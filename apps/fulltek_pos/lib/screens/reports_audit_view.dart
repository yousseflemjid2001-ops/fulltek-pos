import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../models/pos_models.dart';
import '../services/document_barcode_helper.dart';
import '../services/export_helper.dart';
import '../services/receipt_formatter.dart';
import '../services/web_printer.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import 'erp_reports_center_view.dart';

/// Centre de Rapports, Statistiques Graphiques, Facturation Tickets & Journal d'Audit Pro
/// Adapté des meilleurs standards caisse restauration (Aperçu split-screen, Mouchard couleur,
/// 6 graphiques CA, Facturation tickets A4, Export Multi-Rapports Excel/CSV/PDF).
class ReportsAuditView extends StatefulWidget {
  final PosStore store;
  final int initialTab;

  const ReportsAuditView({
    super.key,
    required this.store,
    this.initialTab = 0,
  });

  @override
  State<ReportsAuditView> createState() => _ReportsAuditViewState();
}

class _ReportsAuditViewState extends State<ReportsAuditView> {
  late int _tabIndex; // 0 = Aperçu & Facturation, 1 = Journal Audit, 2 = Graphiques, 3 = Exportation

  // Unified Period & Date-Range selector across ALL 4 tabs
  // today | yesterday | week | month | year | all | custom
  String _period = 'today';
  DateTime _fromDate = DateTime(
      DateTime.now().year, DateTime.now().month, DateTime.now().day);
  DateTime _toDate = DateTime.now();

  // Tab 0 — Aperçu des ventes & Facturation tickets
  String _salesStatusFilter = 'all'; // all | open | closed
  String _salesStaffFilter = 'ALL';
  String _salesTerminalFilter = 'ALL'; // ALL (Consolidé) | C1 | C2 | C3...
  String _salesQuery = '';
  String? _selectedOrderId;
  final Set<String> _checkedOrderIds = {};

  // Tab 1 — Journal d'audit
  String _auditStaffFilter = 'ALL';
  String _auditActionFilter = 'ALL';

  // Tab 2 — Statistiques graphiques
  String _chartType = 'hourly'; // hourly | weekday | family | channel | monthly | yearly | seller
  String _sellerSubMode = 'effort'; // effort (Effort Serveurs & Primes) | cashier (Flouss Encaissement Caissiers X/Z)
  double _sellerCommissionPercent = 2.0; // Taux de prime serveur (%)

  // Tab 3 — Exportation rapports
  bool _expPayments = true;
  bool _expSellers = true;
  bool _expArticles = true;
  bool _expHourly = true;
  bool _expTicketStats = true;
  bool _expJournal = true;
  bool _expMerchandise = true;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab;
    _fromDate = widget.store.currentBusinessDate;
    _toDate = widget.store.currentBusinessDate;
    Future.microtask(() => widget.store.fetchBackOfficeData());
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _fmtDate(DateTime d) {
    final loc = d.toLocal();
    return '${loc.day.toString().padLeft(2, '0')}/${loc.month.toString().padLeft(2, '0')}/${loc.year}';
  }

  String _fmtDateTime(DateTime d) {
    final loc = d.toLocal();
    return '${_fmtDate(loc)} ${loc.hour.toString().padLeft(2, '0')}:${loc.minute.toString().padLeft(2, '0')}';
  }

  void _applyPresetPeriod(String preset) {
    final todayStart = widget.store.currentBusinessDate;
    setState(() {
      _period = preset;
      switch (preset) {
        case 'today':
          _fromDate = todayStart;
          _toDate = todayStart;
        case 'yesterday':
          final y = todayStart.subtract(const Duration(days: 1));
          _fromDate = y;
          _toDate = y;
        case 'week':
          _fromDate = todayStart.subtract(const Duration(days: 6));
          _toDate = todayStart;
        case 'month':
          _fromDate = todayStart.subtract(const Duration(days: 29));
          _toDate = todayStart;
        case 'year':
          _fromDate = todayStart.subtract(const Duration(days: 364));
          _toDate = todayStart;
        case 'all':
          _fromDate = DateTime(2024, 1, 1);
          _toDate = todayStart;
      }
    });
  }

  bool _inSelectedPeriod(DateTime rawDt) {
    if (_period == 'all') return true;
    final d0 = DateTime(_fromDate.year, _fromDate.month, _fromDate.day);
    final d1 = DateTime(_toDate.year, _toDate.month, _toDate.day);
    final start = d0.isBefore(d1) ? d0 : d1;
    final end = d0.isBefore(d1) ? d1 : d0;
    return widget.store.isInBusinessPeriod(rawDt, start, end);
  }

  String _esc(String s) => const HtmlEscape().convert(s);

  List<PosOrder> _ordersInSelectedPeriod(PosStore store) {
    return store.completedOrders.where((o) {
      if (o.isTraining) return false;
      final dt = o.paidAt ?? o.createdAt;
      return _inSelectedPeriod(dt);
    }).toList();
  }

