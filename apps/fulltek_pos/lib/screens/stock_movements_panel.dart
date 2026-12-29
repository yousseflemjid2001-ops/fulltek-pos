import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../models/pos_models.dart';
import '../services/depot_pos_link_service.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../services/web_printer.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _SupplierReturnRecord {
  final String id;
  final String date;
  final String supplierName;
  final String ingredientName;
  final String unit;
  final double qty;
  final double unitCostMru;
  final String reason;

  const _SupplierReturnRecord({
    required this.id,
    required this.date,
    required this.supplierName,
    required this.ingredientName,
    required this.unit,
    required this.qty,
    required this.unitCostMru,
    required this.reason,
  });

  double get totalMru => qty * unitCostMru;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'supplierName': supplierName,
        'ingredientName': ingredientName,
        'unit': unit,
        'qty': qty,
        'unitCostMru': unitCostMru,
        'reason': reason,
      };

  factory _SupplierReturnRecord.fromJson(Map<String, dynamic> m) =>
      _SupplierReturnRecord(
        id: '${m['id'] ?? ''}',
        date: '${m['date'] ?? ''}',
        supplierName: '${m['supplierName'] ?? ''}',
        ingredientName: '${m['ingredientName'] ?? ''}',
        unit: '${m['unit'] ?? 'u'}',
        qty: ((m['qty'] ?? 0) as num).toDouble(),
        unitCostMru: ((m['unitCostMru'] ?? 0) as num).toDouble(),
        reason: '${m['reason'] ?? ''}',
      );
}

class _UnifiedStockMove {
  final String category; // ENTREE | VENTE_POS | VENTE_B2B | AVOIR_CLIENT | RETOUR_FOURN | PERTE | INVENTAIRE | TRANSFERT
  final String badgeLabel;
  final Color color;
  final IconData icon;
  final DateTime sortDate;
  final String dateLabel;
  final String docRef;
  final String partyOrNote;
  final String itemName;
  final double qtyDelta;
  final double? stockAfter;
  final String unit;
  final double valueMru;
  final String staffName;

  const _UnifiedStockMove({
    required this.category,
    required this.badgeLabel,
    required this.color,
    required this.icon,
    required this.sortDate,
    required this.dateLabel,
    required this.docRef,
    required this.partyOrNote,
    required this.itemName,
    required this.qtyDelta,
    this.stockAfter,
    required this.unit,
    required this.valueMru,
    this.staffName = '',
  });
}

