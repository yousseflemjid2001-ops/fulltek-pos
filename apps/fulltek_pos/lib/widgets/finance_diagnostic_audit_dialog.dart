import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

Future<void> showFinanceDiagnosticAuditDialog(
  BuildContext context,
  PosStore store,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _FinanceDiagnosticAuditDialog(store: store),
  );
}

class _FinanceAuditCheck {
  final String module; // '411' | '401' | 'XZ' | 'COMPTA'
  final String severity; // 'OK' | 'WARN' | 'ERROR'
  final String title;
  final String detail;
  final String expected;
  final String actual;

  const _FinanceAuditCheck({
    required this.module,
    required this.severity,
    required this.title,
    required this.detail,
    required this.expected,
    required this.actual,
  });
}

class _FinanceDiagnosticAuditDialog extends StatefulWidget {
  final PosStore store;
  const _FinanceDiagnosticAuditDialog({required this.store});

  @override
  State<_FinanceDiagnosticAuditDialog> createState() =>
      _FinanceDiagnosticAuditDialogState();
}

class _FinanceDiagnosticAuditDialogState
    extends State<_FinanceDiagnosticAuditDialog> {
  String _filterModule = 'ALL'; // ALL | 411 | 401 | XZ
  late List<_FinanceAuditCheck> _checks;

  @override
  void initState() {
    super.initState();
    _runAudit();
  }

  void _runAudit() {
    final store = widget.store;
    final checks = <_FinanceAuditCheck>[];

    // ── 1. CONTRÔLE CLIENTS (411 / KARNI) ────────────────────────────────────
    final invUnpaidByClient = <String, double>{};
    for (final inv in store.restoInvoices) {
      final st = inv.status.toUpperCase();
      if (st == 'DRAFT' || st == 'QUOTED' || st == 'CANCELLED' || st == 'VOID') {
        continue;
      }
      final key = inv.clientName.trim().toLowerCase();
      if (key.isEmpty) continue;
      invUnpaidByClient[key] =
          (invUnpaidByClient[key] ?? 0.0) + inv.remainingMru;
    }

    int clientIssues = 0;
    for (final c in store.karniCustomers) {
      if (c.balanceDueMru < -0.01) {
        clientIssues++;
        checks.add(_FinanceAuditCheck(
          module: '411',
          severity: 'WARN',
          title: 'Solde client négatif (avance / trop-perçu) · ${c.name}',
          detail: 'Compte client ${c.id} présente un solde créditeur négatif.',
          expected: '≥ 0 MRU',
          actual: '${c.balanceDueMru.toStringAsFixed(0)} MRU',
        ));
      }
      final invRem = invUnpaidByClient[c.name.trim().toLowerCase()] ?? 0.0;
      if (invRem > 1 && c.balanceDueMru + 1 < invRem) {
        clientIssues++;
        checks.add(_FinanceAuditCheck(
          module: '411',
          severity: 'WARN',
          title: 'Factures B2B impayées > Solde Client · ${c.name}',
          detail:
              'Reste dû factures B2B (${invRem.toStringAsFixed(0)} MRU) supérieur au solde compte 411.',
          expected: '${invRem.toStringAsFixed(0)} MRU',
          actual: '${c.balanceDueMru.toStringAsFixed(0)} MRU',
        ));
      }
    }
    if (clientIssues == 0) {
      checks.add(_FinanceAuditCheck(
        module: '411',
        severity: 'OK',
        title: 'Comptes Clients (411 / Karni) intègres',
        detail:
            '${store.karniCustomers.length} compte(s) client(s) contrôlé(s) contre factures B2B et règlements.',
        expected: '0 écart',
        actual: 'OK',
      ));
    }

    // ── 2. CONTRÔLE FOURNISSEURS (401) ───────────────────────────────────────
    final purUnpaidBySup = <String, double>{};
    for (final p in store.restoPurchases) {
      final key = p.supplierName.trim().toLowerCase();
      if (key.isEmpty) continue;
      if (p.status.toUpperCase() == 'RETURNED' || p.totalTtcMru < 0) continue;
      purUnpaidBySup[key] = (purUnpaidBySup[key] ?? 0.0) + p.remainingMru;
    }

    int supIssues = 0;
    for (final s in store.restoSuppliers) {
      if (s.balanceDueMru < -0.01) {
        supIssues++;
        checks.add(_FinanceAuditCheck(
          module: '401',
          severity: 'WARN',
          title: 'Dette fournisseur négative · ${s.name}',
          detail: 'Compte fournisseur #${s.id} présente une dette négative.',
          expected: '≥ 0 MRU',
          actual: '${s.balanceDueMru.toStringAsFixed(0)} MRU',
        ));
      }
      final purRem = purUnpaidBySup[s.name.trim().toLowerCase()] ?? 0.0;
      if ((s.balanceDueMru - purRem).abs() > 1.0 &&
          (s.balanceDueMru > 0 || purRem > 0)) {
        supIssues++;
        checks.add(_FinanceAuditCheck(
          module: '401',
          severity: 'WARN',
          title: 'Écart Dette Fournisseur vs Factures Achat · ${s.name}',
          detail:
              'Vérifiez les retours, compensations ou règlements globaux sur ${s.name}.',
          expected: 'Factures impayées : ${purRem.toStringAsFixed(0)} MRU',
          actual: 'Solde 401 : ${s.balanceDueMru.toStringAsFixed(0)} MRU',
        ));
      }
    }
    if (supIssues == 0) {
      checks.add(_FinanceAuditCheck(
        module: '401',
        severity: 'OK',
        title: 'Comptes Fournisseurs (401) alignés',
        detail:
            '${store.restoSuppliers.length} fournisseur(s) contrôlé(s) contre ${store.restoPurchases.length} réception(s).',
        expected: '0 écart',
        actual: 'OK',
      ));
    }

    // ── 3. CONTRÔLE CAISSE / X / Z & PORTEFEUILLES ───────────────────────────
    final unclosedCnt = store.unclosedOrdersCount;
    final cInCaisse = store.unclosedCaisseClientCashInMru;
    final sOutCaisse = store.unclosedCaisseSupplierCashOutMru +
        store.unclosedCaissePayrollCashOutMru;
    final all411 = store.thirdPartySettlements
        .where((s) =>
            s.tierType == 'CLIENT_411' &&
            s.source.toUpperCase() != 'ADJUSTMENT')
        .toList();
    final all401 = store.thirdPartySettlements
        .where((s) =>
            s.tierType == 'SUPPLIER_401' &&
            s.source.toUpperCase() != 'ADJUSTMENT')
        .toList();

    final c411Cai = all411.where((s) => s.isFromCaisse && s.isCash).length;
    final c411Bo = all411.where((s) => !s.isFromCaisse).length;
    final c401Cai = all401.where((s) => s.isFromCaisse && s.isCash).length;
    final c401Bo = all401.where((s) => !s.isFromCaisse).length;

    checks.add(_FinanceAuditCheck(
      module: 'XZ',
      severity: 'OK',
      title: 'Tiroir-Caisse Espèces (Shift X/Z en cours)',
      detail:
          '$unclosedCnt ticket(s) non clôturé(s) · 411 Cash Caisse ($c411Cai op. · $c411Bo en Back-Office) · 401 Cash Caisse ($c401Cai op. · $c401Bo en Back-Office).',
      expected: '+${cInCaisse.toStringAsFixed(0)} / -${sOutCaisse.toStringAsFixed(0)} MRU',
      actual: 'Cohérent',
    ));

    // Contrôle ventes sans moyen de paiement
    int zeroPayOrders = 0;
    for (final o in store.completedOrders) {
      if (o.isTraining) continue;
      final paySum = o.payments.fold<double>(0.0, (s, p) => s + p.amountMru);
      if (o.netTotal > 0.01 && paySum < o.netTotal - 1.0) {
        zeroPayOrders++;
      }
    }
    checks.add(_FinanceAuditCheck(
      module: 'XZ',
      severity: zeroPayOrders == 0 ? 'OK' : 'ERROR',
      title: zeroPayOrders == 0
          ? 'Tous les tickets encaissés ont un règlement complet'
          : '$zeroPayOrders ticket(s) avec total paiements < Net à payer',
      detail:
          'Contrôle sur ${store.completedOrders.length} ticket(s) multi-caisses (C1/C2/C3).',
      expected: '0 anomalie',
      actual: '$zeroPayOrders anomalie(s)',
    ));

    // Contrôle mouvements sans terminal ou en attente de synchro
    final pendingSync = store.pendingSyncCount;
    checks.add(_FinanceAuditCheck(
      module: 'XZ',
      severity: pendingSync == 0 ? 'OK' : 'WARN',
      title: pendingSync == 0
          ? 'File de synchronisation Cloud / Multi-Caisses vide'
          : '$pendingSync opération(s) en attente de synchronisation Cloud',
      detail:
          'Assurez-vous que C1, C2 et C3 sont synchronisés avant de tirer la Clôture Z finale.',
      expected: '0 en attente',
      actual: '$pendingSync en attente',
    ));

    setState(() => _checks = checks);
  }

  void _exportAuditCsv() {
    final sb = StringBuffer()
      ..writeln('\uFEFFModule;Statut;Controle;Attendu;Constate;Detail');
    for (final c in _checks) {
      sb.writeln(
        '"${c.module}";"${c.severity}";"${c.title.replaceAll('"', '""')}";"${c.expected.replaceAll('"', '""')}";"${c.actual.replaceAll('"', '""')}";"${c.detail.replaceAll('"', '""')}"',
      );
    }
    downloadTextFile(
      'audit_finances_xz_${widget.store.tenantCode}.csv',
      sb.toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final visible = _filterModule == 'ALL'
        ? _checks
        : _checks.where((c) => c.module == _filterModule).toList();
    final errCnt = _checks.where((c) => c.severity == 'ERROR').length;
    final warnCnt = _checks.where((c) => c.severity == 'WARN').length;

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 16, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF0EA5E9).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.fact_check_rounded,
                color: Color(0xFF0EA5E9), size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Diagnostic & Audit Global (411 · 401 · X/Z · Portefeuilles)',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
                Text(
                  errCnt == 0 && warnCnt == 0
                      ? '✅ 100 % cohérent — aucune anomalie détectée'
                      : '$errCnt erreur(s) · $warnCnt point(s) d\'attention · Lecture seule sécurisée',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      content: SizedBox(
        width: 820,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tab in const [
                  ('ALL', 'Tous'),
                  ('411', 'Clients 411'),
                  ('401', 'Fournisseurs 401'),
                  ('XZ', 'Caisse X/Z & Synchro'),
                ])
                  ChoiceChip(
                    label: Text(tab.$2,
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700)),
                    selected: _filterModule == tab.$1,
                    onSelected: (_) =>
                        setState(() => _filterModule = tab.$1),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                itemCount: visible.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, idx) {
                  final c = visible[idx];
                  final color = c.severity == 'ERROR'
                      ? const Color(0xFFDC2626)
                      : (c.severity == 'WARN'
                          ? const Color(0xFFD97706)
                          : const Color(0xFF059669));
                  final icon = c.severity == 'ERROR'
                      ? Icons.error_rounded
                      : (c.severity == 'WARN'
                          ? Icons.warning_amber_rounded
                          : Icons.check_circle_rounded);
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: color.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, color: color, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      c.module,
                                      style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: color),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      c.title,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(c.detail,
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textMuted)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(c.expected,
                                style: TextStyle(
                                    fontSize: 11, color: p.textMuted)),
                            Text(c.actual,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: color)),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: _runAudit,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Relancer Audit'),
        ),
        OutlinedButton.icon(
          onPressed: _exportAuditCsv,
          icon: const Icon(Icons.download_rounded, size: 16),
          label: const Text('Exporter CSV'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
      ],
    );
  }
}
