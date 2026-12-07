import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _FixedAsset {
  final String id;
  final String name;
  final String category; // Cuisine | Informatique/POS | Mobilier | Véhicule | Autre
  final double purchaseValueMru;
  final int usefulLifeYears;
  final String acquisitionDate; // YYYY-MM-DD

  const _FixedAsset({
    required this.id,
    required this.name,
    required this.category,
    required this.purchaseValueMru,
    required this.usefulLifeYears,
    required this.acquisitionDate,
  });

  double get annualDepreciationMru =>
      usefulLifeYears > 0 ? purchaseValueMru / usefulLifeYears : 0;
  double get monthlyDepreciationMru => annualDepreciationMru / 12.0;

  double computeAccumulatedMru() {
    final dt = DateTime.tryParse(acquisitionDate);
    if (dt == null || usefulLifeYears <= 0) return 0;
    final now = DateTime.now();
    final months =
        ((now.year - dt.year) * 12 + (now.month - dt.month)).clamp(0, usefulLifeYears * 12);
    return (monthlyDepreciationMru * months).clamp(0.0, purchaseValueMru);
  }

  double get netBookValueMru =>
      (purchaseValueMru - computeAccumulatedMru()).clamp(0.0, purchaseValueMru);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'purchaseValueMru': purchaseValueMru,
        'usefulLifeYears': usefulLifeYears,
        'acquisitionDate': acquisitionDate,
      };

  factory _FixedAsset.fromJson(Map<String, dynamic> m) => _FixedAsset(
        id: '${m['id'] ?? ''}',
        name: '${m['name'] ?? ''}',
        category: '${m['category'] ?? 'Cuisine'}',
        purchaseValueMru: ((m['purchaseValueMru'] ?? 0) as num).toDouble(),
        usefulLifeYears: ((m['usefulLifeYears'] ?? 5) as num).toInt().clamp(1, 50),
        acquisitionDate: '${m['acquisitionDate'] ?? ''}',
      );
}

/// Panneau Comptabilité : Capital Social, Immobilisations & Amortissements du Matériel + Résultat Net Réel.
class AccountingCapitalPanel extends StatefulWidget {
  final PosStore store;
  const AccountingCapitalPanel({super.key, required this.store});

  @override
  State<AccountingCapitalPanel> createState() => _AccountingCapitalPanelState();
}

class _AccountingCapitalPanelState extends State<AccountingCapitalPanel> {
  double _capitalSocialMru = 0;
  final List<_FixedAsset> _assets = [];

