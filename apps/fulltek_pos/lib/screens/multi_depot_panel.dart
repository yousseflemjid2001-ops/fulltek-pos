import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _StockDepot {
  final String id;
  final String name;
  final String type; // CENTRAL | CUISINE | BAR | FROID | VENTE
  final bool isDefault;

  const _StockDepot({
    required this.id,
    required this.name,
    required this.type,
    this.isDefault = false,
  });

  String get iconEmoji => switch (type) {
        'CENTRAL' => '🏬',
        'CUISINE' => '🍳',
        'BAR' => '🥤',
        'FROID' => '❄️',
        _ => '🏪',
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'isDefault': isDefault,
      };

  factory _StockDepot.fromJson(Map<String, dynamic> m) => _StockDepot(
        id: '${m['id'] ?? ''}',
        name: '${m['name'] ?? ''}',
        type: '${m['type'] ?? 'CENTRAL'}',
        isDefault: m['isDefault'] == true,
      );
}

class _DepotTransfer {
  final String id; // TRF-001
  final String date; // YYYY-MM-DD HH:mm
  final String fromDepotId;
  final String fromDepotName;
  final String toDepotId;
  final String toDepotName;
  final String ingredientId;
  final String ingredientName;
  final String unit;
  final double qty;
  final double unitCostMru;
  final String note;
  final String staffName;

  const _DepotTransfer({
    required this.id,
    required this.date,
    required this.fromDepotId,
    required this.fromDepotName,
    required this.toDepotId,
    required this.toDepotName,
    required this.ingredientId,
    required this.ingredientName,
    required this.unit,
    required this.qty,
    required this.unitCostMru,
    required this.note,
    required this.staffName,
  });

  double get totalValueMru => qty * unitCostMru;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'fromDepotId': fromDepotId,
        'fromDepotName': fromDepotName,
        'toDepotId': toDepotId,
        'toDepotName': toDepotName,
        'ingredientId': ingredientId,
        'ingredientName': ingredientName,
        'unit': unit,
        'qty': qty,
        'unitCostMru': unitCostMru,
        'note': note,
        'staffName': staffName,
      };

  factory _DepotTransfer.fromJson(Map<String, dynamic> m) => _DepotTransfer(
        id: '${m['id'] ?? ''}',
        date: '${m['date'] ?? ''}',
        fromDepotId: '${m['fromDepotId'] ?? ''}',
        fromDepotName: '${m['fromDepotName'] ?? ''}',
        toDepotId: '${m['toDepotId'] ?? ''}',
        toDepotName: '${m['toDepotName'] ?? ''}',
        ingredientId: '${m['ingredientId'] ?? ''}',
        ingredientName: '${m['ingredientName'] ?? ''}',
        unit: '${m['unit'] ?? ''}',
        qty: ((m['qty'] ?? 0) as num).toDouble(),
        unitCostMru: ((m['unitCostMru'] ?? 0) as num).toDouble(),
        note: '${m['note'] ?? ''}',
        staffName: '${m['staffName'] ?? ''}',
      );
}

/// Gestion Multi-Dépôts (Dépôt Central, Cuisine, Bar, Chambre Froide, Succursales)
/// + Stock valorisé au PMP par dépôt + Transferts inter-dépôts avec Bons de Transfert PDF A4 & CSV.
class MultiDepotPanel extends StatefulWidget {
  final PosStore store;
  const MultiDepotPanel({super.key, required this.store});

  @override
  State<MultiDepotPanel> createState() => _MultiDepotPanelState();
}

class _MultiDepotPanelState extends State<MultiDepotPanel> {
  static const List<_StockDepot> _defaultDepots = [
    _StockDepot(
        id: 'DEP-CENTRAL',
        name: 'Dépôt Central / Économat',
        type: 'CENTRAL',
        isDefault: true),
    _StockDepot(
        id: 'DEP-CUISINE',
        name: 'Dépôt Cuisine',
        type: 'CUISINE',
        isDefault: true),
    _StockDepot(
        id: 'DEP-BAR',
        name: 'Dépôt Bar / Comptoir',
        type: 'BAR',
        isDefault: true),
  ];

  final List<_StockDepot> _depots = [];
  // depotId -> { ingredientId -> qty }
  final Map<String, Map<String, double>> _stockByDepot = {};
  final List<_DepotTransfer> _transfers = [];

