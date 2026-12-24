import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _FixedAsset {
  final String id;
  final String refCode; // Référence unique auto-générée (ex: IMM-2026-001)
  final String name;
  final String category; // Cuisine | Informatique/POS | Mobilier | Véhicule | Autre
  final int quantity;
  final double unitPriceMru;
  final double purchaseValueMru; // = quantity * unitPriceMru
  final int usefulLifeYears;
  final String acquisitionDate; // YYYY-MM-DD
  final String sourceRef; // '' or 'Charge : ...' (contrôle audit propriétaire)

  const _FixedAsset({
    required this.id,
    required this.refCode,
    required this.name,
    required this.category,
    this.quantity = 1,
    double? unitPriceMru,
    required this.purchaseValueMru,
    required this.usefulLifeYears,
    required this.acquisitionDate,
    this.sourceRef = '',
  }) : unitPriceMru = unitPriceMru ??
            (quantity > 0 ? purchaseValueMru / quantity : purchaseValueMru);

  double get annualDepreciationMru =>
      usefulLifeYears > 0 ? purchaseValueMru / usefulLifeYears : 0;
  double get monthlyDepreciationMru => annualDepreciationMru / 12.0;

  double computeAccumulatedMru() {
    final dt = DateTime.tryParse(acquisitionDate);
    if (dt == null || usefulLifeYears <= 0) return 0;
    final now = DateTime.now();
    final months = ((now.year - dt.year) * 12 + (now.month - dt.month))
        .clamp(0, usefulLifeYears * 12);
    return (monthlyDepreciationMru * months).clamp(0.0, purchaseValueMru);
  }

  double get netBookValueMru =>
      (purchaseValueMru - computeAccumulatedMru()).clamp(0.0, purchaseValueMru);

  Map<String, dynamic> toJson() => {
        'id': id,
        'refCode': refCode,
        'name': name,
        'category': category,
        'quantity': quantity,
        'unitPriceMru': unitPriceMru,
        'purchaseValueMru': purchaseValueMru,
        'usefulLifeYears': usefulLifeYears,
        'acquisitionDate': acquisitionDate,
        'sourceRef': sourceRef,
      };

  factory _FixedAsset.fromJson(Map<String, dynamic> m, {int fallbackIndex = 1}) {
    final qty = ((m['quantity'] ?? 1) as num).toInt().clamp(1, 999999);
    final total = ((m['purchaseValueMru'] ?? 0) as num).toDouble();
    final unit = m['unitPriceMru'] != null
        ? ((m['unitPriceMru'] as num).toDouble())
        : (qty > 0 ? total / qty : total);
    final acqDate = '${m['acquisitionDate'] ?? ''}';
    final year = acqDate.length >= 4 ? acqDate.substring(0, 4) : '${DateTime.now().year}';
    final rawRef = '${m['refCode'] ?? ''}'.trim();
    return _FixedAsset(
      id: '${m['id'] ?? ''}',
      refCode: rawRef.isNotEmpty
          ? rawRef
          : 'IMM-$year-${fallbackIndex.toString().padLeft(3, '0')}',
      name: '${m['name'] ?? ''}',
      category: '${m['category'] ?? 'Matériel Cuisine'}',
      quantity: qty,
      unitPriceMru: unit,
      purchaseValueMru: total > 0 ? total : unit * qty,
      usefulLifeYears: ((m['usefulLifeYears'] ?? 5) as num).toInt().clamp(1, 50),
      acquisitionDate: acqDate,
      sourceRef: '${m['sourceRef'] ?? ''}',
    );
  }
}

/// Panneau Comptabilité : Capital Social, Immobilisations (Qté × PU = Total + Catégories extensibles + Contrôle Audit)
/// & Amortissements du Matériel + Résultat Net Réel.
class AccountingCapitalPanel extends StatefulWidget {
  final PosStore store;
  const AccountingCapitalPanel({super.key, required this.store});

  static String storageKeyForTenant(String tenantCode) {
    final code = tenantCode.trim();
    return code.isNotEmpty
        ? 'fulltek_accounting_capital_v1_$code'
        : 'fulltek_accounting_capital_v1';
  }