  Widget _buildUnifiedPeriodBar(PosStore store, PosPalette p) {
    const presets = <(String, String)>[
      ('today', "Aujourd'hui"),
      ('yesterday', 'Hier'),
      ('week', 'Semaine (7j)'),
      ('month', 'Mois (30j)'),
      ('year', 'Année (365j)'),
      ('all', 'Tout'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.date_range_rounded, size: 17, color: p.primary),
          Text(
            'Période :',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: p.textPrimary,
            ),
          ),
          for (final pr in presets)
            ChoiceChip(
              key: Key('reports_period_${pr.$1}'),
              visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
              selected: _period == pr.$1,
              onSelected: (_) => _applyPresetPeriod(pr.$1),
              label: Text(pr.$2, style: const TextStyle(fontSize: 11.5)),
            ),
          OutlinedButton.icon(
            key: const Key('reports_pick_single_day_btn'),
            style: OutlinedButton.styleFrom(
              visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _fromDate,
                firstDate: DateTime(2024),
                lastDate: DateTime(2030),
              );
              if (picked != null) {
                final day = DateTime(picked.year, picked.month, picked.day);
                setState(() {
                  _period = 'custom';
                  _fromDate = day;
                  _toDate = day;
                });
              }
            },
            icon: const Icon(Icons.today_rounded, size: 14),
            label: const Text('Jour précis', style: TextStyle(fontSize: 11.5)),
          ),
          OutlinedButton.icon(
            key: const Key('reports_pick_from_btn'),
            style: OutlinedButton.styleFrom(
              visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _fromDate,
                firstDate: DateTime(2024),
                lastDate: DateTime(2030),
              );
              if (picked != null) {
                final day = DateTime(picked.year, picked.month, picked.day);
                setState(() {
                  _period = 'custom';
                  _fromDate = day;
                  if (_toDate.isBefore(day)) {
                    _toDate = day;
                  }
                });
              }
            },
            icon: const Icon(Icons.calendar_today_rounded, size: 13),
            label: Text(
              'Du : ${_fmtDate(_fromDate)}',
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
            ),
          ),
          OutlinedButton.icon(
            key: const Key('reports_pick_to_btn'),
            style: OutlinedButton.styleFrom(
              visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _toDate,
                firstDate: DateTime(2024),
                lastDate: DateTime(2030),
              );
              if (picked != null) {
                final day = DateTime(picked.year, picked.month, picked.day);
                setState(() {
                  _period = 'custom';
                  _toDate = day;
                  if (_fromDate.isAfter(day)) {
                    _fromDate = day;
                  }
                });
              }
            },
            icon: const Icon(Icons.event_rounded, size: 13),
            label: Text(
              'Au : ${_fmtDate(_toDate)}',
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
            ),
          ),
          PopupMenuButton<int>(
            key: const Key('reports_cutoff_hour_menu'),
            tooltip:
                'Heure de clôture de la journée commerciale (ventes après minuit)',
            onSelected: (h) {
              setState(() {
                store.setXzReportSettings(cutoffHour: h);
                if (_period != 'custom') {
                  _applyPresetPeriod(_period);
                }
              });
            },
            itemBuilder: (_) => [0, 2, 3, 4, 5, 6, 7]
                .map(
                  (h) => PopupMenuItem<int>(
                    value: h,
                    child: Text(
                      h == 0
                          ? '00h00 (Minuit exact)'
                          : '🌙 Fin journée : ${h.toString().padLeft(2, '0')}h00 du matin',
                      style: TextStyle(
                        fontWeight: store.businessDayCutoffHour == h
                            ? FontWeight.w900
                            : FontWeight.w600,
                        color: store.businessDayCutoffHour == h
                            ? p.primary
                            : p.textPrimary,
                      ),
                    ),
                  ),
                )
                .toList(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: p.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.primary.withValues(alpha: 0.4)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.nightlight_round, size: 13, color: p.primary),
                  const SizedBox(width: 4),
                  Text(
                    'Fin journée : ${store.businessDayCutoffHour.toString().padLeft(2, '0')}h00',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: p.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Actualiser l\'historique depuis le serveur',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              store.fetchCloudCatalog();
              store.fetchBackOfficeData();
              _toast('Synchronisation de l\'historique des ventes lancée...');
            },
            icon: Icon(Icons.sync_rounded, size: 18, color: p.primary),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // FACTURATION D'UN OU PLUSIEURS TICKETS CAISSE -> FACTURE A4 OFFICIELLE
  // =========================================================================
  Future<void> _invoiceSelectedTickets(List<PosOrder> orders) async {
    if (orders.isEmpty) {
      _toast('Sélectionnez au moins un ticket clôturé à facturer.');
      return;
    }
    final store = widget.store;
    final clientCtrl = TextEditingController(
      text: orders.first.customerName?.trim().isNotEmpty == true
          ? orders.first.customerName!.trim()
          : 'Client Passage',
    );
    final nifCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Facturer ${orders.length} ticket(s) en Facture A4'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: clientCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nom du Client / Société *',
                  prefixIcon: Icon(Icons.business_rounded),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nifCtrl,
                decoration: const InputDecoration(
                  labelText: 'NIF / RC Client (optionnel)',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.description_rounded, size: 17),
            label: const Text('Générer Facture A4'),
          ),
        ],
      ),
    );
    final clientName = clientCtrl.text.trim().isEmpty
        ? 'Client Passage'
        : clientCtrl.text.trim();
    final clientNif = nifCtrl.text.trim();
    clientCtrl.dispose();
    nifCtrl.dispose();
    if (ok != true) return;

    final invNo = store.createInvoiceNumberForOrders(orders);
    final grandTotal = orders.fold<double>(0, (s, o) => s + o.netTotal);
    final tvaRate = store.tvaEnabled ? store.tvaRatePercent : 0.0;
    final tvaAmt = tvaRate > 0 ? (grandTotal * tvaRate / (100 + tvaRate)) : 0.0;
    final htAmt = grandTotal - tvaAmt;

    final isMarket = store.tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    final rowsHtml = StringBuffer();
    for (final o in orders) {
      final mktSales = isMarket
          ? store.market.saleRecords
              .where((r) => r.ticketNumber == o.ticketNumber)
              .toList()
          : const [];
      if (isMarket && mktSales.isNotEmpty) {
        for (final r in mktSales) {
          final liveArt = store.market.articles
              .where((a) => a.id == r.articleId)
              .firstOrNull;
          final liveName = liveArt?.nameFr ?? r.articleName;
          final baseQty =
              r.baseUnitsDeducted > 0 ? r.baseUnitsDeducted : r.qtySold;
          final qtyStr = baseQty == baseQty.roundToDouble()
              ? baseQty.toStringAsFixed(0)
              : baseQty.toStringAsFixed(2);
          rowsHtml.writeln(
            '<tr>'
            '<td>${_esc(o.ticketNumber)}</td>'
            '<td>${_esc(liveName)}</td>'
            '<td class="num">$qtyStr</td>'
            '<td class="num">${r.unitPriceTtcMru.toStringAsFixed(0)} MRU</td>'
            '<td class="num">${r.lineTotalTtcMru.toStringAsFixed(0)} MRU</td>'
            '</tr>',
          );
        }
      } else {
        for (final line in o.items) {
          rowsHtml.writeln(
            '<tr>'
            '<td>${_esc(o.ticketNumber)}</td>'
            '<td>${_esc(line.item.nameFr)}</td>'
            '<td class="num">${line.quantity}</td>'
            '<td class="num">${line.unitPriceWithModifiers.toStringAsFixed(0)} MRU</td>'
            '<td class="num">${line.isComp ? 'OFFERT' : '${line.lineTotal.toStringAsFixed(0)} MRU'}</td>'
            '</tr>',
          );
        }
      }
    }

    final html = '''
<div class="header">
  <div>
    <h1>${_esc(store.tenantName)}</h1>
    <div class="meta">${_esc(store.storeAddress)} · Tél: ${_esc(store.storePhone)}</div>
    <div class="meta">${store.storeNif.isNotEmpty ? 'NIF: ${_esc(store.storeNif)} · ' : ''}${store.storeRc.isNotEmpty ? 'RC: ${_esc(store.storeRc)}' : ''}</div>
  </div>
  <div style="text-align:right;">
    <div style="font-size:16px;font-weight:900;color:#059669;">FACTURE $invNo</div>
    <div class="meta">Date : ${_fmtDate(DateTime.now())}</div>
    <div class="meta">Client : <b>${_esc(clientName)}</b>${clientNif.isNotEmpty ? ' · NIF: ${_esc(clientNif)}' : ''}</div>
  </div>
</div>
<h2>${isMarket ? 'Détail des articles' : 'Détail des prestations'} (${orders.length} ticket(s) caisse)</h2>
<table>
  <thead><tr><th>N° Ticket</th><th>Désignation</th><th class="num">Qté</th><th class="num">P.U.</th><th class="num">Total</th></tr></thead>
  <tbody>
    $rowsHtml
    ${tvaRate > 0 ? '<tr><td colspan="4" class="num"><b>Sous-total HT</b></td><td class="num">${htAmt.toStringAsFixed(0)} MRU</td></tr><tr><td colspan="4" class="num"><b>TVA (${tvaRate.toStringAsFixed(0)}%)</b></td><td class="num">${tvaAmt.toStringAsFixed(0)} MRU</td></tr>' : ''}
    <tr class="total-row"><td colspan="4" class="num">TOTAL NET À PAYER (TTC)</td><td class="num">${grandTotal.toStringAsFixed(0)} MRU</td></tr>
  </tbody>
</table>
${DocumentBarcodeHelper.buildA4DocumentBarcodeStrip(docNumber: invNo, docType: 'FACTURE', storeName: store.tenantName, totalMru: grandTotal)}
<p class="meta">Facture acquittée en caisse (sans double mouvement de stock) · Générée par ${isMarket ? 'Full-Tek Market POS' : 'Full-Tek Resto POS'}.</p>
''';

    final printed = printReportA4Html('Facture $invNo', html);
    _toast(printed
        ? 'Facture $invNo générée et prête à imprimer en PDF !'
        : 'Facture $invNo enregistrée.');
  }

  // =========================================================================
  // BUILD
  // =========================================================================
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final p = FullTekThemes.paletteOf(context);
        return Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    key: const Key('reports_tab_sales'),
                    selected: _tabIndex == 0,
                    onSelected: (_) => setState(() => _tabIndex = 0),
                    label: const Text('🧾 Aperçu Ventes & Facturation'),
                  ),
                  ChoiceChip(
                    key: const Key('reports_tab_audit'),
                    selected: _tabIndex == 1,
                    onSelected: (_) => setState(() => _tabIndex = 1),
                    label: Text(
                        '🛡️ Journal d\'Audit (${store.fullAuditTimeline.length})'),
                  ),
                  ChoiceChip(
                    key: const Key('reports_tab_charts'),
                    selected: _tabIndex == 2,
                    onSelected: (_) => setState(() => _tabIndex = 2),
                    label: const Text('📊 Statistiques Graphiques'),
                  ),
                  ChoiceChip(
                    key: const Key('reports_tab_erp_center'),
                    selected: _tabIndex == 4,
                    onSelected: (_) => setState(() => _tabIndex = 4),
                    label: const Text('📑 Rapports ERP Complets (24)'),
                  ),
                  ChoiceChip(
                    key: const Key('reports_tab_export'),
                    selected: _tabIndex == 3,
                    onSelected: (_) => setState(() => _tabIndex = 3),
                    label: const Text('📤 Exportation Rapports (Excel / PDF)'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildUnifiedPeriodBar(store, p),
              const SizedBox(height: 10),
              Expanded(
                child: switch (_tabIndex) {
                  0 => _buildSalesOverviewTab(store, p),
                  1 => _buildAuditJournalTab(store, p),
                  2 => _buildGraphicalStatsTab(store, p),
                  4 => ErpReportsCenterView(
                        store: store,
                        periodKey: _period,
                        fromDate: _fromDate,
                        toDate: _toDate,
                      ),
                  _ => _buildExportReportsTab(store, p),
                },
              ),
            ],
          ),
        );
      },
    );
  }

  // =========================================================================
  // TAB 0 — APERÇU DES VENTES (SPLIT-SCREEN) & FACTURATION TICKETS
  // =========================================================================
  Widget _buildSalesOverviewTab(PosStore store, PosPalette p) {
    final openOrders =
        store.waitingOrders.where((o) => !o.isTraining).toList();
    final closedOrders =
        store.completedOrders.where((o) => !o.isTraining).toList();

    // In Market mode, also include any ticket from store.market.saleRecords
    // (e.g. synced from another terminal or retained after a Z closure) that is
    // not already present in store.completedOrders so Aperçu Ventes always
    // matches Tableau de Bord Financier and Rapports ERP Complets (24).
    final isMarket = store.tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    if (isMarket && store.market.saleRecords.isNotEmpty) {
      String srBatchKey(MarketSaleLineRecord r) {
        final parts = r.id.trim().split('-');
        if (parts.length >= 3 && parts[0] == 'msl') {
          return 'msl-${parts[1]}';
        }
        final soldSec = r.soldAt.millisecondsSinceEpoch ~/ 2000;
        return '${r.ticketNumber.trim().toUpperCase()}|$soldSec|${r.paymentMethod}|${r.terminalCode}';
      }

      final batches = <String, List<MarketSaleLineRecord>>{};
      for (final r in store.market.saleRecords) {
        if (r.ticketNumber.trim().isEmpty) continue;
        batches.putIfAbsent(srBatchKey(r), () => <MarketSaleLineRecord>[]).add(r);
      }

      final matchedOrderIds = <String>{};
      final allTicketNumbersInSr = <String>{};
      final syntheticFromSr = <PosOrder>[];

      for (final entry in batches.entries) {
        final lines = entry.value;
        if (lines.isEmpty) continue;
        final first = lines.first;
        final tkUpper = first.ticketNumber.trim().toUpperCase();
        allTicketNumbersInSr.add(tkUpper);
        final ticketTotal =
            lines.fold<double>(0.0, (s, r) => s + r.lineTotalTtcMru);

        // Match exact local/cloud PosOrder only if ticketNumber, amount, and timestamp all match
        PosOrder? matched;
        for (final o in closedOrders) {
          if (matchedOrderIds.contains(o.id)) continue;
          if (o.ticketNumber.trim().toUpperCase() != tkUpper) continue;
          final oTime = o.paidAt ?? o.createdAt;
          if ((o.netTotal - ticketTotal).abs() <= 1.5 &&
              oTime.difference(first.soldAt).inSeconds.abs() <= 180) {
            matched = o;
            matchedOrderIds.add(o.id);
            break;
          }
        }
        if (matched != null) continue;

        final orderItems = <OrderItem>[];
        for (int i = 0; i < lines.length; i++) {
          final r = lines[i];
          final qtyLabel = r.qtySold % 1 == 0
              ? r.qtySold.toInt().toString()
              : r.qtySold.toStringAsFixed(2);
          orderItems.add(
            OrderItem(
              lineId: 'mkt-sr-${r.id}-$i',
              item: MenuItem(
                id: r.articleId,
                categoryId: r.rayonId ?? 'market',
                sku: r.sku,
                nameFr: '$qtyLabel × ${r.articleName}',
                nameAr: r.articleName,
                nameEn: r.articleName,
                priceMru: r.lineTotalTtcMru,
                kitchenStation: 'MARKET',
                available: true,
                icon: '🛒',
              ),
              quantity: 1,
            ),
          );
        }
        syntheticFromSr.add(
          PosOrder(
            id: 'mkt-syn-${entry.key}',
            ticketNumber: first.ticketNumber,
            staffName: first.terminalCode.isNotEmpty
                ? 'Caisse ${first.terminalCode}'
                : 'Caisse Market',
            cashierName: first.terminalCode.isNotEmpty
                ? 'Caisse ${first.terminalCode}'
                : 'Caisse Market',
            items: orderItems,
            payments: [
              PaymentEntry(
                method: PaymentMethod.fromString(first.paymentMethod),
                amountMru: ticketTotal,
              ),
            ],
            status: 'paid',
            createdAt: first.soldAt,
            paidAt: first.soldAt,
            serviceMode: ServiceMode.takeaway,
          ),
        );
      }

      // Remove any unmatched local Market PosOrder whose ticketNumber already exists in saleRecords
      // (prevents a stale collided PosOrder on one PC from skewing ticket counts vs another PC)
      closedOrders.removeWhere((o) {
        if (matchedOrderIds.contains(o.id)) return false;
        final tk = o.ticketNumber.trim().toUpperCase();
        final prefix = tk.contains('-') ? tk.split('-').first : '';
        final isBo = prefix == 'FAC' || prefix == 'BL' || prefix == 'BO';
        return !isBo && allTicketNumbersInSr.contains(tk);
      });

      closedOrders.addAll(syntheticFromSr);
      closedOrders.sort((a, b) =>
          (b.paidAt ?? b.createdAt).compareTo(a.paidAt ?? a.createdAt));
    }

    final combined = <({PosOrder order, bool isOpen})>[
      if (_salesStatusFilter != 'closed')
        ...openOrders.map((o) => (order: o, isOpen: true)),
      if (_salesStatusFilter != 'open')
        ...closedOrders.map((o) => (order: o, isOpen: false)),
    ];

    final allSellers = <String>{
      'ALL',
      ...store.staff.map((s) => s.name),
      ...combined.map((e) => (e.order.serverName ?? e.order.cashierName ?? e.order.staffName).trim()),
      ...combined.map((e) => (e.order.cashierName ?? e.order.staffName).trim()),
    }.where((s) => s.isNotEmpty).toList();

    final allTerminals = <String>[
      'ALL',
      ...{
        ...store.market.activeTerminals.map((t) => t.code),
        ...combined.map((e) {
          final raw = e.order.ticketNumber.trim().toUpperCase();
          final dash = raw.indexOf('-');
          final pref = dash > 0 ? raw.substring(0, dash) : 'C1';
          return (pref == 'FT' || pref == 'MKT') ? 'C1' : pref;
        }),
      }.where((c) => c.isNotEmpty),
    ];

    final q = _salesQuery.trim().toLowerCase();
    final filtered = combined.where((entry) {
      final o = entry.order;
      final dt = o.paidAt ?? o.createdAt;
      if (!_inSelectedPeriod(dt)) return false;
      final rawTk = o.ticketNumber.trim().toUpperCase();
      final dash = rawTk.indexOf('-');
      final rawPref = dash > 0 ? rawTk.substring(0, dash) : 'C1';
      final termCode = (rawPref == 'FT' || rawPref == 'MKT') ? 'C1' : rawPref;
      if (_salesTerminalFilter != 'ALL' && termCode != _salesTerminalFilter) {
        return false;
      }
      final seller = (o.serverName ?? o.cashierName ?? o.staffName).trim();
      final cashier = (o.cashierName ?? o.staffName).trim();
      if (_salesStaffFilter != 'ALL' &&
          seller != _salesStaffFilter &&
          cashier != _salesStaffFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${o.ticketNumber} ${o.customerName ?? ''} ${o.tableCode ?? ''} $seller $cashier'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    final selectedEntry = filtered
        .where((e) => e.order.id == _selectedOrderId)
        .firstOrNull ?? (filtered.isNotEmpty ? filtered.first : null);
    final selectedOrder = selectedEntry?.order;

    final totalMru =
        filtered.fold<double>(0, (s, e) => s + e.order.netTotal);

    final wide = MediaQuery.of(context).size.width >= 960;

    final listPane = Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(13)),
            ),
            child: Row(
              children: [
                const SizedBox(width: 28),
                const Expanded(
                    flex: 2,
                    child: Text('N° Ticket / Date',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w900))),
                const Expanded(
                    flex: 2,
                    child: Text('Table / Client',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w900))),
                const Expanded(
                    flex: 2,
                    child: Text('Vendeur',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w900))),
                const SizedBox(
                    width: 85,
                    child: Text('Montant',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w900))),
                const SizedBox(
                    width: 72,
                    child: Text('Facture',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w900))),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text('Aucune vente pour ces critères.',
                        style: TextStyle(color: p.textMuted)))
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: p.border),
                    itemBuilder: (_, idx) {
                      final e = filtered[idx];
                      final o = e.order;
                      final isSel = selectedOrder?.id == o.id;
                      final invNo = store.invoicedTicketsByOrderId[o.id];
                      final dt = o.paidAt ?? o.createdAt;
                      return InkWell(
                        onTap: () => setState(() => _selectedOrderId = o.id),
                        child: Container(
                          color: isSel
                              ? p.primary.withValues(alpha: 0.14)
                              : (e.isOpen
                                  ? p.warning.withValues(alpha: 0.06)
                                  : null),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 28,
                                child: e.isOpen
                                    ? Icon(Icons.hourglass_top_rounded,
                                        size: 16, color: p.warning)
                                    : Checkbox(
                                        value: _checkedOrderIds.contains(o.id),
                                        onChanged: (v) => setState(() {
                                          if (v == true) {
                                            _checkedOrderIds.add(o.id);
                                          } else {
                                            _checkedOrderIds.remove(o.id);
                                          }
                                        }),
                                      ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(o.ticketNumber,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: p.textPrimary)),
                                        ),
                                        if (store.paymentProofForOrder(o) !=
                                            null) ...[
                                          const SizedBox(width: 4),
                                          Tooltip(
                                            message:
                                                'Preuve de règlement / capture archivée',
                                            child: Icon(Icons.verified_rounded,
                                                size: 14, color: p.success),
                                          ),
                                        ],
                                      ],
                                    ),
                                    Text(_fmtDateTime(dt),
                                        style: TextStyle(
                                            fontSize: 10.5,
                                            color: p.textMuted)),
                                  ],
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  o.tableCode != null
                                      ? 'Table ${o.tableCode}'
                                      : (o.customerName?.isNotEmpty == true
                                          ? o.customerName!
                                          : 'PASSAGER'),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  o.serverName ?? o.cashierName ?? o.staffName,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textMuted),
                                ),
                              ),
                              SizedBox(
                                width: 85,
                                child: Text(
                                  '${o.netTotal.toStringAsFixed(0)} MRU',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w900,
                                      color: p.primary),
                                ),
                              ),
                              SizedBox(
                                width: 72,
                                child: Text(
                                  e.isOpen
                                      ? 'EN COURS'
                                      : (invNo ?? 'NF'),
                                  textAlign: TextAlign.right,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: e.isOpen
                                        ? p.warning
                                        : (invNo != null
                                            ? p.success
                                            : p.textMuted),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(13)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${filtered.length} ticket(s) · Total : ${totalMru.toStringAsFixed(0)} MRU',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: p.textPrimary),
                ),
                ElevatedButton.icon(
                  key: const Key('invoice_selected_tickets_btn'),
                  onPressed: () {
                    final targets = _checkedOrderIds.isNotEmpty
                        ? closedOrders
                            .where((o) => _checkedOrderIds.contains(o.id))
                            .toList()
                        : (selectedEntry != null && !selectedEntry.isOpen
                            ? [selectedEntry.order]
                            : <PosOrder>[]);
                    _invoiceSelectedTickets(targets);
                  },
                  icon: const Icon(Icons.description_rounded, size: 16),
                  label: Text(_checkedOrderIds.isNotEmpty
                      ? 'Facturer (${_checkedOrderIds.length})'
                      : 'Facturer (A4)'),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final previewText = selectedOrder == null
        ? 'Sélectionnez un ticket dans la liste pour consulter son détail.'
        : ReceiptFormatter.formatOrderReceipt80mm(
            order: selectedOrder,
            storeName: store.tenantName,
            storeNameAr: store.storeNameAr,
            address: store.storeAddress,
            phone: store.storePhone,
            nif: store.storeNif,
            rc: store.storeRc,
            footer: store.receiptFooter,
            showTva: store.tvaEnabled,
            tvaRatePercent: store.tvaRatePercent,
          );
    final selectedProof =
        selectedOrder != null ? store.paymentProofForOrder(selectedOrder) : null;

    final previewPane = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                selectedOrder == null
                    ? 'Aperçu Ticket'
                    : 'Ticket ${selectedOrder.ticketNumber}',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary),
              ),
              if (selectedOrder != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selectedProof != null) ...[
                      FilledButton.tonalIcon(
                        key: const Key('report_view_payment_proof_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: p.success.withValues(alpha: 0.16),
                          foregroundColor: p.success,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 6),
                        ),
                        onPressed: () {
                          Uint8List? bytes;
                          if (selectedProof.receiptDataUrl
                                  .startsWith('data:image/') &&
                              selectedProof.receiptDataUrl.contains(',')) {
                            try {
                              bytes = base64Decode(
                                  selectedProof.receiptDataUrl.split(',').last);
                            } catch (_) {}
                          }
                          showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              backgroundColor: p.surface,
                              title: Text(
                                '🧾 Capture Règlement · ${selectedOrder.ticketNumber}',
                              ),
                              content: SizedBox(
                                width: 420,
                                child: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        'Mode : ${selectedProof.method} · Payé : ${selectedProof.paidMru.toStringAsFixed(0)} MRU',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            color: p.success),
                                      ),
                                      if (selectedProof.ref.isNotEmpty)
                                        Text('Référence : ${selectedProof.ref}',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                color: p.textPrimary)),
                                      const SizedBox(height: 10),
                                      if (bytes != null)
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child: Image.memory(bytes,
                                              fit: BoxFit.contain),
                                        )
                                      else if (selectedProof.receiptDataUrl
                                          .startsWith('http'))
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child: Image.network(
                                              selectedProof.receiptDataUrl,
                                              fit: BoxFit.contain),
                                        )
                                      else
                                        Text(
                                            'Aucune image jointe (Réf : ${selectedProof.ref.isEmpty ? 'N/A' : selectedProof.ref}).',
                                            style:
                                                TextStyle(color: p.textMuted)),
                                    ],
                                  ),
                                ),
                              ),
                              actions: [
                                if (bytes != null)
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      final isPng = selectedProof.receiptDataUrl
                                          .split(',')
                                          .first
                                          .toLowerCase()
                                          .contains('png');
                                      final safe = selectedOrder.ticketNumber
                                          .replaceAll(
                                              RegExp(r'[^A-Za-z0-9_-]'), '_');
                                      downloadBinaryFile(
                                        'Recu_$safe.${isPng ? 'png' : 'jpg'}',
                                        bytes!,
                                        mimeType:
                                            isPng ? 'image/png' : 'image/jpeg',
                                      );
                                    },
                                    icon: const Icon(Icons.download_rounded,
                                        size: 16),
                                    label: const Text('Télécharger'),
                                  ),
                                FilledButton(
                                  onPressed: () => Navigator.of(ctx).pop(),
                                  child: const Text('Fermer'),
                                ),
                              ],
                            ),
                          );
                        },
                        icon: const Icon(Icons.verified_rounded, size: 15),
                        label: Text('Capture ${selectedProof.method}',
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w900)),
                      ),
                      const SizedBox(width: 6),
                    ],
                    OutlinedButton.icon(
                      onPressed: () => printThermal80mm(
                        'Duplicata ${selectedOrder.ticketNumber}',
                        previewText,
                        logoDataUrl: store.receiptLogoDataUrl,
                        logoPosition: store.receiptLogoPosition,
                      ),
                      icon: const Icon(Icons.print_rounded, size: 15),
                      label: const Text('Duplicata 80mm'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFD6D3D1)),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  previewText,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    height: 1.35,
                    color: Color(0xFF1C1917),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              selected: _salesStatusFilter == 'all',
              onSelected: (_) => setState(() => _salesStatusFilter = 'all'),
              label: const Text('Toutes'),
            ),
            ChoiceChip(
              selected: _salesStatusFilter == 'open',
              onSelected: (_) => setState(() => _salesStatusFilter = 'open'),
              label: Text('En Cours (${openOrders.length})'),
            ),
            ChoiceChip(
              selected: _salesStatusFilter == 'closed',
              onSelected: (_) => setState(() => _salesStatusFilter = 'closed'),
              label: Text('Clôturées (${closedOrders.length})'),
            ),
            DropdownButton<String>(
              value: allTerminals.contains(_salesTerminalFilter)
                  ? _salesTerminalFilter
                  : 'ALL',
              items: allTerminals
                  .map((t) => DropdownMenuItem(
                        value: t,
                        child: Text(t == 'ALL'
                            ? '🖥️ Terminal : Tous (Consolidé)'
                            : '🖥️ Terminal : $t'),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _salesTerminalFilter = v);
              },
            ),
            DropdownButton<String>(
              value: allSellers.contains(_salesStaffFilter)
                  ? _salesStaffFilter
                  : 'ALL',
              items: allSellers
                  .map((s) => DropdownMenuItem(
                        value: s,
                        child: Text(s == 'ALL' ? 'Vendeur : Tous' : s),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _salesStaffFilter = v);
              },
            ),
            SizedBox(
              width: 200,
              child: TextField(
                onChanged: (v) => setState(() => _salesQuery = v),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Ticket / Client...',
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: wide
              ? Row(
                  children: [
                    Expanded(flex: 3, child: listPane),
                    const SizedBox(width: 12),
                    SizedBox(width: 350, child: previewPane),
                  ],
                )
              : Column(
                  children: [
                    Expanded(flex: 2, child: listPane),
                    const SizedBox(height: 10),
                    Expanded(child: previewPane),
                  ],
                ),
        ),
      ],
    );
  }

  // =========================================================================
  // TAB 1 — JOURNAL D'AUDIT / ÉVÉNEMENTS CAISSE (MOUCHARD EN COULEURS)
  // =========================================================================
  Color _auditColor(String action) => switch (action) {
        'VENTE' => const Color(0xFFEC4899),
        'MISE EN ATTENTE' => const Color(0xFFEAB308),
        'EDITION NOTE' => const Color(0xFF0EA5E9),
        'OUVERTURE TIROIR' => const Color(0xFFF97316),
        'ANNULATION' => const Color(0xFFEF4444),
        'OFFERT' => const Color(0xFF10B981),
        'FACTURATION' => const Color(0xFF8B5CF6),
        _ => const Color(0xFF64748B),
      };

  Widget _buildAuditJournalTab(PosStore store, PosPalette p) {
    final allEvents = store.fullAuditTimeline;
    final staffList = <String>{
      'ALL',
      ...store.staff.map((s) => s.name),
      ...allEvents.map((e) => e.staffName),
    }.toList();
    const actionTypes = [
      'ALL',
      'VENTE',
      'MISE EN ATTENTE',
      'EDITION NOTE',
      'OUVERTURE TIROIR',
      'ANNULATION',
      'OFFERT',
      'FACTURATION',
    ];

    final filtered = allEvents.where((e) {
      if (!_inSelectedPeriod(e.timestamp)) return false;
      if (_auditStaffFilter != 'ALL' && e.staffName != _auditStaffFilter) {
        return false;
      }
      if (_auditActionFilter != 'ALL' && e.action != _auditActionFilter) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DropdownButton<String>(
                  value: staffList.contains(_auditStaffFilter)
                      ? _auditStaffFilter
                      : 'ALL',
                  items: staffList
                      .map((s) => DropdownMenuItem(
                            value: s,
                            child: Text(
                                s == 'ALL' ? 'Tous les utilisateurs' : s),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _auditStaffFilter = v);
                  },
                ),
                DropdownButton<String>(
                  value: _auditActionFilter,
                  items: actionTypes
                      .map((a) => DropdownMenuItem(
                            value: a,
                            child: Text(
                                a == 'ALL' ? 'Tous les événements' : a),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _auditActionFilter = v);
                  },
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    store.recordCashDrawerOpen(
                        reason: 'Ouverture manuelle depuis Journal Audit');
                    _toast('Ouverture tiroir enregistrée dans le journal.');
                  },
                  icon: const Icon(Icons.point_of_sale_rounded, size: 16),
                  label: const Text('Tracer ouverture tiroir'),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    final buf = StringBuffer(
                        'Date;Action;Utilisateur;N° Ticket;Commentaire\n');
                    for (final e in filtered) {
                      buf.writeln(
                        '"${_fmtDateTime(e.timestamp)}";"${e.action}";"${e.staffName}";"${e.ticketNumber}";"${e.comment.replaceAll('"', '""')}"',
                      );
                    }
                    final ok = downloadTextFile(
                      'journal_audit_${DateTime.now().millisecondsSinceEpoch}.csv',
                      buf.toString(),
                    );
                    _toast(ok
                        ? 'Journal d\'audit exporté en CSV / Excel !'
                        : 'Export CSV disponible sur la version Web.');
                  },
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text('Exporter CSV'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      'Aucun événement enregistré sur cette période.',
                      style: TextStyle(color: p.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: p.border),
                    itemBuilder: (_, idx) {
                      final e = filtered[idx];
                      final c = _auditColor(e.action);
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        color: c.withValues(alpha: 0.08),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 118,
                              child: Text(
                                _fmtDateTime(e.timestamp),
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted),
                              ),
                            ),
                            Container(
                              width: 132,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: c.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: c.withValues(alpha: 0.5)),
                              ),
                              child: Text(
                                e.action,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: c,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 150,
                              child: Text(
                                e.staffName,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary),
                              ),
                            ),
                            SizedBox(
                              width: 82,
                              child: Text(
                                e.ticketNumber,
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.primary),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                e.comment,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12, color: p.textPrimary),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: const [
            'VENTE',
            'MISE EN ATTENTE',
            'EDITION NOTE',
            'OUVERTURE TIROIR',
            'ANNULATION',
            'OFFERT',
            'FACTURATION',
          ].map((act) {
            final c = _auditColor(act);
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                        color: c, borderRadius: BorderRadius.circular(3))),
                const SizedBox(width: 4),
                Text(act,
                    style:
                        const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
              ],
            );
          }).toList(),
        ),
      ],
    );
  }

  // =========================================================================
  // TAB 2 — STATISTIQUES GRAPHIQUES (7 GRAPHES CA FILTRÉS PAR PÉRIODE)
  // =========================================================================
  Widget _buildGraphicalStatsTab(PosStore store, PosPalette p) {
    final orders = _ordersInSelectedPeriod(store);
    final buckets = <String, double>{};

    final sellerTicketsCount = <String, int>{};
    final cashierCashMru = <String, double>{};
    final cashierDigitalMru = <String, double>{};
    if (_chartType == 'hourly') {
      for (final o in orders) {
        final h = (o.paidAt ?? o.createdAt).toLocal().hour;
        final label =
            '${h.toString().padLeft(2, '0')}h - ${(h + 1).toString().padLeft(2, '0')}h';
        buckets[label] = (buckets[label] ?? 0) + o.netTotal;
      }
    } else if (_chartType == 'weekday') {
      const days = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
      for (final d in days) {
        buckets[d] = 0;
      }
      for (final o in orders) {
        final wd = (o.paidAt ?? o.createdAt).toLocal().weekday; // 1..7
        final key = days[(wd - 1).clamp(0, 6)];
        buckets[key] = (buckets[key] ?? 0) + o.netTotal;
      }
    } else if (_chartType == 'family') {
      final catNames = {
        for (final c in store.categories) c.id: c.label(store.lang)
      };
      for (final o in orders) {
        for (final line in o.items) {
          final k = catNames[line.item.categoryId] ??
              (line.item.categoryId.isNotEmpty
                  ? line.item.categoryId
                  : 'Sans famille');
          buckets[k] = (buckets[k] ?? 0) + line.lineTotal;
        }
      }
    } else if (_chartType == 'channel') {
      for (final o in orders) {
        final k = switch (o.serviceMode) {
          ServiceMode.dineIn => 'Sur place (Salle / Khaima)',
          ServiceMode.takeaway => 'À emporter',
          ServiceMode.delivery =>
            'Livraison · ${o.deliveryZone?.nameFr ?? 'Nouakchott'}',
        };
        buckets[k] = (buckets[k] ?? 0) + o.netTotal;
      }
    } else if (_chartType == 'monthly') {
      const months = [
        'Jan', 'Fév', 'Mar', 'Avr', 'Mai', 'Juin',
        'Juil', 'Août', 'Sep', 'Oct', 'Nov', 'Déc'
      ];
      for (final o in orders) {
        final dt = (o.paidAt ?? o.createdAt).toLocal();
        final k = '${months[dt.month - 1]} ${dt.year}';
        buckets[k] = (buckets[k] ?? 0) + o.netTotal;
      }
    } else if (_chartType == 'yearly') {
      for (final o in orders) {
        final dt = (o.paidAt ?? o.createdAt).toLocal();
        final k = 'Année ${dt.year}';
        buckets[k] = (buckets[k] ?? 0) + o.netTotal;
      }
    } else if (_chartType == 'terminal') {
      for (final t in store.market.activeTerminals) {
        buckets['${t.code} · ${t.name}'] = 0.0;
      }
      for (final o in orders) {
        final raw = o.ticketNumber.trim().toUpperCase();
        final dash = raw.indexOf('-');
        final rawPref = dash > 0 ? raw.substring(0, dash) : 'C1';
        final code = (rawPref == 'FT' || rawPref == 'MKT') ? 'C1' : rawPref;
        final match = store.market.terminals
            .where((t) => t.code == code)
            .firstOrNull;
        final label = match != null ? '${match.code} · ${match.name}' : code;
        buckets[label] = (buckets[label] ?? 0) + o.netTotal;
      }
    } else {
      // seller: 2 modes distincts (Effort Vendeurs/Serveurs vs Encaissement Flouss par Caissier)
      for (final s in store.staff.where((s) => s.isActive)) {
        final n = s.name.trim();
        buckets[n] = 0.0;
        sellerTicketsCount[n] = 0;
        cashierCashMru[n] = 0.0;
        cashierDigitalMru[n] = 0.0;
      }
      for (final o in orders) {
        final srv = (o.serverName ?? '').trim();
        final csh = (o.cashierName ?? o.staffName).trim();
        final k = _sellerSubMode == 'cashier'
            ? (csh.isNotEmpty ? csh : 'Caisse')
            : (srv.isNotEmpty ? srv : (csh.isNotEmpty ? csh : 'Caisse'));
        buckets[k] = (buckets[k] ?? 0) + o.netTotal;
        sellerTicketsCount[k] = (sellerTicketsCount[k] ?? 0) + 1;
        if (_sellerSubMode == 'cashier') {
          double ordCash = 0;
          double ordDig = 0;
          for (final pay in o.payments) {
            if (pay.method == PaymentMethod.cash) {
              ordCash += pay.amountMru;
            } else {
              ordDig += pay.amountMru;
            }
          }
          if (o.changeDue > 0) {
            ordCash = (ordCash - o.changeDue).clamp(0.0, double.infinity);
          }
          cashierCashMru[k] = (cashierCashMru[k] ?? 0) + ordCash;
          cashierDigitalMru[k] = (cashierDigitalMru[k] ?? 0) + ordDig;
        }
      }
    }

    final entries = buckets.entries.toList();
    if (_chartType != 'weekday' &&
        _chartType != 'hourly' &&
        _chartType != 'yearly') {
      entries.sort((a, b) => b.value.compareTo(a.value));
    } else if (_chartType == 'hourly' || _chartType == 'yearly') {
      entries.sort((a, b) => a.key.compareTo(b.key));
    }
    final maxVal =
        entries.fold<double>(0, (m, e) => e.value > m ? e.value : m);
    final sumVal = entries.fold<double>(0, (s, e) => s + e.value);
    final totalPeriodMru =
        orders.fold<double>(0, (s, o) => s + o.netTotal);
    final avgBasket =
        orders.isEmpty ? 0.0 : totalPeriodMru / orders.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              selected: _chartType == 'hourly',
              onSelected: (_) => setState(() => _chartType = 'hourly'),
              label: const Text('🕒 CA par Tranches Horaires'),
            ),
            ChoiceChip(
              selected: _chartType == 'weekday',
              onSelected: (_) => setState(() => _chartType = 'weekday'),
              label: const Text('📅 CA par Jour de Semaine'),
            ),
            ChoiceChip(
              selected: _chartType == 'family',
              onSelected: (_) => setState(() => _chartType = 'family'),
              label: const Text('🍽 CA par Famille'),
            ),
            ChoiceChip(
              selected: _chartType == 'channel',
              onSelected: (_) => setState(() => _chartType = 'channel'),
              label: const Text('🗺 CA par Zone / Canal'),
            ),
            ChoiceChip(
              selected: _chartType == 'monthly',
              onSelected: (_) => setState(() => _chartType = 'monthly'),
              label: const Text('📈 Évolution CA Mensuel'),
            ),
            ChoiceChip(
              selected: _chartType == 'yearly',
              onSelected: (_) => setState(() => _chartType = 'yearly'),
              label: const Text('📆 Évolution CA Annuel'),
            ),
            ChoiceChip(
              selected: _chartType == 'seller',
              onSelected: (_) => setState(() => _chartType = 'seller'),
              label: const Text('👤 Résultats par Vendeur'),
            ),
            ChoiceChip(
              selected: _chartType == 'terminal',
              onSelected: (_) => setState(() => _chartType = 'terminal'),
              label: const Text('🖥️ CA par Terminal (C1/C2/C3 + Consolidé)'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: p.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              Text(
                'Période : ${_period == 'all' ? 'Toutes les ventes' : 'Du ${_fmtDate(_fromDate)} au ${_fmtDate(_toDate)}'}',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary),
              ),
              Text(
                'Tickets : ${orders.length}',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: p.primary),
              ),
              Text(
                'CA Total : ${totalPeriodMru.toStringAsFixed(0)} MRU',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: p.primary),
              ),
              Text(
                'Panier moyen : ${avgBasket.toStringAsFixed(0)} MRU',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: p.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_chartType == 'seller') ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const Key('seller_mode_effort_chip'),
                      selected: _sellerSubMode == 'effort',
                      onSelected: (_) =>
                          setState(() => _sellerSubMode = 'effort'),
                      label: const Text(
                        '🤵 1. Effort Vendeurs / Serveurs (Tables & Primes)',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w900),
                      ),
                    ),
                    ChoiceChip(
                      key: const Key('seller_mode_cashier_chip'),
                      selected: _sellerSubMode == 'cashier',
                      onSelected: (_) =>
                          setState(() => _sellerSubMode = 'cashier'),
                      label: const Text(
                        '💵 2. Encaissements par Caissier (Flouss Caisse X/Z)',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
                if (_sellerSubMode == 'effort')
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '🎁 Prime Serveur : ',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: p.textMuted,
                        ),
                      ),
                      for (final rate in const [1.0, 2.0, 3.0, 5.0, 10.0])
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            selected: _sellerCommissionPercent == rate,
                            onSelected: (_) => setState(
                                () => _sellerCommissionPercent = rate),
                            label: Text(
                              '${rate.toStringAsFixed(0)}%',
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w900),
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.border),
            ),
            child: entries.isEmpty || (sumVal <= 0 && _chartType != 'seller')
                ? Center(
                    child: Text(
                      'Aucune vente clôturée disponible pour ce graphique.',
                      style: TextStyle(color: p.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final e = entries[idx];
                      final pct = sumVal > 0 ? (e.value / sumVal * 100) : 0.0;
                      final ratio = maxVal > 0 ? (e.value / maxVal) : 0.0;
                      final sellerCnt = sellerTicketsCount[e.key] ?? 0;
                      final sellerAvg =
                          sellerCnt > 0 ? (e.value / sellerCnt) : 0.0;
                      final commMru =
                          e.value * (_sellerCommissionPercent / 100.0);
                      final cashPart = cashierCashMru[e.key] ?? 0.0;
                      final digPart = cashierDigitalMru[e.key] ?? 0.0;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  _chartType == 'seller'
                                      ? (_sellerSubMode == 'cashier'
                                          ? '💵 Caissier : ${e.key} · $sellerCnt ticket(s) encaissés · Espèces : ${cashPart.toStringAsFixed(0)} MRU · Digital : ${digPart.toStringAsFixed(0)} MRU'
                                          : '🤵 Serveur/Vendeur : ${e.key} · $sellerCnt table(s)/ticket(s) · Panier moy. ${sellerAvg.toStringAsFixed(0)} MRU')
                                      : e.key,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                _chartType == 'seller' &&
                                        _sellerSubMode == 'effort'
                                    ? '${e.value.toStringAsFixed(0)} MRU (${pct.toStringAsFixed(1)}%) · 🎁 Prime : ${commMru.toStringAsFixed(0)} MRU'
                                    : (_chartType == 'seller' &&
                                            _sellerSubMode == 'cashier'
                                        ? 'Total Flouss : ${e.value.toStringAsFixed(0)} MRU (${pct.toStringAsFixed(1)}%)'
                                        : '${e.value.toStringAsFixed(0)} MRU (${pct.toStringAsFixed(1)}%)'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w900,
                                  color: p.primary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: ratio.clamp(0.0, 1.0),
                              minHeight: 12,
                              backgroundColor: p.surfaceAlt,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                idx == 0 ? p.primary : const Color(0xFF0EA5E9),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // TAB 3 — EXPORTATION MULTI-RAPPORTS (EXCEL / CSV / PDF A4)
  // =========================================================================
  String _buildExportCsv(PosStore store, List<PosOrder> orders) {
    final buf = StringBuffer();
    buf.writeln(
        'FULL-TEK RESTO · EXPORT RAPPORTS (${_fmtDate(_fromDate)} au ${_fmtDate(_toDate)})');
    buf.writeln('Restaurant;${store.tenantName}');
    buf.writeln('');

    if (_expPayments) {
      buf.writeln('=== RECAPITULATIF DES REGLEMENTS ===');
      buf.writeln('Mode;Montant MRU');
      final byPay = <String, double>{};
      for (final o in orders) {
        for (final pay in o.payments) {
          final k = pay.displayLabel;
          byPay[k] = (byPay[k] ?? 0) + pay.amountMru;
        }
      }
      for (final e in byPay.entries) {
        buf.writeln('${e.key};${e.value.toStringAsFixed(0)}');
      }
      buf.writeln('');
    }

    if (_expSellers) {
      buf.writeln(
          '=== 1. ENCAISSEMENTS PAR CAISSIER (FLOUSS CAISSE X/Z A VERSER) ===');
      buf.writeln(
          'Caissier;Nb Tickets Encaisses;Especes MRU;Digital Wallets MRU;Total Encaisse MRU');
      final cCnt = <String, int>{};
      final cCash = <String, double>{};
      final cDig = <String, double>{};
      final cTot = <String, double>{};
      for (final o in orders) {
        final c = (o.cashierName ?? o.staffName).trim();
        final k = c.isNotEmpty ? c : 'Caisse';
        cCnt[k] = (cCnt[k] ?? 0) + 1;
        cTot[k] = (cTot[k] ?? 0) + o.netTotal;
        double cash = 0, dig = 0;
        for (final p in o.payments) {
          if (p.method == PaymentMethod.cash) {
            cash += p.amountMru;
          } else {
            dig += p.amountMru;
          }
        }
        if (o.changeDue > 0) {
          cash = (cash - o.changeDue).clamp(0.0, double.infinity);
        }
        cCash[k] = (cCash[k] ?? 0) + cash;
        cDig[k] = (cDig[k] ?? 0) + dig;
      }
      for (final k in cTot.keys) {
        buf.writeln(
          '$k;${cCnt[k]};${(cCash[k] ?? 0).toStringAsFixed(0)};${(cDig[k] ?? 0).toStringAsFixed(0)};${cTot[k]!.toStringAsFixed(0)}',
        );
      }
      buf.writeln('');

      buf.writeln(
          '=== 2. EFFORT COMMERCIAL PAR VENDEUR / SERVEUR (TABLES & PRIMES) ===');
      buf.writeln(
          'Vendeur / Serveur;Nb Tickets Servis;CA Effort MRU;Panier Moyen MRU;Prime (${_sellerCommissionPercent.toStringAsFixed(0)}%) MRU');
      final cnt = <String, int>{};
      final tot = <String, double>{};
      for (final o in orders) {
        final srv = (o.serverName ?? '').trim();
        final csh = (o.cashierName ?? o.staffName).trim();
        final s = srv.isNotEmpty ? srv : (csh.isNotEmpty ? csh : 'Caisse');
        cnt[s] = (cnt[s] ?? 0) + 1;
        tot[s] = (tot[s] ?? 0) + o.netTotal;
      }
      for (final s in tot.keys) {
        final avg = cnt[s]! > 0 ? tot[s]! / cnt[s]! : 0;
        final prime = tot[s]! * (_sellerCommissionPercent / 100.0);
        buf.writeln(
          '$s;${cnt[s]};${tot[s]!.toStringAsFixed(0)};${avg.toStringAsFixed(0)};${prime.toStringAsFixed(0)}',
        );
      }
      buf.writeln('');
    }

    if (_expArticles) {
      buf.writeln('=== RECAPITULATIF VENTES PAR ARTICLES ===');
      buf.writeln('Article;Quantite;Total MRU');
      final qty = <String, int>{};
      final tot = <String, double>{};
      for (final o in orders) {
        for (final l in o.items) {
          qty[l.item.nameFr] = (qty[l.item.nameFr] ?? 0) + l.quantity;
          tot[l.item.nameFr] = (tot[l.item.nameFr] ?? 0) + l.lineTotal;
        }
      }
      for (final a in tot.keys) {
        buf.writeln('"$a";${qty[a]};${tot[a]!.toStringAsFixed(0)}');
      }
      buf.writeln('');
    }

    if (_expHourly) {
      buf.writeln('=== RECAPITULATIF VENTES PAR TRANCHE HORAIRE ===');
      buf.writeln('Tranche;Nb Tickets;CA MRU');
      final cnt = <int, int>{};
      final tot = <int, double>{};
      for (final o in orders) {
        final h = (o.paidAt ?? o.createdAt).hour;
        cnt[h] = (cnt[h] ?? 0) + 1;
        tot[h] = (tot[h] ?? 0) + o.netTotal;
      }
      final hours = tot.keys.toList()..sort();
      for (final h in hours) {
        buf.writeln('${h}h-${h + 1}h;${cnt[h]};${tot[h]!.toStringAsFixed(0)}');
      }
      buf.writeln('');
    }

    if (_expTicketStats) {
      final sum = orders.fold<double>(0, (s, o) => s + o.netTotal);
      final avg = orders.isEmpty ? 0 : sum / orders.length;
      buf.writeln('=== RECAPITULATIF NOMBRE DE TICKETS ===');
      buf.writeln('Nombre de tickets;${orders.length}');
      buf.writeln('Chiffre d\'affaires total;${sum.toStringAsFixed(0)}');
      buf.writeln('Panier moyen;${avg.toStringAsFixed(0)}');
      buf.writeln('');
    }

    if (_expJournal) {
      buf.writeln('=== JOURNAL DES TICKETS ===');
      buf.writeln('Ticket;Date;Table/Mode;Vendeur;Client;Total MRU');
      for (final o in orders) {
        buf.writeln(
          '${o.ticketNumber};${_fmtDateTime(o.paidAt ?? o.createdAt)};${o.tableCode ?? o.serviceMode.name};"${o.cashierName ?? o.staffName}";"${o.customerName ?? 'PASSAGER'}";${o.netTotal.toStringAsFixed(0)}',
        );
      }
      buf.writeln('');
    }

    if (_expMerchandise) {
      buf.writeln('=== CONSOMMATIONS MARCHANDISES (STOCK) ===');
      buf.writeln('Ingredient;Stock Actuel;Unite;Cout PMP MRU');
      for (final ing in store.ingredients) {
        buf.writeln(
          '"${ing.nameFr}";${ing.currentStock.toStringAsFixed(2)};${ing.unit};${ing.pmpCostMru.toStringAsFixed(0)}',
        );
      }
    }
    return buf.toString();
  }

  String _buildExportPdfHtml(PosStore store, List<PosOrder> orders) {
    final sum = orders.fold<double>(0, (s, o) => s + o.netTotal);
    final avg = orders.isEmpty ? 0.0 : sum / orders.length;
    final b = StringBuffer();
    b.writeln('''
<div class="header">
  <div>
    <h1>${_esc(store.tenantName)} · Rapport de Gestion</h1>
    <div class="meta">Période : Du ${_fmtDate(_fromDate)} au ${_fmtDate(_toDate)}</div>
  </div>
  <div style="text-align:right;">
    <div style="font-size:15px;font-weight:900;color:#059669;">CA : ${sum.toStringAsFixed(0)} MRU</div>
    <div class="meta">${orders.length} ticket(s) · Panier moyen : ${avg.toStringAsFixed(0)} MRU</div>
  </div>
</div>
''');

    if (_expPayments) {
      final byPay = <String, double>{};
      for (final o in orders) {
        for (final pay in o.payments) {
          byPay[pay.displayLabel] = (byPay[pay.displayLabel] ?? 0) + pay.amountMru;
        }
      }
      b.writeln('<h2>Récapitulatif des règlements</h2><table><thead><tr><th>Mode</th><th class="num">Montant</th></tr></thead><tbody>');
      for (final e in byPay.entries) {
        b.writeln('<tr><td>${_esc(e.key)}</td><td class="num">${e.value.toStringAsFixed(0)} MRU</td></tr>');
      }
      b.writeln('</tbody></table>');
    }

    if (_expSellers) {
      final cnt = <String, int>{};
      final tot = <String, double>{};
      for (final o in orders) {
        final s = o.cashierName ?? o.staffName;
        cnt[s] = (cnt[s] ?? 0) + 1;
        tot[s] = (tot[s] ?? 0) + o.netTotal;
      }
      b.writeln('<h2>Récapitulatif des résultats vendeurs</h2><table><thead><tr><th>Vendeur</th><th class="num">Tickets</th><th class="num">Total</th></tr></thead><tbody>');
      for (final s in tot.keys) {
        b.writeln('<tr><td>${_esc(s)}</td><td class="num">${cnt[s]}</td><td class="num">${tot[s]!.toStringAsFixed(0)} MRU</td></tr>');
      }
      b.writeln('</tbody></table>');
    }

    if (_expArticles) {
      final qty = <String, int>{};
      final tot = <String, double>{};
      for (final o in orders) {
        for (final l in o.items) {
          qty[l.item.nameFr] = (qty[l.item.nameFr] ?? 0) + l.quantity;
          tot[l.item.nameFr] = (tot[l.item.nameFr] ?? 0) + l.lineTotal;
        }
      }
      b.writeln('<h2>Récapitulatif des ventes par articles</h2><table><thead><tr><th>Article</th><th class="num">Qté</th><th class="num">Total</th></tr></thead><tbody>');
      for (final a in tot.keys) {
        b.writeln('<tr><td>${_esc(a)}</td><td class="num">${qty[a]}</td><td class="num">${tot[a]!.toStringAsFixed(0)} MRU</td></tr>');
      }
      b.writeln('</tbody></table>');
    }

    if (_expJournal) {
      b.writeln('<h2>Journal des tickets</h2><table><thead><tr><th>Ticket</th><th>Date</th><th>Vendeur</th><th class="num">Montant</th></tr></thead><tbody>');
      for (final o in orders.take(60)) {
        b.writeln('<tr><td>${_esc(o.ticketNumber)}</td><td>${_fmtDateTime(o.paidAt ?? o.createdAt)}</td><td>${_esc(o.cashierName ?? o.staffName)}</td><td class="num">${o.netTotal.toStringAsFixed(0)} MRU</td></tr>');
      }
      b.writeln('</tbody></table>');
    }
    return b.toString();
  }

  Widget _buildExportReportsTab(PosStore store, PosPalette p) {
    final orders = _ordersInSelectedPeriod(store);
    final totalMru = orders.fold<double>(0, (s, o) => s + o.netTotal);

    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Exportation Multi-Rapports (Excel / CSV / PDF A4)',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Périmètre sélectionné (${_period == 'all' ? 'Toute période' : 'Du ${_fmtDate(_fromDate)} au ${_fmtDate(_toDate)}'}) : ${orders.length} ticket(s) clôturé(s) · CA total : ${totalMru.toStringAsFixed(0)} MRU',
                  style: TextStyle(
                      fontWeight: FontWeight.w900, color: p.primary),
                ),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Récapitulatif des règlements (Cash, Bankily, Masrivi...)'),
                value: _expPayments,
                onChanged: (v) => setState(() => _expPayments = v ?? true),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Récapitulatif des résultats vendeurs / caissiers'),
                value: _expSellers,
                onChanged: (v) => setState(() => _expSellers = v ?? true),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Récapitulatif des ventes par articles'),
                value: _expArticles,
                onChanged: (v) => setState(() => _expArticles = v ?? true),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Récapitulatif des ventes par tranche horaire'),
                value: _expHourly,
                onChanged: (v) => setState(() => _expHourly = v ?? true),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Récapitulatif des ventes par nombre de tickets & panier moyen'),
                value: _expTicketStats,
                onChanged: (v) => setState(() => _expTicketStats = v ?? true),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Journal complet des tickets'),
                value: _expJournal,
                onChanged: (v) => setState(() => _expJournal = v ?? true),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Consommations & état par marchandises (Stock)'),
                value: _expMerchandise,
                onChanged: (v) => setState(() => _expMerchandise = v ?? true),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    key: const Key('export_reports_csv_btn'),
                    onPressed: () {
                      final csv = _buildExportCsv(store, orders);
                      final ok = downloadTextFile(
                        'rapports_fulltek_${_fmtDate(_fromDate).replaceAll('/', '-')}.csv',
                        csv,
                      );
                      _toast(ok
                          ? 'Export Excel / CSV téléchargé !'
                          : 'Téléchargement disponible sur la version Web.');
                    },
                    icon: const Icon(Icons.table_chart_rounded, size: 18),
                    label: const Text('Exporter Excel / CSV'),
                  ),
                  ElevatedButton.icon(
                    key: const Key('export_reports_pdf_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF7C3AED),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () {
                      final html = _buildExportPdfHtml(store, orders);
                      final ok = printReportA4Html(
                        'Rapports Full-Tek · ${_fmtDate(_fromDate)}',
                        html,
                      );
                      _toast(ok
                          ? 'Rapport PDF A4 ouvert pour impression !'
                          : 'Impression PDF disponible sur la version Web.');
                    },
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                    label: const Text('Exporter / Imprimer PDF (A4)'),
                  ),
                  ElevatedButton.icon(
                    key: const Key('export_reports_whatsapp_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () {
                      final totalCa =
                          orders.fold<double>(0, (s, o) => s + o.grossTotal);
                      final msg =
                          '📊 *Rapports & Audit — ${store.tenantName}*\n'
                          '🗓️ Période : ${_fmtDate(_fromDate)} → ${_fmtDate(_toDate)}\n'
                          '💰 *CA TTC :* ${totalCa.toStringAsFixed(0)} MRU\n'
                          '🧾 *Tickets :* ${orders.length}\n'
                          '🛒 *Panier moyen :* ${(orders.isNotEmpty ? totalCa / orders.length : 0).toStringAsFixed(0)} MRU';
                      openExternalUrl(
                          'https://wa.me/?text=${Uri.encodeComponent(msg)}');
                    },
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: Text(store.lang == 'ar'
                        ? 'مشاركة واتساب'
                        : 'Partager WhatsApp'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
