import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/stock_families_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/whatsapp_share_chooser.dart';

/// 📊 État de Stock Professionnel — Stock Actuel OU Historique à Date & Heure exacte,
/// avec 3 méthodes de valorisation :
///   1. Dernier Prix d'Achat (DPA)
///   2. Prix Moyen Pondéré (PMP)
///   3. Prix de Vente (Catalogue / Fiche Technique)
class StockStatePanel extends StatefulWidget {
  final PosStore store;
  const StockStatePanel({super.key, required this.store});

  @override
  State<StockStatePanel> createState() => _StockStatePanelState();
}

class _StockStatePanelState extends State<StockStatePanel> {
  String _datePreset = 'NOW'; // NOW | YESTERDAY | 2DAYS | LAST_MONTH | LAST_YEAR | CUSTOM
  DateTime _targetDateTime = DateTime.now();
  String _valuationMode = 'PMP'; // DPA | PMP | SALE | ALL3
  String _stockFilter = 'ALL'; // ALL | POSITIVE | LOW
  String _familyFilter = 'ALL'; // ALL | NONE | <familyCode>
  String _search = '';
  int _page = 0;
  static const int _kPageSize = 100;
  String _rowsCacheKey = '';
  List<({
    Ingredient ing,
    StockFamily? fam,
    double qtyAtDate,
    double dpa,
    double pmp,
    double sale,
    double valDpa,
    double valPmp,
    double valSale,
  })> _cachedRows = const [];
  double _cachedSumDpa = 0;
  double _cachedSumPmp = 0;
  double _cachedSumSale = 0;
  final ScrollController _pageScrollCtrl = ScrollController();
  final ScrollController _hScrollCtrl = ScrollController();

  @override
  void dispose() {
    _pageScrollCtrl.dispose();
    _hScrollCtrl.dispose();
    super.dispose();
  }