  /// Appended directly from "Nouvelle Charge d'Exploitation" when marked as Immobilisation / Matériel
  /// (outil de contrôle / audit anti-fraude pour le propriétaire).
  static void appendAssetFromCharge({
    required String tenantCode,
    required String name,
    required String category,
    required int quantity,
    required double totalAmountMru,
    int usefulLifeYears = 5,
    String sourceRef = 'Charge d\'exploitation',
  }) {
    if (name.trim().isEmpty || totalAmountMru <= 0) return;
    final key = storageKeyForTenant(tenantCode);
    double capital = 0;
    final list = <Map<String, dynamic>>[];
    try {
      final raw = localStorageRead(key);
      if (raw != null && raw.trim().isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) {
          capital = ((m['capitalSocialMru'] ?? 0) as num).toDouble();
          if (m['assets'] is List) {
            for (final item in (m['assets'] as List).whereType<Map>()) {
              list.add(Map<String, dynamic>.from(item));
            }
          }
        }
      }
    } catch (_) {}

    final now = DateTime.now();
    final safeQty = quantity.clamp(1, 999999);
    final nextSeq = list.length + 1;
    final asset = _FixedAsset(
      id: 'IMM-${now.millisecondsSinceEpoch}',
      refCode: 'IMM-${now.year}-${nextSeq.toString().padLeft(3, '0')}',
      name: name.trim(),
      category: category.trim().isEmpty ? 'Matériel & Équipement' : category.trim(),
      quantity: safeQty,
      unitPriceMru: totalAmountMru / safeQty,
      purchaseValueMru: totalAmountMru,
      usefulLifeYears: usefulLifeYears.clamp(1, 50),
      acquisitionDate:
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
      sourceRef: sourceRef,
    );
    list.insert(0, asset.toJson());
    try {
      localStorageWrite(
        key,
        jsonEncode({
          'capitalSocialMru': capital,
          'assets': list,
        }),
      );
    } catch (_) {}
  }

  @override
  State<AccountingCapitalPanel> createState() => _AccountingCapitalPanelState();
}

class _AccountingCapitalPanelState extends State<AccountingCapitalPanel> {
  static const List<String> _defaultCategories = [
    'Matériel Cuisine',
    'Informatique / Caisse POS',
    'Mobilier & Salle',
    'Froid & Climatisation',
    'Véhicule Livraison',
    'Équipement Sécurité / Caméras',
    'Autre Immobilisation',
  ];

  double _capitalSocialMru = 0;
  final List<_FixedAsset> _assets = [];
  final List<String> _customCategories = [];

  String get _storageKey =>
      AccountingCapitalPanel.storageKeyForTenant(widget.store.tenantCode);

  String get _catsStorageKey {
    final code = widget.store.tenantCode.trim();
    return code.isNotEmpty
        ? 'fulltek_custom_asset_cats_v1_$code'
        : 'fulltek_custom_asset_cats_v1';
  }

  List<String> get _allCategories => {
        ..._defaultCategories,
        ..._customCategories,
      }.toList();

