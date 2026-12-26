import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/whatsapp_share_chooser.dart';

enum _DashboardPeriod { today, yesterday, week, month, year, all, custom }

class OwnerDashboardView extends StatefulWidget {
  final PosStore store;
  const OwnerDashboardView({super.key, required this.store});

  @override
  State<OwnerDashboardView> createState() => _OwnerDashboardViewState();
}

class _OwnerDashboardViewState extends State<OwnerDashboardView> {
  _DashboardPeriod _period = _DashboardPeriod.today;
  DateTime _customFrom = DateTime(
      DateTime.now().year, DateTime.now().month, DateTime.now().day);
  DateTime _customTo = DateTime.now();

  @override
  void initState() {
    super.initState();
    Future.microtask(() => widget.store.fetchBackOfficeData());
  }

  static const _paymentColors = <PaymentMethod, Color>{
    PaymentMethod.cash: Color(0xFF10B981),
    PaymentMethod.bankily: Color(0xFFF59E0B),
    PaymentMethod.masrivi: Color(0xFF3B82F6),
    PaymentMethod.sedad: Color(0xFF8B5CF6),
    PaymentMethod.bimbank: Color(0xFF06B6D4),
    PaymentMethod.click: Color(0xFFEC4899),
    PaymentMethod.otherWallet: Color(0xFF14B8A6),
    PaymentMethod.karni: Color(0xFFEF4444),
  };

  static const _paymentLabels = <PaymentMethod, String>{
    PaymentMethod.cash: 'Espèces (Cash)',
    PaymentMethod.bankily: 'Bankily',
    PaymentMethod.masrivi: 'Masrvi',
    PaymentMethod.sedad: 'Sedad',
    PaymentMethod.bimbank: 'BIM-Bank',
    PaymentMethod.click: 'Click',
    PaymentMethod.otherWallet: 'Autres Portefeuilles (BCI, Amanty, GazaPay...)',
    PaymentMethod.karni: 'Crédit Karni',
  };

  bool _matchesPeriod(DateTime rawDt) {
    final todayStart = widget.store.currentBusinessDate;
    switch (_period) {
      case _DashboardPeriod.today:
        return widget.store.isInBusinessPeriod(rawDt, todayStart, todayStart);
      case _DashboardPeriod.yesterday:
        final yStart = todayStart.subtract(const Duration(days: 1));
        return widget.store.isInBusinessPeriod(rawDt, yStart, yStart);
      case _DashboardPeriod.week:
        final wStart = todayStart.subtract(const Duration(days: 6));
        return widget.store.isInBusinessPeriod(rawDt, wStart, todayStart);
      case _DashboardPeriod.month:
        final mStart = todayStart.subtract(const Duration(days: 29));
        return widget.store.isInBusinessPeriod(rawDt, mStart, todayStart);
      case _DashboardPeriod.year:
        final yrStart = todayStart.subtract(const Duration(days: 364));
        return widget.store.isInBusinessPeriod(rawDt, yrStart, todayStart);
      case _DashboardPeriod.custom:
        final d0 = DateTime(_customFrom.year, _customFrom.month, _customFrom.day);
        final d1 = DateTime(_customTo.year, _customTo.month, _customTo.day);
        final start = d0.isBefore(d1) ? d0 : d1;
        final end = d0.isBefore(d1) ? d1 : d0;
        return widget.store.isInBusinessPeriod(rawDt, start, end);
      case _DashboardPeriod.all:
        return true;
    }
  }

  List<PosOrder> _ordersForPeriod(PosStore store) {
    return store.completedOrders.where((o) {
      if (o.isTraining) return false;
      return _matchesPeriod(o.paidAt ?? o.createdAt);
    }).toList(growable: false);
  }

  List<ReturnRemakeCompRecord> _remakesForPeriod(PosStore store) {
    return store.remakeRecords
        .where((r) => _matchesPeriod(r.createdAt))
        .toList(growable: false);
  }

  Map<PaymentMethod, double> _paymentBreakdown(List<PosOrder> orders) {
    final map = {for (final m in PaymentMethod.values) m: 0.0};
    for (final o in orders) {
      var remainingChange = o.changeDue;
      for (final p in o.payments) {
        var effective = p.amountMru;
        if (p.method == PaymentMethod.cash && remainingChange > 0) {
          final deducted =
              remainingChange > effective ? effective : remainingChange;
          effective -= deducted;
          remainingChange -= deducted;
        }
        map[p.method] = (map[p.method] ?? 0.0) + effective;
      }
    }
    return map;
  }

  String _fmtMru(double v) {
    final rounded = v.round();
    final str = rounded.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < str.length; i++) {
      final posFromEnd = str.length - i;
      buf.write(str[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) buf.write(' ');
    }
    return '${rounded < 0 ? '-' : ''}$buf MRU';
  }

  String _fmtShortDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _periodLabel(_DashboardPeriod p) => switch (p) {
        _DashboardPeriod.today => "Aujourd'hui",
        _DashboardPeriod.yesterday => 'Hier',
        _DashboardPeriod.week => '7 jours',
        _DashboardPeriod.month => '30 jours',
        _DashboardPeriod.year => '1 an',
        _DashboardPeriod.all => 'Tout',
        _DashboardPeriod.custom =>
          '📅 ${_fmtShortDate(_customFrom)} → ${_fmtShortDate(_customTo)}',
      };

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final i18n = store.i18n;
    final p = FullTekThemes.paletteOf(context);

    final orders = _ordersForPeriod(store);
    final remakes = _remakesForPeriod(store);
    final revenueTtc = orders.fold<double>(0.0, (s, o) => s + o.grossTotal);
    final revenueHt = orders.fold<double>(0.0, (s, o) => s + o.subtotalHtMru);
    final totalTva = orders.fold<double>(0.0, (s, o) => s + o.tvaAmountMru);
    final ticketsCount = orders.length;
    final itemsSoldCount = orders.fold<int>(
      0,
      (s, o) => s + o.items.fold<int>(0, (acc, l) => acc + l.quantity),
    );
    final avgBasket = ticketsCount > 0 ? revenueTtc / ticketsCount : 0.0;
    final maxTicket = orders.isEmpty
        ? 0.0
        : orders.map((o) => o.grossTotal).reduce(math.max);

    final breakdown = _paymentBreakdown(orders);
    final lowStock = store.lowStockIngredients;

    // Live floor occupancy & open orders value
    final totalTables = store.tables.length;
    final occupiedTables = store.tables.where((t) {
      final o = store.orderForTable(t.id);
      return (o != null && o.items.isNotEmpty) ||
          t.status == TableStatus.occupied ||
          t.status == TableStatus.billRequested;
    }).length;
    final openOrdersValue =
        store.waitingOrders.fold<double>(0.0, (s, o) => s + o.netTotal);

    // Voids / Remakes / Comps leakage
    final voidsTotalMru =
        remakes.fold<double>(0.0, (s, r) => s + r.amountMru);