  void _scrollPageBy(double delta) {
    if (!_pageScrollCtrl.hasClients) return;
    final target = (_pageScrollCtrl.offset + delta)
        .clamp(0.0, _pageScrollCtrl.position.maxScrollExtent);
    _pageScrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
    );
  }

  String _fmtDateTime(DateTime d) {
    final l = d.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  DateTime _effectiveTargetTime() {
    final now = DateTime.now();
    switch (_datePreset) {
      case 'YESTERDAY':
        final y = now.subtract(const Duration(days: 1));
        return DateTime(y.year, y.month, y.day, 23, 59);
      case '2DAYS':
        final y = now.subtract(const Duration(days: 2));
        return DateTime(y.year, y.month, y.day, 23, 59);
      case 'LAST_MONTH':
        final endLastMonth = DateTime(now.year, now.month, 0, 23, 59);
        return endLastMonth;
      case 'LAST_YEAR':
        return DateTime(now.year - 1, 12, 31, 23, 59);
      case 'CUSTOM':
        return _targetDateTime;
      default:
        return now;
    }
  }

  Future<void> _pickCustomDateTime() async {
    final init = _targetDateTime;
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: init.hour, minute: init.minute),
    );
    final hh = pickedTime?.hour ?? 23;
    final mm = pickedTime?.minute ?? 59;
    setState(() {
      _datePreset = 'CUSTOM';
      _targetDateTime = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        hh,
        mm,
      );
    });
  }

  /// Resolves a selling price for an ingredient (direct catalog match by SKU/name
  /// or linked single-ingredient recipe dish).
  double _sellingPriceFor(PosStore store, Ingredient ing) {
    final skuLower = ing.sku.trim().toLowerCase();
    final nameLower = ing.nameFr.trim().toLowerCase();
    for (final m in store.menuItems) {
      if (skuLower.isNotEmpty && m.sku.trim().toLowerCase() == skuLower) {
        return m.priceMru;
      }
      if (m.nameFr.trim().toLowerCase() == nameLower) {
        return m.priceMru;
      }
    }
    // Check BOM links where this ingredient is a primary component
    for (final b in store.recipesBom) {
      if (b.ingredientId == ing.id || b.ingredientId == ing.sku) {
        final dish = store.menuItems
            .where((m) => m.id == b.productId || m.sku == b.productId)
            .firstOrNull;
        if (dish != null && b.qtyPerUnit > 0) {
          return dish.priceMru / b.qtyPerUnit;
        }
      }
    }
    return 0.0;
  }

  bool _isMarketMode(PosStore store) =>
      store.tenantModule == 'market' ||
      Uri.base.host.toLowerCase().contains('market.');

  /// Reverse-replays stock movements strictly AFTER [targetTime] to compute
  /// the exact historical stock of every ingredient / Market article at [targetTime].
  Map<String, double> _computeStockAtTime(PosStore store, DateTime targetTime) {
    if (_isMarketMode(store)) {
      final mkt = store.market;
      final result = <String, double>{
        for (final a in mkt.articles) a.id: a.currentStockBaseUnit,
      };
      if (_datePreset == 'NOW') return result;
      for (final mv in mkt.movements) {
        if (!mv.createdAt.toLocal().isAfter(targetTime)) continue;
        if (!result.containsKey(mv.articleId)) continue;
        result[mv.articleId] =
            ((result[mv.articleId] ?? 0) - mv.qtyDeltaBase).clamp(0.0, 1e12);
      }
      return result;
    }

    final result = <String, double>{
      for (final ing in store.ingredients) ing.id: ing.currentStock,
    };
    if (_datePreset == 'NOW') return result;

    final bySku = <String, String>{
      for (final ing in store.ingredients) ing.sku: ing.id,
    };

    // 1. Reverse purchases strictly after targetTime
    for (final pur in store.restoPurchases) {
      final parsed = DateTime.tryParse(pur.docDate);
      if (parsed == null) continue;
      final purDt = pur.docDate.trim().length <= 10
          ? DateTime(parsed.year, parsed.month, parsed.day, 12, 0)
          : parsed.toLocal();
      if (!purDt.isAfter(targetTime)) continue;
      final isReturn = pur.docNumber.startsWith('RET-') || pur.totalTtcMru < 0;
      for (final l in pur.items) {
        final ingId = result.containsKey(l.ingredientId)
            ? l.ingredientId
            : bySku[l.ingredientId];
        if (ingId == null) continue;
        // Normal purchase added +qty after T -> subtract to go back to T
        // Return subtracted -qty after T -> add back to go back to T
        final delta = isReturn ? l.qty.abs() : -l.qty.abs();
        result[ingId] = ((result[ingId] ?? 0) + delta).clamp(0.0, 1e12);
      }
    }

    // 2. Reverse POS sales consumption strictly after targetTime
    final bomByProduct = <String, List<({String ingId, double qtyPerUnit})>>{};
    for (final b in store.recipesBom) {
      final ingId = result.containsKey(b.ingredientId)
          ? b.ingredientId
          : bySku[b.ingredientId];
      if (ingId == null) continue;
      bomByProduct
          .putIfAbsent(b.productId, () => [])
          .add((ingId: ingId, qtyPerUnit: b.qtyPerUnit));
    }
    for (final o in store.completedOrders) {
      if (o.isTraining) continue;
      final dt = (o.paidAt ?? o.createdAt).toLocal();
      if (!dt.isAfter(targetTime)) continue;
      for (final item in o.items) {
        final lines = bomByProduct[item.item.id] ?? bomByProduct[item.item.sku];
        if (lines != null && lines.isNotEmpty) {
          for (final bl in lines) {
            final consumed = item.quantity * bl.qtyPerUnit;
            result[bl.ingId] =
                ((result[bl.ingId] ?? 0) + consumed).clamp(0.0, 1e12);
          }
        } else {
          // Direct retail match by SKU
          final directId = bySku[item.item.sku];
          if (directId != null) {
            result[directId] =
                ((result[directId] ?? 0) + item.quantity).clamp(0.0, 1e12);
          }
        }
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final targetTime = _effectiveTargetTime();
    final isNow = _datePreset == 'NOW';
    final dateLabel =
        isNow ? 'Stock Actuel (${_fmtDateTime(DateTime.now())})' : 'Stock au ${_fmtDateTime(targetTime)}';
    final isMarket = _isMarketMode(store);
    final stockMap = _computeStockAtTime(store, targetTime);

    final families = isMarket
        ? store.market.taxonomy
            .where((t) => t.level == 2)
            .map((f) => StockFamily(
                  code: f.code.trim().isNotEmpty ? f.code.trim() : f.id,
                  name: f.nameFr,
                ))
            .toList()
        : StockFamiliesStore.loadFamilies(store.tenantCode);
    final famMap = isMarket
        ? const <String, String>{}
        : StockFamiliesStore.loadAssignments(store.tenantCode);
    final validFamilyCodes = families.map((f) => f.code).toSet();
    final effectiveFamFilter = (_familyFilter == 'ALL' ||
            _familyFilter == 'NONE' ||
            validFamilyCodes.contains(_familyFilter))
        ? _familyFilter
        : 'ALL';

    final q = _search.trim().toLowerCase();
    final cacheKey = isMarket
        ? 'M|${store.tenantCode}|$isNow|${targetTime.millisecondsSinceEpoch ~/ 60000}|$effectiveFamFilter|$_stockFilter|$q|${store.market.catalogUpdatedAtMs}|${store.market.articles.length}|${store.market.movements.length}'
        : 'R|${store.tenantCode}|$isNow|${targetTime.millisecondsSinceEpoch ~/ 60000}|$effectiveFamFilter|$_stockFilter|$q|${store.ingredients.length}|${store.restoPurchases.length}';

    if (_rowsCacheKey != cacheKey) {
      final famById = isMarket
          ? <String, StockFamily>{
              for (final t in store.market.taxonomy)
                t.id: StockFamily(
                  code: t.code.trim().isNotEmpty ? t.code.trim() : t.id,
                  name: t.nameFr,
                ),
            }
          : const <String, StockFamily>{};
      final rawRows = isMarket
          ? store.market.articles.map((a) {
              final qtyAtDate = stockMap[a.id] ?? a.currentStockBaseUnit;
              final dpa = a.purchasePriceHtMru > 0
                  ? a.purchasePriceHtMru
                  : a.pmpCostMru;
              final pmp = a.pmpCostMru > 0
                  ? a.pmpCostMru
                  : a.purchasePriceHtMru;
              final sale = a.retailPriceMru;
              final fam = a.familleId != null ? famById[a.familleId!] : null;
              final ing = Ingredient(
                id: a.id,
                sku: a.sku,
                barcode: a.primaryBarcode,
                nameFr: a.nameFr,
                nameAr: a.nameAr,
                unit: a.baseUnit,
                pmpCostMru: pmp,
                currentStock: a.currentStockBaseUnit,
                minStock: a.minStockAlert,
              );
              return (
                ing: ing,
                fam: fam,
                qtyAtDate: qtyAtDate,
                dpa: dpa,
                pmp: pmp,
                sale: sale,
                valDpa: qtyAtDate * dpa,
                valPmp: qtyAtDate * pmp,
                valSale: qtyAtDate * sale,
              );
            })
          : store.ingredients.map((ing) {
              final qtyAtDate = stockMap[ing.id] ?? ing.currentStock;
              final dpa =
                  store.lastPurchasePriceByIngId[ing.id] ?? ing.pmpCostMru;
              final pmp = ing.pmpCostMru;
              final sale = _sellingPriceFor(store, ing);
              final fam = StockFamiliesStore.familyFor(
                store.tenantCode,
                ingredientId: ing.id,
                sku: ing.sku,
                cachedFamilies: families,
                cachedMap: famMap,
              );
              return (
                ing: ing,
                fam: fam,
                qtyAtDate: qtyAtDate,
                dpa: dpa,
                pmp: pmp,
                sale: sale,
                valDpa: qtyAtDate * dpa,
                valPmp: qtyAtDate * pmp,
                valSale: qtyAtDate * sale,
              );
            });
      final computedRows = rawRows.where((r) {
        if (effectiveFamFilter == 'NONE' && r.fam != null) return false;
        if (effectiveFamFilter != 'ALL' &&
            effectiveFamFilter != 'NONE' &&
            r.fam?.code != effectiveFamFilter) {
          return false;
        }
        if (_stockFilter == 'POSITIVE' && r.qtyAtDate <= 0) return false;
        if (_stockFilter == 'LOW' && r.qtyAtDate > r.ing.minStock) {
          return false;
        }
        if (q.isNotEmpty) {
          final hay =
              '${r.ing.nameFr} ${r.ing.sku} ${r.ing.barcode} ${r.ing.unit} ${r.fam?.code ?? ''} ${r.fam?.name ?? ''}'
                  .toLowerCase();
          if (!hay.contains(q)) return false;
        }
        return true;
      }).toList()
        ..sort((a, b) => b.valPmp.compareTo(a.valPmp));

      double sDpa = 0, sPmp = 0, sSale = 0;
      for (final r in computedRows) {
        sDpa += r.valDpa;
        sPmp += r.valPmp;
        sSale += r.valSale;
      }
      _rowsCacheKey = cacheKey;
      _cachedRows = computedRows;
      _cachedSumDpa = sDpa;
      _cachedSumPmp = sPmp;
      _cachedSumSale = sSale;
    }

    final rows = _cachedRows;
    final sumDpa = _cachedSumDpa;
    final sumPmp = _cachedSumPmp;
    final sumSale = _cachedSumSale;

    ({String filename, String content}) buildCsvData() {
      final sb = StringBuffer()
        ..writeln(
            '\uFEFFFamille;Article;SKU;Code-Barres;Unite;Stock Date ($dateLabel);Stock Actuel;DPA (MRU);PMP (MRU);Prix Vente (MRU);Valeur DPA (MRU);Valeur PMP (MRU);Valeur Vente (MRU)');
      for (final r in rows) {
        final famStr = r.fam != null ? r.fam!.displayLabel : '';
        sb.writeln(
            '"${famStr.replaceAll('"', '""')}";"${r.ing.nameFr.replaceAll('"', '""')}";"${r.ing.sku}";"${r.ing.barcode}";"${r.ing.unit}";${r.qtyAtDate.toStringAsFixed(2)};${r.ing.currentStock.toStringAsFixed(2)};${r.dpa.toStringAsFixed(2)};${r.pmp.toStringAsFixed(2)};${r.sale.toStringAsFixed(2)};${r.valDpa.toStringAsFixed(0)};${r.valPmp.toStringAsFixed(0)};${r.valSale.toStringAsFixed(0)}');
      }
      sb.writeln(
          '"";"TOTAUX";"";"";"";"";"";"";"";"";${sumDpa.toStringAsFixed(0)};${sumPmp.toStringAsFixed(0)};${sumSale.toStringAsFixed(0)}');
      return (
        filename:
            'etat_stock_${_fmtDateTime(targetTime).replaceAll(RegExp(r'[^0-9]'), '_')}.csv',
        content: sb.toString(),
      );
    }

    void exportCsv() {
      final d = buildCsvData();
      downloadTextFile(d.filename, d.content);
    }

    String buildPdfHtml() {
      const esc = HtmlEscape();
      final valTitle = _valuationMode == 'DPA'
          ? 'Dernier Prix d\'Achat (DPA)'
          : (_valuationMode == 'SALE'
              ? 'Prix de Vente'
              : (_valuationMode == 'ALL3'
                  ? 'Comparatif DPA · PMP · Vente'
                  : 'Prix Moyen Pondéré (PMP)'));
      final trs = rows
          .map((r) => '<tr>'
              '<td><b>${esc.convert(r.ing.nameFr)}</b> <span style="color:#64748b;font-size:10px;">${esc.convert(r.ing.sku)}</span></td>'
              '<td style="text-align:right;font-weight:800;">${r.qtyAtDate.toStringAsFixed(r.qtyAtDate == r.qtyAtDate.roundToDouble() ? 0 : 2)} ${esc.convert(r.ing.unit)}</td>'
              '<td style="text-align:right;">${r.dpa.toStringAsFixed(1)}</td>'
              '<td style="text-align:right;">${r.pmp.toStringAsFixed(1)}</td>'
              '<td style="text-align:right;">${r.sale > 0 ? r.sale.toStringAsFixed(0) : '—'}</td>'
              '<td style="text-align:right;">${r.valDpa.toStringAsFixed(0)}</td>'
              '<td style="text-align:right;font-weight:800;color:#1e3a8a;">${r.valPmp.toStringAsFixed(0)}</td>'
              '<td style="text-align:right;color:#15803d;font-weight:800;">${r.valSale > 0 ? r.valSale.toStringAsFixed(0) : '—'}</td>'
              '</tr>')
          .join('');
      return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:10px;">
  <h2 style="margin:0 0 4px;color:#1e3a8a;">État de Stock & Valorisation — ${esc.convert(store.tenantName)}</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:10px;">
    <b>${esc.convert(dateLabel)}</b> · Valorisation : <b>$valTitle</b> · ${rows.length} article(s)<br/>
    Valeur DPA : <b>${sumDpa.toStringAsFixed(0)} MRU</b> · Valeur PMP : <b>${sumPmp.toStringAsFixed(0)} MRU</b> · Valeur Vente : <b>${sumSale.toStringAsFixed(0)} MRU</b>
  </div>
  <table border="1" cellspacing="0" cellpadding="5" style="width:100%;border-collapse:collapse;font-size:11px;">
    <thead style="background:#e2e8f0;font-weight:800;">
      <tr><th>Article</th><th style="text-align:right;">Qté</th><th style="text-align:right;">DPA</th><th style="text-align:right;">PMP</th><th style="text-align:right;">P. Vente</th><th style="text-align:right;">Val. DPA</th><th style="text-align:right;">Val. PMP</th><th style="text-align:right;">Val. Vente</th></tr>
    </thead>
    <tbody>$trs</tbody>
    <tfoot style="background:#f1f5f9;font-weight:900;">
      <tr><td colspan="5">TOTAUX VALORISATION STOCK</td><td style="text-align:right;">${sumDpa.toStringAsFixed(0)} MRU</td><td style="text-align:right;color:#1e3a8a;">${sumPmp.toStringAsFixed(0)} MRU</td><td style="text-align:right;color:#15803d;">${sumSale.toStringAsFixed(0)} MRU</td></tr>
    </tfoot>
  </table>
</div>''';
    }

    void exportPdf() {
      printReportA4Html('État de Stock — $dateLabel', buildPdfHtml());
    }

    String buildWhatsAppMessage() => '''*État de Stock — ${store.tenantName}*
$dateLabel · ${rows.length} article(s)
• Valeur Dernier Prix d'Achat (DPA) : *${sumDpa.toStringAsFixed(0)} MRU*
• Valeur Prix Moyen Pondéré (PMP) : *${sumPmp.toStringAsFixed(0)} MRU*
• Valeur Prix de Vente (CA potentiel) : *${sumSale.toStringAsFixed(0)} MRU*''';

    void shareWhatsApp() {
      openExternalUrl(
          'https://wa.me/?text=${Uri.encodeComponent(buildWhatsAppMessage())}');
    }

    Widget kpiBox(String label, String val, Color c, bool active) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: c.withValues(alpha: active ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: c.withValues(alpha: active ? 0.7 : 0.3),
              width: active ? 1.6 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: p.textMuted)),
            Text(val,
                style: TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w900, color: c)),
          ],
        ),
      );
    }

    return Focus(
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowDown) {
          _scrollPageBy(120);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          _scrollPageBy(-120);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.pageDown) {
          _scrollPageBy(360);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.pageUp) {
          _scrollPageBy(-360);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scrollbar(
        controller: _pageScrollCtrl,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _pageScrollCtrl,
          padding: const EdgeInsets.only(right: 10, bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
        // 1. Date & Time Selector + Valuation Mode + Exports
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final pr in const [
                    ('NOW', '⚡ Actuel'),
                    ('YESTERDAY', '📅 Hier (23:59)'),
                    ('2DAYS', '📅 Avant-hier'),
                    ('LAST_MONTH', '📅 Fin mois dernier'),
                    ('LAST_YEAR', '📅 Fin année dernière'),
                  ])
                    ChoiceChip(
                      selected: _datePreset == pr.$1,
                      label: Text(pr.$2, style: const TextStyle(fontSize: 11.5)),
                      onSelected: (_) => setState(() => _datePreset = pr.$1),
                    ),
                  OutlinedButton.icon(
                    onPressed: _pickCustomDateTime,
                    icon: const Icon(Icons.calendar_month_rounded, size: 16),
                    label: Text(
                      _datePreset == 'CUSTOM'
                          ? '🗓️ ${_fmtDateTime(_targetDateTime)}'
                          : '🗓️ Date & Heure exacte',
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Valorisation :',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: p.textMuted)),
                  for (final vm in const [
                    ('DPA', '🏷️ Dernier Prix Achat (DPA)'),
                    ('PMP', '⚖️ Prix Moyen Pondéré (PMP)'),
                    ('SALE', '💰 Prix de Vente'),
                    ('ALL3', '📊 Comparer les 3'),
                  ])
                    ChoiceChip(
                      selected: _valuationMode == vm.$1,
                      label: Text(vm.$2, style: const TextStyle(fontSize: 11.5)),
                      onSelected: (_) => setState(() => _valuationMode = vm.$1),
                    ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 215,
                    height: 34,
                    child: TextField(
                      onChanged: (v) => setState(() => _search = v),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.qr_code_scanner_rounded, size: 16),
                        hintText: 'Code-barres, SKU, article...',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  DropdownButton<String>(
                    value: effectiveFamFilter,
                    underline: const SizedBox.shrink(),
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary),
                    items: [
                      const DropdownMenuItem(
                          value: 'ALL', child: Text('🏷️ Toutes familles')),
                      for (final f in families)
                        DropdownMenuItem(
                            value: f.code, child: Text('🏷️ ${f.displayLabel}')),
                      const DropdownMenuItem(
                          value: 'NONE', child: Text('— Sans famille')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _familyFilter = v);
                    },
                  ),
                  OutlinedButton.icon(
                    onPressed: () => showStockFamiliesManagerDialog(
                      context,
                      store,
                      onChanged: () => setState(() {}),
                    ),
                    icon: const Icon(Icons.category_outlined, size: 15),
                    label: Text('Familles (${families.length})',
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                  DropdownButton<String>(
                    value: _stockFilter,
                    underline: const SizedBox.shrink(),
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary),
                    items: const [
                      DropdownMenuItem(value: 'ALL', child: Text('Tous articles')),
                      DropdownMenuItem(
                          value: 'POSITIVE', child: Text('✅ En stock (> 0)')),
                      DropdownMenuItem(
                          value: 'LOW', child: Text('⚠️ Stock bas / Rupture')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _stockFilter = v);
                    },
                  ),
                  OutlinedButton.icon(
                    onPressed: exportCsv,
                    icon: const Icon(Icons.table_chart_rounded, size: 15),
                    label: const Text('Excel', style: TextStyle(fontSize: 11.5)),
                  ),
                  OutlinedButton.icon(
                    onPressed: exportPdf,
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                    label: const Text('PDF A4', style: TextStyle(fontSize: 11.5)),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => showWhatsAppShareChooser(
                      context: context,
                      title: 'État de Stock',
                      onOpenWhatsApp: shareWhatsApp,
                      onExportPdf: exportPdf,
                      onExportCsv: exportCsv,
                      messageText: buildWhatsAppMessage(),
                      tenantCode: store.tenantCode,
                      buildPdfHtml: buildPdfHtml,
                      buildCsvData: buildCsvData,
                    ),
                    icon: const Icon(Icons.share_rounded, size: 15),
                    label:
                        const Text('WhatsApp', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // 2. KPI Strip
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            kpiBox('📅 Référence', dateLabel, p.textPrimary, false),
            kpiBox('Articles', '${rows.length}', p.accent, false),
            kpiBox('🏷️ Valeur DPA', '${sumDpa.toStringAsFixed(0)} MRU',
                Colors.indigo, _valuationMode == 'DPA' || _valuationMode == 'ALL3'),
            kpiBox('⚖️ Valeur PMP', '${sumPmp.toStringAsFixed(0)} MRU',
                p.primary, _valuationMode == 'PMP' || _valuationMode == 'ALL3'),
            kpiBox('💰 Valeur Vente', '${sumSale.toStringAsFixed(0)} MRU',
                p.success, _valuationMode == 'SALE' || _valuationMode == 'ALL3'),
          ],
        ),
        const SizedBox(height: 10),
        // 3. Stock Table (pleine page fluide avec scroll vertical global + horizontal)
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text('Aucun article trouvé pour ce filtre.',
                        style: TextStyle(color: p.textMuted)),
                  ),
                )
              : Builder(builder: (_) {
                  final totalPages =
                      (rows.length / _kPageSize).ceil().clamp(1, 999999);
                  final safePage = _page.clamp(0, totalPages - 1);
                  final start = safePage * _kPageSize;
                  final end = (start + _kPageSize).clamp(0, rows.length);
                  final pageRows = rows.sublist(start, end);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Scrollbar(
                        controller: _hScrollCtrl,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          controller: _hScrollCtrl,
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                        headingRowHeight: 38,
                        dataRowMinHeight: 38,
                        dataRowMaxHeight: 46,
                        columnSpacing: 16,
                        columns: [
                          const DataColumn(
                              label: Text('Article & SKU',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800))),
                          DataColumn(
                              label: Text(isNow ? 'Stock Actuel' : 'Stock à Date',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                              numeric: true),
                          if (!isNow)
                            const DataColumn(
                                label: Text('Actuel',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                                numeric: true),
                          if (_valuationMode == 'DPA' ||
                              _valuationMode == 'ALL3') ...[
                            const DataColumn(
                                label: Text('DPA Unit.',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                                numeric: true),
                            const DataColumn(
                                label: Text('Valeur DPA',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                                numeric: true),
                          ],
                          if (_valuationMode == 'PMP' ||
                              _valuationMode == 'ALL3') ...[
                            const DataColumn(
                                label: Text('PMP Unit.',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                                numeric: true),
                            const DataColumn(
                                label: Text('Valeur PMP',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                                numeric: true),
                          ],
                          if (_valuationMode == 'SALE' ||
                              _valuationMode == 'ALL3') ...[
                            const DataColumn(
                                label: Text('Prix Vente',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                                numeric: true),
                            const DataColumn(
                                label: Text('Valeur Vente',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                                numeric: true),
                          ],
                        ],
                        rows: pageRows.map((r) {
                          final resQty = (isNow && _isMarketMode(widget.store))
                              ? widget.store.market
                                  .reservedQtyForArticle(r.ing.id)
                              : 0.0;
                          final dispQty = r.qtyAtDate - resQty;
                          final isLow = dispQty <= r.ing.minStock;
                          String fmtQ(double v) => v.toStringAsFixed(
                              v == v.roundToDouble() ? 0 : 2);
                          return DataRow(cells: [
                            DataCell(Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.ing.nameFr,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5)),
                                Text(
                                    '${r.fam != null ? '[${r.fam!.code}] ${r.fam!.name} · ' : ''}${r.ing.sku}${r.ing.barcode.isNotEmpty ? ' · CB: ${r.ing.barcode}' : ''}',
                                    style: TextStyle(
                                        fontSize: 10.5, color: p.textMuted)),
                              ],
                            )),
                            DataCell(resQty > 0.0001
                                ? Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        'Dispo ${fmtQ(dispQty)} ${r.ing.unit}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                          color: isLow
                                              ? p.danger
                                              : Colors.deepOrange,
                                        ),
                                      ),
                                      Text(
                                        '🔒 Rés. ${fmtQ(resQty)} · Brut ${fmtQ(r.qtyAtDate)}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.orange.shade800,
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    '${fmtQ(r.qtyAtDate)} ${r.ing.unit}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: isLow ? p.danger : p.textPrimary,
                                    ),
                                  )),
                            if (!isNow)
                              DataCell(Text(
                                '${r.ing.currentStock.toStringAsFixed(r.ing.currentStock == r.ing.currentStock.roundToDouble() ? 0 : 2)} ${r.ing.unit}',
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted),
                              )),
                            if (_valuationMode == 'DPA' ||
                                _valuationMode == 'ALL3') ...[
                              DataCell(
                                  Text('${r.dpa.toStringAsFixed(1)} MRU')),
                              DataCell(Text(
                                '${r.valDpa.toStringAsFixed(0)} MRU',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: Colors.indigo),
                              )),
                            ],
                            if (_valuationMode == 'PMP' ||
                                _valuationMode == 'ALL3') ...[
                              DataCell(
                                  Text('${r.pmp.toStringAsFixed(1)} MRU')),
                              DataCell(Text(
                                '${r.valPmp.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: p.primary),
                              )),
                            ],
                            if (_valuationMode == 'SALE' ||
                                _valuationMode == 'ALL3') ...[
                              DataCell(Text(r.sale > 0
                                  ? '${r.sale.toStringAsFixed(0)} MRU'
                                  : '—')),
                              DataCell(Text(
                                r.valSale > 0
                                    ? '${r.valSale.toStringAsFixed(0)} MRU'
                                    : '—',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: p.success),
                              )),
                            ],
                          ]);
                        }).toList(),
                          ),
                        ),
                      ),
                      if (rows.length > _kPageSize)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: p.surfaceAlt,
                            border: Border(top: BorderSide(color: p.border)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Affichage ${start + 1}–$end sur ${rows.length} articles (Page ${safePage + 1} / $totalPages)',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.textMuted),
                              ),
                              Row(
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: safePage > 0
                                        ? () =>
                                            setState(() => _page = safePage - 1)
                                        : null,
                                    icon: const Icon(Icons.chevron_left_rounded,
                                        size: 18),
                                    label: const Text('Précédent'),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton.icon(
                                    onPressed: safePage + 1 < totalPages
                                        ? () =>
                                            setState(() => _page = safePage + 1)
                                        : null,
                                    icon: const Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18),
                                    label: const Text('Suivant'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                }),
        ),
            ],
          ),
        ),
      ),
    );
  }
}