  String _selectedDepotFilter = 'ALL'; // ALL or depotId
  int _viewMode = 0; // 0 = Stock par Dépôt, 1 = Bons de Transfert
  String _search = '';

  String get _storageKey {
    final code = widget.store.tenantCode.trim();
    return code.isNotEmpty
        ? 'fulltek_multi_depots_v1_$code'
        : 'fulltek_multi_depots_v1';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _depots
      ..clear()
      ..addAll(_defaultDepots);
    _stockByDepot.clear();
    _transfers.clear();
    try {
      final raw = localStorageRead(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) {
          final dList = m['depots'];
          if (dList is List && dList.isNotEmpty) {
            _depots
              ..clear()
              ..addAll(dList
                  .whereType<Map>()
                  .map((e) => _StockDepot.fromJson(Map<String, dynamic>.from(e))));
          }
          final sMap = m['stockByDepot'];
          if (sMap is Map) {
            for (final entry in sMap.entries) {
              if (entry.value is Map) {
                _stockByDepot['${entry.key}'] = {
                  for (final inner in (entry.value as Map).entries)
                    '${inner.key}': ((inner.value ?? 0) as num).toDouble(),
                };
              }
            }
          }
          final tList = m['transfers'];
          if (tList is List) {
            _transfers.addAll(tList
                .whereType<Map>()
                .map((e) => _DepotTransfer.fromJson(Map<String, dynamic>.from(e))));
          }
        }
      }
    } catch (_) {}