    double orderTotalDiscount(PosOrder o) =>
        o.discountAmount +
        o.items.fold<double>(
            0.0, (ls, l) => ls + (l.isComp ? 0.0 : l.lineDiscountMru));
    final totalDiscountsMru = orders.fold<double>(
      0.0,
      (s, o) => s + orderTotalDiscount(o),
    );
    final discountedTicketsCount =
        orders.where((o) => orderTotalDiscount(o) > 0.01).length;

    // Hourly revenue 08h -> 23h
    final hourly = <int, double>{for (var h = 8; h <= 23; h++) h: 0.0};
    for (final o in orders) {
      final hr = (o.paidAt ?? o.createdAt).hour.clamp(8, 23);
      hourly[hr] = (hourly[hr] ?? 0.0) + o.grossTotal;
    }

    // Channel split (Sur place / Emporter / Livraison)
    final channelRevenue = {for (final m in ServiceMode.values) m: 0.0};
    final channelCount = {for (final m in ServiceMode.values) m: 0};
    for (final o in orders) {
      channelRevenue[o.serviceMode] =
          (channelRevenue[o.serviceMode] ?? 0.0) + o.grossTotal;
      channelCount[o.serviceMode] = (channelCount[o.serviceMode] ?? 0) + 1;
    }

    // Category revenue breakdown
    final catNames = {for (final c in store.categories) c.id: '${c.icon} ${c.label(store.lang)}'};
    final catRevenue = <String, double>{};
    final catQty = <String, int>{};
    for (final o in orders) {
      for (final l in o.items) {
        final label = catNames[l.item.categoryId] ?? '📦 Sans famille';
        catRevenue[label] = (catRevenue[label] ?? 0.0) + l.lineTotal;
        catQty[label] = (catQty[label] ?? 0) + l.quantity;
      }
    }
    final rankedCategories = catRevenue.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // Top dishes with qty + revenue
    final dishStats = <String, ({int qty, double rev, String icon})>{};
    for (final o in orders) {
      for (final l in o.items) {
        final name = l.item.label(store.lang);
        final prev = dishStats[name];
        dishStats[name] = (
          qty: (prev?.qty ?? 0) + l.quantity,
          rev: (prev?.rev ?? 0.0) + l.lineTotal,
          icon: l.item.icon,
        );
      }
    }
    final rankedDishes = dishStats.entries.toList()
      ..sort((a, b) => b.value.rev.compareTo(a.value.rev));

    // Staff / Waiter leaderboard
    final staffStats = <String, ({int tickets, double rev})>{};
    for (final o in orders) {
      final who = (o.serverName != null && o.serverName!.trim().isNotEmpty)
          ? o.serverName!.trim()
          : (o.cashierName ?? o.staffName);
      final prev = staffStats[who];
      staffStats[who] = (
        tickets: (prev?.tickets ?? 0) + 1,
        rev: (prev?.rev ?? 0.0) + o.grossTotal,
      );
    }
    final rankedStaff = staffStats.entries.toList()
      ..sort((a, b) => b.value.rev.compareTo(a.value.rev));

    final now = DateTime.now();
    final dateHeader =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} · '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    void exportExecutivePdf() {
      final periodLabel = _periodLabel(_period);
      final payRows = breakdown.entries
          .where((e) => e.value > 0)
          .map((e) =>
              '<tr><td>${_paymentLabels[e.key] ?? e.key.name}</td><td style="text-align:right;font-weight:700;">${e.value.toStringAsFixed(0)} MRU</td></tr>')
          .join('');
      final dishRows = rankedDishes
          .take(12)
          .map((e) =>
              '<tr><td>${e.key}</td><td style="text-align:center;">${e.value.qty}</td><td style="text-align:right;font-weight:700;">${e.value.rev.toStringAsFixed(0)} MRU</td></tr>')
          .join('');
      final staffRows = rankedStaff
          .take(10)
          .map((e) =>
              '<tr><td>${e.key}</td><td style="text-align:center;">${e.value.tickets}</td><td style="text-align:right;font-weight:700;">${e.value.rev.toStringAsFixed(0)} MRU</td></tr>')
          .join('');
      final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:8px;">
  <div style="display:flex;justify-content:space-between;align-items:center;border-bottom:3px solid #1e3a8a;padding-bottom:10px;margin-bottom:16px;">
    <div>
      <h1 style="margin:0;font-size:22px;color:#1e3a8a;">Tableau de Bord Exécutif — ${store.tenantName}</h1>
      <div style="font-size:12px;color:#475569;margin-top:4px;">Période : <b>$periodLabel</b> · Généré le $dateHeader</div>
    </div>
    <div style="text-align:right;font-size:12px;color:#475569;">Full·Tek Resto POS</div>
  </div>
  <div style="display:grid;grid-template-columns:repeat(4,1fr);gap:10px;margin-bottom:18px;">
    <div style="border:1px solid #cbd5e1;border-radius:10px;padding:12px;background:#f8fafc;">
      <div style="font-size:11px;color:#64748b;font-weight:700;">CHIFFRE D'AFFAIRES TTC</div>
      <div style="font-size:20px;font-weight:900;color:#0f172a;margin-top:4px;">${revenueTtc.toStringAsFixed(0)} MRU</div>
      <div style="font-size:11px;color:#64748b;">HT : ${revenueHt.toStringAsFixed(0)} · TVA : ${totalTva.toStringAsFixed(0)}</div>
    </div>
    <div style="border:1px solid #cbd5e1;border-radius:10px;padding:12px;background:#f8fafc;">
      <div style="font-size:11px;color:#64748b;font-weight:700;">TICKETS & ARTICLES</div>
      <div style="font-size:20px;font-weight:900;color:#0f172a;margin-top:4px;">$ticketsCount tickets</div>
      <div style="font-size:11px;color:#64748b;">$itemsSoldCount article(s) vendu(s)</div>
    </div>
    <div style="border:1px solid #cbd5e1;border-radius:10px;padding:12px;background:#f8fafc;">
      <div style="font-size:11px;color:#64748b;font-weight:700;">PANIER MOYEN</div>
      <div style="font-size:20px;font-weight:900;color:#059669;margin-top:4px;">${avgBasket.toStringAsFixed(0)} MRU</div>
      <div style="font-size:11px;color:#64748b;">Ticket max : ${maxTicket.toStringAsFixed(0)} MRU</div>
    </div>
    <div style="border:1px solid #fecaca;border-radius:10px;padding:12px;background:#fef2f2;">
      <div style="font-size:11px;color:#b91c1c;font-weight:700;">ANNULATIONS / OFFERTS</div>
      <div style="font-size:20px;font-weight:900;color:#b91c1c;margin-top:4px;">${voidsTotalMru.toStringAsFixed(0)} MRU</div>
      <div style="font-size:11px;color:#991b1b;">${remakes.length} opération(s) tracée(s)</div>
    </div>
  </div>
  <div style="display:grid;grid-template-columns:1fr 1fr;gap:16px;margin-bottom:16px;">
    <div>
      <h3 style="margin:0 0 8px;font-size:14px;color:#1e3a8a;">Répartition des Paiements</h3>
      <table style="width:100%;border-collapse:collapse;font-size:12px;">
        <thead><tr style="background:#e2e8f0;"><th style="text-align:left;padding:6px;">Mode</th><th style="text-align:right;padding:6px;">Montant</th></tr></thead>
        <tbody>${payRows.isEmpty ? '<tr><td colspan="2" style="padding:6px;color:#64748b;">Aucun encaissement</td></tr>' : payRows}</tbody>
      </table>
    </div>
    <div>
      <h3 style="margin:0 0 8px;font-size:14px;color:#1e3a8a;">Performance Équipe</h3>
      <table style="width:100%;border-collapse:collapse;font-size:12px;">
        <thead><tr style="background:#e2e8f0;"><th style="text-align:left;padding:6px;">Employé</th><th style="text-align:center;padding:6px;">Tickets</th><th style="text-align:right;padding:6px;">CA</th></tr></thead>
        <tbody>${staffRows.isEmpty ? '<tr><td colspan="3" style="padding:6px;color:#64748b;">Aucune vente</td></tr>' : staffRows}</tbody>
      </table>
    </div>
  </div>
  <h3 style="margin:0 0 8px;font-size:14px;color:#1e3a8a;">Top Articles Vendus</h3>
  <table style="width:100%;border-collapse:collapse;font-size:12px;">
    <thead><tr style="background:#e2e8f0;"><th style="text-align:left;padding:6px;">Article</th><th style="text-align:center;padding:6px;">Qté</th><th style="text-align:right;padding:6px;">CA</th></tr></thead>
    <tbody>${dishRows.isEmpty ? '<tr><td colspan="3" style="padding:6px;color:#64748b;">Aucun article</td></tr>' : dishRows}</tbody>
  </table>
