import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

Future<void> showStockDiagnosticRepairDialog(
  BuildContext context,
  PosStore store,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _StockDiagnosticRepairDialog(store: store),
  );
}

class _StockDiagnosticRepairDialog extends StatefulWidget {
  final PosStore store;
  const _StockDiagnosticRepairDialog({required this.store});

  @override
  State<_StockDiagnosticRepairDialog> createState() =>
      _StockDiagnosticRepairDialogState();
}

class _StockDiagnosticRepairDialogState
    extends State<_StockDiagnosticRepairDialog> {
  int _tabIndex = 0; // 0 = Simulation (Dry-Run), 1 = Journal d'Audit
  String _search = '';
  late List<MarketStockDiscrepancy> _discrepancies;
  final Set<String> _selectedArticleIds = <String>{};
  final TextEditingController _reasonCtrl = TextEditingController(
    text: 'Alignement contrôlé Stock / Mouvements (Dry-Run)',
  );
  bool _isApplying = false;
  MarketStockRepairAudit? _lastAppliedAudit;

  @override
  void initState() {
    super.initState();
    _runDryRunSimulation();
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _runDryRunSimulation() {
    final found = widget.store.market.diagnoseStockDiscrepancies();
    setState(() {
      _discrepancies = found;
      _selectedArticleIds
        ..clear()
        ..addAll(found.map((e) => e.articleId));
    });
  }

  String _fmtQty(double v, bool weighed) =>
      v.toStringAsFixed(weighed ? 3 : 0);

  void _exportSimulationCsv(List<MarketStockDiscrepancy> list) {
    final sb = StringBuffer()
      ..writeln(
          '\uFEFFSKU;Code-Barres;Designation;Unite;Stock Actuel;Stock Initial/Ancrage;Somme Mouvements;Stock Reel Attendu;Ecart;Cause Probable');
    for (final d in list) {
      final dec = d.isWeighed ? 3 : 0;
      sb.writeln(
          '"${d.sku}";"${d.barcode}";"${d.articleName.replaceAll('"', '""')}";"${d.unit}";${d.currentStock.toStringAsFixed(dec)};${d.anchorOrOpeningStock.toStringAsFixed(dec)};${d.netMovementsDelta.toStringAsFixed(dec)};${d.expectedStock.toStringAsFixed(dec)};${d.diff.toStringAsFixed(dec)};"${d.probableCause.replaceAll('"', '""')}"');
    }
    downloadTextFile(
      'diagnostic_stock_dryrun_${widget.store.tenantCode}.csv',
      sb.toString(),
    );
  }

  void _exportAuditBackupJson(MarketStockRepairAudit audit) {
    final pretty = const JsonEncoder.withIndent('  ').convert({
      'tenantCode': widget.store.tenantCode,
      ...audit.toJson(),
    });
    downloadTextFile(
      'audit_reparation_stock_${widget.store.tenantCode}_${audit.repairUid}.json',
      pretty,
    );
  }

  Future<void> _confirmAndApplyRepair(
      List<MarketStockDiscrepancy> visible) async {
    final toRepair = _discrepancies
        .where((d) => _selectedArticleIds.contains(d.articleId))
        .toList();
    if (toRepair.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c2) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.verified_user_rounded, color: Color(0xFF059669)),
            SizedBox(width: 8),
            Expanded(
              child: Text('Confirmer la Réparation Contrôlée & Sauvegarde'),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Vous êtes sur le point de réaligner ${toRepair.length} article(s) sur leur stock réel calculé :',
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF059669).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: const Color(0xFF059669).withValues(alpha: 0.3)),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('🛡️ Garanties professionnelles appliquées :',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 12)),
                    SizedBox(height: 4),
                    Text(
                        '• Sauvegarde automatique Avant / Après (Locale + SQLite Cloud)',
                        style: TextStyle(fontSize: 11.5)),
                    Text(
                        '• Aucun impact sur les autres articles ni sur les autres clients',
                        style: TextStyle(fontSize: 11.5)),
                    Text(
                        '• Propagation immédiate Delta Cloud + Relais LAN (C1 / C2 / C3)',
                        style: TextStyle(fontSize: 11.5)),
                    Text(
                        '• Enregistrement permanent dans le Journal d\'Audit',
                        style: TextStyle(fontSize: 11.5)),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c2).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF059669)),
            onPressed: () => Navigator.of(c2).pop(true),
            icon: const Icon(Icons.build_circle_rounded, size: 17),
            label: Text('Sauvegarder & Réparer (${toRepair.length})'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _isApplying = true);

    final actor = widget.store.currentStaff?.name ?? 'Gérant';
    final audit = widget.store.market.applyAuditedStockRepair(
      selected: toRepair,
      actor: actor,
      reason: _reasonCtrl.text.trim(),
    );

    if (audit != null) {
      unawaited(widget.store.pushCloudStockRepairAudit(audit));
      unawaited(widget.store.pushMarketCloudState());
      unawaited(widget.store.pushLanRelayState());
    }

    if (!mounted) return;
    setState(() {
      _isApplying = false;
      _lastAppliedAudit = audit;
    });
    _runDryRunSimulation();

    if (audit != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF059669),
          content: Text(
            '✅ ${audit.items.length} article(s) réparé(s) et sauvegardé(s) (${audit.repairUid}).',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final mkt = widget.store.market;
    final q = _search.trim().toLowerCase();
    final visible = q.isEmpty
        ? _discrepancies
        : _discrepancies
            .where((d) =>
                d.articleName.toLowerCase().contains(q) ||
                d.sku.toLowerCase().contains(q) ||
                d.barcode.toLowerCase().contains(q) ||
                d.probableCause.toLowerCase().contains(q))
            .toList();

    final selectedCount = _discrepancies
        .where((d) => _selectedArticleIds.contains(d.articleId))
        .length;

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
            child: const Icon(Icons.health_and_safety_rounded,
                color: Color(0xFF0EA5E9), size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Diagnostic & Réparation de Stock (Dry-Run)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                Text(
                  '${mkt.articles.length} articles analysés · ${mkt.movements.length} mouvements · Zéro modification sans validation',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ],
            ),
          ),
          SegmentedButton<int>(
            segments: [
              ButtonSegment(
                value: 0,
                icon: const Icon(Icons.science_rounded, size: 16),
                label: Text('Simulation (${_discrepancies.length})',
                    style: const TextStyle(fontSize: 11.5)),
              ),
              ButtonSegment(
                value: 1,
                icon: const Icon(Icons.history_edu_rounded, size: 16),
                label: Text('Audit (${mkt.stockRepairAudits.length})',
                    style: const TextStyle(fontSize: 11.5)),
              ),
            ],
            selected: {_tabIndex},
            onSelectionChanged: (s) => setState(() => _tabIndex = s.first),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Fermer',
            onPressed: _isApplying ? null : () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      content: SizedBox(
        width: 880,
        height: 520,
        child: _tabIndex == 0
            ? _buildSimulationTab(p, visible, selectedCount)
            : _buildAuditTab(p, mkt.stockRepairAudits),
      ),
      actions: _tabIndex == 0
          ? [
              OutlinedButton.icon(
                onPressed: _isApplying ? null : _runDryRunSimulation,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Relancer Simulation'),
              ),
              if (_discrepancies.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: _isApplying
                      ? null
                      : () => _exportSimulationCsv(_discrepancies),
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text('Exporter Aperçu CSV'),
                ),
              if (_lastAppliedAudit != null)
                OutlinedButton.icon(
                  onPressed: () => _exportAuditBackupJson(_lastAppliedAudit!),
                  icon: const Icon(Icons.save_alt_rounded, size: 16),
                  label: Text(
                      'Télécharger Sauvegarde (${_lastAppliedAudit!.repairUid})'),
                ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                ),
                onPressed: (_isApplying || selectedCount == 0)
                    ? null
                    : () => _confirmAndApplyRepair(visible),
                icon: _isApplying
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.verified_rounded, size: 17),
                label: Text(
                  selectedCount > 0
                      ? 'Sauvegarder & Réparer ($selectedCount article(s))'
                      : 'Aucune anomalie à réparer',
                ),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Fermer'),
              ),
            ],
    );
  }

  Widget _buildSimulationTab(
    PosPalette p,
    List<MarketStockDiscrepancy> visible,
    int selectedCount,
  ) {
    if (_discrepancies.isEmpty) {
      return Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF059669).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: const Color(0xFF059669).withValues(alpha: 0.3)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle_rounded,
                  color: Color(0xFF059669), size: 48),
              const SizedBox(height: 10),
              const Text(
                '100 % Intègre — Aucune anomalie de stock détectée',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Tous les articles suivis correspondent exactement à leur stock initial + historique des mouvements.',
                style: TextStyle(fontSize: 12.5, color: p.textMuted),
                textAlign: TextAlign.center,
              ),
              if (_lastAppliedAudit != null) ...[
                const SizedBox(height: 14),
                Text(
                  'Dernière réparation effectuée : ${_lastAppliedAudit!.repairUid} (${_lastAppliedAudit!.items.length} article(s))',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF059669)),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final allVisibleSelected = visible.isNotEmpty &&
        visible.every((d) => _selectedArticleIds.contains(d.articleId));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: SizedBox(
                height: 36,
                child: TextField(
                  onChanged: (v) => setState(() => _search = v),
                  decoration: const InputDecoration(
                    hintText:
                        'Filtrer par désignation, SKU, code-barres (ex: 4003514008544)…',
                    prefixIcon: Icon(Icons.search_rounded, size: 17),
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller: _reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Motif d\'audit',
                    prefixIcon: Icon(Icons.edit_note_rounded, size: 17),
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: () {
                setState(() {
                  if (allVisibleSelected) {
                    for (final d in visible) {
                      _selectedArticleIds.remove(d.articleId);
                    }
                  } else {
                    for (final d in visible) {
                      _selectedArticleIds.add(d.articleId);
                    }
                  }
                });
              },
              icon: Icon(
                allVisibleSelected
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 17,
              ),
              label: Text(allVisibleSelected ? 'Tout décocher' : 'Tout cocher',
                  style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: ListView.separated(
              itemCount: visible.length,
              separatorBuilder: (_, __) => Divider(height: 1, color: p.border),
              itemBuilder: (_, idx) {
                final d = visible[idx];
                final checked = _selectedArticleIds.contains(d.articleId);
                final isOver = d.diff > 0;
                return CheckboxListTile(
                  value: checked,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        _selectedArticleIds.add(d.articleId);
                      } else {
                        _selectedArticleIds.remove(d.articleId);
                      }
                    });
                  },
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          d.articleName,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 13),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Affiché : ${_fmtQty(d.currentStock, d.isWeighed)} ${d.unit}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.redAccent,
                          ),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(Icons.arrow_forward_rounded, size: 15),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF059669).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Réel : ${_fmtQty(d.expectedStock, d.isWeighed)} ${d.unit}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF059669),
                          ),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '${d.sku}${d.barcode.isNotEmpty ? ' · CB: ${d.barcode}' : ''} · '
                      'Initial/Ancrage: ${_fmtQty(d.anchorOrOpeningStock, d.isWeighed)} + '
                      'Σ Mouvements (${d.movementCount}): ${d.netMovementsDelta >= 0 ? '+' : ''}${_fmtQty(d.netMovementsDelta, d.isWeighed)} · '
                      'Écart: ${isOver ? '+' : ''}${_fmtQty(d.diff, d.isWeighed)} ${d.unit}\n'
                      '⚠️ ${d.probableCause}',
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAuditTab(
      PosPalette p, List<MarketStockRepairAudit> audits) {
    if (audits.isEmpty) {
      return Center(
        child: Text(
          'Aucune réparation enregistrée dans le journal d\'audit pour le moment.',
          style: TextStyle(color: p.textMuted, fontSize: 13),
        ),
      );
    }
    return ListView.separated(
      itemCount: audits.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final a = audits[idx];
        final dt = a.createdAt.toLocal().toString().substring(0, 16);
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.verified_user_rounded,
                      size: 17, color: Color(0xFF059669)),
                  const SizedBox(width: 6),
                  Text(
                    '${a.repairUid} · $dt · par ${a.actor}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => _exportAuditBackupJson(a),
                    icon: const Icon(Icons.download_rounded, size: 14),
                    label: const Text('JSON Avant/Après',
                        style: TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text('Motif : ${a.reason}',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              const SizedBox(height: 6),
              ...a.items.take(8).map((it) => Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '• ${it.articleName} (${it.sku}${it.barcode.isNotEmpty ? ' · ${it.barcode}' : ''}) : '
                      '${it.stockBefore.toStringAsFixed(0)} → ${it.stockAfter.toStringAsFixed(0)} ${it.unit} '
                      '(${it.deltaApplied >= 0 ? '+' : ''}${it.deltaApplied.toStringAsFixed(0)}) — ${it.cause}',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  )),
              if (a.items.length > 8)
                Text('… et ${a.items.length - 8} autre(s) article(s)',
                    style: TextStyle(fontSize: 11, color: p.textMuted)),
            ],
          ),
        );
      },
    );
  }
}
