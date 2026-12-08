import 'dart:async';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

/// Centre d'Observation Live Super-Admin (Lecture seule sécurisée) :
/// Permet d'observer en temps réel toutes les transactions caisse, clôtures Z,
/// achats fournisseurs, charges, factures B2B et mouchard d'audit d'un client.
class TenantLiveObserverScreen extends StatefulWidget {
  final TenantStore store;

  const TenantLiveObserverScreen({
    super.key,
    required this.store,
  });

  @override
  State<TenantLiveObserverScreen> createState() =>
      _TenantLiveObserverScreenState();
}

class _TenantLiveObserverScreenState extends State<TenantLiveObserverScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  String _period = 'today'; // today | yesterday | 7d | 30d | all
  String _query = '';
  bool _autoRefresh = true;
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _data;
  DateTime? _lastFetchedAt;
  Timer? _pollTimer;

  static const _periods = <(String, String)>[
    ('today', 'Aujourd\'hui'),
    ('yesterday', 'Hier'),
    ('7d', '7 jours'),
    ('30d', '30 jours'),
    ('all', 'Tout'),
  ];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _load(showSpinner: true);
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && _autoRefresh) {
        _load(showSpinner: false);
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = false}) async {
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final key = '${widget.store.id}';
    final res = await ApiService.fetchTenantActivity(key, period: _period);
    if (!mounted) return;
    if (!res.ok || res.data == null) {
      setState(() {
        _loading = false;
        _error = res.error ?? 'Impossible de charger les opérations live.';
      });
      return;
    }
    setState(() {
      _loading = false;
      _error = null;
      _data = res.data;
      _lastFetchedAt = DateTime.now();
    });
  }

  String _fmtMru(num v) {
    final s = v.round().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final pos = s.length - i;
      buf.write(s[i]);
      if (pos > 1 && pos % 3 == 1 && s[i] != '-') buf.write(' ');
    }
    return '${buf.toString()} MRU';
  }

  String _fmtShortTime(String raw) {
    if (raw.length >= 16) return raw.substring(5, 16).replaceAll('T', ' ');
    return raw;
  }

  Color _payColor(String m) {
    final l = m.toLowerCase();
    if (l.contains('bankily')) return const Color(0xFF10B981);
    if (l.contains('masr')) return const Color(0xFF38BDF8);
    if (l.contains('sedad')) return const Color(0xFFA78BFA);
    if (l.contains('karni')) return const Color(0xFFF59E0B);
    return const Color(0xFF22C55E);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final kpis = (_data?['kpis'] as Map?)?.cast<String, dynamic>() ?? const {};
    final orders = (_data?['orders'] as List?)?.whereType<Map>().toList() ?? const [];
    final closings = (_data?['closingsZ'] as List?)?.whereType<Map>().toList() ?? const [];
    final purchases = (_data?['purchases'] as List?)?.whereType<Map>().toList() ?? const [];
    final expenses = (_data?['expenses'] as List?)?.whereType<Map>().toList() ?? const [];
    final invoices = (_data?['invoices'] as List?)?.whereType<Map>().toList() ?? const [];
    final audits = (_data?['auditLogs'] as List?)?.whereType<Map>().toList() ?? const [];

    final lastAct = '${kpis['lastActivityAt'] ?? ''}';
    final isOnline = _isRecent(lastAct);

    final q = _query.trim().toLowerCase();
    final filteredOrders = orders.where((o) {
      if (q.isEmpty) return true;
      return '${o['orderCode']} ${o['cashierName']} ${o['tableName']} ${o['payMethod']} ${o['customerName']}'
          .toLowerCase()
          .contains(q);
    }).toList();
    final filteredAudits = audits.where((a) {
      if (q.isEmpty) return true;
      return '${a['actor']} ${a['title']} ${a['subtitle']} ${a['action']}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF071217),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B1C24),
        elevation: 0,
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isOnline ? const Color(0xFF10B981) : Colors.amber,
                boxShadow: [
                  BoxShadow(
                    color: (isOnline ? const Color(0xFF10B981) : Colors.amber)
                        .withValues(alpha: 0.7),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '👁️ Observation Live · ${s.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    '#${s.id} · ${s.city} · ${isOnline ? 'Caisse active 🟢' : 'Dernière activité : ${lastAct.isEmpty ? 'Aucune' : _fmtShortTime(lastAct)}'} · Lecture seule',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: FTColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Tooltip(
            message: 'Actualisation automatique toutes les 15s',
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() => _autoRefresh = !_autoRefresh),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _autoRefresh
                      ? const Color(0xFF10B981).withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _autoRefresh
                        ? const Color(0xFF10B981)
                        : Colors.white24,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _autoRefresh ? Icons.sensors_rounded : Icons.pause_circle_outline,
                      size: 15,
                      color: _autoRefresh ? const Color(0xFF10B981) : Colors.white70,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _autoRefresh ? 'LIVE 15s' : 'PAUSE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: _autoRefresh ? const Color(0xFF10B981) : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Actualiser maintenant',
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: () => _load(showSpinner: true),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          // Filter bar + search
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1C24),
              border: Border(
                bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
              ),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _periods.map((item) {
                    final sel = _period == item.$1;
                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        setState(() => _period = item.$1);
                        _load(showSpinner: true);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 13, vertical: 7),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: sel
                              ? const Color(0xFF10B981)
                              : Colors.white.withValues(alpha: 0.06),
                          border: Border.all(
                            color: sel
                                ? const Color(0xFF10B981)
                                : Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: Text(
                          item.$2,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: sel ? const Color(0xFF04130D) : Colors.white70,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                SizedBox(
                  width: 260,
                  height: 36,
                  child: TextField(
                    style: const TextStyle(color: Colors.white, fontSize: 12.5),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.06),
                      hintText: 'Filtrer ticket, caissier, wallet...',
                      hintStyle: const TextStyle(color: FTColors.muted, fontSize: 12),
                      prefixIcon: const Icon(Icons.search_rounded,
                          size: 17, color: FTColors.muted),
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide:
                            BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide:
                            BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                      ),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              ],
            ),
          ),

          if (_loading && _data == null)
            const Expanded(
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFF10B981)),
              ),
            )
          else if (_error != null && _data == null)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded,
                        size: 44, color: Colors.redAccent),
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => _load(showSpinner: true),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Réessayer'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            // KPI Hero Strip
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: _buildKpiStrip(kpis),
            ),
            // Tabs
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: const Color(0xFF0E1F27),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: TabBar(
                controller: _tabCtrl,
                indicator: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.6)),
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                labelColor: const Color(0xFF10B981),
                unselectedLabelColor: Colors.white70,
                labelStyle:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                dividerColor: Colors.transparent,
                tabs: [
                  Tab(text: '⚡ Ventes (${filteredOrders.length})'),
                  Tab(text: '🔒 Clôtures Z (${closings.length})'),
                  Tab(
                      text:
                          '📦 Back-Office (${purchases.length + expenses.length + invoices.length})'),
                  Tab(text: '🛡️ Audit (${filteredAudits.length})'),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildOrdersTab(filteredOrders),
                  _buildClosingsTab(closings),
                  _buildBackOfficeTab(purchases, expenses, invoices),
                  _buildAuditTab(filteredAudits),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool _isRecent(String iso) {
    if (iso.isEmpty) return false;
    final dt = DateTime.tryParse(iso.replaceFirst(' ', 'T'));
    if (dt == null) return false;
    return DateTime.now().difference(dt).inMinutes.abs() <= 60;
  }

  Widget _buildKpiStrip(Map<String, dynamic> kpis) {
    final rev = (kpis['totalRevenueMru'] as num?) ?? 0;
    final cnt = (kpis['ordersCount'] as num?) ?? 0;
    final avg = (kpis['avgTicketMru'] as num?) ?? 0;
    final disc = (kpis['totalDiscountsMru'] as num?) ?? 0;
    final pur = (kpis['purchasesTotalMru'] as num?) ?? 0;
    final exp = (kpis['expensesTotalMru'] as num?) ?? 0;
    final byPay =
        (kpis['byPaymentMethod'] as Map?)?.cast<String, dynamic>() ?? const {};

    Widget card(String emoji, String title, String value, String sub, Color accent) {
      return Container(
        width: 220,
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: 0.16),
              const Color(0xFF0E1B22),
            ],
          ),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$emoji $title',
                style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white70)),
            const SizedBox(height: 4),
            Text(value,
                style: TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w900, color: accent)),
            const SizedBox(height: 2),
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: FTColors.muted)),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              card('💰', 'Chiffre d\'Affaires', _fmtMru(rev),
                  'Remises : ${_fmtMru(disc)}', const Color(0xFF10B981)),
              const SizedBox(width: 10),
              card('🧾', 'Tickets Caisse', '$cnt ticket(s)',
                  'Panier moyen : ${_fmtMru(avg)}', const Color(0xFF38BDF8)),
              const SizedBox(width: 10),
              card('📦', 'Achats & Charges', _fmtMru(pur + exp),
                  'Achats ${_fmtMru(pur)} · Charges ${_fmtMru(exp)}',
                  const Color(0xFFF59E0B)),
              const SizedBox(width: 10),
              card(
                  '🕒',
                  'Sync Live',
                  _lastFetchedAt == null
                      ? '—'
                      : '${_lastFetchedAt!.hour.toString().padLeft(2, '0')}:${_lastFetchedAt!.minute.toString().padLeft(2, '0')}:${_lastFetchedAt!.second.toString().padLeft(2, '0')}',
                  'Mise à jour temps réel',
                  const Color(0xFFA78BFA)),
            ],
          ),
        ),
        if (byPay.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: byPay.entries.map((e) {
              final c = _payColor(e.key);
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.withValues(alpha: 0.4)),
                ),
                child: Text(
                  '${e.key} : ${_fmtMru((e.value as num?) ?? 0)}',
                  style: TextStyle(
                      fontSize: 11.5, fontWeight: FontWeight.w800, color: c),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildOrdersTab(List<Map> orders) {
    if (orders.isEmpty) {
      return const Center(
        child: Text('Aucune vente enregistrée sur cette période.',
            style: TextStyle(color: FTColors.muted)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      itemCount: orders.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final o = orders[idx];
        final items = (o['items'] as List?)?.whereType<Map>().toList() ?? const [];
        final pm = '${o['payMethod'] ?? 'Cash'}';
        final col = _payColor(pm);
        final status = '${o['status'] ?? 'PAID'}';
        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0E1D25),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            iconColor: Colors.white70,
            collapsedIconColor: Colors.white54,
            leading: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: col.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: col.withValues(alpha: 0.45)),
              ),
              child: Text(
                pm,
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w900, color: col),
              ),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    '${o['orderCode']} · ${o['cashierName']}${'${o['tableName']}'.isNotEmpty ? ' · Table ${o['tableName']}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white),
                  ),
                ),
                Text(
                  _fmtMru((o['totalMru'] as num?) ?? 0),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF10B981),
                  ),
                ),
              ],
            ),
            subtitle: Text(
              '${_fmtShortTime('${o['createdAt']}')} · ${o['serviceMode']} · $status${'${o['customerName']}'.isNotEmpty ? ' · Client: ${o['customerName']}' : ''}',
              style: const TextStyle(fontSize: 11.5, color: FTColors.muted),
            ),
            children: [
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text('Détail lignes non transmis.',
                      style: TextStyle(fontSize: 12, color: FTColors.muted)),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    children: items
                        .map((it) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Text('${it['qty']}× ',
                                      style: const TextStyle(
                                          color: Color(0xFF38BDF8),
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12)),
                                  Expanded(
                                    child: Text('${it['name']}',
                                        style: const TextStyle(
                                            color: Colors.white70, fontSize: 12)),
                                  ),
                                  Text(
                                    _fmtMru(((it['qty'] as num?) ?? 1) *
                                        ((it['unitPriceMru'] as num?) ?? 0)),
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12),
                                  ),
                                ],
                              ),
                            ))
                        .toList(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildClosingsTab(List<Map> closings) {
    if (closings.isEmpty) {
      return const Center(
        child: Text('Aucune Clôture Z sur cette période.',
            style: TextStyle(color: FTColors.muted)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      itemCount: closings.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final z = closings[idx];
        final variance = ((z['varianceMru'] as num?) ?? 0).toDouble();
        final vColor = variance.abs() < 1
            ? const Color(0xFF10B981)
            : (variance < 0 ? Colors.redAccent : Colors.amber);
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0E1D25),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: vColor.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(Icons.lock_clock_rounded, color: vColor),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Clôture Z #${z['id']} · ${z['cashierName']}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: Colors.white),
                    ),
                    Text(
                      '${_fmtShortTime('${z['closedAt']}')} · Attendu: ${_fmtMru((z['expectedMru'] as num?) ?? 0)} · Compté: ${_fmtMru((z['countedMru'] as num?) ?? 0)} · Digital: ${_fmtMru((z['digitalMru'] as num?) ?? 0)}',
                      style: const TextStyle(fontSize: 11.5, color: FTColors.muted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: vColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Écart : ${variance >= 0 ? '+' : ''}${_fmtMru(variance)}',
                  style: TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 12, color: vColor),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBackOfficeTab(
      List<Map> purchases, List<Map> expenses, List<Map> invoices) {
    if (purchases.isEmpty && expenses.isEmpty && invoices.isEmpty) {
      return const Center(
        child: Text('Aucune opération Back-Office sur cette période.',
            style: TextStyle(color: FTColors.muted)),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      children: [
        if (purchases.isNotEmpty) ...[
          const Text('📦 Réceptions & Achats Fournisseurs',
              style: TextStyle(
                  color: Color(0xFF38BDF8),
                  fontWeight: FontWeight.w900,
                  fontSize: 13)),
          const SizedBox(height: 6),
          ...purchases.map((p) => _miniOpTile(
                title: '${p['docNumber']} · ${p['supplierName']}',
                subtitle: '${p['docDate']} · ${p['payMethod']} · ${p['status']}',
                amount: _fmtMru((p['totalTtcMru'] as num?) ?? 0),
                color: const Color(0xFF38BDF8),
              )),
          const SizedBox(height: 12),
        ],
        if (expenses.isNotEmpty) ...[
          const Text('💸 Charges & Dépenses',
              style: TextStyle(
                  color: Colors.amber,
                  fontWeight: FontWeight.w900,
                  fontSize: 13)),
          const SizedBox(height: 6),
          ...expenses.map((e) => _miniOpTile(
                title: '${e['category']} · ${e['label']}',
                subtitle: '${e['expenseDate']} · ${e['payMethod']}',
                amount: '- ${_fmtMru((e['amountMru'] as num?) ?? 0)}',
                color: Colors.amber,
              )),
          const SizedBox(height: 12),
        ],
        if (invoices.isNotEmpty) ...[
          const Text('📄 Factures, Devis & BL Clients',
              style: TextStyle(
                  color: Color(0xFF10B981),
                  fontWeight: FontWeight.w900,
                  fontSize: 13)),
          const SizedBox(height: 6),
          ...invoices.map((i) => _miniOpTile(
                title: '${i['docType']} ${i['docNumber']} · ${i['clientName']}',
                subtitle: '${i['docDate']} · ${i['status']} · ${i['payMethod']}',
                amount: _fmtMru((i['totalTtcMru'] as num?) ?? 0),
                color: const Color(0xFF10B981),
              )),
        ],
      ],
    );
  }

  Widget _miniOpTile({
    required String title,
    required String subtitle,
    required String amount,
    required Color color,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1D25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5)),
                Text(subtitle,
                    style: const TextStyle(color: FTColors.muted, fontSize: 11)),
              ],
            ),
          ),
          Text(amount,
              style: TextStyle(
                  color: color, fontWeight: FontWeight.w900, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _buildAuditTab(List<Map> audits) {
    if (audits.isEmpty) {
      return const Center(
        child: Text('Aucun événement d\'audit sur cette période.',
            style: TextStyle(color: FTColors.muted)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      itemCount: audits.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, idx) {
        final a = audits[idx];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF0E1D25),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
          ),
          child: Row(
            children: [
              const Icon(Icons.shield_outlined,
                  size: 18, color: Color(0xFFA78BFA)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${a['title']}',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5)),
                    Text(
                      '${a['subtitle']} · Par ${a['actor']}',
                      style: const TextStyle(color: FTColors.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Text(
                '${a['timeLabel'] ?? ''}'.isNotEmpty
                    ? '${a['timeLabel']}'
                    : _fmtShortTime('${a['createdAt']}'),
                style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w700),
              ),
            ],
          ),
        );
      },
    );
  }
}