</div>
''';
      printReportA4Html('Tableau de Bord — ${store.tenantName}', html);
    }

    void shareExecutiveWhatsapp() {
      final periodLabel = _periodLabel(_period);
      final buf = StringBuffer()
        ..writeln('📊 *Tableau de Bord — ${store.tenantName}*')
        ..writeln('🗓️ Période : *$periodLabel* ($dateHeader)')
        ..writeln('')
        ..writeln('💰 *CA TTC :* ${revenueTtc.toStringAsFixed(0)} MRU')
        ..writeln('🧾 *Tickets :* $ticketsCount ($itemsSoldCount articles)')
        ..writeln('🛒 *Panier moyen :* ${avgBasket.toStringAsFixed(0)} MRU')
        ..writeln('🛡️ *Annulations / Offerts :* ${voidsTotalMru.toStringAsFixed(0)} MRU (${remakes.length})')
        ..writeln('');
      final nonZeroPay = breakdown.entries.where((e) => e.value > 0).toList();
      if (nonZeroPay.isNotEmpty) {
        buf.writeln('💳 *Paiements :*');
        for (final e in nonZeroPay) {
          buf.writeln('  • ${_paymentLabels[e.key] ?? e.key.name} : ${e.value.toStringAsFixed(0)} MRU');
        }
        buf.writeln('');
      }
      if (rankedDishes.isNotEmpty) {
        buf.writeln('🏆 *Top 5 Articles :*');
        for (final d in rankedDishes.take(5)) {
          buf.writeln('  • ${d.key} (${d.value.qty}x) : ${d.value.rev.toStringAsFixed(0)} MRU');
        }
      }
      if (lowStock.isNotEmpty) {
        buf.writeln('');
        buf.writeln('⚠️ *Alertes Stock Bas :* ${lowStock.length} article(s)');
      }
      openExternalUrl('https://wa.me/?text=${Uri.encodeComponent(buf.toString())}');
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Executive Header + Period Filter + Training Switch
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  p.primary.withValues(alpha: 0.14),
                  p.surface,
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: p.primary.withValues(alpha: 0.3)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 14,
              runSpacing: 12,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.primary.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(Icons.insights_rounded,
                          color: p.primary, size: 26),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Tableau de Bord Exécutif',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: p.success.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: p.success,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'LIVE',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: p.success,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${store.tenantName} · Mis à jour le $dateHeader',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      ],
                    ),
                  ],
                ),
                // Period Selector Segmented Control
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: Wrap(
                    spacing: 2,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: _DashboardPeriod.values.map((per) {
                      final active = _period == per;
                      return InkWell(
                        key: Key('dash_period_${per.name}'),
                        borderRadius: BorderRadius.circular(9),
                        onTap: () async {
                          if (per == _DashboardPeriod.custom) {
                            final picked = await showDateRangePicker(
                              context: context,
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2030),
                              initialDateRange: DateTimeRange(
                                start: _customFrom,
                                end: _customTo.isBefore(_customFrom)
                                    ? _customFrom
                                    : _customTo,
                              ),
                            );
                            if (picked != null) {
                              setState(() {
                                _customFrom = picked.start;
                                _customTo = picked.end;
                                _period = _DashboardPeriod.custom;
                              });
                            }
                            return;
                          }
                          setState(() => _period = per);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: active ? p.primary : Colors.transparent,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            _periodLabel(per),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: active ? p.onPrimary : p.textMuted,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                // Export PDF A4 + Partage WhatsApp
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('dashboard_export_pdf_btn'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: Text(
                        store.lang == 'ar' ? 'تصدير PDF' : 'Export PDF',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                      onPressed: exportExecutivePdf,
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      key: const Key('dashboard_share_whatsapp_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.share_rounded, size: 16),
                      label: Text(
                        store.lang == 'ar' ? 'واتساب' : 'WhatsApp',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                      onPressed: shareExecutiveWhatsapp,
                    ),
                  ],
                ),
                // Training Mode toggle
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: store.trainingMode
                        ? p.warning.withValues(alpha: 0.16)
                        : p.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: store.trainingMode ? p.warning : p.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.school_rounded,
                          size: 17,
                          color: store.trainingMode ? p.warning : p.textMuted),
                      const SizedBox(width: 6),
                      Text(
                        i18n.t('training_mode'),
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: p.textPrimary),
                      ),
                      const SizedBox(width: 6),
                      Switch(
                        key: const Key('dashboard_training_switch'),
                        value: store.trainingMode,
                        onChanged: (_) => store.toggleTrainingMode(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2. 6 Modern Executive KPI Cards
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth >= 1120
                  ? 3
                  : (c.maxWidth >= 660 ? 2 : 1);
              final ratio = cols == 3 ? 2.55 : (cols == 2 ? 2.4 : 3.0);
              final fcColor = store.foodCostPercent <= 35
                  ? p.success
                  : (store.foodCostPercent <= 45 ? p.warning : p.danger);

              return GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: cols,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: ratio,
                children: [
                  _modernKpiCard(
                    key: const Key('kpi_revenue_card'),
                    title: store.tvaEnabled
                        ? 'Chiffre d\'Affaires TTC (${_periodLabel(_period)})'
                        : 'Chiffre d\'Affaires (${_periodLabel(_period)})',
                    value: _fmtMru(revenueTtc),
                    subtitle: store.tvaEnabled
                        ? 'HT : ${_fmtMru(revenueHt)}  ·  TVA ${store.tvaRatePercent.toStringAsFixed(0)}% : ${_fmtMru(totalTva)}'
                        : '$ticketsCount ticket(s) encaissé(s)',
                    badge: '$ticketsCount ticket(s)',
                    icon: Icons.payments_rounded,
                    color: p.primary,
                    p: p,
                  ),
                  _modernKpiCard(
                    key: const Key('kpi_tickets_card'),
                    title: 'Volume Tickets & Articles',
                    value: '$ticketsCount tickets',
                    subtitle: '$itemsSoldCount article(s) vendus sur la période',
                    badge: ticketsCount > 0
                        ? '${(itemsSoldCount / ticketsCount).toStringAsFixed(1)} art/ticket'
                        : '0 art/ticket',
                    icon: Icons.receipt_long_rounded,
                    color: p.accent,
                    p: p,
                  ),
                  _modernKpiCard(
                    title: 'Panier Moyen',
                    value: _fmtMru(avgBasket),
                    subtitle: 'Ticket max : ${_fmtMru(maxTicket)}',
                    badge: 'Moyenne TTC',
                    icon: Icons.shopping_bag_rounded,
                    color: p.success,
                    p: p,
                  ),
                  _modernKpiCard(
                    title: 'Total Remises (${_periodLabel(_period)})',
                    value: _fmtMru(totalDiscountsMru),
                    subtitle:
                        '$discountedTicketsCount ticket(s) avec remise · ${revenueTtc > 0 ? (totalDiscountsMru * 100 / (revenueTtc + totalDiscountsMru)).toStringAsFixed(1) : '0.0'}% du brut',
                    badge: discountedTicketsCount > 0
                        ? '$discountedTicketsCount remise(s)'
                        : '0 remise',
                    icon: Icons.local_offer_rounded,
                    color: p.warning,
                    p: p,
                  ),
                  if (store.tenantModule.toLowerCase() == 'market') ...[
                    _modernKpiCard(
                      title: 'Marge Brute & Coût PMP',
                      value: '${store.grossMarginPercent.toStringAsFixed(1)} %',
                      subtitle:
                          'Coût d\'achat PMP : ${_fmtMru(store.todayFoodCostMru)}',
                      badge: store.grossMarginPercent >= 15
                          ? 'Rentable'
                          : 'À surveiller',
                      icon: Icons.pie_chart_rounded,
                      color: fcColor,
                      p: p,
                    ),
                    _modernKpiCard(
                      title: 'Catalogue & Alertes Stock',
                      value: '${store.market.articles.length} articles',
                      subtitle:
                          'Ruptures / bas : ${store.market.articles.where((a) => a.trackStock && a.currentStockBaseUnit <= a.minStockAlert).length} · Lots suivis : ${store.market.lots.length}',
                      badge: store.market.articles.any((a) =>
                              a.trackStock &&
                              a.currentStockBaseUnit <= a.minStockAlert)
                          ? 'Réassort'
                          : 'Stock OK',
                      icon: Icons.inventory_2_rounded,
                      color: p.warning,
                      p: p,
                    ),
                  ] else ...[
                    _modernKpiCard(
                      title: 'Marge Brute & Food Cost',
                      value: '${store.grossMarginPercent.toStringAsFixed(1)} %',
                      subtitle:
                          'Food Cost : ${store.foodCostPercent.toStringAsFixed(1)}% (${_fmtMru(store.todayFoodCostMru)})',
                      badge: store.foodCostPercent <= 35
                          ? 'Optimal'
                          : (store.foodCostPercent <= 45
                              ? 'À surveiller'
                              : 'Élevé'),
                      icon: Icons.pie_chart_rounded,
                      color: fcColor,
                      p: p,
                    ),
                    _modernKpiCard(
                      title: 'Occupation Salle (En cours)',
                      value: '$occupiedTables / $totalTables tables',
                      subtitle:
                          'Encours non encaissé : ${_fmtMru(openOrdersValue)}',
                      badge: totalTables > 0
                          ? '${((occupiedTables / totalTables) * 100).round()} %'
                          : '0 %',
                      icon: Icons.table_restaurant_rounded,
                      color: p.warning,
                      p: p,
                    ),
                  ],
                  _modernKpiCard(
                    title: 'Annulations, Retours & Offerts',
                    value: _fmtMru(voidsTotalMru),
                    subtitle: '${remakes.length} opération(s) tracée(s) · Contrôle anti-fraude',
                    badge: remakes.isEmpty ? 'RAS' : '⚠ ${remakes.length}',
                    icon: Icons.shield_outlined,
                    color: remakes.isEmpty ? p.success : p.danger,
                    p: p,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // 2b. Rapport Rentabilité Rapide (Ventes - Achats - Dépenses - Salaires & Taux Coûts %)
          _buildQuickProfitabilityRatioCard(store, revenueTtc, p),
          const SizedBox(height: 16),

          // 3. Visual Charts Row: Hourly Sales Curve + Payment Methods Donut
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 900;
              final hourlyCard = _buildHourlyChartCard(hourly, p);
              final donutCard = _buildPaymentDonutCard(breakdown, i18n, p);
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 58, child: hourlyCard),
                    const SizedBox(width: 14),
                    Expanded(flex: 42, child: donutCard),
                  ],
                );
              }
              return Column(
                children: [
                  hourlyCard,
                  const SizedBox(height: 14),
                  donutCard,
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // 4. Service Channels Split + Revenue by Category
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 900;
              final channelCard = _buildServiceChannelCard(
                  channelRevenue, channelCount, revenueTtc, p);
              final catCard =
                  _buildCategoryRevenueCard(rankedCategories, catQty, revenueTtc, p);
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 48, child: channelCard),
                    const SizedBox(width: 14),
                    Expanded(flex: 52, child: catCard),
                  ],
                );
              }
              return Column(
                children: [
                  channelCard,
                  const SizedBox(height: 14),
                  catCard,
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // 5. Top Selling Dishes Leaderboard + Team Performance (Servers & Cashiers)
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 900;
              final dishesCard = _buildTopDishesCard(rankedDishes, p);
              final teamCard =
                  _buildTeamPerformanceCard(rankedStaff, revenueTtc, p);
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: dishesCard),
                    const SizedBox(width: 14),
                    Expanded(child: teamCard),
                  ],
                );
              }
              return Column(
                children: [
                  dishesCard,
                  const SizedBox(height: 14),
                  teamCard,
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // 6. BOM Stock Health + Financial Pulse (Karni, Last Z, Cloud Sync)
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 900;
              final stockCard = _buildBomStockCard(lowStock, i18n, p);
              final healthCard = _buildFinancialHealthCard(store, p);
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 58, child: stockCard),
                    const SizedBox(width: 14),
                    Expanded(flex: 42, child: healthCard),
                  ],
                );
              }
              return Column(
                children: [
                  stockCard,
                  const SizedBox(height: 14),
                  healthCard,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _modernKpiCard({
    Key? key,
    required String title,
    required String value,
    required String subtitle,
    required String badge,
    required IconData icon,
    required Color color,
    required PosPalette p,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.textMuted,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required PosPalette p,
    required IconData icon,
    required String title,
    String? trailingBadge,
    Color? badgeColor,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: p.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (trailingBadge != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (badgeColor ?? p.primary).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    trailingBadge,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: badgeColor ?? p.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _buildHourlyChartCard(Map<int, double> hourly, PosPalette p) {
    final entries = hourly.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final peak = entries.reduce((a, b) => a.value >= b.value ? a : b);
    final hasData = peak.value > 0;

    return _sectionCard(
      p: p,
      icon: Icons.show_chart_rounded,
      title: 'Évolution du CA par Heure (08h → 23h)',
      trailingBadge: hasData
          ? '🔥 Pic ${peak.key}h : ${_fmtMru(peak.value)}'
          : 'En attente de ventes',
      badgeColor: hasData ? p.warning : p.textMuted,
      child: Column(
        children: [
          SizedBox(
            height: 210,
            child: CustomPaint(
              size: const Size(double.infinity, 210),
              painter: _HourlyRevenueChartPainter(
                entries: entries,
                primaryColor: p.primary,
                accentColor: p.accent,
                gridColor: p.border,
                textColor: p.textMuted,
                peakHour: hasData ? peak.key : -1,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final h in const [8, 10, 12, 14, 16, 18, 20, 22])
                Text(
                  '${h}h',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: h == peak.key && hasData
                        ? FontWeight.w900
                        : FontWeight.w600,
                    color: h == peak.key && hasData ? p.primary : p.textMuted,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentDonutCard(
      Map<PaymentMethod, double> breakdown, dynamic i18n, PosPalette p) {
    final total = breakdown.values.fold<double>(0.0, (a, b) => a + b);
    final activeSegments = PaymentMethod.values
        .map((m) => (
              method: m,
              amount: breakdown[m] ?? 0.0,
              color: _paymentColors[m] ?? p.primary,
            ))
        .toList();

    return _sectionCard(
      p: p,
      icon: Icons.donut_large_rounded,
      title: 'Répartition des Paiements (7 modes)',
      trailingBadge: _fmtMru(total),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 146,
            height: 146,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: const Size(146, 146),
                  painter: _PaymentDonutPainter(
                    segments: activeSegments,
                    emptyColor: p.surfaceAlt,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'TOTAL',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: p.textMuted,
                      ),
                    ),
                    Text(
                      total > 0 ? '${total.round()}' : '0',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      'MRU',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: p.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              children: activeSegments.map((s) {
                final pct = total > 0 ? (s.amount / total) * 100 : 0.0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: s.color,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          _paymentLabels[s.method] ?? s.method.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${pct.toStringAsFixed(0)}%',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 72,
                        child: Text(
                          _fmtMru(s.amount),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: s.amount > 0 ? p.textPrimary : p.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServiceChannelCard(
    Map<ServiceMode, double> rev,
    Map<ServiceMode, int> count,
    double totalRev,
    PosPalette p,
  ) {
    final colors = {
      ServiceMode.dineIn: const Color(0xFF10B981),
      ServiceMode.takeaway: const Color(0xFFF59E0B),
      ServiceMode.delivery: const Color(0xFF3B82F6),
    };

    return _sectionCard(
      p: p,
      icon: Icons.storefront_rounded,
      title: 'Canaux de Service (Sur place · Emporter · Livraison)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Horizontal Stacked Distribution Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 14,
              child: totalRev <= 0
                  ? Container(color: p.surfaceAlt)
                  : Row(
                      children: ServiceMode.values.map((m) {
                        final v = rev[m] ?? 0.0;
                        if (v <= 0) return const SizedBox.shrink();
                        return Expanded(
                          flex: math.max(1, v.round()),
                          child: Container(color: colors[m]),
                        );
                      }).toList(),
                    ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: ServiceMode.values.map((m) {
              final r = rev[m] ?? 0.0;
              final c = count[m] ?? 0;
              final pct = totalRev > 0 ? (r / totalRev) * 100 : 0.0;
              final col = colors[m]!;
              return Expanded(
                child: Container(
                  margin: EdgeInsets.only(
                      right: m == ServiceMode.delivery ? 0 : 8),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: col.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${m.emoji} ${m.label(widget.store.lang)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: col,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _fmtMru(r),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w900,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$c cmd · ${pct.toStringAsFixed(0)}%',
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryRevenueCard(
    List<MapEntry<String, double>> ranked,
    Map<String, int> qtyMap,
    double totalRev,
    PosPalette p,
  ) {
    final maxVal = ranked.isNotEmpty ? ranked.first.value : 1.0;
    return _sectionCard(
      p: p,
      icon: Icons.category_rounded,
      title: 'Chiffre d\'Affaires par Famille',
      trailingBadge: '${ranked.length} famille(s)',
      child: ranked.isEmpty
          ? _emptyHint('Aucune vente enregistrée sur cette période.', p)
          : Column(
              children: ranked.take(6).map((e) {
                final ratio = maxVal > 0 ? (e.value / maxVal).clamp(0.0, 1.0) : 0.0;
                final share = totalRev > 0 ? (e.value / totalRev) * 100 : 0.0;
                final qty = qtyMap[e.key] ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${e.key} ($qty art.)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            '${share.toStringAsFixed(0)}% · ${_fmtMru(e.value)}',
                            style: TextStyle(
                              fontSize: 12,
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
                          value: ratio,
                          minHeight: 8,
                          backgroundColor: p.surfaceAlt,
                          color: p.primary,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildTopDishesCard(
    List<MapEntry<String, ({int qty, double rev, String icon})>> ranked,
    PosPalette p,
  ) {
    final maxRev = ranked.isNotEmpty ? ranked.first.value.rev : 1.0;
    const medals = ['🥇', '🥈', '🥉'];

    return _sectionCard(
      p: p,
      icon: Icons.emoji_events_rounded,
      title: 'Top Plats les Plus Rentables',
      trailingBadge: 'Top ${math.min(6, ranked.length)}',
      badgeColor: p.vipGold,
      child: ranked.isEmpty
          ? _emptyHint('Aucun plat vendu sur cette période.', p)
          : Column(
              children: ranked.take(6).toList().asMap().entries.map((entry) {
                final i = entry.key;
                final item = entry.value;
                final ratio =
                    maxRev > 0 ? (item.value.rev / maxRev).clamp(0.0, 1.0) : 0.0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: Text(
                          i < 3 ? medals[i] : '#${i + 1}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: i < 3 ? 16 : 12,
                            fontWeight: FontWeight.w900,
                            color: p.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${item.value.icon} ${item.key}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${item.value.qty}x · ${_fmtMru(item.value.rev)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: p.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 6,
                                backgroundColor: p.surfaceAlt,
                                color: i == 0 ? p.vipGold : p.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildTeamPerformanceCard(
    List<MapEntry<String, ({int tickets, double rev})>> rankedStaff,
    double totalRev,
    PosPalette p,
  ) {
    return _sectionCard(
      p: p,
      icon: Icons.groups_rounded,
      title: 'Performance Équipe (Serveurs & Caissiers)',
      trailingBadge: '${rankedStaff.length} actif(s)',
      child: rankedStaff.isEmpty
          ? _emptyHint('Aucune vente par opérateur sur cette période.', p)
          : Column(
              children: rankedStaff.take(6).map((e) {
                final avg =
                    e.value.tickets > 0 ? e.value.rev / e.value.tickets : 0.0;
                final share = totalRev > 0 ? (e.value.rev / totalRev) * 100 : 0.0;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: p.primary.withValues(alpha: 0.16),
                        child: Text(
                          e.key.isNotEmpty ? e.key[0].toUpperCase() : '?',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: p.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              '${e.value.tickets} ticket(s) · Panier moy. ${_fmtMru(avg)}',
                              style: TextStyle(fontSize: 11, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _fmtMru(e.value.rev),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: p.primary,
                            ),
                          ),
                          Text(
                            '${share.toStringAsFixed(0)} % du CA',
                            style: TextStyle(fontSize: 10.5, color: p.textMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildBomStockCard(
      List<Ingredient> lowStock, dynamic i18n, PosPalette p) {
    final stockValuation = widget.store.ingredients
        .fold<double>(0.0, (s, i) => s + (i.currentStock * i.pmpCostMru));
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.inventory_2_rounded, color: p.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${i18n.t('stock_title')} · Valeur ${_fmtMru(stockValuation)}',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      color: p.textPrimary),
                ),
              ),
              if (lowStock.isNotEmpty)
                Container(
                  key: const Key('low_stock_alert_badge'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: p.danger.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '⚠ ${lowStock.length} ${i18n.t('stock_low_alert')}',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: p.danger),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (widget.store.ingredients.isEmpty)
            _emptyHint('Aucun ingrédient configuré.', p)
          else
            ...widget.store.ingredients.take(8).map((ing) {
              final low = ing.isLowStock;
              final maxScale = math.max(ing.minStock * 2.5, ing.currentStock);
              final ratio =
                  maxScale > 0 ? (ing.currentStock / maxScale).clamp(0.0, 1.0) : 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          low
                              ? Icons.warning_amber_rounded
                              : Icons.check_circle_outline_rounded,
                          color: low ? p.danger : p.success,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            ing.label(widget.store.lang),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${ing.currentStock.toStringAsFixed(1)} / min ${ing.minStock} ${ing.unit}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: low ? p.danger : p.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 6,
                        backgroundColor: p.surfaceAlt,
                        color: low ? p.danger : p.success,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildFinancialHealthCard(PosStore store, PosPalette p) {
    final totalKarniDue =
        store.karniCustomers.fold<double>(0.0, (s, c) => s + c.balanceDueMru);
    final lastZ = store.closingsZ.isNotEmpty ? store.closingsZ.first : null;

    return _sectionCard(
      p: p,
      icon: Icons.account_balance_wallet_rounded,
      title: 'Santé Trésorerie & Synchronisation',
      child: Column(
        children: [
          _healthRow(
            icon: Icons.menu_book_rounded,
            color: totalKarniDue > 0 ? p.warning : p.success,
            title: 'Créances Karni (Crédit Clients)',
            subtitle: '${store.karniCustomers.length} client(s) suivi(s)',
            value: _fmtMru(totalKarniDue),
            p: p,
          ),
          const SizedBox(height: 10),
          _healthRow(
            icon: Icons.receipt_rounded,
            color: lastZ == null
                ? p.textMuted
                : (lastZ.cashVarianceMru == 0
                    ? p.success
                    : (lastZ.cashVarianceMru > 0 ? p.primary : p.danger)),
            title: lastZ != null
                ? 'Dernière Clôture ${lastZ.id} (${lastZ.cashierName})'
                : 'Aucune Clôture Z enregistrée',
            subtitle: lastZ != null
                ? '${lastZ.ordersCount} ticket(s) · CA ${_fmtMru(lastZ.totalExpectedMru)}'
                : 'Effectuez une Clôture Z en fin de journée',
            value: lastZ != null
                ? 'Écart ${lastZ.cashVarianceMru >= 0 ? '+' : ''}${lastZ.cashVarianceMru.round()} MRU'
                : '—',
            p: p,
          ),
          const SizedBox(height: 10),
          _healthRow(
            icon: Icons.cloud_done_rounded,
            color: store.pendingSyncCount == 0 ? p.success : p.warning,
            title: 'Synchronisation Cloud API',
            subtitle: store.cloudConnected
                ? 'Connecté à api.full-tek.com'
                : 'Mode hors-ligne actif',
            value: store.pendingSyncCount == 0
                ? 'À jour ✓'
                : '${store.pendingSyncCount} en attente',
            p: p,
          ),
        ],
      ),
    );
  }

  Widget _healthRow({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required String value,
    required PosPalette p,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyHint(String text, PosPalette p) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: Text(
          text,
          style: TextStyle(fontSize: 12.5, color: p.textMuted),
        ),
      ),
    );
  }

  /// Rapport Rentabilité Rapide (Jour / Semaine / Mois / Année) :
  /// Ventes (Caisse POS + Factures B2B Back-Office) − Achats − Dépenses − Salaires (Mensuels + Journaliers) = Bénéfice Théorique & Taux Coûts %.
  Widget _buildQuickProfitabilityRatioCard(
      PosStore store, double posSalesMru, PosPalette p) {
    final isAr = store.lang == 'ar';
    final periodLbl = _periodLabel(_period);

    bool matchDateStr(String ymd) {
      final dt = DateTime.tryParse(ymd.length >= 10 ? ymd.substring(0, 10) : ymd);
      if (dt == null) return _period == _DashboardPeriod.all;
      return _matchesPeriod(DateTime(dt.year, dt.month, dt.day, 12));
    }

    final b2bSalesMru = store.restoInvoices
        .where((inv) =>
            inv.docType.toUpperCase() == 'FACTURE' &&
            inv.status.toUpperCase() != 'CONVERTED' &&
            matchDateStr(inv.docDate))
        .fold<double>(0, (s, inv) => s + inv.totalTtcMru);
    final salesMru = posSalesMru + b2bSalesMru;

    final purchasesMru = store.restoPurchases
        .where((pur) => matchDateStr(pur.docDate))
        .fold<double>(0, (s, pur) => s + pur.totalTtcMru);
    final expensesMru = store.restoExpenses
        .where((ex) => matchDateStr(ex.expenseDate))
        .fold<double>(0, (s, ex) => s + ex.amountMru);
    final salariesMru = store.payrollTransactions
        .where((pt) =>
            pt.type == 'SALARY_PAYOUT' && _matchesPeriod(pt.createdAt))
        .fold<double>(0, (s, pt) => s + pt.amountMru);

    final totalCostsMru = purchasesMru + expensesMru + salariesMru;
    final netBenefitMru = salesMru - totalCostsMru;

    double pctOf(double v) => salesMru > 0 ? (v / salesMru * 100.0) : 0.0;
    final posPct = pctOf(posSalesMru);
    final b2bPct = pctOf(b2bSalesMru);
    final purchasesPct = pctOf(purchasesMru);
    final expensesPct = pctOf(expensesMru);
    final salariesPct = pctOf(salariesMru);
    final totalCostRatioPct = pctOf(totalCostsMru);
    final netMarginPct = pctOf(netBenefitMru);

    final ratioColor = totalCostRatioPct <= 65
        ? p.success
        : (totalCostRatioPct <= 80 ? p.warning : p.danger);

    void exportRatioCsv() {
      final sb = StringBuffer()
        ..writeln('\uFEFFPoste;Montant (MRU);% des Ventes')
        ..writeln('"Ventes Caisse POS";${posSalesMru.toStringAsFixed(0)};${posPct.toStringAsFixed(1)}%')
        ..writeln('"Ventes Factures B2B (Back-Office)";${b2bSalesMru.toStringAsFixed(0)};${b2bPct.toStringAsFixed(1)}%')
        ..writeln('"TOTAL VENTES (POS + B2B)";${salesMru.toStringAsFixed(0)};100.0%')
        ..writeln('"(-) Achats Fournisseurs";-${purchasesMru.toStringAsFixed(0)};${purchasesPct.toStringAsFixed(1)}%')
        ..writeln('"(-) Depenses / Charges";-${expensesMru.toStringAsFixed(0)};${expensesPct.toStringAsFixed(1)}%')
        ..writeln('"(-) Salaires (Mensuels + Journaliers)";-${salariesMru.toStringAsFixed(0)};${salariesPct.toStringAsFixed(1)}%')
        ..writeln('"TOTAL COUTS";${totalCostsMru.toStringAsFixed(0)};${totalCostRatioPct.toStringAsFixed(1)}%')
        ..writeln('"BENEFICE THEORIQUE NET";${netBenefitMru.toStringAsFixed(0)};${netMarginPct.toStringAsFixed(1)}%');
      downloadTextFile('rapport_rentabilite_${periodLbl.replaceAll(' ', '_')}.csv', sb.toString());
    }

    void exportRatioPdf() {
      final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:12px;">
  <h2 style="margin:0 0 4px;color:#1e3a8a;">Rapport Rentabilité & Taux Coûts ($periodLbl) — ${store.tenantName}</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:12px;">Ventes (Caisse POS + Factures B2B) − Achats − Dépenses − Salaires (Mensuels & Journaliers)</div>
  <table border="1" cellspacing="0" cellpadding="7" style="width:100%;border-collapse:collapse;font-size:12.5px;">
    <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
      <tr><th style="text-align:left;">Poste</th><th style="text-align:right;">Montant (MRU)</th><th style="text-align:right;">% des Ventes</th></tr>
    </thead>
    <tbody>
      <tr><td>🛒 Ventes Caisse (POS)</td><td style="text-align:right;">${_fmtMru(posSalesMru)}</td><td style="text-align:right;">${posPct.toStringAsFixed(1)} %</td></tr>
      <tr><td>🧾 Ventes Factures B2B (Back-Office)</td><td style="text-align:right;">${_fmtMru(b2bSalesMru)}</td><td style="text-align:right;">${b2bPct.toStringAsFixed(1)} %</td></tr>
      <tr style="background:#eff6ff;font-weight:800;"><td>💰 TOTAL VENTES (POS + B2B · $periodLbl)</td><td style="text-align:right;">${_fmtMru(salesMru)}</td><td style="text-align:right;">100.0 %</td></tr>
      <tr><td>(-) 📦 Achats Marchandises</td><td style="text-align:right;">- ${_fmtMru(purchasesMru)}</td><td style="text-align:right;">${purchasesPct.toStringAsFixed(1)} %</td></tr>
      <tr><td>(-) 💸 Dépenses / Charges</td><td style="text-align:right;">- ${_fmtMru(expensesMru)}</td><td style="text-align:right;">${expensesPct.toStringAsFixed(1)} %</td></tr>
      <tr><td>(-) 👥 Salaires (Mensuels + Journaliers)</td><td style="text-align:right;">- ${_fmtMru(salariesMru)}</td><td style="text-align:right;">${salariesPct.toStringAsFixed(1)} %</td></tr>
      <tr style="background:#f8fafc;font-weight:800;"><td>📊 TOTAL COÛTS (Taux d'exploitation)</td><td style="text-align:right;">${_fmtMru(totalCostsMru)}</td><td style="text-align:right;">${totalCostRatioPct.toStringAsFixed(1)} %</td></tr>
      <tr style="background:#e2e8f0;font-weight:900;"><td>✅ BÉNÉFICE THÉORIQUE NET</td><td style="text-align:right;">${_fmtMru(netBenefitMru)}</td><td style="text-align:right;">${netMarginPct.toStringAsFixed(1)} %</td></tr>
    </tbody>
  </table>
</div>''';
      printReportA4Html('Rentabilité $periodLbl — ${store.tenantName}', html);
    }

    void shareRatioWhatsApp() {
      final msg = '''📊 *Rapport Rentabilité ($periodLbl) — ${store.tenantName}*
🛒 Ventes Caisse POS : ${_fmtMru(posSalesMru)} (${posPct.toStringAsFixed(1)} %)
🧾 Ventes Factures B2B : ${_fmtMru(b2bSalesMru)} (${b2bPct.toStringAsFixed(1)} %)
💰 *TOTAL VENTES* : *${_fmtMru(salesMru)}* (100 %)
📦 Achats : -${_fmtMru(purchasesMru)} (${purchasesPct.toStringAsFixed(1)} %)
💸 Dépenses : -${_fmtMru(expensesMru)} (${expensesPct.toStringAsFixed(1)} %)
👥 Salaires : -${_fmtMru(salariesMru)} (${salariesPct.toStringAsFixed(1)} %)
⚡ *Taux Coûts / Ventes* : *${totalCostRatioPct.toStringAsFixed(1)} %*
✅ *Bénéfice Théorique* : *${_fmtMru(netBenefitMru)}* (${netMarginPct.toStringAsFixed(1)} %)''';
      openExternalUrl('https://wa.me/?text=${Uri.encodeComponent(msg)}');
    }

    Widget ratioPill(String label, String amount, String pct, Color c) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: c.withValues(alpha: 0.35)),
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
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(amount,
                    style: TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w900, color: c)),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(pct,
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          color: c)),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ratioColor.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr
                        ? '📊 تقرير الربحية السريع ($periodLbl) : المبيعات − المشتريات − المصاريف والرواتب'
                        : '📊 Rapport Rentabilité Rapide ($periodLbl) : Ventes − Achats − Dépenses & Salaires',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: p.textPrimary),
                  ),
                  Text(
                    isAr
                        ? 'نسبة التكاليف الإجمالية من المبيعات : ${totalCostRatioPct.toStringAsFixed(1)} % · الربح النظري : ${_fmtMru(netBenefitMru)}'
                        : 'Taux Global Coûts / Ventes : ${totalCostRatioPct.toStringAsFixed(1)} % · Bénéfice Théorique : ${_fmtMru(netBenefitMru)} (${netMarginPct.toStringAsFixed(1)} %)',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: ratioColor),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: exportRatioCsv,
                    icon: const Icon(Icons.table_chart_rounded, size: 15),
                    label: const Text('Excel/CSV',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ),
                  OutlinedButton.icon(
                    onPressed: exportRatioPdf,
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                    label: const Text('PDF',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => showWhatsAppShareChooser(
                      context: context,
                      title: 'Rapport Rentabilité ($periodLbl)',
                      onOpenWhatsApp: shareRatioWhatsApp,
                      onExportPdf: exportRatioPdf,
                      onExportCsv: exportRatioCsv,
                    ),
                    icon: const Icon(Icons.share_rounded, size: 15),
                    label: const Text('WhatsApp',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Visual cost-to-sales ratio bar
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 9,
              value: (totalCostRatioPct / 100.0).clamp(0.0, 1.0),
              backgroundColor: p.surfaceAlt,
              valueColor: AlwaysStoppedAnimation<Color>(ratioColor),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ratioPill('💰 Total Ventes (POS+B2B)', _fmtMru(salesMru), '100%', p.primary),
              if (b2bSalesMru > 0) ...[
                ratioPill('🛒 Ventes POS', _fmtMru(posSalesMru),
                    '${posPct.toStringAsFixed(1)}%', Colors.blue),
                ratioPill('🧾 Ventes B2B', _fmtMru(b2bSalesMru),
                    '${b2bPct.toStringAsFixed(1)}%', Colors.indigo),
              ],
              ratioPill('📦 Achats', '-${_fmtMru(purchasesMru)}',
                  '${purchasesPct.toStringAsFixed(1)}%', p.warning),
              ratioPill('💸 Dépenses', '-${_fmtMru(expensesMru)}',
                  '${expensesPct.toStringAsFixed(1)}%', Colors.deepOrange),
              ratioPill('👥 Salaires (Mois+Jour)', '-${_fmtMru(salariesMru)}',
                  '${salariesPct.toStringAsFixed(1)}%', Colors.purple),
              ratioPill(
                  '⚡ Taux Coûts',
                  _fmtMru(totalCostsMru),
                  '${totalCostRatioPct.toStringAsFixed(1)}%',
                  ratioColor),
              ratioPill(
                  '✅ Bénéfice Net',
                  _fmtMru(netBenefitMru),
                  '${netMarginPct.toStringAsFixed(1)}%',
                  netBenefitMru >= 0 ? p.success : p.danger),
            ],
          ),
        ],
      ),
    );
  }
}