/// Ouvre le dialogue officiel « Nouveau Retour Fournisseur » depuis n'importe quel onglet
/// (barre d'actions Stock & Achats ou Mouvement de Stock) : crée la pièce RET-xxxx,
/// diminue la dette 401 + déduit le stock + ouvre le Bon de Retour A4 imprimable.
Future<void> showQuickSupplierReturnDialog(
    BuildContext context, PosStore store) async {
  final isMkt = (store.tenantModule == 'market' ||
          Uri.base.host.toLowerCase().contains('market.')) &&
      store.market.articles.isNotEmpty;
  if (!isMkt && store.ingredients.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Aucun article disponible en stock.')),
    );
    return;
  }

  int? selectedSupId =
      store.restoSuppliers.isNotEmpty ? store.restoSuppliers.first.id : null;
  String supplierName = store.restoSuppliers.isNotEmpty
      ? store.restoSuppliers.first.name
      : 'Fournisseur';
  MarketArticle? selectedArt = isMkt ? store.market.articles.first : null;
  Ingredient? selectedIng = !isMkt ? store.ingredients.first : null;

  final qtyCtrl = TextEditingController(text: '1');
  final costCtrl = TextEditingController(
    text: (isMkt
            ? (selectedArt?.effectiveCostMru ?? 0)
            : (selectedIng?.pmpCostMru ?? 0))
        .toStringAsFixed(0),
  );
  final reasonCtrl =
      TextEditingController(text: 'Produit non conforme / Périmé');
  String? err;

  String fmtNow() {
    final l = DateTime.now().toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }

  void printVoucher({
    required String docNumber,
    required String itemName,
    required String unit,
    required double qty,
    required double unitCostMru,
    required String reason,
  }) {
    final total = qty * unitCostMru;
    final staff = store.currentStaff?.name ?? 'Gérant';
    final html = '''
      <style>@page { size: A4 portrait; margin: 14mm; }</style>
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:10px;max-width:740px;">
        <div style="display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2px solid #ea580c;padding-bottom:10px;margin-bottom:14px;">
          <div>
            <div style="font-size:18px;font-weight:900;color:#0f172a;">${store.tenantName}</div>
            ${store.storePhone.isNotEmpty ? '<div style="font-size:11px;color:#475569;">Tél : ${store.storePhone}</div>' : ''}
            ${store.storeAddress.isNotEmpty ? '<div style="font-size:11px;color:#475569;">${store.storeAddress}</div>' : ''}
          </div>
          <div style="text-align:right;">
            <div style="font-size:16px;font-weight:900;color:#c2410c;">BON DE RETOUR / AVOIR FOURNISSEUR</div>
            <div style="font-size:12px;font-weight:800;color:#0f172a;">N° Pièce : $docNumber</div>
            <div style="font-size:11px;color:#475569;">Date : ${fmtNow()}</div>
          </div>
        </div>
        <div style="background:#fff7ed;border:1px solid #fdba74;border-radius:8px;padding:10px 14px;margin-bottom:14px;font-size:12px;">
          <b>Fournisseur :</b> $supplierName<br/>
          <b>Motif du retour :</b> ${reason.isNotEmpty ? reason : 'Produit non conforme / Retour stock'}<br/>
          <b>Établi par :</b> $staff
        </div>
        <table border="1" cellspacing="0" cellpadding="8" style="width:100%;border-collapse:collapse;font-size:12px;margin-bottom:16px;">
          <thead>
            <tr style="background:#f8fafc;">
              <th style="text-align:left;">Article / Désignation</th>
              <th style="text-align:right;">Quantité Retournée</th>
              <th style="text-align:right;">P.U Achat (MRU)</th>
              <th style="text-align:right;">Total Avoir (MRU)</th>
            </tr>
          </thead>
          <tbody>
            <tr>
              <td><b>$itemName</b></td>
              <td style="text-align:right;">-${qty.toStringAsFixed(qty % 1 == 0 ? 0 : 2)} $unit</td>
              <td style="text-align:right;">${unitCostMru.toStringAsFixed(2)} MRU</td>
              <td style="text-align:right;font-weight:900;color:#c2410c;">-${total.toStringAsFixed(0)} MRU</td>
            </tr>
          </tbody>
        </table>
        <div style="text-align:right;font-size:15px;font-weight:900;color:#c2410c;margin-bottom:22px;">
          TOTAL À DÉDUIRE DU COMPTE FOURNISSEUR (401) : -${total.toStringAsFixed(0)} MRU
        </div>
        <div style="display:flex;justify-content:space-between;gap:18px;font-size:11px;">
          <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:82px;border-radius:6px;">
            <b>Cachet &amp; Signature Magasin / Expéditeur :</b><br/>
            <span style="color:#64748b;">Opérateur : $staff</span>
          </div>
          <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:82px;border-radius:6px;">
            <b>Accusé de Réception Fournisseur / Livreur :</b><br/>
            <span style="color:#64748b;">Marchandise reprise conforme · Nom, CNI/Tél &amp; Signature</span>
          </div>
        </div>
      </div>
    ''';
    printReportA4Html('$docNumber - Retour Fournisseur $supplierName', html);
  }

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        final curUnit = isMkt
            ? (selectedArt?.baseUnit ?? 'pcs')
            : (selectedIng?.unit ?? 'u');
        return AlertDialog(
          title: const Text('↩️ Nouveau Retour Fournisseur (Sortie Stock)'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (err != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(err!,
                          style: const TextStyle(color: Colors.redAccent)),
                    ),
                  if (store.restoSuppliers.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: supplierName,
                      decoration:
                          const InputDecoration(labelText: 'Fournisseur'),
                      items: store.restoSuppliers
                          .map((s) => DropdownMenuItem(
                              value: s.name, child: Text(s.name)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          final hit = store.restoSuppliers
                              .where((s) => s.name == v)
                              .firstOrNull;
                          setD(() {
                            supplierName = v;
                            selectedSupId = hit?.id;
                          });
                        }
                      },
                    ),
                  const SizedBox(height: 8),
                  if (isMkt)
                    DropdownButtonFormField<String>(
                      initialValue: selectedArt!.id,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Article retourné'),
                      items: store.market.articles
                          .map((a) => DropdownMenuItem(
                                value: a.id,
                                child: Text(
                                  '${a.nameFr} (Stock: ${a.currentStockBaseUnit.toStringAsFixed(a.currentStockBaseUnit % 1 == 0 ? 0 : 2)} ${a.baseUnit})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (id) {
                        final f = store.market.articles
                            .where((a) => a.id == id)
                            .firstOrNull;
                        if (f != null) {
                          setD(() {
                            selectedArt = f;
                            costCtrl.text =
                                f.effectiveCostMru.toStringAsFixed(0);
                          });
                        }
                      },
                    )
                  else
                    DropdownButtonFormField<String>(
                      initialValue: selectedIng!.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'Marchandise retournée'),
                      items: store.ingredients
                          .map((i) => DropdownMenuItem(
                                value: i.id,
                                child: Text(
                                    '${i.nameFr} (Stock: ${i.currentStock.toStringAsFixed(1)} ${i.unit})'),
                              ))
                          .toList(),
                      onChanged: (id) {
                        final f = store.ingredients
                            .where((i) => i.id == id)
                            .firstOrNull;
                        if (f != null) {
                          setD(() {
                            selectedIng = f;
                            costCtrl.text = f.pmpCostMru.toStringAsFixed(0);
                          });
                        }
                      },
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: qtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Quantité ($curUnit) *',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: costCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Prix Unit. (MRU)',
                            suffixText: 'MRU',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: reasonCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Motif du retour'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler')),
            FilledButton.icon(
              icon: const Icon(Icons.assignment_return_rounded, size: 16),
              label: const Text('Valider Retour + Bon A4'),
              onPressed: () async {
                final q = double.tryParse(
                        qtyCtrl.text.trim().replaceAll(',', '.')) ??
                    0;
                final c = double.tryParse(
                        costCtrl.text.trim().replaceAll(',', '.')) ??
                    0;
                if (q <= 0) {
                  setD(() => err = 'Quantité > 0 requise.');
                  return;
                }
                final now = DateTime.now();
                final refId = 'RET-${now.millisecondsSinceEpoch % 1000000}';
                final cleanReason = reasonCtrl.text.trim();
                if (isMkt && selectedArt != null) {
                  final retDoc = await store.createStandaloneSupplierReturn(
                    supplierId: selectedSupId,
                    supplierName: supplierName,
                    itemId: selectedArt!.id,
                    itemName: selectedArt!.nameFr,
                    unit: selectedArt!.baseUnit,
                    qty: q,
                    unitCostMru: c,
                    reason: cleanReason,
                    docNumber: refId,
                  );
                  store.market.reversePurchaseStock(
                    lines: [
                      (
                        articleId: selectedArt!.id,
                        articleName: selectedArt!.nameFr,
                        qtyBase: q,
                        unitCostHtMru: c,
                      ),
                    ],
                    ref: retDoc.docNumber,
                    reason: 'Retour $supplierName · $cleanReason',
                    staffName: store.currentStaff?.name ?? 'Gérant',
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  printVoucher(
                    docNumber: retDoc.docNumber,
                    itemName: selectedArt!.nameFr,
                    unit: selectedArt!.baseUnit,
                    qty: q,
                    unitCostMru: c,
                    reason: cleanReason,
                  );
                  return;
                } else if (selectedIng != null) {
                  final retDoc = await store.createStandaloneSupplierReturn(
                    supplierId: selectedSupId,
                    supplierName: supplierName,
                    itemId: selectedIng!.id,
                    itemName: selectedIng!.nameFr,
                    unit: selectedIng!.unit,
                    qty: q,
                    unitCostMru: c,
                    reason: cleanReason,
                    docNumber: refId,
                  );
                  final nextStock =
                      (selectedIng!.currentStock - q).clamp(0.0, 9999999.0);
                  await store.updateIngredient(
                    id: selectedIng!.id,
                    nameFr: selectedIng!.nameFr,
                    nameAr: selectedIng!.nameAr,
                    barcode: selectedIng!.barcode,
                    unit: selectedIng!.unit,
                    currentStock: nextStock,
                    minThreshold: selectedIng!.minStock,
                    pmpCostMru: selectedIng!.pmpCostMru,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  printVoucher(
                    docNumber: retDoc.docNumber,
                    itemName: selectedIng!.nameFr,
                    unit: selectedIng!.unit,
                    qty: q,
                    unitCostMru: c,
                    reason: cleanReason,
                  );
                  return;
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
          ],
        );
      },
    ),
  );
  qtyCtrl.dispose();
  costCtrl.dispose();
  reasonCtrl.dispose();
}

/// Journal complet "Mouvement de Stock" : regroupe TOUS les mouvements
/// (Entrées/Réceptions, Ventes Caisse POS, Ventes B2B BL/Factures, Avoirs/Retours Clients,
/// Retours Fournisseurs, Pertes/Casse, Inventaires/Ajustements, Transferts Dépôts)
/// avec un code couleur distinct par type pour une traçabilité immédiate.
class StockMovementsPanel extends StatefulWidget {
  final PosStore store;
  const StockMovementsPanel({super.key, required this.store});

  @override
  State<StockMovementsPanel> createState() => _StockMovementsPanelState();
}

class _StockMovementsPanelState extends State<StockMovementsPanel> {
  final List<_SupplierReturnRecord> _returns = [];
  String _filterType = 'ALL';
  String _datePeriod = 'ALL'; // ALL | TODAY | YESTERDAY | 7D | MONTH | YEAR | CUSTOM
  DateTime? _customDate;
  String _searchQuery = '';

  bool _matchesDatePeriod(DateTime dt) {
    if (_datePeriod == 'ALL') return true;
    final l = dt.toLocal();
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final dOnly = DateTime(l.year, l.month, l.day);
    switch (_datePeriod) {
      case 'TODAY':
        return dOnly == todayStart;
      case 'YESTERDAY':
        return dOnly == todayStart.subtract(const Duration(days: 1));
      case '7D':
        return !dOnly.isBefore(todayStart.subtract(const Duration(days: 6)));
      case 'MONTH':
        return l.year == now.year && l.month == now.month;
      case 'YEAR':
        return l.year == now.year;
      case 'CUSTOM':
        if (_customDate == null) return true;
        return l.year == _customDate!.year &&
            l.month == _customDate!.month &&
            l.day == _customDate!.day;
      default:
        return true;
    }
  }

  bool get _isMarketMode =>
      widget.store.tenantModule == 'market' ||
      Uri.base.host.toLowerCase().contains('market.');

  String get _storageKey {
    final code = widget.store.tenantCode.trim();
    return code.isNotEmpty
        ? 'fulltek_supplier_returns_v1_$code'
        : 'fulltek_supplier_returns_v1';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    try {
      final raw = localStorageRead(_storageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final list = jsonDecode(raw);
      _returns.clear();
      if (list is List) {
        for (final item in list.whereType<Map>()) {
          _returns.add(
              _SupplierReturnRecord.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    } catch (_) {}
  }

  void _save() {
    try {
      localStorageWrite(
        _storageKey,
        jsonEncode(_returns.map((r) => r.toJson()).toList()),
      );
    } catch (_) {}
  }

  String _fmtDateTime(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }

  DateTime _parseDateStr(String s) {
    final parsed = DateTime.tryParse(s.trim());
    if (parsed != null) return parsed;
    return DateTime.now();
  }

  void _printSupplierReturnVoucherA4(
    PosStore store, {
    required String docNumber,
    required String supplierName,
    required String itemName,
    required String unit,
    required double qty,
    required double unitCostMru,
    required String reason,
  }) {
    final total = qty * unitCostMru;
    final nowStr = _fmtDateTime(DateTime.now());
    final staff = store.currentStaff?.name ?? 'Gérant';
    final html = '''
      <style>@page { size: A4 portrait; margin: 14mm; }</style>
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:10px;max-width:740px;">
        <div style="display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2px solid #ea580c;padding-bottom:10px;margin-bottom:14px;">
          <div>
            <div style="font-size:18px;font-weight:900;color:#0f172a;">${store.tenantName}</div>
            ${store.storePhone.isNotEmpty ? '<div style="font-size:11px;color:#475569;">Tél : ${store.storePhone}</div>' : ''}
            ${store.storeAddress.isNotEmpty ? '<div style="font-size:11px;color:#475569;">${store.storeAddress}</div>' : ''}
          </div>
          <div style="text-align:right;">
            <div style="font-size:16px;font-weight:900;color:#c2410c;">BON DE RETOUR / AVOIR FOURNISSEUR</div>
            <div style="font-size:12px;font-weight:800;color:#0f172a;">N° Pièce : $docNumber</div>
            <div style="font-size:11px;color:#475569;">Date : $nowStr</div>
          </div>
        </div>
        <div style="background:#fff7ed;border:1px solid #fdba74;border-radius:8px;padding:10px 14px;margin-bottom:14px;font-size:12px;">
          <b>Fournisseur :</b> $supplierName<br/>
          <b>Motif du retour :</b> ${reason.isNotEmpty ? reason : 'Produit non conforme / Retour stock'}<br/>
          <b>Établi par :</b> $staff
        </div>
        <table border="1" cellspacing="0" cellpadding="8" style="width:100%;border-collapse:collapse;font-size:12px;margin-bottom:16px;">
          <thead>
            <tr style="background:#f8fafc;">
              <th style="text-align:left;">Article / Désignation</th>
              <th style="text-align:right;">Quantité Retournée</th>
              <th style="text-align:right;">P.U Achat (MRU)</th>
              <th style="text-align:right;">Total Avoir (MRU)</th>
            </tr>
          </thead>
          <tbody>
            <tr>
              <td><b>$itemName</b></td>
              <td style="text-align:right;">-${qty.toStringAsFixed(qty % 1 == 0 ? 0 : 2)} $unit</td>
              <td style="text-align:right;">${unitCostMru.toStringAsFixed(2)} MRU</td>
              <td style="text-align:right;font-weight:900;color:#c2410c;">-${total.toStringAsFixed(0)} MRU</td>
            </tr>
          </tbody>
        </table>
        <div style="text-align:right;font-size:15px;font-weight:900;color:#c2410c;margin-bottom:22px;">
          TOTAL À DÉDUIRE DU COMPTE FOURNISSEUR (401) : -${total.toStringAsFixed(0)} MRU
        </div>
        <div style="display:flex;justify-content:space-between;gap:18px;font-size:11px;">
          <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:82px;border-radius:6px;">
            <b>Cachet &amp; Signature Magasin / Expéditeur :</b><br/>
            <span style="color:#64748b;">Opérateur : $staff</span>
          </div>
          <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:82px;border-radius:6px;">
            <b>Accusé de Réception Fournisseur / Livreur :</b><br/>
            <span style="color:#64748b;">Marchandise reprise conforme · Nom, CNI/Tél &amp; Signature</span>
          </div>
        </div>
      </div>
    ''';
    printReportA4Html('$docNumber - Retour Fournisseur $supplierName', html);
  }

  Future<void> _openSupplierReturnDialog() async {
    final store = widget.store;
    final isMkt = _isMarketMode && store.market.articles.isNotEmpty;
    if (!isMkt && store.ingredients.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Aucun article disponible en stock.')),
      );
      return;
    }

    int? selectedSupId =
        store.restoSuppliers.isNotEmpty ? store.restoSuppliers.first.id : null;
    String supplierName = store.restoSuppliers.isNotEmpty
        ? store.restoSuppliers.first.name
        : 'Fournisseur';
    MarketArticle? selectedArt = isMkt ? store.market.articles.first : null;
    Ingredient? selectedIng = !isMkt ? store.ingredients.first : null;

    final qtyCtrl = TextEditingController(text: '1');
    final costCtrl = TextEditingController(
      text: (isMkt
              ? (selectedArt?.effectiveCostMru ?? 0)
              : (selectedIng?.pmpCostMru ?? 0))
          .toStringAsFixed(0),
    );
    final reasonCtrl =
        TextEditingController(text: 'Produit non conforme / Périmé');
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final curUnit = isMkt
              ? (selectedArt?.baseUnit ?? 'pcs')
              : (selectedIng?.unit ?? 'u');
          return AlertDialog(
            title: const Text('↩️ Nouveau Retour Fournisseur (Sortie Stock)'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (err != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(err!,
                            style: const TextStyle(color: Colors.redAccent)),
                      ),
                    if (store.restoSuppliers.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: supplierName,
                        decoration:
                            const InputDecoration(labelText: 'Fournisseur'),
                        items: store.restoSuppliers
                            .map((s) => DropdownMenuItem(
                                value: s.name, child: Text(s.name)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            final hit = store.restoSuppliers
                                .where((s) => s.name == v)
                                .firstOrNull;
                            setD(() {
                              supplierName = v;
                              selectedSupId = hit?.id;
                            });
                          }
                        },
                      ),
                    const SizedBox(height: 8),
                    if (isMkt)
                      DropdownButtonFormField<String>(
                        initialValue: selectedArt!.id,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Article retourné'),
                        items: store.market.articles
                            .map((a) => DropdownMenuItem(
                                  value: a.id,
                                  child: Text(
                                    '${a.nameFr} (Stock: ${a.currentStockBaseUnit.toStringAsFixed(a.currentStockBaseUnit % 1 == 0 ? 0 : 2)} ${a.baseUnit})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ))
                            .toList(),
                        onChanged: (id) {
                          final f = store.market.articles
                              .where((a) => a.id == id)
                              .firstOrNull;
                          if (f != null) {
                            setD(() {
                              selectedArt = f;
                              costCtrl.text =
                                  f.effectiveCostMru.toStringAsFixed(0);
                            });
                          }
                        },
                      )
                    else
                      DropdownButtonFormField<String>(
                        initialValue: selectedIng!.id,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Marchandise retournée'),
                        items: store.ingredients
                            .map((i) => DropdownMenuItem(
                                  value: i.id,
                                  child: Text(
                                      '${i.nameFr} (Stock: ${i.currentStock.toStringAsFixed(1)} ${i.unit})'),
                                ))
                            .toList(),
                        onChanged: (id) {
                          final f = store.ingredients
                              .where((i) => i.id == id)
                              .firstOrNull;
                          if (f != null) {
                            setD(() {
                              selectedIng = f;
                              costCtrl.text = f.pmpCostMru.toStringAsFixed(0);
                            });
                          }
                        },
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: 'Quantité ($curUnit) *',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: costCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Prix Unit. (MRU)',
                              suffixText: 'MRU',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: reasonCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Motif du retour'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler')),
              FilledButton.icon(
                icon: const Icon(Icons.assignment_return_rounded, size: 16),
                label: const Text('Valider Retour'),
                onPressed: () async {
                  final q = double.tryParse(
                          qtyCtrl.text.trim().replaceAll(',', '.')) ??
                      0;
                  final c = double.tryParse(
                          costCtrl.text.trim().replaceAll(',', '.')) ??
                      0;
                  if (q <= 0) {
                    setD(() => err = 'Quantité > 0 requise.');
                    return;
                  }
                  final now = DateTime.now();
                  final refId = 'RET-${now.millisecondsSinceEpoch % 1000000}';
                  final cleanReason = reasonCtrl.text.trim();
                  if (isMkt && selectedArt != null) {
                    // 1. Créer la pièce officielle RET-xxxx dans Factures & Réceptions + déduire la dette Fournisseur 401 (Cloud + LAN)
                    final retDoc = await store.createStandaloneSupplierReturn(
                      supplierId: selectedSupId,
                      supplierName: supplierName,
                      itemId: selectedArt!.id,
                      itemName: selectedArt!.nameFr,
                      unit: selectedArt!.baseUnit,
                      qty: q,
                      unitCostMru: c,
                      reason: cleanReason,
                      docNumber: refId,
                    );
                    // 2. Déduire le stock + mouvement RETURN_SUPPLIER avec la même référence RET-xxxx (sans doublon)
                    store.market.reversePurchaseStock(
                      lines: [
                        (
                          articleId: selectedArt!.id,
                          articleName: selectedArt!.nameFr,
                          qtyBase: q,
                          unitCostHtMru: c,
                        ),
                      ],
                      ref: retDoc.docNumber,
                      reason: 'Retour $supplierName · $cleanReason',
                      staffName: store.currentStaff?.name ?? 'Gérant',
                    );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    // 3. Ouvrir automatiquement le Bon de Retour / Avoir Fournisseur A4 imprimable
                    _printSupplierReturnVoucherA4(
                      store,
                      docNumber: retDoc.docNumber,
                      supplierName: supplierName,
                      itemName: selectedArt!.nameFr,
                      unit: selectedArt!.baseUnit,
                      qty: q,
                      unitCostMru: c,
                      reason: cleanReason,
                    );
                    return;
                  } else if (selectedIng != null) {
                    final retDoc = await store.createStandaloneSupplierReturn(
                      supplierId: selectedSupId,
                      supplierName: supplierName,
                      itemId: selectedIng!.id,
                      itemName: selectedIng!.nameFr,
                      unit: selectedIng!.unit,
                      qty: q,
                      unitCostMru: c,
                      reason: cleanReason,
                      docNumber: refId,
                    );
                    final nextStock =
                        (selectedIng!.currentStock - q).clamp(0.0, 9999999.0);
                    await store.updateIngredient(
                      id: selectedIng!.id,
                      nameFr: selectedIng!.nameFr,
                      nameAr: selectedIng!.nameAr,
                      barcode: selectedIng!.barcode,
                      unit: selectedIng!.unit,
                      currentStock: nextStock,
                      minThreshold: selectedIng!.minStock,
                      pmpCostMru: selectedIng!.pmpCostMru,
                    );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    _printSupplierReturnVoucherA4(
                      store,
                      docNumber: retDoc.docNumber,
                      supplierName: supplierName,
                      itemName: selectedIng!.nameFr,
                      unit: selectedIng!.unit,
                      qty: q,
                      unitCostMru: c,
                      reason: cleanReason,
                    );
                    return;
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
              ),
            ],
          );
        },
      ),
    );
    qtyCtrl.dispose();
    costCtrl.dispose();
    reasonCtrl.dispose();
  }

  List<_UnifiedStockMove> _buildUnifiedMovements(PosStore store) {
    final moves = <_UnifiedStockMove>[];
    final artById = {for (final a in store.market.articles) a.id: a};
    final seenReceiptDocs = <String>{};

    // Palette distincte pour chaque type de mouvement :
    const colEntree = Color(0xFF16A34A); // Vert émeraude
    const colVentePos = Color(0xFF2563EB); // Bleu royal
    const colVenteB2b = Color(0xFF7C3AED); // Violet
    const colAvoirClient = Color(0xFF0891B2); // Cyan / Turquoise
    const colRetourFourn = Color(0xFFEA580C); // Orange vif
    const colPerte = Color(0xFFDC2626); // Rouge carmin
    const colInventaire = Color(0xFFD97706); // Ambre doré
    const colTransfert = Color(0xFF4F46E5); // Indigo

    // 1. TOUS les mouvements temps réel de MarketStore (Entrées BR, Ventes Caisse, Ventes B2B, Avoirs Clients, Retours Fourn., Pertes, Inventaires)
    for (final mv in store.market.movements) {
      final t = mv.type.trim().toUpperCase();
      final art = artById[mv.articleId];
      final unit = art?.baseUnit ?? 'pcs';
      final absVal = mv.qtyDeltaBase.abs() * mv.unitCostMru;

      String cat;
      String lbl;
      Color col;
      IconData ic;

      switch (t) {
        case 'RECEPTION':
        case 'RECEIPT':
        case 'PURCHASE':
        case 'IN':
          cat = 'ENTREE';
          lbl = 'ENTRÉE STOCK';
          col = colEntree;
          ic = Icons.move_to_inbox_rounded;
          if (mv.refDoc.trim().isNotEmpty) {
            seenReceiptDocs.add(
                '${mv.refDoc.trim().toUpperCase()}|${mv.articleName.trim().toLowerCase()}');
          }
          break;
        case 'SALE':
          cat = 'VENTE_POS';
          lbl = 'VENTE CAISSE';
          col = colVentePos;
          ic = Icons.point_of_sale_rounded;
          break;
        case 'SALE_B2B':
          cat = 'VENTE_B2B';
          lbl = 'VENTE BL / FAC';
          col = colVenteB2b;
          ic = Icons.receipt_long_rounded;
          break;
        case 'RETURN_CLIENT':
        case 'RETURN':
          cat = 'AVOIR_CLIENT';
          lbl = 'AVOIR / RETOUR CLIENT';
          col = colAvoirClient;
          ic = Icons.keyboard_return_rounded;
          break;
        case 'RETURN_SUPPLIER':
          cat = 'RETOUR_FOURN';
          lbl = 'RETOUR FOURNISSEUR';
          col = colRetourFourn;
          ic = Icons.assignment_return_rounded;
          break;
        case 'LOSS':
        case 'WASTE':
        case 'DAMAGE':
          cat = 'PERTE';
          lbl = 'PERTE / CASSE';
          col = colPerte;
          ic = Icons.report_problem_rounded;
          break;
        case 'INVENTORY':
        case 'ADJUSTMENT':
        default:
          cat = 'INVENTAIRE';
          lbl = t == 'INVENTORY' ? 'INVENTAIRE' : 'AJUSTEMENT';
          col = colInventaire;
          ic = Icons.fact_check_rounded;
          break;
      }

      moves.add(_UnifiedStockMove(
        category: cat,
        badgeLabel: lbl,
        color: col,
        icon: ic,
        sortDate: mv.createdAt,
        dateLabel: _fmtDateTime(mv.createdAt),
        docRef: mv.refDoc.isNotEmpty ? mv.refDoc : mv.id,
        partyOrNote: mv.note.isNotEmpty ? mv.note : mv.staffName,
        itemName: mv.articleName,
        qtyDelta: mv.qtyDeltaBase,
        stockAfter: mv.stockAfterBase,
        unit: unit,
        valueMru: absVal,
        staffName: mv.staffName,
      ));
    }

    // 2. Réceptions / Retours achats Back-Office (restoPurchases) non déjà présents dans market.movements
    for (final pur in store.restoPurchases) {
      final isRet = pur.status.toUpperCase() == 'RETURNED' && pur.totalTtcMru < 0;
      final dt = _parseDateStr(pur.docDate);
      if (pur.items.isEmpty) {
        final key = '${pur.docNumber.trim().toUpperCase()}|réception globale';
        if (seenReceiptDocs.contains(key)) continue;
        moves.add(_UnifiedStockMove(
          category: isRet ? 'RETOUR_FOURN' : 'ENTREE',
          badgeLabel: isRet ? 'RETOUR FOURNISSEUR' : 'ENTRÉE STOCK',
          color: isRet ? colRetourFourn : colEntree,
          icon: isRet
              ? Icons.assignment_return_rounded
              : Icons.move_to_inbox_rounded,
          sortDate: dt,
          dateLabel: pur.docDateTimeLabel,
          docRef: pur.docNumber,
          partyOrNote: pur.supplierName,
          itemName: 'Réception globale',
          qtyDelta: isRet ? -1 : 1,
          unit: 'lot',
          valueMru: pur.totalTtcMru.abs(),
        ));
      } else {
        for (final l in pur.items) {
          final key =
              '${pur.docNumber.trim().toUpperCase()}|${l.name.trim().toLowerCase()}';
          if (!isRet && seenReceiptDocs.contains(key)) continue;
          // Eviter doublon si market.movements a déjà un RECEPTION / RECEIPT / RETURN_SUPPLIER correspondant
          final dupInMarket = store.market.movements.any((m) {
            final mt = m.type.trim().toUpperCase();
            final typeMatches = isRet
                ? mt == 'RETURN_SUPPLIER'
                : (mt == 'RECEPTION' || mt == 'RECEIPT' || mt == 'PURCHASE' || mt == 'IN');
            if (!typeMatches) return false;
            if (m.articleName.trim().toLowerCase() != l.name.trim().toLowerCase()) {
              return false;
            }
            if ((m.qtyDeltaBase.abs() - l.qty.abs()).abs() >= 0.01) return false;
            final ml = m.createdAt.toLocal();
            final mDateLocal =
                '${ml.year}-${ml.month.toString().padLeft(2, '0')}-${ml.day.toString().padLeft(2, '0')}';
            final mDateUtc = m.createdAt.toIso8601String().substring(0, 10);
            final pDate = pur.docDate.trim().length >= 10
                ? pur.docDate.trim().substring(0, 10)
                : pur.docDate.trim();
            return mDateLocal == pDate ||
                mDateUtc == pDate ||
                m.note.contains(pur.docNumber);
          });
          if (dupInMarket) continue;

          moves.add(_UnifiedStockMove(
            category: isRet ? 'RETOUR_FOURN' : 'ENTREE',
            badgeLabel: isRet ? 'RETOUR FOURNISSEUR' : 'ENTRÉE STOCK',
            color: isRet ? colRetourFourn : colEntree,
            icon: isRet
                ? Icons.assignment_return_rounded
                : Icons.move_to_inbox_rounded,
            sortDate: dt,
            dateLabel: pur.docDateTimeLabel,
            docRef: pur.docNumber,
            partyOrNote: pur.supplierName,
            itemName: l.name,
            qtyDelta: isRet ? -l.qty.abs() : l.qty.abs(),
            unit: l.unit,
            valueMru: l.lineTotalMru.abs(),
          ));
        }
      }
    }

    // 3. Retours fournisseurs manuels locaux (Resto / historique)
    for (final r in _returns) {
      moves.add(_UnifiedStockMove(
        category: 'RETOUR_FOURN',
        badgeLabel: 'RETOUR FOURNISSEUR',
        color: colRetourFourn,
        icon: Icons.assignment_return_rounded,
        sortDate: _parseDateStr(r.date),
        dateLabel: r.date,
        docRef: r.id,
        partyOrNote: '${r.supplierName} · ${r.reason}',
        itemName: r.ingredientName,
        qtyDelta: -r.qty.abs(),
        unit: r.unit,
        valueMru: r.totalMru.abs(),
      ));
    }

    // 4. Transferts inter-dépôts (Multi-Dépôts)
    final depotState =
        DepotPosLinkService.load(store.tenantCode, isMarket: _isMarketMode);
    for (final tr in depotState.transfers) {
      moves.add(_UnifiedStockMove(
        category: 'TRANSFERT',
        badgeLabel: 'TRANSFERT DÉPÔT',
        color: colTransfert,
        icon: Icons.swap_horiz_rounded,
        sortDate: _parseDateStr(tr.date),
        dateLabel: tr.date,
        docRef: tr.id,
        partyOrNote:
            '${tr.fromDepotName} → ${tr.toDepotName}${tr.note.isNotEmpty ? ' · ${tr.note}' : ''}',
        itemName: tr.ingredientName,
        qtyDelta: tr.qty,
        unit: tr.unit,
        valueMru: tr.totalValueMru,
        staffName: tr.staffName,
      ));
    }

    // 5. En mode Resto sans market.movements : inclure aussi les ventes POS (completedOrders) & B2B
    if (!_isMarketMode && store.market.movements.isEmpty) {
      for (final o in store.completedOrders.take(150)) {
        if (o.isTraining) continue;
        final dt = o.paidAt ?? o.createdAt;
        for (final it in o.items) {
          moves.add(_UnifiedStockMove(
            category: 'VENTE_POS',
            badgeLabel: 'VENTE CAISSE',
            color: colVentePos,
            icon: Icons.point_of_sale_rounded,
            sortDate: dt,
            dateLabel: _fmtDateTime(dt),
            docRef: o.ticketNumber,
            partyOrNote: o.cashierName ?? o.staffName,
            itemName: it.item.nameFr,
            qtyDelta: -it.quantity.toDouble(),
            unit: 'u',
            valueMru: it.lineTotal,
          ));
        }
      }
    }

    moves.sort((a, b) => b.sortDate.compareTo(a.sortDate));
    return moves;
  }

  Widget _filterChip({
    required String code,
    required String label,
    required int count,
    required Color color,
    required PosPalette p,
  }) {
    final selected = _filterType == code;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() => _filterType = code),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? color : color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? color : color.withValues(alpha: 0.45),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          '$label ($count)',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : color,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);

    return AnimatedBuilder(
      animation: Listenable.merge([store, store.market]),
      builder: (context, _) {
        final allMoves = _buildUnifiedMovements(store);
        final moves =
            allMoves.where((m) => _matchesDatePeriod(m.sortDate)).toList();
        final q = _searchQuery.trim().toLowerCase();
        final visible = moves.where((m) {
          if (_filterType != 'ALL' && m.category != _filterType) return false;
          if (q.isEmpty) return true;
          return m.itemName.toLowerCase().contains(q) ||
              m.docRef.toLowerCase().contains(q) ||
              m.partyOrNote.toLowerCase().contains(q) ||
              m.badgeLabel.toLowerCase().contains(q);
        }).toList();

        int countOf(String cat) =>
            moves.where((m) => m.category == cat).length;

        double totalInQty = 0;
        double totalOutQty = 0;
        double totalValMru = 0;
        for (final m in visible) {
          if (m.qtyDelta > 0) {
            totalInQty += m.qtyDelta;
          } else {
            totalOutQty += m.qtyDelta.abs();
          }
          totalValMru += m.valueMru;
        }

        Widget periodPill(String code, String label) {
          final sel = _datePeriod == code;
          return InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _datePeriod = code),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: sel ? p.primary : p.surfaceAlt,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: sel ? p.primary : p.border,
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: sel ? Colors.white : p.textPrimary,
                ),
              ),
            ),
          );
        }

        final customDateTxt = _customDate == null
            ? '📅 Date précise'
            : '📅 ${_customDate!.day.toString().padLeft(2, '0')}/${_customDate!.month.toString().padLeft(2, '0')}/${_customDate!.year}';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Période :',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: p.textMuted,
                  ),
                ),
                periodPill('TODAY', "Aujourd'hui"),
                periodPill('YESTERDAY', 'Hier'),
                periodPill('7D', '7 jours'),
                periodPill('MONTH', 'Ce mois'),
                periodPill('YEAR', 'Année'),
                periodPill('ALL', 'Tout'),
                InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _customDate ?? DateTime.now(),
                      firstDate: DateTime(2023),
                      lastDate: DateTime(2035),
                    );
                    if (picked != null && mounted) {
                      setState(() {
                        _customDate = picked;
                        _datePeriod = 'CUSTOM';
                      });
                    }
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color:
                          _datePeriod == 'CUSTOM' ? p.primary : p.surfaceAlt,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: _datePeriod == 'CUSTOM' ? p.primary : p.border,
                      ),
                    ),
                    child: Text(
                      customDateTxt,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: _datePeriod == 'CUSTOM'
                            ? Colors.white
                            : p.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(18),
                    border:
                        Border.all(color: p.primary.withValues(alpha: 0.25)),
                  ),
                  child: Text(
                    '${visible.length} mvt(s) · +${totalInQty.toStringAsFixed(totalInQty % 1 == 0 ? 0 : 1)} / -${totalOutQty.toStringAsFixed(totalOutQty % 1 == 0 ? 0 : 1)} · ${totalValMru.toStringAsFixed(0)} MRU',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: p.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _filterChip(
                      code: 'ALL',
                      label: 'Tous',
                      count: moves.length,
                      color: const Color(0xFF0F172A),
                      p: p,
                    ),
                    _filterChip(
                      code: 'ENTREE',
                      label: '📥 Entrées',
                      count: countOf('ENTREE'),
                      color: const Color(0xFF16A34A),
                      p: p,
                    ),
                    _filterChip(
                      code: 'VENTE_POS',
                      label: '🛒 Ventes Caisse',
                      count: countOf('VENTE_POS'),
                      color: const Color(0xFF2563EB),
                      p: p,
                    ),
                    _filterChip(
                      code: 'VENTE_B2B',
                      label: '🧾 BL / Factures',
                      count: countOf('VENTE_B2B'),
                      color: const Color(0xFF7C3AED),
                      p: p,
                    ),
                    _filterChip(
                      code: 'AVOIR_CLIENT',
                      label: '↩️ Avoirs Clients',
                      count: countOf('AVOIR_CLIENT'),
                      color: const Color(0xFF0891B2),
                      p: p,
                    ),
                    _filterChip(
                      code: 'RETOUR_FOURN',
                      label: '🚚 Retours Fourn.',
                      count: countOf('RETOUR_FOURN'),
                      color: const Color(0xFFEA580C),
                      p: p,
                    ),
                    _filterChip(
                      code: 'PERTE',
                      label: '⚠️ Pertes / Casse',
                      count: countOf('PERTE'),
                      color: const Color(0xFFDC2626),
                      p: p,
                    ),
                    _filterChip(
                      code: 'INVENTAIRE',
                      label: '📋 Inventaires',
                      count: countOf('INVENTAIRE'),
                      color: const Color(0xFFD97706),
                      p: p,
                    ),
                    _filterChip(
                      code: 'TRANSFERT',
                      label: '🔁 Transferts',
                      count: countOf('TRANSFERT'),
                      color: const Color(0xFF4F46E5),
                      p: p,
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    FilledButton.icon(
                      icon:
                          const Icon(Icons.assignment_return_rounded, size: 16),
                      label: const Text('↩️ Nouveau Retour Fournisseur',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800)),
                      onPressed: _openSupplierReturnDialog,
                    ),
                    if (_isMarketMode)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.sync_rounded, size: 15),
                        label: const Text('Recalculer Stock',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w800)),
                        onPressed: () {
                          final n = store.market.reconcileStockFromMovements();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(n > 0
                                  ? '✅ Stock & PMP recalculés exactement depuis les mouvements ($n article(s) aligné(s)).'
                                  : '✅ Tous les stocks correspondent déjà exactement à la somme des mouvements.'),
                            ),
                          );
                        },
                      ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.table_chart_rounded, size: 15),
                      label: const Text('Excel/CSV',
                          style: TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w800)),
                      onPressed: () {
                        final sb = StringBuffer()
                          ..writeln(
                              '\uFEFFType;Date;Piece;Article;Quantite;Unite;Stock Apres;Valeur (MRU);Tiers / Detail');
                        for (final m in visible) {
                          sb.writeln(
                              '"${m.badgeLabel}";"${m.dateLabel}";"${m.docRef}";"${m.itemName.replaceAll('"', '""')}";${m.qtyDelta.toStringAsFixed(2)};"${m.unit}";"${m.stockAfter != null ? m.stockAfter!.toStringAsFixed(2) : ''}";${m.valueMru.toStringAsFixed(0)};"${m.partyOrNote.replaceAll('"', '""')}"');
                        }
                        downloadTextFile(
                            'mouvement_stock_${store.tenantCode}.csv',
                            sb.toString());
                      },
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 38,
              child: TextField(
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                  hintText:
                      'Rechercher un article, n° ticket/BL/facture/avoir, fournisseur ou opérateur...',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        'Aucun mouvement de stock pour ce filtre.',
                        style: TextStyle(color: p.textMuted),
                      ),
                    )
                  : ListView.separated(
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final m = visible[i];
                        final qtyStr = m.category == 'TRANSFERT'
                            ? '⇄ ${m.qtyDelta.abs().toStringAsFixed(m.qtyDelta % 1 == 0 ? 0 : 2)} ${m.unit}'
                            : '${m.qtyDelta >= 0 ? '+' : ''}${m.qtyDelta.toStringAsFixed(m.qtyDelta % 1 == 0 ? 0 : 2)} ${m.unit}';
                        return Container(
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: m.color.withValues(alpha: 0.35),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Row(
                            children: [
                              Container(
                                width: 5,
                                height: 60,
                                color: m.color,
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: m.color.withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(7),
                                          border: Border.all(
                                              color: m.color
                                                  .withValues(alpha: 0.45)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(m.icon,
                                                size: 14, color: m.color),
                                            const SizedBox(width: 5),
                                            Text(
                                              m.badgeLabel,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w900,
                                                color: m.color,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              m.itemName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              '${m.dateLabel} · ${m.docRef}${m.partyOrNote.isNotEmpty ? ' · ${m.partyOrNote}' : ''}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            qtyStr,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13,
                                              color: m.color,
                                            ),
                                          ),
                                          if (m.stockAfter != null)
                                            Text(
                                              'Stock après : ${m.stockAfter!.toStringAsFixed(m.stockAfter! % 1 == 0 ? 0 : 2)} ${m.unit}',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: p.textMuted,
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(width: 14),
                                      SizedBox(
                                        width: 92,
                                        child: Text(
                                          '${m.valueMru.toStringAsFixed(0)} MRU',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12.5,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