  @override
  void initState() {
    super.initState();
    _load();
    widget.store.addListener(_onStoreChanged);
    Future.microtask(() async {
      await widget.store.refreshErpFinancialState();
      if (mounted) {
        _load();
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    if (!mounted) return;
    _load();
    setState(() {});
  }

  void _load() {
    final store = widget.store;
    // Prioritize Cloud-synced PosStore state, falling back to localStorage for legacy migration
    if (store.capitalSocialMru > 0 || store.fixedAssets.isNotEmpty) {
      _capitalSocialMru = store.capitalSocialMru;
      _assets.clear();
      int seq = 1;
      for (final item in store.fixedAssets) {
        _assets.add(_FixedAsset.fromJson(item, fallbackIndex: seq++));
      }
      _customCategories
        ..clear()
        ..addAll(store.customAssetCategories);
      return;
    }
    try {
      final raw = localStorageRead(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) {
          _capitalSocialMru = ((m['capitalSocialMru'] ?? 0) as num).toDouble();
          final list = m['assets'];
          _assets.clear();
          if (list is List) {
            int seq = 1;
            for (final item in list.whereType<Map>()) {
              _assets.add(_FixedAsset.fromJson(
                Map<String, dynamic>.from(item),
                fallbackIndex: seq++,
              ));
            }
          }
        }
      }
    } catch (_) {}
    try {
      final rawC = localStorageRead(_catsStorageKey);
      if (rawC != null && rawC.trim().isNotEmpty) {
        final list = jsonDecode(rawC);
        _customCategories.clear();
        if (list is List) {
          _customCategories.addAll(
            list.map((e) => '$e'.trim()).where((e) => e.isNotEmpty),
          );
        }
      }
    } catch (_) {}
    // Auto-migrate legacy local data to Cloud-synced PosStore
    if (_capitalSocialMru > 0 || _assets.isNotEmpty) {
      store.saveAccountingCapitalState(
        capitalMru: _capitalSocialMru,
        assets: _assets.map((a) => a.toJson()).toList(),
        customCategories: _customCategories,
      );
    }
  }

  void _save({String? deletedAssetId}) {
    widget.store.saveAccountingCapitalState(
      capitalMru: _capitalSocialMru,
      assets: _assets.map((a) => a.toJson()).toList(),
      customCategories: _customCategories,
      deletedAssetId: deletedAssetId,
    );
  }

  Future<void> _editCapitalDialog() async {
    final ctrl =
        TextEditingController(text: _capitalSocialMru.toStringAsFixed(0));
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('🏦 Définir le Capital Social (MRU)'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Capital Social / Fonds Propres (MRU)',
            suffixText: 'MRU',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(ctrl.text.trim()) ?? 0;
              setState(() {
                _capitalSocialMru = v < 0 ? 0 : v;
              });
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

  String _nextRefCode() {
    final yr = DateTime.now().year;
    final used = _assets.map((a) => a.refCode).toSet();
    int n = _assets.length + 1;
    while (used.contains('IMM-$yr-${n.toString().padLeft(3, '0')}')) {
      n++;
    }
    return 'IMM-$yr-${n.toString().padLeft(3, '0')}';
  }

  /// Imprime une planche d'étiquettes / stickers prêts à découper et coller sur chaque matériel
  /// (1 sticker numéroté par pièce : ex. IMM-2026-001 #1/5 ... #5/5).
  void _printAssetStickers(List<_FixedAsset> targets) {
    if (targets.isEmpty) return;
    final store = widget.store;
    final cards = <String>[];
    for (final a in targets) {
      final count = a.quantity.clamp(1, 100);
      for (int i = 1; i <= count; i++) {
        final unitCode = count > 1 ? '${a.refCode}-${i.toString().padLeft(2, '0')}' : a.refCode;
        final unitIdx = count > 1 ? 'Pièce $i / $count' : 'Pièce 1 / 1';
        // Pseudo-barcode stripes deterministically seeded from unitCode for crisp visual asset tags
        final bars = StringBuffer();
        for (int b = 0; b < unitCode.length; b++) {
          final c = unitCode.codeUnitAt(b);
          final w1 = (c % 3) + 1;
          final w2 = ((c >> 2) % 2) + 1;
          bars.write(
              '<span style="display:inline-block;width:${w1}px;height:26px;background:#0f172a;margin-right:${w2}px;"></span>');
          bars.write(
              '<span style="display:inline-block;width:${w2}px;height:26px;background:#0f172a;margin-right:1px;"></span>');
        }
        cards.add('''
<div style="width:46%;min-width:240px;border:2px dashed #334155;border-radius:10px;padding:10px 12px;margin:6px;display:inline-block;vertical-align:top;page-break-inside:avoid;background:#ffffff;">
  <div style="display:flex;justify-content:space-between;align-items:center;border-bottom:1.5px solid #e2e8f0;padding-bottom:4px;margin-bottom:6px;">
    <span style="font-size:10px;font-weight:900;color:#1e3a8a;text-transform:uppercase;">${store.tenantName}</span>
    <span style="font-size:10px;font-weight:800;color:#475569;">$unitIdx</span>
  </div>
  <div style="font-size:15px;font-weight:900;letter-spacing:1px;color:#0f172a;margin-bottom:3px;">🏷️ $unitCode</div>
  <div style="font-size:12px;font-weight:800;color:#1e293b;margin-bottom:2px;">${a.name}</div>
  <div style="font-size:10.5px;color:#475569;margin-bottom:6px;">${a.category} · Acquis le ${a.acquisitionDate}</div>
  <div style="text-align:center;padding:4px 0 2px;border-top:1px solid #e2e8f0;">
    <div>${bars.toString()}</div>
    <div style="font-family:monospace;font-size:10px;font-weight:800;letter-spacing:1.5px;margin-top:2px;">$unitCode</div>
  </div>
</div>''');
      }
    }
    final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:6px;">
  <div style="font-size:12px;font-weight:800;color:#475569;margin-bottom:8px;">
    Étiquettes / Stickers d'Inventaire Immobilisations — ${store.tenantName} (${cards.length} étiquette(s) à découper et coller)
  </div>
  <div style="display:flex;flex-wrap:wrap;">${cards.join('')}</div>
</div>''';
    printReportA4Html('Stickers Immobilisations — ${store.tenantName}', html);
  }

  Future<void> _openAssetDialog({_FixedAsset? existing}) async {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final qtyCtrl = TextEditingController(text: '${existing?.quantity ?? 1}');
    final unitCtrl = TextEditingController(
      text: existing != null ? existing.unitPriceMru.toStringAsFixed(0) : '',
    );
    final yearsCtrl =
        TextEditingController(text: '${existing?.usefulLifeYears ?? 5}');
    final now = DateTime.now();
    final dateCtrl = TextEditingController(
      text: existing?.acquisitionDate ??
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
    );
    final newCatCtrl = TextEditingController();
    bool showNewCat = false;
    String cat = existing?.category ?? _allCategories.first;
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final cats = _allCategories;
          if (!cats.contains(cat)) cats.add(cat);
          final parsedQty = (int.tryParse(qtyCtrl.text.trim()) ?? 1).clamp(1, 999999);
          final parsedUnit = double.tryParse(
                  unitCtrl.text.trim().replaceAll(',', '.')) ??
              0;
          final computedTotal = parsedQty * parsedUnit;

          void addCat() {
            final c = newCatCtrl.text.trim();
            if (c.isEmpty) return;
            if (!_allCategories
                .any((x) => x.toLowerCase() == c.toLowerCase())) {
              _customCategories.add(c);
              _save();
            }
            setD(() {
              cat = c;
              newCatCtrl.clear();
              showNewCat = false;
            });
          }

          return AlertDialog(
            title: Text(isEdit
                ? '✏️ Modifier Immobilisation / Matériel'
                : '🏗️ Nouvelle Immobilisation / Matériel'),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (err != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(err!,
                            style: const TextStyle(color: Colors.redAccent)),
                      ),
                    TextField(
                      controller: nameCtrl,
                      autofocus: !isEdit,
                      decoration: const InputDecoration(
                        labelText: 'Désignation du matériel *',
                        hintText: 'Ex: Imprimante Thermique 80mm, Four Pizza...',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: cat,
                            isExpanded: true,
                            decoration:
                                const InputDecoration(labelText: 'Catégorie'),
                            items: cats
                                .map((c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(c,
                                        overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => cat = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 14),
                          ),
                          onPressed: () =>
                              setD(() => showNewCat = !showNewCat),
                          icon: Icon(
                            showNewCat ? Icons.close_rounded : Icons.add_rounded,
                            size: 16,
                          ),
                          label: const Text('Catégorie',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    if (showNewCat) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: newCatCtrl,
                              autofocus: true,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Nouvelle catégorie (ex: Sonorisation...)',
                              ),
                              onSubmitted: (_) => addCat(),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton(
                              onPressed: addCat, child: const Text('Ajouter')),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        SizedBox(
                          width: 90,
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Qté *',
                            ),
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: unitCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Prix unitaire (MRU) *',
                              suffixText: 'MRU',
                            ),
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 95,
                          child: TextField(
                            controller: yearsCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Durée *',
                              suffixText: 'ans',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.blue.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border:
                            Border.all(color: Colors.blue.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        'Total Immobilisation : $parsedQty × ${parsedUnit.toStringAsFixed(0)} MRU = ${computedTotal.toStringAsFixed(0)} MRU',
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 12.5),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: dateCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Date mise en service (AAAA-MM-JJ)',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler')),
              FilledButton(
                onPressed: () {
                  final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
                  final unit = double.tryParse(
                          unitCtrl.text.trim().replaceAll(',', '.')) ??
                      0;
                  final yrs = int.tryParse(yearsCtrl.text.trim()) ?? 0;
                  if (nameCtrl.text.trim().isEmpty ||
                      qty <= 0 ||
                      unit <= 0 ||
                      yrs <= 0) {
                    setD(() => err =
                        'Désignation, quantité (> 0), prix unitaire (> 0) et durée (> 0) requis.');
                    return;
                  }
                  final item = _FixedAsset(
                    id: existing?.id ??
                        'IMM-${DateTime.now().millisecondsSinceEpoch}',
                    refCode: existing?.refCode ?? _nextRefCode(),
                    name: nameCtrl.text.trim(),
                    category: cat,
                    quantity: qty,
                    unitPriceMru: unit,
                    purchaseValueMru: qty * unit,
                    usefulLifeYears: yrs,
                    acquisitionDate: dateCtrl.text.trim(),
                    sourceRef: existing?.sourceRef ?? '',
                  );
                  setState(() {
                    if (isEdit) {
                      final idx = _assets.indexWhere((x) => x.id == existing.id);
                      if (idx >= 0) {
                        _assets[idx] = item;
                      } else {
                        _assets.insert(0, item);
                      }
                    } else {
                      _assets.insert(0, item);
                    }
                  });
                  _save();
                  Navigator.of(ctx).pop();
                },
                child: Text(isEdit ? 'Enregistrer' : 'Ajouter'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
    yearsCtrl.dispose();
    dateCtrl.dispose();
    newCatCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final isAr = store.lang == 'ar';

    final totalAssetsBrut =
        _assets.fold<double>(0, (s, a) => s + a.purchaseValueMru);
    final totalUnits = _assets.fold<int>(0, (s, a) => s + a.quantity);
    final totalMonthlyAmort =
        _assets.fold<double>(0, (s, a) => s + a.monthlyDepreciationMru);
    final totalAnnualAmort =
        _assets.fold<double>(0, (s, a) => s + a.annualDepreciationMru);
    final totalVnc = _assets.fold<double>(0, (s, a) => s + a.netBookValueMru);

    final caHt = store.completedOrders
        .fold<double>(0, (s, o) => s + o.subtotalHtMru);
    final achats = store.restoPurchases
        .fold<double>(0, (s, pur) => s + pur.totalTtcMru);
    final charges = store.restoExpenses
        .fold<double>(0, (s, ex) => s + ex.amountMru);
    final salairesBase = store.payrollEmployees
        .fold<double>(0, (s, e) => s + e.baseSalaryMru);
    final resultatNet =
        caHt - achats - charges - salairesBase - totalMonthlyAmort;

    void exportPdf() {
      final rows = _assets
          .map((a) => '<tr>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;font-weight:700;">${a.name}${a.sourceRef.isNotEmpty ? '<br/><small style="color:#0284c7;">🔗 ${a.sourceRef}</small>' : ''}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">${a.category}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:center;font-weight:800;">${a.quantity}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;">${a.unitPriceMru.toStringAsFixed(0)}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:700;">${a.purchaseValueMru.toStringAsFixed(0)}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">${a.acquisitionDate} (${a.usefulLifeYears} ans)</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;">${a.monthlyDepreciationMru.toStringAsFixed(0)} / mois</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:800;">${a.netBookValueMru.toStringAsFixed(0)} MRU</td>'
              '</tr>')
          .join('');
      final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:8px;">
  <h2 style="margin:0 0 8px;color:#1e3a8a;">Registre Contrôle Immobilisations, Capital & Amortissements — ${store.tenantName}</h2>
  <div style="font-size:12px;margin-bottom:12px;">
    <b>Capital Social :</b> ${_capitalSocialMru.toStringAsFixed(0)} MRU ·
    <b>Matériel ($totalUnits pcs) Brut :</b> ${totalAssetsBrut.toStringAsFixed(0)} MRU ·
    <b>VNC Actuelle :</b> ${totalVnc.toStringAsFixed(0)} MRU ·
    <b>Amortissement / Mois :</b> ${totalMonthlyAmort.toStringAsFixed(0)} MRU
  </div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11px;">
    <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
      <tr><th>Désignation Matériel</th><th>Catégorie</th><th style="text-align:center;">Qté</th><th style="text-align:right;">PU (MRU)</th><th style="text-align:right;">Total Brut</th><th>Mise en service</th><th style="text-align:right;">Amort./Mois</th><th style="text-align:right;">VNC Actuelle</th></tr>
    </thead>
    <tbody>${rows.isEmpty ? '<tr><td colspan="8" style="text-align:center;color:#64748b;">Aucune immobilisation enregistrée</td></tr>' : rows}</tbody>
  </table>
</div>''';
      printReportA4Html('Registre Immobilisations — ${store.tenantName}', html);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                isAr
                    ? '🏦 رأس المال، الأصول والمعدات (مراقبة الجرد) والإهلاك'
                    : '🏦 Capital Social, Registre Immobilisations (Contrôle Audit) & Amortissements',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.account_balance_rounded, size: 15),
                    label: Text(isAr ? 'تعديل رأس المال' : 'Capital Social',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                    onPressed: _editCapitalDialog,
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: Text(isAr ? '+ إضافة أصل/معدات' : '+ Immobilisation',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                    onPressed: () => _openAssetDialog(),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.qr_code_2_rounded, size: 15),
                    label: Text(isAr ? 'ملصقات (Stickers)' : 'Stickers',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                    onPressed: _assets.isEmpty
                        ? null
                        : () => _printAssetStickers(_assets),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                    label: const Text('PDF Audit',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                    onPressed: exportPdf,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _statBox('Capital Social',
                  '${_capitalSocialMru.toStringAsFixed(0)} MRU', p.primary, p),
              _statBox('Matériel ($totalUnits pcs)',
                  '${totalAssetsBrut.toStringAsFixed(0)} MRU', p.accent, p),
              _statBox('VNC Actuelle', '${totalVnc.toStringAsFixed(0)} MRU',
                  const Color(0xFF0EA5E9), p),
              _statBox(
                  'Amortissement',
                  '${totalMonthlyAmort.toStringAsFixed(0)} / mois (${totalAnnualAmort.toStringAsFixed(0)}/an)',
                  p.warning,
                  p),
              _statBox(
                  'Résultat Net Estimé',
                  '${resultatNet.toStringAsFixed(0)} MRU',
                  resultatNet >= 0 ? p.success : p.danger,
                  p),
            ],
          ),
          if (_assets.isNotEmpty) ...[
            const SizedBox(height: 10),
            ..._assets.map(
              (a) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 17,
                  backgroundColor: p.primary.withValues(alpha: 0.14),
                  child: Text(
                    '×${a.quantity}',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 11.5,
                        color: p.primary),
                  ),
                ),
                title: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                        border:
                            Border.all(color: p.primary.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        '🏷️ ${a.refCode}',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: p.primary),
                      ),
                    ),
                    Text(
                      '${a.quantity} × ${a.name} · ${a.category}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                    if (a.sourceRef.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0284C7).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '🔗 ${a.sourceRef}',
                          style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0284C7)),
                        ),
                      ),
                  ],
                ),
                subtitle: Text(
                  'Acquis le ${a.acquisitionDate} · PU: ${a.unitPriceMru.toStringAsFixed(0)} MRU · Total: ${a.purchaseValueMru.toStringAsFixed(0)} MRU · ${a.usefulLifeYears} ans · Amort: ${a.monthlyDepreciationMru.toStringAsFixed(0)}/mois · VNC: ${a.netBookValueMru.toStringAsFixed(0)} MRU',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Imprimer Sticker / Étiquette (${a.refCode})',
                      icon: Icon(Icons.qr_code_2_rounded,
                          size: 18, color: p.accent),
                      onPressed: () => _printAssetStickers([a]),
                    ),
                    IconButton(
                      tooltip: 'Modifier',
                      icon: Icon(Icons.edit_outlined, size: 17, color: p.primary),
                      onPressed: () => _openAssetDialog(existing: a),
                    ),
                    IconButton(
                      tooltip: 'Supprimer',
                      icon: Icon(Icons.delete_outline, size: 17, color: p.danger),
                      onPressed: () {
                        setState(() => _assets.removeWhere((x) => x.id == a.id));
                        _save();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statBox(String label, String val, Color col, PosPalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: col.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: col.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: p.textMuted)),
          Text(val,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w900, color: col)),
        ],
      ),
    );
  }
}