/// Custom-painted modern Gradient Bar + Smooth Area Chart for Hourly Sales.
class _HourlyRevenueChartPainter extends CustomPainter {
  final List<MapEntry<int, double>> entries;
  final Color primaryColor;
  final Color accentColor;
  final Color gridColor;
  final Color textColor;
  final int peakHour;

  const _HourlyRevenueChartPainter({
    required this.entries,
    required this.primaryColor,
    required this.accentColor,
    required this.gridColor,
    required this.textColor,
    required this.peakHour,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (entries.isEmpty) return;
    final maxVal =
        entries.map((e) => e.value).fold<double>(0.0, math.max);
    final ceiling = maxVal > 0 ? maxVal * 1.18 : 1000.0;
    const topPad = 14.0;
    const bottomPad = 8.0;
    final chartH = size.height - topPad - bottomPad;

    // Horizontal dashed/subtle grid lines
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.65)
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = topPad + (chartH * i / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final slotW = size.width / entries.length;
    final barW = (slotW * 0.56).clamp(6.0, 22.0);

    final linePoints = <Offset>[];
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final ratio = (e.value / ceiling).clamp(0.0, 1.0);
      final cx = slotW * i + slotW / 2;
      final barH = ratio * chartH;
      final topY = topPad + chartH - barH;
      linePoints.add(Offset(cx, topY));

      if (e.value > 0) {
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(cx - barW / 2, topY, barW, barH),
          topLeft: const Radius.circular(6),
          topRight: const Radius.circular(6),
        );
        final isPeak = e.key == peakHour;
        final barPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isPeak
                ? [const Color(0xFFF59E0B), const Color(0xFFF59E0B).withValues(alpha: 0.35)]
                : [primaryColor, primaryColor.withValues(alpha: 0.25)],
          ).createShader(rect.outerRect);
        canvas.drawRRect(rect, barPaint);
      } else {
        // Minimal baseline tick so the chart feels alive even at 0
        final tickRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - barW / 2, topPad + chartH - 3, barW, 3),
          const Radius.circular(2),
        );
        canvas.drawRRect(
          tickRect,
          Paint()..color = gridColor.withValues(alpha: 0.5),
        );
      }
    }

    // Smooth trend line overlay when there is data
    if (maxVal > 0 && linePoints.length >= 2) {
      final path = Path()..moveTo(linePoints.first.dx, linePoints.first.dy);
      for (var i = 1; i < linePoints.length; i++) {
        final prev = linePoints[i - 1];
        final curr = linePoints[i];
        final midX = (prev.dx + curr.dx) / 2;
        path.cubicTo(midX, prev.dy, midX, curr.dy, curr.dx, curr.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = accentColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );

      // Peak dot
      for (var i = 0; i < entries.length; i++) {
        if (entries[i].value > 0) {
          final pt = linePoints[i];
          final isPeak = entries[i].key == peakHour;
          canvas.drawCircle(
            pt,
            isPeak ? 5.0 : 3.2,
            Paint()
              ..color = isPeak ? const Color(0xFFF59E0B) : accentColor,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HourlyRevenueChartPainter old) => true;
}

/// Custom-painted Donut Chart for the 7 Mauritanian payment methods.
class _PaymentDonutPainter extends CustomPainter {
  final List<({PaymentMethod method, double amount, Color color})> segments;
  final Color emptyColor;

  const _PaymentDonutPainter({
    required this.segments,
    required this.emptyColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 10;
    const strokeW = 18.0;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final total = segments.fold<double>(0.0, (s, e) => s + e.amount);
    if (total <= 0) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = emptyColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW,
      );
      return;
    }

    double startAngle = -math.pi / 2;
    const gap = 0.04;
    final activeCount = segments.where((s) => s.amount > 0).length;

    for (final s in segments) {
      if (s.amount <= 0) continue;
      final sweep = (s.amount / total) * (math.pi * 2);
      final effectiveSweep =
          activeCount > 1 ? math.max(0.05, sweep - gap) : sweep;
      canvas.drawArc(
        rect,
        startAngle,
        effectiveSweep,
        false,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _PaymentDonutPainter old) => true;
}