    // Auto-seed Dépôt Central for any ingredient that has global stock > 0 but 0 across all depots
    if (_depots.isNotEmpty && widget.store.ingredients.isNotEmpty) {
      final centralId = _depots.first.id;
      bool seeded = false;
      for (final ing in widget.store.ingredients) {
        final totalInDepots = _depots.fold<double>(
            0.0, (s, d) => s + (_stockByDepot[d.id]?[ing.id] ?? 0.0));
        if (totalInDepots <= 0.0001 && ing.currentStock > 0) {
          _stockByDepot.putIfAbsent(centralId, () => <String, double>{});
          _stockByDepot[centralId]![ing.id] = ing.currentStock;
          seeded = true;
        }
      }
      if (seeded) _save();
    }
  }

  void _save() {
    try {
      localStorageWrite(
        _storageKey,
        jsonEncode({
          'depots': _depots.map((d) => d.toJson()).toList(),
          'stockByDepot': _stockByDepot,
          'transfers': _transfers.map((t) => t.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  double _qtyInDepot(String depotId, String ingredientId) =>
      _stockByDepot[depotId]?[ingredientId] ?? 0.0;

  void _setQtyInDepot(String depotId, String ingredientId, double qty) {
    _stockByDepot.putIfAbsent(depotId, () => <String, double>{});
    _stockByDepot[depotId]![ingredientId] = qty < 0 ? 0 : qty;
  }

  double _depotValuation(String depotId) {
    double sum = 0;
    for (final ing in widget.store.ingredients) {
      sum += _qtyInDepot(depotId, ing.id) * ing.pmpCostMru;
    }
    return sum;
  }

  String _nowStamp() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')} '
        '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _openCreateDepotDialog() async {
    final isAr = widget.store.lang == 'ar';
    final nameCtrl = TextEditingController();
    String type = 'CENTRAL';
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(isAr ? '🏬 إضافة مخزن جديد' : '🏬 Nouveau Dépôt / Magasin'),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!,
                        style: const TextStyle(color: Colors.redAccent)),
                  ),
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: isAr
                        ? 'اسم المخزن *'
                        : 'Nom du dépôt (ex: Chambre Froide, Succursale...) *',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration:
                      InputDecoration(labelText: isAr ? 'النوع' : 'Type de dépôt'),
                  items: const [
                    DropdownMenuItem(value: 'CENTRAL', child: Text('🏬 Dépôt Central / Économat')),
                    DropdownMenuItem(value: 'CUISINE', child: Text('🍳 Dépôt Cuisine')),
                    DropdownMenuItem(value: 'BAR', child: Text('🥤 Dépôt Bar / Comptoir')),
                    DropdownMenuItem(value: 'FROID', child: Text('❄️ Chambre Froide / Congélateur')),
                    DropdownMenuItem(value: 'VENTE', child: Text('🏪 Point de Vente / Succursale')),
                  ],
                  onChanged: (v) {
                    if (v != null) setD(() => type = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(isAr ? 'إلغاء' : 'Annuler')),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  setD(() => err = 'Nom du dépôt requis.');
                  return;
                }
                setState(() {
                  _depots.add(_StockDepot(
                    id: 'DEP-${DateTime.now().millisecondsSinceEpoch}',
                    name: name,
                    type: type,
                  ));
                });
                _save();
                Navigator.of(ctx).pop();
              },
              child: Text(isAr ? 'إضافة' : 'Créer Dépôt'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
  }

  Future<void> _openTransferDialog({Ingredient? preselected}) async {
    final store = widget.store;
    final isAr = store.lang == 'ar';
    if (_depots.length < 2 || store.ingredients.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Il faut au moins 2 dépôts et 1 article en stock pour effectuer un transfert.')),
      );
      return;
    }

    String fromId = _depots.first.id;
    String toId = _depots[1].id;
    String ingId = (preselected ?? store.ingredients.first).id;
    final qtyCtrl = TextEditingController(text: '1');
    final noteCtrl = TextEditingController();
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final ing = store.ingredients.firstWhere((x) => x.id == ingId,
              orElse: () => store.ingredients.first);
          final availSource = _qtyInDepot(fromId, ing.id);
          final availDest = _qtyInDepot(toId, ing.id);

          return AlertDialog(
            title: Text(isAr
                ? '🔁 تحويل مخزون بين المخازن'
                : '🔁 Transfert Inter-Dépôts (Bon de Transfert)'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (err != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(err!,
                            style: const TextStyle(
                                color: Colors.redAccent,
                                fontWeight: FontWeight.w700)),
                      ),
                    DropdownButtonFormField<String>(
                      initialValue: fromId,
                      isExpanded: true,
                      decoration: InputDecoration(
                          labelText: isAr ? 'من المخزن (المصدر)' : 'Dépôt Source (Sortie)'),
                      items: _depots
                          .map((d) => DropdownMenuItem(
                              value: d.id,
                              child: Text('${d.iconEmoji} ${d.name}')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => fromId = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: toId,
                      isExpanded: true,
                      decoration: InputDecoration(
                          labelText: isAr ? 'إلى المخزن (الوجهة)' : 'Dépôt Destination (Entrée)'),
                      items: _depots
                          .map((d) => DropdownMenuItem(
                              value: d.id,
                              child: Text('${d.iconEmoji} ${d.name}')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => toId = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: ingId,
                      isExpanded: true,
                      decoration: InputDecoration(
                          labelText: isAr ? 'المادة / الصنف' : 'Article / Ingrédient'),
                      items: store.ingredients
                          .map((i) => DropdownMenuItem(
                              value: i.id,
                              child: Text(
                                  '${i.nameFr} (${i.unit}) — PMP ${i.pmpCostMru.toStringAsFixed(0)} MRU',
                                  overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => ingId = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.blueGrey.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Stock Source : ${availSource.toStringAsFixed(2)} ${ing.unit}  →  Stock Destination : ${availDest.toStringAsFixed(2)} ${ing.unit}',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Quantité à transférer (${ing.unit}) *',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Motif / Référence (optionnel)',
                        hintText: 'Ex: Approvisionnement service du soir',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(isAr ? 'إلغاء' : 'Annuler')),
              FilledButton.icon(
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text(isAr ? 'تأكيد التحويل' : 'Valider Transfert'),
                onPressed: () {
                  final qty = double.tryParse(
                          qtyCtrl.text.trim().replaceAll(',', '.')) ??
                      0;
                  if (fromId == toId) {
                    setD(() => err =
                        'Le dépôt source et le dépôt destination doivent être différents.');
                    return;
                  }
                  if (qty <= 0) {
                    setD(() => err = 'Quantité invalide (> 0).');
                    return;
                  }
                  if (qty > availSource + 0.0001) {
                    setD(() => err =
                        'Stock insuffisant dans le dépôt source (${availSource.toStringAsFixed(2)} ${ing.unit} dispo).');
                    return;
                  }
                  final fromD = _depots.firstWhere((d) => d.id == fromId);
                  final toD = _depots.firstWhere((d) => d.id == toId);
                  final trf = _DepotTransfer(
                    id: 'TRF-${(_transfers.length + 1).toString().padLeft(3, '0')}',
                    date: _nowStamp(),
                    fromDepotId: fromD.id,
                    fromDepotName: fromD.name,
                    toDepotId: toD.id,
                    toDepotName: toD.name,
                    ingredientId: ing.id,
                    ingredientName: ing.nameFr,
                    unit: ing.unit,
                    qty: qty,
                    unitCostMru: ing.pmpCostMru,
                    note: noteCtrl.text.trim(),
                    staffName: store.currentStaff?.name ?? 'Admin',
                  );
                  setState(() {
                    _setQtyInDepot(fromId, ing.id, availSource - qty);
                    _setQtyInDepot(toId, ing.id, availDest + qty);
                    _transfers.insert(0, trf);
                  });
                  _save();
                  Navigator.of(ctx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          'Bon ${trf.id} validé : ${qty.toStringAsFixed(2)} ${ing.unit} (${fromD.name} → ${toD.name})'),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
    qtyCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _openAdjustDepotStockDialog(
      _StockDepot depot, Ingredient ing) async {
    final current = _qtyInDepot(depot.id, ing.id);
    final ctrl = TextEditingController(text: current.toStringAsFixed(2));
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('${depot.iconEmoji} Stock ${depot.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${ing.nameFr} (${ing.unit})',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Quantité réelle dans ce dépôt (${ing.unit})',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              final v =
                  double.tryParse(ctrl.text.trim().replaceAll(',', '.')) ?? 0;
              setState(() => _setQtyInDepot(depot.id, ing.id, v));
              _save();
              Navigator.of(ctx).pop();
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  void _printTransferSlipPdf(_DepotTransfer t) {
    final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:14px;">
  <h2 style="margin:0 0 4px;color:#1e3a8a;">BON DE TRANSFERT INTER-DÉPÔTS #${t.id}</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:14px;">
    Établissement : <b>${widget.store.tenantName}</b> · Date : ${t.date} · Agent : ${t.staffName}
  </div>
  <table border="1" cellspacing="0" cellpadding="8" style="width:100%;border-collapse:collapse;font-size:12.5px;margin-bottom:16px;">
    <tr><td style="width:35%;background:#f8fafc;font-weight:800;">Dépôt Source (Expéditeur)</td><td><b>${t.fromDepotName}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Dépôt Destination (Réception)</td><td><b>${t.toDepotName}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Article / Ingrédient</td><td><b>${t.ingredientName}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Quantité Transférée</td><td><b>${t.qty.toStringAsFixed(2)} ${t.unit}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Valorisation PMP</td><td>${t.unitCostMru.toStringAsFixed(0)} MRU / ${t.unit} → <b>${t.totalValueMru.toStringAsFixed(0)} MRU</b></td></tr>
    ${t.note.isNotEmpty ? '<tr><td style="background:#f8fafc;font-weight:800;">Motif / Observations</td><td>${t.note}</td></tr>' : ''}
  </table>
  <table style="width:100%;margin-top:28px;font-size:12px;">
    <tr>
      <td style="width:50%;text-align:center;"><b>Signature Expéditeur (${t.fromDepotName})</b><br/><br/><br/>___________________</td>
      <td style="width:50%;text-align:center;"><b>Signature Réceptionnaire (${t.toDepotName})</b><br/><br/><br/>___________________</td>
    </tr>
  </table>
</div>''';
    printReportA4Html('Bon de Transfert ${t.id}', html);
  }

  void _exportMultiDepotCsv() {
    final headers = <String>[
      'Article',
      'Unite',
      'PMP_MRU',
      ..._depots.map((d) => d.name),
      'Total_Depots',
      'Valeur_Totale_MRU',
    ];
    final rows = <List<String>>[headers];
    for (final ing in widget.store.ingredients) {
      double tot = 0;
      final depotCols = _depots.map((d) {
        final q = _qtyInDepot(d.id, ing.id);
        tot += q;
        return q.toStringAsFixed(2);
      }).toList();
      rows.add([
        ing.nameFr,
        ing.unit,
        ing.pmpCostMru.toStringAsFixed(0),
        ...depotCols,
        tot.toStringAsFixed(2),
        (tot * ing.pmpCostMru).toStringAsFixed(0),
      ]);
    }
    downloadTextFile(
      'multi_depots_stocks.csv',
      '\uFEFF${rows.map((r) => r.map((c) => '"${c.replaceAll('"', '""')}"').join(';')).join('\n')}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final isAr = store.lang == 'ar';
    final q = _search.trim().toLowerCase();
    final filteredIngredients = store.ingredients.where((i) {
      if (q.isEmpty) return true;
      return i.nameFr.toLowerCase().contains(q) ||
          i.nameAr.toLowerCase().contains(q) ||
          i.sku.toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top action bar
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
                  selected: _viewMode == 0,
                  onSelected: (_) => setState(() => _viewMode = 0),
                  label: Text(isAr
                      ? '🏬 المخزون حسب المخزن (${_depots.length})'
                      : '🏬 Stock par Dépôt (${_depots.length})'),
                ),
                ChoiceChip(
                  selected: _viewMode == 1,
                  onSelected: (_) => setState(() => _viewMode = 1),
                  label: Text(isAr
                      ? '🔁 التحويلات (${_transfers.length})'
                      : '🔁 Bons de Transfert (${_transfers.length})'),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.add_business_rounded, size: 16),
                  label: Text(isAr ? '+ مخزن جديد' : '+ Nouveau Dépôt'),
                  onPressed: _openCreateDepotDialog,
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.table_view_rounded, size: 16),
                  label: const Text('Excel / CSV'),
                  onPressed: _exportMultiDepotCsv,
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                  label: Text(isAr ? 'تحويل بين المخازن' : 'Nouveau Transfert'),
                  onPressed: () => _openTransferDialog(),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Depot summary cards
        SizedBox(
          height: 68,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _depotCard(
                p: p,
                selected: _selectedDepotFilter == 'ALL',
                emoji: '🌐',
                title: isAr ? 'كل المخازن' : 'Tous les Dépôts',
                subtitle: '${_depots.length} dépôts · ${_transfers.length} transferts',
                onTap: () => setState(() => _selectedDepotFilter = 'ALL'),
              ),
              ..._depots.map((d) => _depotCard(
                    p: p,
                    selected: _selectedDepotFilter == d.id,
                    emoji: d.iconEmoji,
                    title: d.name,
                    subtitle: 'Val. PMP : ${_depotValuation(d.id).toStringAsFixed(0)} MRU',
                    onTap: () => setState(() => _selectedDepotFilter = d.id),
                    onDelete: d.isDefault
                        ? null
                        : () {
                            setState(() {
                              _depots.removeWhere((x) => x.id == d.id);
                              if (_selectedDepotFilter == d.id) {
                                _selectedDepotFilter = 'ALL';
                              }
                            });
                            _save();
                          },
                  )),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_viewMode == 0) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    hintText: isAr
                        ? 'بحث عن مادة في المخازن...'
                        : 'Rechercher un article / ingrédient...',
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.sync_rounded, size: 16),
                label: const Text('Sync Stock → Central'),
                onPressed: () {
                  final centralId = _depots.first.id;
                  setState(() {
                    for (final ing in store.ingredients) {
                      final others = _depots
                          .where((d) => d.id != centralId)
                          .fold<double>(
                              0, (s, d) => s + _qtyInDepot(d.id, ing.id));
                      _setQtyInDepot(
                          centralId, ing.id, (ing.currentStock - others).clamp(0, 999999));
                    }
                  });
                  _save();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: filteredIngredients.isEmpty
                  ? Center(
                      child: Text('Aucun article en stock.',
                          style: TextStyle(color: p.textMuted)))
                  : Builder(
                      builder: (_) {
                        final visibleDepots = _selectedDepotFilter == 'ALL'
                            ? _depots
                            : _depots
                                .where((d) => d.id == _selectedDepotFilter)
                                .toList();
                        return Column(
                          children: [
                            // En-tête tableau ERP aligné
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: p.surfaceAlt,
                                borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(11)),
                                border: Border(
                                    bottom: BorderSide(color: p.border)),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      isAr
                                          ? 'المادة / الوحدة'
                                          : 'Article / Ingrédient',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                          color: p.textPrimary),
                                    ),
                                  ),
                                  ...visibleDepots.map((d) => Expanded(
                                        flex: 2,
                                        child: Text(
                                          '${d.iconEmoji} ${d.name}',
                                          textAlign: TextAlign.center,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 11.5,
                                              color: p.textPrimary),
                                        ),
                                      )),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      isAr
                                          ? 'المجموع · القيمة'
                                          : 'Total · Val. PMP',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                          color: p.primary),
                                    ),
                                  ),
                                  const SizedBox(width: 44),
                                ],
                              ),
                            ),
                            Expanded(
                              child: ListView.separated(
                                itemCount: filteredIngredients.length,
                                separatorBuilder: (_, __) =>
                                    Divider(height: 1, color: p.border),
                                itemBuilder: (_, idx) {
                                  final ing = filteredIngredients[idx];
                                  final sumDepots = _depots.fold<double>(
                                      0, (s, d) => s + _qtyInDepot(d.id, ing.id));
                                  final valMru = sumDepots * ing.pmpCostMru;
                                  return Container(
                                    color: idx.isOdd
                                        ? p.surfaceAlt.withValues(alpha: 0.35)
                                        : Colors.transparent,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 8),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 3,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                ing.nameFr,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 12.5,
                                                    color: p.textPrimary),
                                              ),
                                              Text(
                                                'Unité : ${ing.unit} · PMP : ${ing.pmpCostMru.toStringAsFixed(0)} MRU',
                                                style: TextStyle(
                                                    fontSize: 10.5,
                                                    color: p.textMuted),
                                              ),
                                            ],
                                          ),
                                        ),
                                        ...visibleDepots.map((d) {
                                          final qd = _qtyInDepot(d.id, ing.id);
                                          final hasQty = qd > 0.0001;
                                          return Expanded(
                                            flex: 2,
                                            child: Center(
                                              child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                onTap: () =>
                                                    _openAdjustDepotStockDialog(
                                                        d, ing),
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 10,
                                                      vertical: 5),
                                                  decoration: BoxDecoration(
                                                    color: hasQty
                                                        ? p.primary.withValues(
                                                            alpha: 0.10)
                                                        : p.surfaceAlt,
                                                    borderRadius:
                                                        BorderRadius.circular(8),
                                                    border: Border.all(
                                                      color: hasQty
                                                          ? p.primary
                                                              .withValues(
                                                                  alpha: 0.35)
                                                          : p.border,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    '${qd.toStringAsFixed(qd % 1 == 0 ? 0 : 2)} ${ing.unit}',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: hasQty
                                                          ? p.primary
                                                          : p.textMuted,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                        Expanded(
                                          flex: 2,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                '${sumDepots.toStringAsFixed(sumDepots % 1 == 0 ? 0 : 2)} ${ing.unit}',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w900,
                                                    color: p.textPrimary),
                                              ),
                                              Text(
                                                '${valMru.toStringAsFixed(0)} MRU',
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                    color: p.primary),
                                              ),
                                            ],
                                          ),
                                        ),
                                        SizedBox(
                                          width: 44,
                                          child: IconButton(
                                            tooltip: 'Transférer cet article',
                                            icon: Icon(
                                                Icons.swap_horiz_rounded,
                                                color: p.primary,
                                                size: 20),
                                            onPressed: () =>
                                                _openTransferDialog(
                                                    preselected: ing),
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
                    ),
            ),
          ),
        ] else ...[
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: _transfers.isEmpty
                  ? Center(
                      child: Text(
                        'Aucun bon de transfert enregistré. Cliquez sur "Nouveau Transfert".',
                        style: TextStyle(color: p.textMuted),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _transfers.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, color: p.border),
                      itemBuilder: (_, idx) {
                        final t = _transfers[idx];
                        return ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            radius: 17,
                            backgroundColor: p.primary.withValues(alpha: 0.14),
                            child: Icon(Icons.swap_horiz_rounded,
                                size: 18, color: p.primary),
                          ),
                          title: Text(
                            '${t.id} · ${t.ingredientName} — ${t.qty.toStringAsFixed(2)} ${t.unit}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                          subtitle: Text(
                            '${t.date} · ${t.fromDepotName} → ${t.toDepotName} · Val: ${t.totalValueMru.toStringAsFixed(0)} MRU${t.note.isNotEmpty ? ' · ${t.note}' : ''}',
                            style:
                                TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                          trailing: OutlinedButton.icon(
                            icon: const Icon(Icons.picture_as_pdf_rounded,
                                size: 15),
                            label: const Text('Bon PDF',
                                style: TextStyle(fontSize: 11.5)),
                            onPressed: () => _printTransferSlipPdf(t),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _depotCard({
    required PosPalette p,
    required bool selected,
    required String emoji,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    VoidCallback? onDelete,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? p.primary.withValues(alpha: 0.14)
                : p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? p.primary : p.border,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                          color: selected ? p.primary : p.textPrimary)),
                  Text(subtitle,
                      style: TextStyle(fontSize: 11, color: p.textMuted)),
                ],
              ),
              if (onDelete != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(Icons.close_rounded, size: 15, color: p.danger),
                  onPressed: onDelete,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
