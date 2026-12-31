import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _ReportDef {
  final String id;
  final String group;
  final String label;
  final IconData icon;
  final bool isChart;
  const _ReportDef(this.id, this.group, this.label, this.icon,
      {this.isChart = false});
}

class _TableData {
  final List<String> headers;
  final List<List<String>> rows;
  final String summaryText;
  final List<({String label, double value})>? chartBars;
  const _TableData({
    required this.headers,
    required this.rows,
    required this.summaryText,
    this.chartBars,
  });
}

/// Centre de Rapports ERP Complet (21 rapports & statistiques graphiques)
/// couvrant Ventes, Marges, Comparatif PV/PA, Achats, Charges, Mouvements Stock
/// (Entrées/Sorties par issue) et Graphiques CA (Annuel, Mensuel, Jour, Heure, Famille).
class ErpReportsCenterView extends StatefulWidget {
  final PosStore store;
  final String? periodKey;
  final DateTime? fromDate;
  final DateTime? toDate;
  const ErpReportsCenterView({
    super.key,
    required this.store,
    this.periodKey,
    this.fromDate,
    this.toDate,
  });

  @override
  State<ErpReportsCenterView> createState() => _ErpReportsCenterViewState();
}

class _ErpReportsCenterViewState extends State<ErpReportsCenterView> {
  String _selectedId = 'sales_by_family';
  String _period = 'ALL'; // TODAY | 7D | MONTH | YEAR | ALL
  String _search = '';

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await widget.store.fetchBackOfficeData();
      if (widget.store.tenantModule == 'market' ||
          Uri.base.host.toLowerCase().contains('market.')) {
        await widget.store.fetchMarketCloudState();
      }
      if (mounted) setState(() {});
    });
  }

  static const _reports = <_ReportDef>[
    // 1. VENTES & MARGES
    _ReportDef('sales_by_family', 'Ventes & Marges', 'Ventes par Famille',
        Icons.category_rounded),
    _ReportDef('sales_by_family_article', 'Ventes & Marges',
        'Ventes par Famille & Article', Icons.account_tree_rounded),
    _ReportDef('sales_by_article', 'Ventes & Marges', 'Ventes par Articles',
        Icons.inventory_2_rounded),
    _ReportDef('sales_by_client', 'Ventes & Marges', 'Ventes par Client',
        Icons.person_rounded),
    _ReportDef('sales_by_client_article', 'Ventes & Marges',
        'Ventes par Client & Article', Icons.assignment_ind_rounded),
    _ReportDef('sales_by_client_group', 'Ventes & Marges',
        'Ventes par Groupe Client', Icons.groups_rounded),
    _ReportDef('sales_by_terminal', 'Ventes & Marges',
        'Ventes par Terminaux & PDV', Icons.point_of_sale_rounded),
    _ReportDef('gross_margins', 'Ventes & Marges',
        'Marges Bénéficiaires Brutes', Icons.trending_up_rounded),
    _ReportDef('price_vs_cost', 'Ventes & Marges',
        'Comparatif Prix Vente vs Prix Achat', Icons.compare_arrows_rounded),

    // 2. ACHATS & CHARGES
    _ReportDef('purchases_by_supplier', 'Achats & Charges',
        'Achats par Fournisseur', Icons.local_shipping_rounded),
    _ReportDef('purchases_by_article', 'Achats & Charges',
        'Achats par Articles', Icons.shopping_bag_rounded),
    _ReportDef('expenses_by_type', 'Achats & Charges', 'Charges par Types',
        Icons.account_balance_wallet_rounded),

    // 3. MOUVEMENTS STOCK (ENTRÉES & SORTIES)
    _ReportDef('stock_all', 'Mouvements Stock',
        'Entrées & Sorties (Complet)', Icons.swap_vert_rounded),
    _ReportDef('stock_in_all', 'Mouvements Stock',
        'Entrées via Toutes les Issues', Icons.call_received_rounded),
    _ReportDef('stock_in_purchases', 'Mouvements Stock',
        'Entrées via Achats / Réceptions', Icons.add_box_rounded),
    _ReportDef('stock_in_other', 'Mouvements Stock',
        'Entrées via Autres Issues', Icons.move_to_inbox_rounded),
    _ReportDef('stock_out_all', 'Mouvements Stock',
        'Sorties via Toutes les Issues', Icons.call_made_rounded),
    _ReportDef('stock_out_sales', 'Mouvements Stock',
        'Sorties via les Ventes', Icons.shopping_cart_checkout_rounded),
    _ReportDef('stock_out_other', 'Mouvements Stock',
        'Sorties via Autres Issues (Pertes/Inv.)', Icons.delete_sweep_rounded),

    // 4. STATISTIQUES GRAPHIQUES
    _ReportDef('chart_yearly', 'Statistiques Graphiques',
        'Évolution du CA Annuel', Icons.bar_chart_rounded,
        isChart: true),
    _ReportDef('chart_monthly', 'Statistiques Graphiques',
        'Évolution du CA Mensuel', Icons.show_chart_rounded,
        isChart: true),
    _ReportDef('chart_weekday', 'Statistiques Graphiques',
        'Répartition CA par Jour de Semaine', Icons.calendar_view_week_rounded,
        isChart: true),
    _ReportDef('chart_hourly', 'Statistiques Graphiques',
        'Répartition CA par Tranche Horaire', Icons.schedule_rounded,
        isChart: true),
    _ReportDef('chart_family', 'Statistiques Graphiques',
        'Répartition CA par Famille', Icons.pie_chart_rounded,
        isChart: true),
  ];

  bool _inPeriod(DateTime dt) {
    // 1. Si l'utilisateur a choisi un sous-filtre local (hors 'ALL'), on l'applique
    if (_period != 'ALL') {
      final now = DateTime.now();
      final local = dt.toLocal();
      if (_period == 'TODAY') {
        return local.year == now.year &&
            local.month == now.month &&
            local.day == now.day;
      }
      if (_period == '7D') {
        return now.difference(local).inDays < 7;
      }
      if (_period == 'MONTH') {
        return local.year == now.year && local.month == now.month;
      }
      if (_period == 'YEAR') {
        return local.year == now.year;
      }
      return true;
    }
    // 2. Sinon, on applique la période globale sélectionnée dans la barre du haut (Aujourd'hui, Hier, 7j, Mois, Année, Jour précis, Du..Au)
    if (widget.periodKey == 'all') return true;
    if (widget.fromDate != null && widget.toDate != null) {
      return widget.store.isInBusinessPeriod(dt, widget.fromDate!, widget.toDate!);
    }
    return true;
  }

  DateTime _parseIsoDate(String s) {
    final trimmed = s.trim();
    final parsed = DateTime.tryParse(trimmed);
    if (parsed == null) return DateTime.now();
    // Les documents datés sans heure ('YYYY-MM-DD') valent 00:00:00 et tombaient
    // dans HIER lorsque Fin journée > 00h (ex: 05h00). On les ancre à 12h00.
    if (trimmed.length <= 10 &&
        !trimmed.contains('T') &&
        !trimmed.contains(':')) {
      return DateTime(parsed.year, parsed.month, parsed.day, 12, 0, 0);
    }
    return parsed;
  }

  String _fmtDate(DateTime d) {
    final l = d.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  _TableData _computeReport(PosStore store) {
    final mkt = store.market;
    final orders = store.completedOrders
        .where((o) => !o.isTraining && _inPeriod(o.paidAt ?? o.createdAt))
        .toList();
    final invoices = store.restoInvoices
        .where((inv) =>
            !inv.isDevis &&
            !inv.isConverted &&
            _inPeriod(_parseIsoDate(inv.docDate)))
        .toList();
    final purchases = store.restoPurchases
        .where((pur) => _inPeriod(_parseIsoDate(pur.docDate)))
        .toList();
    final mktReceipts = mkt.receipts
        .where((br) => _inPeriod(br.receivedAt))
        .toList();
    final expenses = store.restoExpenses
        .where((e) => _inPeriod(_parseIsoDate(e.expenseDate)))
        .toList();
    final mktSales =
        mkt.saleRecords.where((r) => _inPeriod(r.soldAt)).toList();
    final mktMoves =
        mkt.movements.where((m) => _inPeriod(m.createdAt)).toList();

    final rayonNames = {for (final t in mkt.taxonomy) t.id: t.nameFr};
    final catNames = {for (final c in store.categories) c.id: c.nameFr};
    final articleById = {for (final a in mkt.articles) a.id: a};
    final articleByName = {
      for (final a in mkt.articles) a.nameFr.trim().toLowerCase(): a,
    };
    final menuByName = {
      for (final m in store.menuItems) m.nameFr.trim().toLowerCase(): m,
    };

    String resolveFamily({
      String? articleId,
      String? rayonId,
      required String label,
    }) {
      final cleanLabel = label.trim().toLowerCase();
      final art = (articleId != null ? articleById[articleId] : null) ??
          articleByName[cleanLabel];
      if (art != null) {
        final famName =
            art.familleId != null ? rayonNames[art.familleId!] : null;
        if (famName != null && famName.trim().isNotEmpty) return famName.trim();
        final rayName = art.rayonId != null ? rayonNames[art.rayonId!] : null;
        if (rayName != null && rayName.trim().isNotEmpty) return rayName.trim();
      }
      if (rayonId != null) {
        final rName = rayonNames[rayonId];
        if (rName != null && rName.trim().isNotEmpty) return rName.trim();
      }
      final menu = menuByName[cleanLabel];
      if (menu != null) {
        final cName = catNames[menu.categoryId];
        if (cName != null && cName.trim().isNotEmpty) return cName.trim();
      }
      return 'Non classé (Sans famille)';
    }

    // Unified sales line iterator (Market saleRecords + Resto completedOrders + B2B invoices)
    final unifiedLines = <({
      String family,
      String article,
      String client,
      String clientGroup,
      String terminal,
      double qty,
      double caMru,
      double costMru,
      DateTime date,
    })>[];

    final clientByOrderTicket = <String, ({String name, String group})>{};
    for (final o in orders) {
      final cname = (o.customerName ?? '').trim().isNotEmpty
          ? o.customerName!.trim()
          : 'Client Comptoir';
      final isKarni = o.payments.any((p) => p.method == PaymentMethod.karni);
      final grp = isKarni
          ? 'Compte Client (411)'
          : (o.serviceMode == ServiceMode.delivery
              ? 'Livraison'
              : 'Comptoir Détail');
      clientByOrderTicket[o.ticketNumber] = (name: cname, group: grp);
    }

    if (mktSales.isNotEmpty) {
      for (final r in mktSales) {
        final fam = resolveFamily(
          articleId: r.articleId,
          rayonId: r.rayonId,
          label: r.articleName,
        );
        final cInfo = clientByOrderTicket[r.ticketNumber];
        final cName = cInfo?.name ??
            (r.paymentMethod.contains('Compte Client')
                ? r.paymentMethod
                : 'Client Comptoir');
        final cGrp = cInfo?.group ??
            (r.paymentMethod.contains('Compte Client')
                ? 'Compte Client (411)'
                : (r.paymentMethod.contains('Employé')
                    ? 'Employés (421)'
                    : 'Comptoir Détail'));
        final effectiveBaseQty =
            r.baseUnitsDeducted > 0 ? r.baseUnitsDeducted : r.qtySold;
        final matchedSaleArt = (r.articleId.isNotEmpty
                ? articleById[r.articleId]
                : null) ??
            articleByName[r.articleName.trim().toLowerCase()];
        final computedSaleCost = matchedSaleArt != null
            ? mkt.costBasisForArticle(matchedSaleArt) * effectiveBaseQty
            : r.lineCostMru;
        unifiedLines.add((
          family: fam,
          article: r.articleName,
          client: cName,
          clientGroup: cGrp,
          terminal: r.terminalCode.isEmpty ? 'C1' : r.terminalCode,
          qty: effectiveBaseQty,
          caMru: r.lineTotalTtcMru,
          costMru: computedSaleCost,
          date: r.soldAt,
        ));
      }
    } else {
      for (final o in orders) {
        final cInfo = clientByOrderTicket[o.ticketNumber]!;
        final term = o.ticketNumber.contains('-')
            ? o.ticketNumber.split('-').first
            : 'C1';
        for (final it in o.items) {
          if (it.isComp) continue;
          final fam = catNames[it.item.categoryId] ?? 'Carte';
          unifiedLines.add((
            family: fam,
            article: it.item.nameFr,
            client: cInfo.name,
            clientGroup: cInfo.group,
            terminal: term,
            qty: it.quantity.toDouble(),
            caMru: it.lineTotal,
            costMru: 0,
            date: o.paidAt ?? o.createdAt,
          ));
        }
      }
    }

    // Add B2B Invoices, active BLs & Avoirs (Avoir = signe négatif pour déduire du CA / Qté / Coût)
    for (final inv in invoices) {
      final dt = _parseIsoDate(inv.docDate);
      final cname =
          inv.clientName.trim().isEmpty ? 'Client B2B' : inv.clientName.trim();
      final isAvoir = inv.isAvoir || inv.totalTtcMru < 0;
      final sign = isAvoir ? -1.0 : 1.0;
      if (inv.items.isEmpty) {
        unifiedLines.add((
          family: 'Facturation B2B A4',
          article: '${inv.docType} ${inv.docNumber}',
          client: cname,
          clientGroup: 'Clients B2B / Gros (411)',
          terminal: 'BACK-OFFICE',
          qty: sign,
          caMru: inv.totalTtcMru,
          costMru: 0,
          date: dt,
        ));
      } else {
        for (final l in inv.items) {
          final matchedArt = (l.articleId.isNotEmpty
                  ? articleById[l.articleId]
                  : null) ??
              articleByName[l.label.trim().toLowerCase()];
          final baseQty = l.baseUnitsQty;
          unifiedLines.add((
            family: resolveFamily(articleId: l.articleId.isNotEmpty ? l.articleId : null, label: l.label),
            article: l.label,
            client: cname,
            clientGroup: 'Clients B2B / Gros (411)',
            terminal: 'BACK-OFFICE',
            qty: sign * baseQty,
            caMru: sign * l.lineTotalMru.abs(),
            costMru: matchedArt != null
                ? sign * mkt.costBasisForArticle(matchedArt) * baseQty
                : 0,
            date: dt,
          ));
        }
      }
    }

    switch (_selectedId) {
      case 'sales_by_family':
      case 'chart_family':
        final agg = <String, ({double qty, double ca, double cost})>{};
        for (final l in unifiedLines) {
          final prev = agg[l.family] ?? (qty: 0.0, ca: 0.0, cost: 0.0);
          agg[l.family] = (
            qty: prev.qty + l.qty,
            ca: prev.ca + l.caMru,
            cost: prev.cost + l.costMru,
          );
        }
        final list = agg.entries.toList()
          ..sort((a, b) => b.value.ca.compareTo(a.value.ca));
        final totCa = list.fold<double>(0, (s, e) => s + e.value.ca);
        return _TableData(
          headers: const ['Famille / Rayon', 'Qté', 'CA TTC (MRU)', '% CA'],
          rows: list
              .map((e) => [
                    e.key,
                    _fmtNum(e.value.qty),
                    '${e.value.ca.toStringAsFixed(0)} MRU',
                    totCa > 0
                        ? '${(e.value.ca * 100 / totCa).toStringAsFixed(1)} %'
                        : '0 %',
                  ])
              .toList(),
          summaryText:
              '${list.length} famille(s) · CA Total : ${totCa.toStringAsFixed(0)} MRU',
          chartBars: list
              .map((e) => (label: e.key, value: e.value.ca))
              .toList(),
        );

      case 'sales_by_family_article':
        final agg = <String, ({String fam, String art, double qty, double ca})>{};
        for (final l in unifiedLines) {
          final k = '${l.family}|||${l.article}';
          final prev =
              agg[k] ?? (fam: l.family, art: l.article, qty: 0.0, ca: 0.0);
          agg[k] = (
            fam: l.family,
            art: l.article,
            qty: prev.qty + l.qty,
            ca: prev.ca + l.caMru,
          );
        }
        final list = agg.values.toList()..sort((a, b) => b.ca.compareTo(a.ca));
        final totCa = list.fold<double>(0, (s, e) => s + e.ca);
        return _TableData(
          headers: const ['Famille', 'Article', 'Qté Vendue', 'CA TTC (MRU)'],
          rows: list
              .map((e) => [
                    e.fam,
                    e.art,
                    _fmtNum(e.qty),
                    '${e.ca.toStringAsFixed(0)} MRU',
                  ])
              .toList(),
          summaryText:
              '${list.length} ligne(s) · CA Total : ${totCa.toStringAsFixed(0)} MRU',
        );

      case 'sales_by_article':
        final agg = <String, ({double qty, double ca, double cost})>{};
        for (final l in unifiedLines) {
          final prev = agg[l.article] ?? (qty: 0.0, ca: 0.0, cost: 0.0);
          agg[l.article] = (
            qty: prev.qty + l.qty,
            ca: prev.ca + l.caMru,
            cost: prev.cost + l.costMru,
          );
        }
        final list = agg.entries.toList()
          ..sort((a, b) => b.value.ca.compareTo(a.value.ca));
        final totCa = list.fold<double>(0, (s, e) => s + e.value.ca);
        return _TableData(
          headers: const ['Article', 'Qté', 'P.U Moyen', 'CA TTC (MRU)'],
          rows: list
              .map((e) => [
                    e.key,
                    _fmtNum(e.value.qty),
                    e.value.qty > 0
                        ? '${(e.value.ca / e.value.qty).toStringAsFixed(0)} MRU'
                        : '0 MRU',
                    '${e.value.ca.toStringAsFixed(0)} MRU',
                  ])
              .toList(),
          summaryText:
              '${list.length} article(s) · CA Total : ${totCa.toStringAsFixed(0)} MRU',
        );

      case 'sales_by_client':
        final agg = <String, ({double qty, double ca, String grp})>{};
        for (final l in unifiedLines) {
          final prev =
              agg[l.client] ?? (qty: 0.0, ca: 0.0, grp: l.clientGroup);
          agg[l.client] = (
            qty: prev.qty + l.qty,
            ca: prev.ca + l.caMru,
            grp: prev.grp,
          );
        }
        final list = agg.entries.toList()
          ..sort((a, b) => b.value.ca.compareTo(a.value.ca));
        final totCa = list.fold<double>(0, (s, e) => s + e.value.ca);
        return _TableData(
          headers: const ['Client', 'Groupe', 'Qté Articles', 'CA TTC (MRU)'],
          rows: list
              .map((e) => [
                    e.key,
                    e.value.grp,
                    _fmtNum(e.value.qty),
                    '${e.value.ca.toStringAsFixed(0)} MRU',
                  ])
              .toList(),
          summaryText:
              '${list.length} client(s) · CA Total : ${totCa.toStringAsFixed(0)} MRU',
        );

      case 'sales_by_client_article':
        final agg =
            <String, ({String client, String art, double qty, double ca})>{};
        for (final l in unifiedLines) {
          final k = '${l.client}|||${l.article}';
          final prev =
              agg[k] ?? (client: l.client, art: l.article, qty: 0.0, ca: 0.0);
          agg[k] = (
            client: l.client,
            art: l.article,
            qty: prev.qty + l.qty,
            ca: prev.ca + l.caMru,
          );
        }
        final list = agg.values.toList()..sort((a, b) => b.ca.compareTo(a.ca));
        final totCa = list.fold<double>(0, (s, e) => s + e.ca);
        return _TableData(
          headers: const ['Client', 'Article', 'Qté', 'CA TTC (MRU)'],
          rows: list
              .map((e) => [
                    e.client,
                    e.art,
                    _fmtNum(e.qty),
                    '${e.ca.toStringAsFixed(0)} MRU',
                  ])
              .toList(),
          summaryText:
              '${list.length} ligne(s) · CA Total : ${totCa.toStringAsFixed(0)} MRU',
        );

      case 'sales_by_client_group':
        final agg = <String, ({double qty, double ca})>{};
        for (final l in unifiedLines) {
          final prev = agg[l.clientGroup] ?? (qty: 0.0, ca: 0.0);
          agg[l.clientGroup] = (qty: prev.qty + l.qty, ca: prev.ca + l.caMru);
        }
        final list = agg.entries.toList()
          ..sort((a, b) => b.value.ca.compareTo(a.value.ca));
        final totCa = list.fold<double>(0, (s, e) => s + e.value.ca);
        return _TableData(
          headers: const ['Groupe Client', 'Qté Articles', 'CA TTC (MRU)', '% CA'],
          rows: list
              .map((e) => [
                    e.key,
                    _fmtNum(e.value.qty),
                    '${e.value.ca.toStringAsFixed(0)} MRU',
                    totCa > 0
                        ? '${(e.value.ca * 100 / totCa).toStringAsFixed(1)} %'
                        : '0 %',
                  ])
              .toList(),
          summaryText:
              '${list.length} groupe(s) · CA Total : ${totCa.toStringAsFixed(0)} MRU',
        );

      case 'sales_by_terminal':
        final agg = <String, ({double qty, double ca})>{};
        for (final l in unifiedLines) {
          final prev = agg[l.terminal] ?? (qty: 0.0, ca: 0.0);
          agg[l.terminal] = (qty: prev.qty + l.qty, ca: prev.ca + l.caMru);
        }
        final list = agg.entries.toList()
          ..sort((a, b) => b.value.ca.compareTo(a.value.ca));
        final totCa = list.fold<double>(0, (s, e) => s + e.value.ca);
        return _TableData(
          headers: const ['Terminal / PDV', 'Qté Articles', 'CA TTC (MRU)', '% CA'],
          rows: list
              .map((e) => [
                    '${e.key} (${store.tenantName})',
                    _fmtNum(e.value.qty),
                    '${e.value.ca.toStringAsFixed(0)} MRU',
                    totCa > 0
                        ? '${(e.value.ca * 100 / totCa).toStringAsFixed(1)} %'
                        : '0 %',
                  ])
              .toList(),
          summaryText:
              '${list.length} terminal(aux) · CA Total : ${totCa.toStringAsFixed(0)} MRU',
        );

      case 'gross_margins':
        final agg = <String, ({double qty, double ca, double cost})>{};
        for (final l in unifiedLines) {
          final prev = agg[l.article] ?? (qty: 0.0, ca: 0.0, cost: 0.0);
          agg[l.article] = (
            qty: prev.qty + l.qty,
            ca: prev.ca + l.caMru,
            cost: prev.cost + l.costMru,
          );
        }
        final list = agg.entries.toList()
          ..sort((a, b) =>
              (b.value.ca - b.value.cost).compareTo(a.value.ca - a.value.cost));
        final totCa = list.fold<double>(0, (s, e) => s + e.value.ca);
        final totCost = list.fold<double>(0, (s, e) => s + e.value.cost);
        final totMargin = totCa - totCost;
        final isLast = mkt.marginCostBasis == 'LAST_PURCHASE';
        return _TableData(
          headers: [
            'Article',
            'Qté',
            'CA (MRU)',
            isLast ? 'Dernier Achat' : 'Coût PMP',
            'Marge Brute',
            'Marge %'
          ],
          rows: list.map((e) {
            final m = e.value.ca - e.value.cost;
            final pct = e.value.ca > 0 ? (m * 100 / e.value.ca) : 0.0;
            return [
              e.key,
              _fmtNum(e.value.qty),
              '${e.value.ca.toStringAsFixed(0)} MRU',
              '${e.value.cost.toStringAsFixed(0)} MRU',
              '${m.toStringAsFixed(0)} MRU',
              '${pct.toStringAsFixed(1)} %',
            ];
          }).toList(),
          summaryText:
              'Base : ${isLast ? 'Dernier Prix d\'Achat' : 'PMP'} · CA : ${totCa.toStringAsFixed(0)} MRU · Coût : ${totCost.toStringAsFixed(0)} MRU · Marge Brute : ${totMargin.toStringAsFixed(0)} MRU (${totCa > 0 ? (totMargin * 100 / totCa).toStringAsFixed(1) : '0'} %)',
        );

      case 'price_vs_cost':
        final rows = <List<String>>[];
        int alerts = 0;
        for (final a in mkt.articles) {
          final cost = a.effectiveCostMru;
          final price = a.retailPriceMru;
          final diff = price - cost;
          final pct = price > 0 ? (diff * 100 / price) : 0.0;
          if (diff <= 0 || pct < mkt.lowMarginThresholdPercent) alerts++;
          rows.add([
            a.nameFr,
            rayonNames[a.rayonId ?? ''] ?? '-',
            '${cost.toStringAsFixed(0)} MRU',
            '${price.toStringAsFixed(0)} MRU',
            '${diff.toStringAsFixed(0)} MRU',
            '${pct.toStringAsFixed(1)} %',
          ]);
        }
        return _TableData(
          headers: const [
            'Article',
            'Famille',
            'Prix Achat (PMP)',
            'Prix Vente TTC',
            'Écart (MRU)',
            'Marge %'
          ],
          rows: rows,
          summaryText:
              '${rows.length} article(s) comparés · $alerts alerte(s) perte ou marge faible',
        );

      case 'purchases_by_supplier':
        final agg =
            <String, ({int count, double ttc, double paid, double rem})>{};
        final seenSupReceipts = <String>{};
        for (final pur in purchases) {
          if (pur.status.toUpperCase() == 'RETURNED') continue;
          final k = pur.supplierName.trim().isEmpty
              ? 'Fournisseur'
              : pur.supplierName.trim();
          seenSupReceipts.add(
              '${k.toLowerCase()}|${pur.totalTtcMru.round()}');
          final prev = agg[k] ?? (count: 0, ttc: 0.0, paid: 0.0, rem: 0.0);
          agg[k] = (
            count: prev.count + 1,
            ttc: prev.ttc + pur.totalTtcMru,
            paid: prev.paid + pur.paidMru,
            rem: prev.rem + pur.remainingMru,
          );
        }
        for (final br in mktReceipts) {
          final k = br.supplierName.trim().isEmpty
              ? 'Fournisseur'
              : br.supplierName.trim();
          final sig = '${k.toLowerCase()}|${br.totalHtMru.round()}';
          if (seenSupReceipts.contains(sig)) continue;
          final isCredit = br.paymentMode == 'CREDIT_401';
          final paid = isCredit ? 0.0 : br.totalHtMru;
          final rem = isCredit ? br.totalHtMru : 0.0;
          final prev = agg[k] ?? (count: 0, ttc: 0.0, paid: 0.0, rem: 0.0);
          agg[k] = (
            count: prev.count + 1,
            ttc: prev.ttc + br.totalHtMru,
            paid: prev.paid + paid,
            rem: prev.rem + rem,
          );
        }
        final list = agg.entries.toList()
          ..sort((a, b) => b.value.ttc.compareTo(a.value.ttc));
        final tot = list.fold<double>(0, (s, e) => s + e.value.ttc);
        return _TableData(
          headers: const [
            'Fournisseur (401)',
            'Nb Pièces',
            'Total Achats TTC',
            'Payé',
            'Reste Dû'
          ],
          rows: list
              .map((e) => [
                    e.key,
                    '${e.value.count}',
                    '${e.value.ttc.toStringAsFixed(0)} MRU',
                    '${e.value.paid.toStringAsFixed(0)} MRU',
                    '${e.value.rem.toStringAsFixed(0)} MRU',
                  ])
              .toList(),
          summaryText:
              '${list.length} fournisseur(s) · Total Achats : ${tot.toStringAsFixed(0)} MRU',
        );

      case 'purchases_by_article':
        final agg = <String, ({double qty, double total, String unit})>{};
        final seenArtReceipts = <String>{};
        for (final pur in purchases) {
          if (pur.status.toUpperCase() == 'RETURNED') continue;
          for (final l in pur.items) {
            seenArtReceipts.add(
                '${l.name.trim().toLowerCase()}|${l.qty.round()}|${l.lineTotalMru.round()}');
            final prev = agg[l.name] ?? (qty: 0.0, total: 0.0, unit: l.unit);
            agg[l.name] = (
              qty: prev.qty + l.qty,
              total: prev.total + l.lineTotalMru,
              unit: l.unit,
            );
          }
        }
        for (final br in mktReceipts) {
          for (final l in br.lines) {
            final lineTot = l.lineTotalHtMru;
            final sig =
                '${l.articleName.trim().toLowerCase()}|${l.qtyUom.round()}|${lineTot.round()}';
            if (seenArtReceipts.contains(sig)) continue;
            final prev =
                agg[l.articleName] ?? (qty: 0.0, total: 0.0, unit: l.uomLabel);
            agg[l.articleName] = (
              qty: prev.qty + l.qtyUom,
              total: prev.total + lineTot,
              unit: l.uomLabel,
            );
          }
        }
        final list = agg.entries.toList()
          ..sort((a, b) => b.value.total.compareTo(a.value.total));
        final tot = list.fold<double>(0, (s, e) => s + e.value.total);
        return _TableData(
          headers: const [
            'Article Acheté',
            'Qté Achetée',
            'Coût Moyen',
            'Total Achats (MRU)'
          ],
          rows: list
              .map((e) => [
                    e.key,
                    '${_fmtNum(e.value.qty)} ${e.value.unit}',
                    e.value.qty > 0
                        ? '${(e.value.total / e.value.qty).toStringAsFixed(0)} MRU'
                        : '0 MRU',
                    '${e.value.total.toStringAsFixed(0)} MRU',
                  ])
              .toList(),
          summaryText:
              '${list.length} article(s) · Total Achats : ${tot.toStringAsFixed(0)} MRU',
        );

      case 'expenses_by_type':
        final agg = <String, ({int count, double total})>{};
        for (final ex in expenses) {
          final k = ex.category.trim().isEmpty ? 'Autre' : ex.category.trim();
          final prev = agg[k] ?? (count: 0, total: 0.0);
          agg[k] = (count: prev.count + 1, total: prev.total + ex.amountMru);
        }
        final list = agg.entries.toList()
          ..sort((a, b) => b.value.total.compareTo(a.value.total));
        final tot = list.fold<double>(0, (s, e) => s + e.value.total);
        return _TableData(
          headers: const ['Type de Charge', 'Nb Opérations', 'Total (MRU)', '%'],
          rows: list
              .map((e) => [
                    e.key,
                    '${e.value.count}',
                    '${e.value.total.toStringAsFixed(0)} MRU',
                    tot > 0
                        ? '${(e.value.total * 100 / tot).toStringAsFixed(1)} %'
                        : '0 %',
                  ])
              .toList(),
          summaryText:
              '${list.length} type(s) de charges · Total : ${tot.toStringAsFixed(0)} MRU',
        );

      case 'stock_all':
      case 'stock_in_all':
      case 'stock_in_purchases':
      case 'stock_in_other':
      case 'stock_out_all':
      case 'stock_out_sales':
      case 'stock_out_other':
        final filteredMoves = mktMoves.where((m) {
          final t = m.type.toUpperCase();
          final isIn = m.qtyDeltaBase > 0;
          final isOut = m.qtyDeltaBase < 0;
          return switch (_selectedId) {
            'stock_in_all' => isIn,
            'stock_in_purchases' =>
                isIn && (t == 'RECEPTION' || t == 'RECEIPT'),
            'stock_in_other' => isIn && t != 'RECEPTION' && t != 'RECEIPT',
            'stock_out_all' => isOut,
            'stock_out_sales' => isOut && (t == 'SALE' || t == 'SALE_B2B'),
            'stock_out_other' => isOut && t != 'SALE' && t != 'SALE_B2B',
            _ => true,
          };
        }).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        final totVal = filteredMoves.fold<double>(
            0, (s, m) => s + (m.qtyDeltaBase.abs() * m.unitCostMru));
        return _TableData(
          headers: const [
            'Date',
            'Type',
            'Article',
            'Variation',
            'Stock Après',
            'Réf / Opérateur'
          ],
          rows: filteredMoves
              .map((m) => [
                    _fmtDate(m.createdAt),
                    m.type,
                    m.articleName,
                    '${m.qtyDeltaBase >= 0 ? '+' : ''}${_fmtNum(m.qtyDeltaBase)} ${articleById[m.articleId]?.baseUnit ?? ''}',
                    _fmtNum(m.stockAfterBase),
                    '${m.refDoc.isNotEmpty ? m.refDoc : '-'} · ${m.staffName}',
                  ])
              .toList(),
          summaryText:
              '${filteredMoves.length} mouvement(s) · Valeur PMP cumulée : ${totVal.toStringAsFixed(0)} MRU',
        );

      case 'chart_yearly':
        final agg = <String, double>{};
        for (final l in unifiedLines) {
          final k = '${l.date.toLocal().year}';
          agg[k] = (agg[k] ?? 0) + l.caMru;
        }
        final list = agg.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
        final tot = list.fold<double>(0, (s, e) => s + e.value);
        return _TableData(
          headers: const ['Année', 'CA TTC (MRU)'],
          rows: list
              .map((e) => [e.key, '${e.value.toStringAsFixed(0)} MRU'])
              .toList(),
          summaryText: 'Évolution CA Annuel · Cumul : ${tot.toStringAsFixed(0)} MRU',
          chartBars: list.map((e) => (label: e.key, value: e.value)).toList(),
        );

      case 'chart_monthly':
        const months = [
          'Jan', 'Fév', 'Mar', 'Avr', 'Mai', 'Juin',
          'Juil', 'Août', 'Sep', 'Oct', 'Nov', 'Déc'
        ];
        final vals = List<double>.filled(12, 0.0);
        for (final l in unifiedLines) {
          vals[l.date.toLocal().month - 1] += l.caMru;
        }
        final tot = vals.fold<double>(0, (s, v) => s + v);
        final bars = List.generate(12, (i) => (label: months[i], value: vals[i]));
        return _TableData(
          headers: const ['Mois', 'CA TTC (MRU)'],
          rows: bars
              .map((b) => [b.label, '${b.value.toStringAsFixed(0)} MRU'])
              .toList(),
          summaryText: 'Évolution CA Mensuel · Cumul : ${tot.toStringAsFixed(0)} MRU',
          chartBars: bars,
        );

      case 'chart_weekday':
        const days = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
        final vals = List<double>.filled(7, 0.0);
        for (final l in unifiedLines) {
          vals[l.date.toLocal().weekday - 1] += l.caMru;
        }
        final tot = vals.fold<double>(0, (s, v) => s + v);
        final bars = List.generate(7, (i) => (label: days[i], value: vals[i]));
        return _TableData(
          headers: const ['Jour de Semaine', 'CA Cumulé (MRU)'],
          rows: bars
              .map((b) => [b.label, '${b.value.toStringAsFixed(0)} MRU'])
              .toList(),
          summaryText:
              'Répartition CA par Jour de Semaine · Cumul : ${tot.toStringAsFixed(0)} MRU',
          chartBars: bars,
        );

      case 'chart_hourly':
        final vals = List<double>.filled(24, 0.0);
        for (final l in unifiedLines) {
          vals[l.date.toLocal().hour] += l.caMru;
        }
        final tot = vals.fold<double>(0, (s, v) => s + v);
        final bars = List.generate(
          24,
          (h) => (label: '${h.toString().padLeft(2, '0')}h', value: vals[h]),
        );
        return _TableData(
          headers: const ['Tranche Horaire', 'CA Cumulé (MRU)'],
          rows: bars
              .where((b) => b.value > 0)
              .map((b) => [b.label, '${b.value.toStringAsFixed(0)} MRU'])
              .toList(),
          summaryText:
              'Répartition CA par Tranche Horaire · Cumul : ${tot.toStringAsFixed(0)} MRU',
          chartBars: bars,
        );

      default:
        return const _TableData(headers: [], rows: [], summaryText: '');
    }
  }

  void _exportCsv(_ReportDef def, _TableData data) {
    final sb = StringBuffer();
    sb.writeln(data.headers.map((h) => '"${h.replaceAll('"', '""')}"').join(';'));
    for (final row in data.rows) {
      sb.writeln(row.map((c) => '"${c.replaceAll('"', '""')}"').join(';'));
    }
    downloadTextFile(
      'fulltek_rapport_${def.id}.csv',
      '\uFEFF${sb.toString()}',
      mimeType: 'text/csv;charset=utf-8',
    );
  }

  void _printPdf(_ReportDef def, _TableData data) {
    const esc = HtmlEscape();
    final ths = data.headers.map((h) => '<th>${esc.convert(h)}</th>').join('');
    final trs = data.rows
        .map((r) =>
            '<tr>${r.map((c) => '<td>${esc.convert(c)}</td>').join('')}</tr>')
        .join('');
    final html = '''
<style>
  @page { size: A4 portrait; margin: 12mm; }
  body { font-family: 'Segoe UI', Arial, sans-serif; color: #0f172a; font-size: 11px; }
  h2 { margin: 0 0 4px 0; color: #0f172a; }
  .meta { color: #475569; margin-bottom: 12px; font-size: 10.5px; }
  .sum { background: #f1f5f9; border-left: 4px solid #0ea5e9; padding: 8px 12px; font-weight: 800; margin-bottom: 12px; border-radius: 4px; }
  table { width: 100%; border-collapse: collapse; }
  th { background: #0f172a; color: #fff; padding: 6px 8px; text-align: left; }
  td { padding: 5px 8px; border-bottom: 1px solid #e2e8f0; }
  tr:nth-child(even) td { background: #f8fafc; }
</style>
<h2>${esc.convert(widget.store.tenantName)} — ${esc.convert(def.label)}</h2>
<div class="meta">Édité le ${_fmtDate(DateTime.now())} · Période : $_period</div>
<div class="sum">${esc.convert(data.summaryText)}</div>
<table><thead><tr>$ths</tr></thead><tbody>$trs</tbody></table>''';
    printReportA4Html(def.label, html);
  }

  void _shareWhatsApp(_ReportDef def, _TableData data) {
    final periodLabel = switch (_period) {
      'TODAY' => 'Aujourd’hui',
      '7D' => '7 derniers jours',
      'MONTH' => 'Ce mois',
      'YEAR' => 'Cette année',
      _ => 'Toutes dates',
    };
    final sb = StringBuffer()
      ..writeln('📊 *${widget.store.tenantName} — ${def.label}*')
      ..writeln('📅 Période : $periodLabel · Édité le ${_fmtDate(DateTime.now())}')
      ..writeln('📌 ${data.summaryText}')
      ..writeln('────────────────────');
    if (def.isChart && data.chartBars != null && data.chartBars!.isNotEmpty) {
      for (final b in data.chartBars!.take(25)) {
        sb.writeln('• *${b.label}* : ${b.value.toStringAsFixed(0)} MRU');
      }
    } else if (data.rows.isNotEmpty) {
      final limit = data.rows.length > 25 ? 25 : data.rows.length;
      for (int i = 0; i < limit; i++) {
        final r = data.rows[i];
        sb.writeln('${i + 1}. ${r.join(' · ')}');
      }
      if (data.rows.length > 25) {
        sb.writeln('… (+${data.rows.length - 25} autre(s) ligne(s))');
      }
    } else {
      sb.writeln('Aucune donnée sur cette période.');
    }
    final msg = sb.toString();
    Clipboard.setData(ClipboardData(text: msg));
    openExternalUrl('https://wa.me/?text=${Uri.encodeComponent(msg)}');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('📲 Rapport prêt sur WhatsApp (et copié dans le presse-papiers).'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  bool _isNumericHeader(String h) {
    final low = h.toLowerCase();
    return low.contains('mru') ||
        low.contains('%') ||
        low.contains('qté') ||
        low.contains('prix') ||
        low.contains('marge') ||
        low.contains('solde') ||
        low.contains('coût') ||
        low.contains('stock') ||
        low.contains('nb') ||
        low.contains('total');
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final store = widget.store;
    final activeDef = _reports.firstWhere((r) => r.id == _selectedId);
    final rawData = _computeReport(store);
    final q = _search.trim().toLowerCase();
    final filteredRows = q.isEmpty
        ? rawData.rows
        : rawData.rows
            .where((r) => r.any((c) => c.toLowerCase().contains(q)))
            .toList();
    final displayData = _TableData(
      headers: rawData.headers,
      rows: filteredRows,
      summaryText: rawData.summaryText,
      chartBars: rawData.chartBars,
    );

    final groups = <String>[
      'Ventes & Marges',
      'Achats & Charges',
      'Mouvements Stock',
      'Statistiques Graphiques',
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Colonne gauche : catalogue complet des rapports
        Container(
          width: 265,
          margin: const EdgeInsets.only(right: 12),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: groups.map((g) {
                final items = _reports.where((r) => r.group == g).toList();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
                      child: Text(
                        g.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: p.primary,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    ...items.map((r) {
                      final sel = r.id == _selectedId;
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _selectedId = r.id),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 7),
                          margin: const EdgeInsets.only(bottom: 3),
                          decoration: BoxDecoration(
                            color: sel
                                ? p.primary.withValues(alpha: 0.16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: sel ? p.primary : Colors.transparent,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(r.icon,
                                  size: 15,
                                  color: sel ? p.primary : p.textMuted),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  r.label,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight:
                                        sel ? FontWeight.w900 : FontWeight.w600,
                                    color: sel ? p.primary : p.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                );
              }).toList(),
            ),
          ),
        ),

        // Colonne droite : contenu du rapport actif + filtres + exports
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(activeDef.icon, color: p.primary, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            activeDef.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                              color: p.textPrimary,
                            ),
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
                        Container(
                          height: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: p.surfaceAlt,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.border),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _period,
                              isDense: true,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                              items: const [
                                DropdownMenuItem(
                                    value: 'TODAY', child: Text('Aujourd’hui')),
                                DropdownMenuItem(
                                    value: '7D', child: Text('7 jours')),
                                DropdownMenuItem(
                                    value: 'MONTH', child: Text('Ce mois')),
                                DropdownMenuItem(
                                    value: 'YEAR', child: Text('Cette année')),
                                DropdownMenuItem(
                                    value: 'ALL', child: Text('Toutes dates')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _period = v);
                              },
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 170,
                          height: 34,
                          child: TextField(
                            onChanged: (v) => setState(() => _search = v),
                            decoration: const InputDecoration(
                              isDense: true,
                              prefixIcon: Icon(Icons.search, size: 16),
                              hintText: 'Filtrer...',
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 6),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            minimumSize: const Size(0, 34),
                          ),
                          onPressed: () => _exportCsv(activeDef, displayData),
                          icon: const Icon(Icons.table_chart_rounded, size: 15),
                          label: const Text('Excel (CSV)',
                              style: TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800)),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            minimumSize: const Size(0, 34),
                          ),
                          onPressed: () => _printPdf(activeDef, displayData),
                          icon: const Icon(Icons.picture_as_pdf_rounded,
                              size: 15),
                          label: const Text('PDF A4',
                              style: TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800)),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            minimumSize: const Size(0, 34),
                          ),
                          onPressed: () =>
                              _shareWhatsApp(activeDef, displayData),
                          icon: const Icon(Icons.chat_rounded, size: 15),
                          label: const Text('WhatsApp',
                              style: TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800)),
                        ),
                        if (_selectedId == 'gross_margins') ...[
                          const SizedBox(width: 6),
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                value: 'PMP',
                                label: Text('PMP',
                                    style: TextStyle(fontSize: 11)),
                              ),
                              ButtonSegment(
                                value: 'LAST_PURCHASE',
                                label: Text('Dernier Achat',
                                    style: TextStyle(fontSize: 11)),
                              ),
                            ],
                            selected: {widget.store.market.marginCostBasis},
                            onSelectionChanged: (s) {
                              widget.store.market.setMarginCostBasis(s.first);
                              setState(() {});
                            },
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: p.primary.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    displayData.summaryText,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: activeDef.isChart && displayData.chartBars != null
                      ? _buildChartBars(displayData.chartBars!, p)
                      : (displayData.rows.isEmpty
                          ? Center(
                              child: Text(
                                'Aucune donnée sur cette période.',
                                style: TextStyle(color: p.textMuted),
                              ),
                            )
                          : LayoutBuilder(
                              builder: (ctx, constraints) =>
                                  SingleChildScrollView(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minWidth: constraints.maxWidth,
                                    ),
                                    child: DataTable(
                                      headingRowHeight: 38,
                                      dataRowMinHeight: 36,
                                      dataRowMaxHeight: 44,
                                      columnSpacing: 20,
                                      horizontalMargin: 14,
                                      headingRowColor: WidgetStatePropertyAll(
                                        p.surfaceAlt,
                                      ),
                                      border: TableBorder.all(
                                        color: p.border.withValues(alpha: 0.45),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      columns: displayData.headers
                                          .map((h) => DataColumn(
                                                numeric: _isNumericHeader(h),
                                                label: Text(
                                                  h,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w900,
                                                    fontSize: 11.5,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                              ))
                                          .toList(),
                                      rows: List.generate(
                                        displayData.rows.length > 300
                                            ? 300
                                            : displayData.rows.length,
                                        (idx) {
                                          final r = displayData.rows[idx];
                                          return DataRow(
                                            color: WidgetStatePropertyAll(
                                              idx.isEven
                                                  ? p.surface
                                                  : p.surfaceAlt
                                                      .withValues(alpha: 0.45),
                                            ),
                                            cells: List.generate(r.length, (ci) {
                                              final isNum = ci <
                                                      displayData
                                                          .headers.length &&
                                                  _isNumericHeader(
                                                      displayData.headers[ci]);
                                              return DataCell(
                                                Text(
                                                  r[ci],
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: isNum
                                                        ? FontWeight.w800
                                                        : FontWeight.w600,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                              );
                                            }),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            )),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildChartBars(
      List<({String label, double value})> bars, PosPalette p) {
    final maxVal = bars.fold<double>(
        0.0, (m, b) => b.value > m ? b.value : m);
    if (maxVal <= 0) {
      return Center(
        child: Text(
          'Aucun chiffre d’affaires enregistré sur cette période.',
          style: TextStyle(color: p.textMuted),
        ),
      );
    }
    return ListView.separated(
      itemCount: bars.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final b = bars[i];
        final ratio = (b.value / maxVal).clamp(0.0, 1.0);
        return Row(
          children: [
            SizedBox(
              width: 130,
              child: Text(
                b.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  height: 22,
                  color: p.surfaceAlt,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: ratio,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [p.primary, const Color(0xFF0EA5E9)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 95,
              child: Text(
                '${b.value.toStringAsFixed(0)} MRU',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: p.primary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