  String get _storageKey {
    final code = widget.store.tenantCode.trim();
    return code.isNotEmpty
        ? 'fulltek_accounting_capital_v1_$code'
        : 'fulltek_accounting_capital_v1';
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
      final m = jsonDecode(raw);
      if (m is! Map) return;
      _capitalSocialMru = ((m['capitalSocialMru'] ?? 0) as num).toDouble();
      final list = m['assets'];
      _assets.clear();
      if (list is List) {
        for (final item in list.whereType<Map>()) {
          _assets.add(_FixedAsset.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    } catch (_) {}
  }

  void _save() {
    try {
      localStorageWrite(
        _storageKey,
        jsonEncode({
          'capitalSocialMru': _capitalSocialMru,
          'assets': _assets.map((a) => a.toJson()).toList(),
        }),
      );
    } catch (_) {}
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

  Future<void> _addAssetDialog() async {
    final nameCtrl = TextEditingController();
    final valCtrl = TextEditingController();
    final yearsCtrl = TextEditingController(text: '5');
    final now = DateTime.now();
    final dateCtrl = TextEditingController(
        text:
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}');
    String cat = 'Matériel Cuisine';
    const cats = [
      'Matériel Cuisine',
      'Informatique / Caisse POS',
      'Mobilier & Salle',
      'Froid & Climatisation',
      'Véhicule Livraison',
      'Autre Immobilisation',
    ];
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('🏗️ Nouvelle Immobilisation / Matériel'),
          content: SizedBox(
            width: 420,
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
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Désignation du matériel *',
                      hintText: 'Ex: Four Pizza, Caisse Tactile, Frigo...',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: cat,
                    decoration: const InputDecoration(labelText: 'Catégorie'),
                    items: cats
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => cat = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: valCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Valeur d’achat (MRU) *',
                            suffixText: 'MRU',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: yearsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Durée (Années) *',
                            suffixText: 'ans',
                          ),
                        ),
                      ),
                    ],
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
                final val = double.tryParse(valCtrl.text.trim()) ?? 0;
                final yrs = int.tryParse(yearsCtrl.text.trim()) ?? 0;
                if (nameCtrl.text.trim().isEmpty || val <= 0 || yrs <= 0) {
                  setD(() => err = 'Nom, valeur (> 0) et durée (> 0) requis.');
                  return;
                }
                setState(() {
                  _assets.add(_FixedAsset(
                    id: 'IMM-${DateTime.now().millisecondsSinceEpoch}',
                    name: nameCtrl.text.trim(),
                    category: cat,
                    purchaseValueMru: val,
                    usefulLifeYears: yrs,
                    acquisitionDate: dateCtrl.text.trim(),
                  ));
                });
                _save();
                Navigator.of(ctx).pop();
              },
              child: const Text('Ajouter'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    valCtrl.dispose();
    yearsCtrl.dispose();
    dateCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final isAr = store.lang == 'ar';

    final totalAssetsBrut =
        _assets.fold<double>(0, (s, a) => s + a.purchaseValueMru);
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
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;font-weight:700;">${a.name}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">${a.category}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">${a.acquisitionDate}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;">${a.purchaseValueMru.toStringAsFixed(0)}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:center;">${a.usefulLifeYears} ans</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;">${a.monthlyDepreciationMru.toStringAsFixed(0)} / mois</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:800;">${a.netBookValueMru.toStringAsFixed(0)} MRU</td>'
              '</tr>')
          .join('');
      final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:8px;">
  <h2 style="margin:0 0 8px;color:#1e3a8a;">Bilan Capital, Immobilisations & Résultat — ${store.tenantName}</h2>
  <div style="font-size:12px;margin-bottom:12px;">
    <b>Capital Social :</b> ${_capitalSocialMru.toStringAsFixed(0)} MRU ·
    <b>Immobilisations Brut :</b> ${totalAssetsBrut.toStringAsFixed(0)} MRU ·
    <b>VNC Actuelle :</b> ${totalVnc.toStringAsFixed(0)} MRU ·
    <b>Amortissement / Mois :</b> ${totalMonthlyAmort.toStringAsFixed(0)} MRU
  </div>
  <div style="padding:10px;border-radius:8px;background:#f8fafc;border:1px solid #cbd5e1;margin-bottom:14px;font-size:12px;">
    <b>Compte de Résultat Synthétique :</b>
    CA HT (${caHt.toStringAsFixed(0)}) − Achats (${achats.toStringAsFixed(0)}) − Charges (${charges.toStringAsFixed(0)}) − Salaires (${salairesBase.toStringAsFixed(0)}) − Amortissements (${totalMonthlyAmort.toStringAsFixed(0)})
    = <b>${resultatNet.toStringAsFixed(0)} MRU</b>
  </div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
      <tr><th>Matériel</th><th>Catégorie</th><th>Date</th><th style="text-align:right;">Valeur Brut</th><th style="text-align:center;">Durée</th><th style="text-align:right;">Amort. Mensuel</th><th style="text-align:right;">VNC Actuelle</th></tr>
    </thead>
    <tbody>${rows.isEmpty ? '<tr><td colspan="7" style="text-align:center;color:#64748b;">Aucune immobilisation enregistrée</td></tr>' : rows}</tbody>
  </table>
</div>''';
      printReportA4Html('Capital & Amortissements — ${store.tenantName}', html);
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
                    ? '🏦 رأس المال، الأصول والإهلاك والنتيجة الصافية'
                    : '🏦 Capital Social, Immobilisations, Amortissements & Résultat Net',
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
                    onPressed: _addAssetDialog,
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                    label: const Text('PDF',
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
              _statBox('Matériel (Brut)',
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
                leading: const Icon(Icons.precision_manufacturing_outlined,
                    size: 18),
                title: Text(
                  '${a.name} · ${a.category}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
                subtitle: Text(
                  'Acquis le ${a.acquisitionDate} · Brut: ${a.purchaseValueMru.toStringAsFixed(0)} MRU · ${a.usefulLifeYears} ans · Amort: ${a.monthlyDepreciationMru.toStringAsFixed(0)} MRU/mois · VNC: ${a.netBookValueMru.toStringAsFixed(0)} MRU',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
                trailing: IconButton(
                  icon: Icon(Icons.delete_outline, size: 17, color: p.danger),
                  onPressed: () {
                    setState(() => _assets.removeWhere((x) => x.id == a.id));
                    _save();
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statBox(String label, String value, Color color, PosPalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: p.textMuted)),
          Text(value,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w900, color: color)),
        ],
      ),
    );
  }
}
