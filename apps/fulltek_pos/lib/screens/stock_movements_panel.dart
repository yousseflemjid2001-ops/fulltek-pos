import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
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

/// Consultation des Mouvements de Stock (Entrées, Retours Fournisseurs, Pertes) + Saisie Retour Fournisseur.
class StockMovementsPanel extends StatefulWidget {
  final PosStore store;
  const StockMovementsPanel({super.key, required this.store});

  @override
  State<StockMovementsPanel> createState() => _StockMovementsPanelState();
}

class _StockMovementsPanelState extends State<StockMovementsPanel> {
  final List<_SupplierReturnRecord> _returns = [];
  String _filterType = 'ALL'; // ALL | ENTREE | RETOUR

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

  Future<void> _openSupplierReturnDialog() async {
    final store = widget.store;
    if (store.ingredients.isEmpty) return;
    String supplierName = store.restoSuppliers.isNotEmpty
        ? store.restoSuppliers.first.name
        : 'Fournisseur';
    Ingredient selectedIng = store.ingredients.first;
    final qtyCtrl = TextEditingController(text: '1');
    final costCtrl =
        TextEditingController(text: selectedIng.pmpCostMru.toStringAsFixed(0));
    final reasonCtrl = TextEditingController(text: 'Produit non conforme / Périmé');
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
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
                        if (v != null) setD(() => supplierName = v);
                      },
                    ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: selectedIng.id,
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
                      final f =
                          store.ingredients.where((i) => i.id == id).firstOrNull;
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
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Quantité (${selectedIng.unit}) *',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: costCtrl,
                          keyboardType: TextInputType.number,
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
                final q = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                final c = double.tryParse(costCtrl.text.trim()) ?? 0;
                if (q <= 0) {
                  setD(() => err = 'Quantité > 0 requise.');
                  return;
                }
                final now = DateTime.now();
                final dStr =
                    '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
                final rec = _SupplierReturnRecord(
                  id: 'RET-${now.millisecondsSinceEpoch % 1000000}',
                  date: dStr,
                  supplierName: supplierName,
                  ingredientName: selectedIng.nameFr,
                  unit: selectedIng.unit,
                  qty: q,
                  unitCostMru: c,
                  reason: reasonCtrl.text.trim(),
                );
                // Deduct returned qty from stock cleanly
                final nextStock =
                    (selectedIng.currentStock - q).clamp(0.0, 9999999.0);
                await store.updateIngredient(
                  id: selectedIng.id,
                  nameFr: selectedIng.nameFr,
                  nameAr: selectedIng.nameAr,
                  barcode: selectedIng.barcode,
                  unit: selectedIng.unit,
                  currentStock: nextStock,
                  minThreshold: selectedIng.minStock,
                  pmpCostMru: selectedIng.pmpCostMru,
                );
                setState(() => _returns.insert(0, rec));
                _save();
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
            ),
          ],
        ),
      ),
    );
    qtyCtrl.dispose();
    costCtrl.dispose();
    reasonCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);

    final moves = <({
      String type,
      String date,
      String doc,
      String party,
      String item,
      double qty,
      String unit,
      double totalMru,
    })>[];

    for (final pur in store.restoPurchases) {
      if (pur.items.isEmpty) {
        moves.add((
          type: 'ENTREE',
          date: pur.docDate,
          doc: pur.docNumber,
          party: pur.supplierName,
          item: 'Réception globale',
          qty: 1,
          unit: 'lot',
          totalMru: pur.totalTtcMru,
        ));
      } else {
        for (final l in pur.items) {
          moves.add((
            type: 'ENTREE',
            date: pur.docDate,
            doc: pur.docNumber,
            party: pur.supplierName,
            item: l.name,
            qty: l.qty,
            unit: l.unit,
            totalMru: l.lineTotalMru,
          ));
        }
      }
    }
    for (final r in _returns) {
      moves.add((
        type: 'RETOUR',
        date: r.date,
        doc: r.id,
        party: r.supplierName,
        item: '${r.ingredientName} (${r.reason})',
        qty: r.qty,
        unit: r.unit,
        totalMru: r.totalMru,
      ));
    }
    moves.sort((a, b) => b.date.compareTo(a.date));

    final visible = _filterType == 'ALL'
        ? moves
        : moves.where((m) => m.type == _filterType).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: Text('Tous (${moves.length})'),
                  selected: _filterType == 'ALL',
                  onSelected: (_) => setState(() => _filterType = 'ALL'),
                ),
                ChoiceChip(
                  label: Text(
                      '📥 Entrées Stock (${moves.where((m) => m.type == 'ENTREE').length})'),
                  selected: _filterType == 'ENTREE',
                  onSelected: (_) => setState(() => _filterType = 'ENTREE'),
                ),
                ChoiceChip(
                  label: Text('↩️ Retours Fournisseurs (${_returns.length})'),
                  selected: _filterType == 'RETOUR',
                  onSelected: (_) => setState(() => _filterType = 'RETOUR'),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.assignment_return_rounded, size: 16),
                  label: const Text('↩️ Nouveau Retour Fournisseur',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  onPressed: _openSupplierReturnDialog,
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.table_chart_rounded, size: 15),
                  label: const Text('Excel/CSV',
                      style:
                          TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                  onPressed: () {
                    final sb = StringBuffer()
                      ..writeln(
                          '\uFEFFType;Date;Piece;Fournisseur;Marchandise;Quantite;Unite;Montant (MRU)');
                    for (final m in visible) {
                      sb.writeln(
                          '"${m.type}";"${m.date}";"${m.doc}";"${m.party}";"${m.item.replaceAll('"', '""')}";${m.qty};"${m.unit}";${m.totalMru.toStringAsFixed(0)}');
                    }
                    downloadTextFile(
                        'mouvements_stock_${store.tenantCode}.csv',
                        sb.toString());
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text('Aucun mouvement de stock enregistré.',
                      style: TextStyle(color: p.textMuted)),
                )
              : ListView.separated(
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final m = visible[i];
                    final isRet = m.type == 'RETOUR';
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: isRet
                                ? p.warning.withValues(alpha: 0.45)
                                : p.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isRet
                                ? Icons.assignment_return_rounded
                                : Icons.move_to_inbox_rounded,
                            color: isRet ? p.warning : p.success,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${isRet ? 'RETOUR' : 'ENTRÉE'} · ${m.item}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13),
                                ),
                                Text(
                                  '${m.date} · ${m.doc} · ${m.party}',
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textMuted),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '${isRet ? '-' : '+'}${m.qty.toStringAsFixed(1)} ${m.unit}',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              color: isRet ? p.warning : p.success,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Text(
                            '${m.totalMru.toStringAsFixed(0)} MRU',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
