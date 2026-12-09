import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../theme/fulltek_themes.dart';
import 'whatsapp_share_chooser.dart';

class ContainerImportLineResult {
  final String ingredientId;
  final String name;
  final String unit;
  final double qty;
  final double landedUnitCostMru;
  final double landedTotalMru;

  const ContainerImportLineResult({
    required this.ingredientId,
    required this.name,
    required this.unit,
    required this.qty,
    required this.landedUnitCostMru,
    required this.landedTotalMru,
  });
}

class ContainerImportResult {
  final List<ContainerImportLineResult> lines;
  final double totalLandedMru;
  final double totalApproachMru;
  final String summaryNote;

  const ContainerImportResult({
    required this.lines,
    required this.totalLandedMru,
    required this.totalApproachMru,
    required this.summaryNote,
  });
}

class _ContainerImportLine {
  final String ingredientId;
  final String name;
  final String unit;
  final double cartons;
  final double unitsPerCarton;
  final double fobUnitForeign; // price per piece or per carton in selected currency
  final bool pricePerCarton;

  const _ContainerImportLine({
    this.ingredientId = '',
    required this.name,
    this.unit = 'pcs',
    required this.cartons,
    required this.unitsPerCarton,
    required this.fobUnitForeign,
    this.pricePerCarton = false,
  });

  double get totalUnits => (cartons * unitsPerCarton).clamp(0.0, 1e12);
  double get totalFobForeign =>
      pricePerCarton ? (cartons * fobUnitForeign) : (totalUnits * fobUnitForeign);
}

/// 🚢 Assistant Import Conteneur Multi-Articles relié directement à l'Entrée en Stock.
Future<ContainerImportResult?> showContainerImportAssistantDialog({
  required BuildContext context,
  required PosPalette palette,
  required List<({String id, String name, String unit})> catalogIngredients,
}) async {
  const defaultRates = <String, double>{
    'MRU': 1.0,
    'USD': 39.80,
    'EUR': 43.20,
    'CNY': 5.50,
    'MAD': 3.95,
    'AED': 10.85,
  };
  const symbols = <String, String>{
    'MRU': 'MRU',
    'USD': '\$',
    'EUR': '€',
    'CNY': '¥',
    'MAD': 'DH',
    'AED': 'AED',
  };

  String currency = 'USD';
  bool freightInForeign = true;
  String allocMode = 'MIXED';
  String? selectedIngId =
      catalogIngredients.isNotEmpty ? catalogIngredients.first.id : null;

  final rateCtrl = TextEditingController(text: '39.80');
  final freightCtrl = TextEditingController(text: '2500');
  final customsCtrl = TextEditingController(text: '150000');
  final transitCtrl = TextEditingController(text: '45000');
  final bankCtrl = TextEditingController(text: '10000');

  final nameCtrl = TextEditingController();
  final cartonsCtrl = TextEditingController(text: '20');
  final upcCtrl = TextEditingController(text: '24');
  final fobCtrl = TextEditingController();
  bool pricePerCarton = true;
  final lines = <_ContainerImportLine>[];

  double p(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0.0;

  final res = await showDialog<ContainerImportResult>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        final rate =
            currency == 'MRU' ? 1.0 : (p(rateCtrl) <= 0 ? 1.0 : p(rateCtrl));
        final freightRaw = p(freightCtrl).clamp(0.0, 1e12);
        final freightMru = (freightInForeign && currency != 'MRU')
            ? freightRaw * rate
            : freightRaw;
        final customsMru = p(customsCtrl).clamp(0.0, 1e12);
        final transitMru = p(transitCtrl).clamp(0.0, 1e12);
        final bankMru = p(bankCtrl).clamp(0.0, 1e12);
        final totalApproachMru = freightMru + customsMru + transitMru + bankMru;
        final sym = symbols[currency] ?? currency;

        final totalFobMru =
            lines.fold<double>(0.0, (s, l) => s + (l.totalFobForeign * rate));
        final totalCartons = lines.fold<double>(0.0, (s, l) => s + l.cartons);
        final totalLandedMru = totalFobMru + totalApproachMru;
        final avgCoeff = totalFobMru > 0 ? totalLandedMru / totalFobMru : 1.0;

        final breakdown = lines.map((l) {
          final fobMru = l.totalFobForeign * rate;
          final valRatio = totalFobMru > 0 ? fobMru / totalFobMru : 0.0;
          final ctnRatio = totalCartons > 0 ? l.cartons / totalCartons : 0.0;
          final double share;
          if (allocMode == 'CARTONS') {
            share = totalApproachMru * ctnRatio;
          } else if (allocMode == 'MIXED') {
            share = ((customsMru + bankMru) * valRatio) +
                ((freightMru + transitMru) * ctnRatio);
          } else {
            share = totalApproachMru * valRatio;
          }
          final landed = fobMru + share;
          final dpaUnit = l.totalUnits > 0 ? landed / l.totalUnits : 0.0;
          final coeff = fobMru > 0 ? landed / fobMru : 1.0;
          return (
            line: l,
            fobMru: fobMru,
            share: share,
            landed: landed,
            dpaUnit: dpaUnit,
            coeff: coeff,
          );
        }).toList();

        return AlertDialog(
          backgroundColor: palette.surface,
          title: Row(
            children: [
              Icon(Icons.directions_boat_filled_rounded, color: palette.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '🚢 Import Conteneur Multi-Articles → Entrée Stock (PMP Auto)',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 860,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ...defaultRates.keys.map((cur) => ChoiceChip(
                            label: Text(
                              cur == 'MRU'
                                  ? 'MRU (Local)'
                                  : '$cur (${symbols[cur]})',
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: currency == cur,
                            onSelected: (_) => setD(() {
                              currency = cur;
                              rateCtrl.text =
                                  defaultRates[cur]!.toStringAsFixed(2);
                            }),
                          )),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 140,
                        child: TextField(
                          controller: rateCtrl,
                          enabled: currency != 'MRU',
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText: 'Taux (1 $currency)',
                            suffixText: 'MRU',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: freightCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText:
                                'Fret (${(freightInForeign && currency != 'MRU') ? sym : 'MRU'})',
                            isDense: true,
                          ),
                        ),
                      ),
                      if (currency != 'MRU') ...[
                        const SizedBox(width: 6),
                        FilterChip(
                          label: Text(freightInForeign ? 'En $currency' : 'En MRU',
                              style: const TextStyle(fontSize: 11)),
                          selected: freightInForeign,
                          onSelected: (v) => setD(() => freightInForeign = v),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: customsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Douane & Taxes (MRU)',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: transitCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Port PANPA / Transit (MRU)',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: bankCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Banque / Swift (MRU)',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        selected: allocMode == 'MIXED',
                        label: const Text(
                            '⚖️ Mixte Pro (Douane/Banque Valeur + Fret/Port Cartons)',
                            style: TextStyle(fontSize: 11.5)),
                        onSelected: (_) => setD(() => allocMode = 'MIXED'),
                      ),
                      ChoiceChip(
                        selected: allocMode == 'VALUE',
                        label: const Text('💰 100% Valeur FOB',
                            style: TextStyle(fontSize: 11.5)),
                        onSelected: (_) => setD(() => allocMode = 'VALUE'),
                      ),
                      ChoiceChip(
                        selected: allocMode == 'CARTONS',
                        label: const Text('📦 100% Cartons',
                            style: TextStyle(fontSize: 11.5)),
                        onSelected: (_) => setD(() => allocMode = 'CARTONS'),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  Row(
                    children: [
                      if (catalogIngredients.isNotEmpty) ...[
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            initialValue: selectedIngId,
                            isExpanded: true,
                            isDense: true,
                            decoration: const InputDecoration(
                                labelText: 'Article du stock'),
                            items: catalogIngredients
                                .map((i) => DropdownMenuItem(
                                      value: i.id,
                                      child: Text('${i.name} (${i.unit})',
                                          overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) => setD(() => selectedIngId = v),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ] else ...[
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Désignation article', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: cartonsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                              labelText: 'Cartons', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: upcCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                              labelText: 'Pcs/Carton', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: fobCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: InputDecoration(
                            labelText: pricePerCarton
                                ? 'Prix Achat / Carton ($sym)'
                                : 'Prix Achat / Pièce ($sym)',
                            hintText: 'Ex: 15.50',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilterChip(
                        label: Text(pricePerCarton ? '/Carton' : '/Pièce',
                            style: const TextStyle(fontSize: 11)),
                        selected: pricePerCarton,
                        onSelected: (v) => setD(() => pricePerCarton = v),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filled(
                        icon: const Icon(Icons.add_rounded),
                        onPressed: () {
                          final ctns = p(cartonsCtrl);
                          final upc = p(upcCtrl);
                          final fob = p(fobCtrl);
                          if (ctns <= 0 || upc <= 0 || fob <= 0) return;
                          final catItem = catalogIngredients
                              .where((i) => i.id == selectedIngId)
                              .firstOrNull;
                          final nm = catItem?.name ?? nameCtrl.text.trim();
                          if (nm.isEmpty) return;
                          setD(() {
                            lines.add(_ContainerImportLine(
                              ingredientId: catItem?.id ?? '',
                              name: nm,
                              unit: catItem?.unit ?? 'pcs',
                              cartons: ctns,
                              unitsPerCarton: upc,
                              fobUnitForeign: fob,
                              pricePerCarton: pricePerCarton,
                            ));
                            nameCtrl.clear();
                            fobCtrl.clear();
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (breakdown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Center(
                        child: Text(
                          'Ajoutez chaque article du conteneur avec son propre Prix d\'Achat FOB ($sym), puis cliquez sur Transférer vers Réception Stock.',
                          style:
                              TextStyle(color: palette.textMuted, fontSize: 12),
                        ),
                      ),
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 34,
                        dataRowMinHeight: 36,
                        dataRowMaxHeight: 42,
                        columnSpacing: 12,
                        columns: [
                          const DataColumn(
                              label: Text('Article',
                                  style: TextStyle(fontWeight: FontWeight.w800))),
                          DataColumn(
                              label: Text('Prix FOB ($sym)',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                              numeric: true),
                          const DataColumn(
                              label: Text('Qté Totale',
                                  style: TextStyle(fontWeight: FontWeight.w800)),
                              numeric: true),
                          const DataColumn(
                              label: Text('FOB (MRU)',
                                  style: TextStyle(fontWeight: FontWeight.w800)),
                              numeric: true),
                          const DataColumn(
                              label: Text('Frais Approche',
                                  style: TextStyle(fontWeight: FontWeight.w800)),
                              numeric: true),
                          const DataColumn(
                              label: Text('Coût Rendu',
                                  style: TextStyle(fontWeight: FontWeight.w800)),
                              numeric: true),
                          const DataColumn(
                              label: Text('DPA Unitaire',
                                  style: TextStyle(fontWeight: FontWeight.w800)),
                              numeric: true),
                          const DataColumn(label: Text('')),
                        ],
                        rows: List.generate(breakdown.length, (i) {
                          final r = breakdown[i];
                          return DataRow(cells: [
                            DataCell(Text(r.line.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 12))),
                            DataCell(Text(
                              '${r.line.fobUnitForeign.toStringAsFixed(2)} $sym/${r.line.pricePerCarton ? 'Ctn' : 'Pc'}',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: palette.primary,
                                  fontSize: 11.5),
                            )),
                            DataCell(Text(
                                '${r.line.totalUnits.toStringAsFixed(0)} ${r.line.unit}')),
                            DataCell(Text(r.fobMru.toStringAsFixed(0))),
                            DataCell(Text('+${r.share.toStringAsFixed(0)}',
                                style: TextStyle(color: palette.warning))),
                            DataCell(Text(r.landed.toStringAsFixed(0),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800))),
                            DataCell(Text('${r.dpaUnit.toStringAsFixed(2)} MRU',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: palette.success))),
                            DataCell(Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Modifier Prix FOB / Qté',
                                  icon: Icon(Icons.edit_rounded,
                                      size: 16, color: palette.primary),
                                  onPressed: () async {
                                    final eCtn = TextEditingController(
                                        text: r.line.cartons.toStringAsFixed(0));
                                    final eUpc = TextEditingController(
                                        text: r.line.unitsPerCarton
                                            .toStringAsFixed(0));
                                    final eFob = TextEditingController(
                                        text: r.line.fobUnitForeign
                                            .toStringAsFixed(2));
                                    bool ePerCtn = r.line.pricePerCarton;
                                    final edited =
                                        await showDialog<_ContainerImportLine>(
                                      context: ctx,
                                      builder: (c2) => StatefulBuilder(
                                        builder: (c2, setE) => AlertDialog(
                                          title: Text('✏️ ${r.line.name}',
                                              style: const TextStyle(
                                                  fontSize: 15)),
                                          content: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: TextField(
                                                      controller: eCtn,
                                                      keyboardType: const TextInputType
                                                          .numberWithOptions(
                                                          decimal: true),
                                                      decoration:
                                                          const InputDecoration(
                                                        labelText: 'Cartons',
                                                        border:
                                                            OutlineInputBorder(),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: TextField(
                                                      controller: eUpc,
                                                      keyboardType: const TextInputType
                                                          .numberWithOptions(
                                                          decimal: true),
                                                      decoration:
                                                          const InputDecoration(
                                                        labelText: 'Pcs/Carton',
                                                        border:
                                                            OutlineInputBorder(),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 10),
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: TextField(
                                                      controller: eFob,
                                                      autofocus: true,
                                                      keyboardType: const TextInputType
                                                          .numberWithOptions(
                                                          decimal: true),
                                                      decoration:
                                                          InputDecoration(
                                                        labelText: ePerCtn
                                                            ? 'Prix Achat / Carton ($sym)'
                                                            : 'Prix Achat / Pièce ($sym)',
                                                        border:
                                                            const OutlineInputBorder(),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  FilterChip(
                                                    label: Text(ePerCtn
                                                        ? '/Carton'
                                                        : '/Pièce'),
                                                    selected: ePerCtn,
                                                    onSelected: (v) =>
                                                        setE(() => ePerCtn = v),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.of(c2).pop(),
                                              child: const Text('Annuler'),
                                            ),
                                            FilledButton(
                                              onPressed: () {
                                                final nc = p(eCtn);
                                                final nu = p(eUpc);
                                                final nf = p(eFob);
                                                if (nc > 0 &&
                                                    nu > 0 &&
                                                    nf > 0) {
                                                  Navigator.of(c2).pop(
                                                    _ContainerImportLine(
                                                      ingredientId:
                                                          r.line.ingredientId,
                                                      name: r.line.name,
                                                      unit: r.line.unit,
                                                      cartons: nc,
                                                      unitsPerCarton: nu,
                                                      fobUnitForeign: nf,
                                                      pricePerCarton: ePerCtn,
                                                    ),
                                                  );
                                                }
                                              },
                                              child: const Text('Modifier'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                    eCtn.dispose();
                                    eUpc.dispose();
                                    eFob.dispose();
                                    if (edited != null) {
                                      setD(() => lines[i] = edited);
                                    }
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close_rounded,
                                      size: 16, color: Colors.redAccent),
                                  onPressed: () =>
                                      setD(() => lines.removeAt(i)),
                                ),
                              ],
                            )),
                          ]);
                        }),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: palette.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: palette.primary.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      'FOB : ${totalFobMru.toStringAsFixed(0)} MRU · Frais Approche : +${totalApproachMru.toStringAsFixed(0)} MRU · TOTAL RENDU DÉPÔT : ${totalLandedMru.toStringAsFixed(0)} MRU (Coeff ×${avgCoeff.toStringAsFixed(3)})',
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                          color: palette.primary),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.download_done_rounded, size: 17),
              onPressed: breakdown.isEmpty
                  ? null
                  : () {
                      Navigator.of(ctx).pop(
                        ContainerImportResult(
                          lines: breakdown
                              .map((r) => ContainerImportLineResult(
                                    ingredientId: r.line.ingredientId,
                                    name: r.line.name,
                                    unit: r.line.unit,
                                    qty: r.line.totalUnits,
                                    landedUnitCostMru: r.dpaUnit,
                                    landedTotalMru: r.landed,
                                  ))
                              .toList(),
                          totalLandedMru: totalLandedMru,
                          totalApproachMru: totalApproachMru,
                          summaryNote:
                              'Import Conteneur $currency (1 $currency=${rate.toStringAsFixed(2)} MRU · Frais Approche: ${totalApproachMru.toStringAsFixed(0)} MRU · Coeff ×${avgCoeff.toStringAsFixed(2)})',
                        ),
                      );
                    },
              label: Text(
                  '📥 Transférer vers Réception Stock (${breakdown.length} art.)'),
            ),
          ],
        );
      },
    ),
  );

  rateCtrl.dispose();
  freightCtrl.dispose();
  customsCtrl.dispose();
  transitCtrl.dispose();
  bankCtrl.dispose();
  nameCtrl.dispose();
  cartonsCtrl.dispose();
  upcCtrl.dispose();
  fobCtrl.dispose();
  return res;
}

class SellingPriceAssistantResult {
  final double retailPriceTtc;
  final double? vipPriceTtc;
  final double? semiWholesalePriceTtc;
  final double? wholesalePriceTtc;
  final double minFloorPriceTtc;
  final bool applyVip;

  const SellingPriceAssistantResult({
    required this.retailPriceTtc,
    this.vipPriceTtc,
    this.semiWholesalePriceTtc,
    this.wholesalePriceTtc,
    required this.minFloorPriceTtc,
    this.applyVip = false,
  });
}

/// 🧮 Assistant Fiche d'Article Pro — Aide au Calcul du Prix d'Achat
/// (Import Multi-Devises USD/EUR/CNY/MAD/AED → MRU + Frais d'Approche + Colisage).
Future<double?> showPurchasePriceAssistantDialog({
  required BuildContext context,
  required PosPalette palette,
  String articleName = '',
  String unitLabel = 'unité',
  double initialUnitCostMru = 0,
  double currentStock = 0,
  double currentPmpMru = 0,
}) async {
  const defaultRates = <String, double>{
    'MRU': 1.0,
    'USD': 39.80,
    'EUR': 43.20,
    'CNY': 5.50,
    'MAD': 3.95,
    'AED': 10.85,
  };
  const symbols = <String, String>{
    'MRU': 'MRU',
    'USD': '\$',
    'EUR': '€',
    'CNY': '¥',
    'MAD': 'DH',
    'AED': 'AED',
  };

  String currency = 'USD';
  bool freightInForeign = true;
  bool multiMode = false; // false = Article Unique, true = Conteneur Multi-Articles
  String allocMode = 'MIXED'; // VALUE | CARTONS | MIXED

  final rateCtrl = TextEditingController(text: '39.80');
  final invoiceCtrl = TextEditingController(
    text: initialUnitCostMru > 0 ? (initialUnitCostMru * 10 / 39.80).toStringAsFixed(2) : '1000',
  );
  final freightCtrl = TextEditingController(text: '150');
  final customsCtrl = TextEditingController(text: '5000');
  final transitCtrl = TextEditingController(text: '2500');
  final bankCtrl = TextEditingController(text: '0');
  final cartonsCtrl = TextEditingController(text: '10');
  final unitsPerCartonCtrl = TextEditingController(text: '10');
  final lossUnitsCtrl = TextEditingController(text: '0');

  // Multi-article container state
  final cNameCtrl = TextEditingController();
  final cCartonsCtrl = TextEditingController(text: '20');
  final cUpcCtrl = TextEditingController(text: '24');
  final cFobCtrl = TextEditingController(text: '12');
  bool cPricePerCarton = true;
  final containerLines = <_ContainerImportLine>[
    if (articleName.trim().isNotEmpty)
      _ContainerImportLine(
        name: articleName.trim(),
        cartons: 10,
        unitsPerCarton: 12,
        fobUnitForeign: initialUnitCostMru > 0
            ? double.parse(((initialUnitCostMru * 12) / 39.80).toStringAsFixed(2))
            : 25.0,
        pricePerCarton: true,
      ),
  ];

  double p(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0.0;

  final result = await showDialog<double>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        final rate = currency == 'MRU' ? 1.0 : (p(rateCtrl) <= 0 ? 1.0 : p(rateCtrl));
        final invoiceForeign = p(invoiceCtrl).clamp(0.0, 1e12);
        final invoiceMru = invoiceForeign * rate;
        final freightRaw = p(freightCtrl).clamp(0.0, 1e12);
        final freightMru =
            (freightInForeign && currency != 'MRU') ? freightRaw * rate : freightRaw;
        final customsMru = p(customsCtrl).clamp(0.0, 1e12);
        final transitMru = p(transitCtrl).clamp(0.0, 1e12);
        final bankMru = p(bankCtrl).clamp(0.0, 1e12);

        final totalApproachMru = freightMru + customsMru + transitMru + bankMru;
        final totalLandedMru = invoiceMru + totalApproachMru;
        final approachCoeff = invoiceMru > 0 ? totalLandedMru / invoiceMru : 1.0;
        final approachPct = (approachCoeff - 1.0) * 100.0;

        final cartons = p(cartonsCtrl).clamp(0.0, 1e9);
        final unitsPerCarton = p(unitsPerCartonCtrl).clamp(0.0, 1e9);
        final grossUnits = cartons * unitsPerCarton;
        final lossUnits = p(lossUnitsCtrl).clamp(0.0, grossUnits);
        final netUnits = (grossUnits - lossUnits).clamp(0.0, 1e12);

        final unitCostMru = netUnits > 0 ? totalLandedMru / netUnits : 0.0;
        final cartonCostMru = cartons > 0 ? totalLandedMru / cartons : 0.0;

        final hasExistingStock = currentStock > 0 && currentPmpMru > 0;
        final projectedPmp = (hasExistingStock && netUnits > 0)
            ? ((currentStock * currentPmpMru) + totalLandedMru) /
                (currentStock + netUnits)
            : unitCostMru;

        final sym = symbols[currency] ?? currency;

        // Multi-article container calculations
        final totalContFobMru = containerLines.fold<double>(
            0.0, (s, l) => s + (l.totalFobForeign * rate));
        final totalContCartons =
            containerLines.fold<double>(0.0, (s, l) => s + l.cartons);
        final totalContLandedMru = totalContFobMru + totalApproachMru;
        final avgContCoeff =
            totalContFobMru > 0 ? totalContLandedMru / totalContFobMru : 1.0;

        List<({
          _ContainerImportLine line,
          double fobMru,
          double approachShareMru,
          double landedTotalMru,
          double dpaUnitMru,
          double dpaCartonMru,
          double coeff,
        })> computeContainerBreakdown() {
          return containerLines.map((l) {
            final fobMru = l.totalFobForeign * rate;
            final valRatio = totalContFobMru > 0 ? fobMru / totalContFobMru : 0.0;
            final ctnRatio =
                totalContCartons > 0 ? l.cartons / totalContCartons : 0.0;
            double share;
            if (allocMode == 'CARTONS') {
              share = totalApproachMru * ctnRatio;
            } else if (allocMode == 'MIXED') {
              // Douane & Banque par Valeur FOB + Fret & Port/Transit par Cartons
              final byVal = (customsMru + bankMru) * valRatio;
              final byCtn = (freightMru + transitMru) * ctnRatio;
              share = byVal + byCtn;
            } else {
              share = totalApproachMru * valRatio;
            }
            final landed = fobMru + share;
            final dpaUnit = l.totalUnits > 0 ? landed / l.totalUnits : 0.0;
            final dpaCarton = l.cartons > 0 ? landed / l.cartons : 0.0;
            final coeff = fobMru > 0 ? landed / fobMru : 1.0;
            return (
              line: l,
              fobMru: fobMru,
              approachShareMru: share,
              landedTotalMru: landed,
              dpaUnitMru: dpaUnit,
              dpaCartonMru: dpaCarton,
              coeff: coeff,
            );
          }).toList();
        }

        final breakdown = multiMode ? computeContainerBreakdown() : const [];

        ({String filename, String content}) buildContainerCsvData() {
          final sb = StringBuffer()
            ..writeln(
                '\uFEFFArticle;Cartons;Pcs/Carton;Qte Totale;FOB ($currency);FOB (MRU);Part Frais Approche (MRU);Cout Rendu Total (MRU);DPA Unitaire (MRU);Cout Carton (MRU);Coeff');
          for (final r in breakdown) {
            sb.writeln(
                '"${r.line.name.replaceAll('"', '""')}";${r.line.cartons.toStringAsFixed(0)};${r.line.unitsPerCarton.toStringAsFixed(0)};${r.line.totalUnits.toStringAsFixed(0)};${r.line.totalFobForeign.toStringAsFixed(2)};${r.fobMru.toStringAsFixed(0)};${r.approachShareMru.toStringAsFixed(0)};${r.landedTotalMru.toStringAsFixed(0)};${r.dpaUnitMru.toStringAsFixed(2)};${r.dpaCartonMru.toStringAsFixed(0)};${r.coeff.toStringAsFixed(3)}');
          }
          sb.writeln(
              '"TOTAUX CONTENEUR";${totalContCartons.toStringAsFixed(0)};"";"";"";${totalContFobMru.toStringAsFixed(0)};${totalApproachMru.toStringAsFixed(0)};${totalContLandedMru.toStringAsFixed(0)};"";"";${avgContCoeff.toStringAsFixed(3)}');
          return (
            filename: 'cout_revient_conteneur_import.csv',
            content: sb.toString(),
          );
        }

        void exportContainerCsv() {
          final d = buildContainerCsvData();
          downloadTextFile(d.filename, d.content);
        }

        String buildContainerPdfHtml() {
          const esc = HtmlEscape();
          final modeLbl = allocMode == 'MIXED'
              ? 'Mixte (Douane/Banque par Valeur + Fret/Port par Cartons)'
              : (allocMode == 'CARTONS'
                  ? 'Prorata Nombre de Cartons'
                  : 'Prorata Valeur FOB (%)');
          final rows = breakdown
              .map((r) => '<tr>'
                  '<td><b>${esc.convert(r.line.name)}</b></td>'
                  '<td style="text-align:center;">${r.line.cartons.toStringAsFixed(0)}</td>'
                  '<td style="text-align:center;">${r.line.totalUnits.toStringAsFixed(0)}</td>'
                  '<td style="text-align:right;">${r.fobMru.toStringAsFixed(0)}</td>'
                  '<td style="text-align:right;">+${r.approachShareMru.toStringAsFixed(0)}</td>'
                  '<td style="text-align:right;font-weight:700;">${r.landedTotalMru.toStringAsFixed(0)}</td>'
                  '<td style="text-align:right;font-weight:900;color:#15803d;">${r.dpaUnitMru.toStringAsFixed(2)} MRU</td>'
                  '<td style="text-align:right;">×${r.coeff.toStringAsFixed(2)}</td>'
                  '</tr>')
              .join('');
          return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:12px;">
  <h2 style="margin:0 0 4px;color:#1e3a8a;">Fiche de Coût de Revient Import — Conteneur Multi-Articles (${breakdown.length} articles)</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:10px;">
    Devise : $currency (1 $currency = ${rate.toStringAsFixed(2)} MRU) · Clé : $modeLbl<br/>
    FOB Total : <b>${totalContFobMru.toStringAsFixed(0)} MRU</b> · Frais d'Approche : <b>+${totalApproachMru.toStringAsFixed(0)} MRU</b> (Fret: ${freightMru.toStringAsFixed(0)} · Douane: ${customsMru.toStringAsFixed(0)} · Port/Transit: ${transitMru.toStringAsFixed(0)} · Banque: ${bankMru.toStringAsFixed(0)}) ·
    <b>COÛT RENDU TOTAL : ${totalContLandedMru.toStringAsFixed(0)} MRU</b> (Coeff moyen ×${avgContCoeff.toStringAsFixed(3)})
  </div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead style="background:#e2e8f0;font-weight:800;">
      <tr><th>Article</th><th>Cartons</th><th>Qté (pcs)</th><th style="text-align:right;">FOB (MRU)</th><th style="text-align:right;">Frais Approche</th><th style="text-align:right;">Coût Rendu</th><th style="text-align:right;">DPA Unitaire</th><th style="text-align:right;">Coeff</th></tr>
    </thead>
    <tbody>$rows</tbody>
    <tfoot style="background:#f1f5f9;font-weight:900;">
      <tr><td>TOTAUX CONTENEUR</td><td style="text-align:center;">${totalContCartons.toStringAsFixed(0)}</td><td></td><td style="text-align:right;">${totalContFobMru.toStringAsFixed(0)}</td><td style="text-align:right;">+${totalApproachMru.toStringAsFixed(0)}</td><td style="text-align:right;">${totalContLandedMru.toStringAsFixed(0)} MRU</td><td></td><td style="text-align:right;">×${avgContCoeff.toStringAsFixed(2)}</td></tr>
    </tfoot>
  </table>
</div>''';
        }

        void exportContainerPdf() {
          printReportA4Html(
              'Coût Revient Conteneur Multi-Articles', buildContainerPdfHtml());
        }

        String buildContainerWhatsAppMsg() {
          final sb = StringBuffer()
            ..writeln('*Coût de Revient Conteneur Import (${breakdown.length} articles)*')
            ..writeln('• Devise : $currency (1 $currency = ${rate.toStringAsFixed(2)} MRU)')
            ..writeln('• Valeur FOB Totale : ${totalContFobMru.toStringAsFixed(0)} MRU')
            ..writeln('• Frais d\'Approche : +${totalApproachMru.toStringAsFixed(0)} MRU')
            ..writeln('• *Coût Total Rendu Dépôt : ${totalContLandedMru.toStringAsFixed(0)} MRU* (Coeff ×${avgContCoeff.toStringAsFixed(2)})')
            ..writeln('');
          for (final r in breakdown.take(15)) {
            sb.writeln(
                '· *${r.line.name}* (${r.line.totalUnits.toStringAsFixed(0)} pcs) -> *DPA ${r.dpaUnitMru.toStringAsFixed(2)} MRU/pc* (Carton: ${r.dpaCartonMru.toStringAsFixed(0)} MRU)');
          }
          return sb.toString();
        }

        void shareContainerWhatsApp() {
          openExternalUrl(
              'https://wa.me/?text=${Uri.encodeComponent(buildContainerWhatsAppMsg())}');
        }

        return AlertDialog(
          backgroundColor: palette.surface,
          title: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.calculate_rounded, color: palette.primary),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Aide Calcul Prix d\'Achat (Import & Colisage)',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      if (articleName.trim().isNotEmpty)
                        Text(
                          '$articleName · Unité stock : $unitLabel',
                          style: TextStyle(fontSize: 12, color: palette.textMuted),
                        ),
                    ],
                  ),
                ],
              ),
              if (multiMode && breakdown.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: exportContainerCsv,
                      icon: const Icon(Icons.table_chart_rounded, size: 15),
                      label: const Text('Excel', style: TextStyle(fontSize: 11.5)),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: exportContainerPdf,
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                      label: const Text('PDF A4', style: TextStyle(fontSize: 11.5)),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => showWhatsAppShareChooser(
                        context: ctx,
                        title: 'Conteneur Import (${breakdown.length} art.)',
                        onOpenWhatsApp: shareContainerWhatsApp,
                        onExportPdf: exportContainerPdf,
                        onExportCsv: exportContainerCsv,
                        messageText: buildContainerWhatsAppMsg(),
                        buildPdfHtml: buildContainerPdfHtml,
                        buildCsvData: buildContainerCsvData,
                      ),
                      icon: const Icon(Icons.share_rounded, size: 15),
                      label: const Text('WhatsApp', style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
            ],
          ),
          content: SizedBox(
            width: multiMode ? 840 : 580,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Mode switcher: Single Article vs Multi-Article Container
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        selected: !multiMode,
                        avatar: const Icon(Icons.inventory_2_outlined, size: 16),
                        label: const Text('📦 Article Unique',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                        onSelected: (_) => setD(() => multiMode = false),
                      ),
                      ChoiceChip(
                        selected: multiMode,
                        avatar: const Icon(Icons.directions_boat_filled_rounded, size: 16),
                        label: Text(
                            '🚢 Conteneur Multi-Articles (${containerLines.length})',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                        onSelected: (_) => setD(() => multiMode = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '1. Devise fournisseur & Taux de change',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: palette.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: defaultRates.keys.map((cur) {
                      final selected = currency == cur;
                      return ChoiceChip(
                        label: Text(
                          cur == 'MRU' ? 'MRU (Local)' : '$cur (${symbols[cur]})',
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: selected,
                        onSelected: (_) => setD(() {
                          currency = cur;
                          rateCtrl.text = defaultRates[cur]!.toStringAsFixed(2);
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (!multiMode) ...[
                        Expanded(
                          child: TextField(
                            controller: invoiceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setD(() {}),
                            decoration: InputDecoration(
                              labelText: 'Facture Fournisseur ($sym)',
                              suffixText: sym,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: TextField(
                          controller: rateCtrl,
                          enabled: currency != 'MRU',
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText: 'Taux (1 $currency → MRU)',
                            suffixText: 'MRU',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    multiMode
                        ? '2. Frais d\'Approche Globaux du Conteneur (Fret, Douane, Port, Banque)'
                        : '2. Frais d\'Approche (Conteneur, Douane, Transit, Port)',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: palette.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: freightCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText:
                                'Fret & Assurance (${(freightInForeign && currency != 'MRU') ? sym : 'MRU'})',
                          ),
                        ),
                      ),
                      if (currency != 'MRU') ...[
                        const SizedBox(width: 8),
                        FilterChip(
                          label: Text(
                            freightInForeign ? 'En $currency' : 'En MRU',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: freightInForeign,
                          onSelected: (v) => setD(() => freightInForeign = v),
                        ),
                      ],
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: customsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Douane & Taxes (MRU)',
                            suffixText: 'MRU',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: transitCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Transit, Port PANPA & Camion',
                            suffixText: 'MRU',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: bankCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Frais bancaires / Swift',
                            suffixText: 'MRU',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (multiMode) ...[
                    Text(
                      '3. Clé de Répartition des Frais d\'Approche sur les Articles',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: palette.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          selected: allocMode == 'MIXED',
                          label: const Text(
                            '⚖️ Mixte Pro (Douane/Banque par Valeur + Fret/Port par Cartons)',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                          onSelected: (_) => setD(() => allocMode = 'MIXED'),
                        ),
                        ChoiceChip(
                          selected: allocMode == 'VALUE',
                          label: const Text('💰 100% par Valeur FOB (%)',
                              style: TextStyle(fontSize: 11.5)),
                          onSelected: (_) => setD(() => allocMode = 'VALUE'),
                        ),
                        ChoiceChip(
                          selected: allocMode == 'CARTONS',
                          label: const Text('📦 100% par Nb Cartons',
                              style: TextStyle(fontSize: 11.5)),
                          onSelected: (_) => setD(() => allocMode = 'CARTONS'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '4. Articles du Conteneur (ajoutez 1 à 50+ articles avec leur propre prix FOB)',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: palette.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: cNameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Désignation article',
                              hintText: 'Ex: Huile 5L, Riz 25kg...',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: cCartonsCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'Cartons', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: cUpcCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'Pcs/Carton', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: cFobCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: cPricePerCarton
                                  ? 'FOB/Carton ($sym)'
                                  : 'FOB/Pc ($sym)',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        FilterChip(
                          label: Text(cPricePerCarton ? '/Carton' : '/Pièce',
                              style: const TextStyle(fontSize: 11)),
                          selected: cPricePerCarton,
                          onSelected: (v) => setD(() => cPricePerCarton = v),
                        ),
                        const SizedBox(width: 4),
                        IconButton.filled(
                          tooltip: 'Ajouter cet article au conteneur',
                          icon: const Icon(Icons.add_rounded),
                          onPressed: () {
                            final nm = cNameCtrl.text.trim();
                            final ctns = p(cCartonsCtrl);
                            final upc = p(cUpcCtrl);
                            final fob = p(cFobCtrl);
                            if (nm.isEmpty || ctns <= 0 || upc <= 0 || fob <= 0) {
                              return;
                            }
                            setD(() {
                              containerLines.add(_ContainerImportLine(
                                name: nm,
                                cartons: ctns,
                                unitsPerCarton: upc,
                                fobUnitForeign: fob,
                                pricePerCarton: cPricePerCarton,
                              ));
                              cNameCtrl.clear();
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (breakdown.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: Text(
                            'Ajoutez les articles du conteneur ci-dessus pour calculer le DPA exact de chaque article.',
                            style: TextStyle(color: palette.textMuted, fontSize: 12.5),
                          ),
                        ),
                      )
                    else
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingRowHeight: 36,
                          dataRowMinHeight: 38,
                          dataRowMaxHeight: 46,
                          columnSpacing: 12,
                          columns: const [
                            DataColumn(label: Text('Article', style: TextStyle(fontWeight: FontWeight.w800))),
                            DataColumn(label: Text('Cartons', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                            DataColumn(label: Text('Qté (pcs)', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                            DataColumn(label: Text('FOB (MRU)', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                            DataColumn(label: Text('Part Frais', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                            DataColumn(label: Text('Coût Rendu', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                            DataColumn(label: Text('DPA / pc', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                            DataColumn(label: Text('Coeff', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                            DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.w800))),
                          ],
                          rows: List.generate(breakdown.length, (i) {
                            final r = breakdown[i];
                            return DataRow(cells: [
                              DataCell(Text(r.line.name,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                              DataCell(Text(r.line.cartons.toStringAsFixed(0))),
                              DataCell(Text(r.line.totalUnits.toStringAsFixed(0))),
                              DataCell(Text(r.fobMru.toStringAsFixed(0))),
                              DataCell(Text('+${r.approachShareMru.toStringAsFixed(0)}',
                                  style: TextStyle(color: palette.warning, fontWeight: FontWeight.w700))),
                              DataCell(Text(r.landedTotalMru.toStringAsFixed(0),
                                  style: const TextStyle(fontWeight: FontWeight.w800))),
                              DataCell(Text(
                                '${r.dpaUnitMru.toStringAsFixed(2)} MRU',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: palette.success),
                              )),
                              DataCell(Text('×${r.coeff.toStringAsFixed(2)}',
                                  style: const TextStyle(fontSize: 11.5))),
                              DataCell(Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      minimumSize: Size.zero,
                                    ),
                                    onPressed: () => Navigator.of(ctx).pop(
                                      double.parse(r.dpaUnitMru.toStringAsFixed(2)),
                                    ),
                                    child: const Text('Appliquer',
                                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                                  ),
                                  IconButton(
                                    tooltip: 'Supprimer',
                                    icon: const Icon(Icons.close_rounded,
                                        size: 16, color: Colors.redAccent),
                                    onPressed: () =>
                                        setD(() => containerLines.removeAt(i)),
                                  ),
                                ],
                              )),
                            ]);
                          }),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: palette.primary.withValues(alpha: 0.35)),
                      ),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text('Total FOB : ${totalContFobMru.toStringAsFixed(0)} MRU',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                          Text('Frais Approche : +${totalApproachMru.toStringAsFixed(0)} MRU',
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: palette.warning)),
                          Text(
                            'COÛT TOTAL CONTENEUR : ${totalContLandedMru.toStringAsFixed(0)} MRU (Coeff moyen ×${avgContCoeff.toStringAsFixed(3)})',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: palette.primary),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Text(
                      '3. Colisage Multi-Niveaux (Cartons / Sacs → $unitLabel)',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: palette.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: cartonsCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setD(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Nb Cartons / Colis',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: unitsPerCartonCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setD(() {}),
                            decoration: InputDecoration(
                              labelText: '$unitLabel / Carton',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: lossUnitsCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setD(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Casse / Perte',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: palette.primary.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Valeur Facture convertie :',
                                  style: TextStyle(fontSize: 12, color: palette.textMuted)),
                              Text('${invoiceMru.toStringAsFixed(0)} MRU',
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Total Frais d\'Approche :',
                                  style: TextStyle(fontSize: 12, color: palette.textMuted)),
                              Text(
                                '+${totalApproachMru.toStringAsFixed(0)} MRU  (Coeff. ${approachCoeff.toStringAsFixed(3)} = +${approachPct.toStringAsFixed(1)}%)',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                              ),
                            ],
                          ),
                          const Divider(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('COÛT TOTAL RENDU DÉPÔT :',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                              Text(
                                '${totalLandedMru.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  color: palette.primary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Quantité nette reçue : ${netUnits.toStringAsFixed(1)} $unitLabel',
                                  style: TextStyle(fontSize: 12, color: palette.textMuted)),
                              Text('Par carton : ${cartonCostMru.toStringAsFixed(1)} MRU',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: palette.success.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'PRIX D\'ACHAT UNITAIRE RENDU (DPA) :',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12.5,
                                    color: palette.success,
                                  ),
                                ),
                                Text(
                                  '${unitCostMru.toStringAsFixed(2)} MRU / $unitLabel',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                    color: palette.success,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (hasExistingStock) ...[
                            const SizedBox(height: 6),
                            Text(
                              '📊 Stock existant (${currentStock.toStringAsFixed(1)} $unitLabel à ${currentPmpMru.toStringAsFixed(1)} MRU) → Nouveau PMP projeté : ${projectedPmp.toStringAsFixed(2)} MRU / $unitLabel',
                              style: TextStyle(fontSize: 11.5, color: palette.textMuted),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer'),
            ),
            if (!multiMode && hasExistingStock && projectedPmp > 0)
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(
                  double.parse(projectedPmp.toStringAsFixed(2)),
                ),
                child: Text('Appliquer PMP (${projectedPmp.toStringAsFixed(1)})'),
              ),
            if (!multiMode)
              ElevatedButton.icon(
                icon: const Icon(Icons.check_rounded, size: 18),
                onPressed: unitCostMru > 0
                    ? () => Navigator.of(ctx).pop(
                          double.parse(unitCostMru.toStringAsFixed(2)),
                        )
                    : null,
                label: Text('Appliquer DPA (${unitCostMru.toStringAsFixed(2)} MRU)'),
              ),
          ],
        );
      },
    ),
  );

  cNameCtrl.dispose();
  cCartonsCtrl.dispose();
  cUpcCtrl.dispose();
  cFobCtrl.dispose();
  rateCtrl.dispose();
  invoiceCtrl.dispose();
  freightCtrl.dispose();
  customsCtrl.dispose();
  transitCtrl.dispose();
  bankCtrl.dispose();
  cartonsCtrl.dispose();
  unitsPerCartonCtrl.dispose();
  lossUnitsCtrl.dispose();
  return result;
}

enum _SellCalcMode { marginPct, markupPct, foodCostPct, gainMru }

/// 💰 Assistant Fiche d'Article Pro — Aide au Calcul du Prix de Vente, Marges,
/// Food Cost Cible, Arrondi Commercial MRU & Grille Multi-Tarifs.
Future<SellingPriceAssistantResult?> showSellingPriceAssistantDialog({
  required BuildContext context,
  required PosPalette palette,
  String articleName = '',
  required double baseCostMru,
  double? lastPurchaseCostMru,
  double defaultTvaPercent = 16.0,
  bool isRestoDish = true,
  bool allowVipApply = true,
}) async {
  int costSource = 0; // 0 = base/PMP, 1 = DPA, 2 = max(PMP, DPA)
  final hasDpa = lastPurchaseCostMru != null && lastPurchaseCostMru > 0;
  _SellCalcMode mode =
      isRestoDish ? _SellCalcMode.foodCostPct : _SellCalcMode.marginPct;
  bool includeTva = defaultTvaPercent > 0;
  int roundingStep = 5; // 0 = exact, 5, 10, 50
  bool applyVip = false;

  final costCtrl = TextEditingController(
    text: baseCostMru > 0 ? baseCostMru.toStringAsFixed(1) : '60',
  );
  final paramCtrl = TextEditingController(
    text: isRestoDish ? '30' : '40',
  );
  final tvaCtrl = TextEditingController(
    text: defaultTvaPercent.toStringAsFixed(0),
  );

  double p(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0.0;

  double roundStep(double val, int step) {
    if (step <= 0) return double.parse(val.toStringAsFixed(1));
    return (val / step).ceil() * step.toDouble();
  }

  final res = await showDialog<SellingPriceAssistantResult>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        final cost = p(costCtrl).clamp(0.0, 1e12);
        final param = p(paramCtrl).clamp(0.0, 1e12);
        final tvaPct = includeTva ? p(tvaCtrl).clamp(0.0, 50.0) : 0.0;

        double priceHt;
        switch (mode) {
          case _SellCalcMode.marginPct:
            priceHt = cost * (1.0 + param / 100.0);
          case _SellCalcMode.markupPct:
            final denom = (1.0 - (param / 100.0)).clamp(0.05, 1.0);
            priceHt = cost / denom;
          case _SellCalcMode.foodCostPct:
            final fc = (param / 100.0).clamp(0.05, 0.98);
            priceHt = cost / fc;
          case _SellCalcMode.gainMru:
            priceHt = cost + param;
        }

        final tvaAmount = priceHt * (tvaPct / 100.0);
        final rawTtc = priceHt + tvaAmount;
        final retailTtc = roundStep(rawTtc, roundingStep);
        final effHt = tvaPct > 0 ? retailTtc / (1.0 + tvaPct / 100.0) : retailTtc;
        final gainHt = effHt - cost;
        final effMarginPct = cost > 0 ? (gainHt / cost) * 100.0 : 0.0;
        final effFoodCostPct = effHt > 0 ? (cost / effHt) * 100.0 : 0.0;
        final coeff = cost > 0 ? retailTtc / cost : 0.0;

        // Grille Multi-Tarifs
        final vipTtc = roundStep(
          (cost + gainHt * 0.78) * (1.0 + tvaPct / 100.0),
          roundingStep > 0 ? roundingStep : 5,
        );
        final semiWholesaleTtc = roundStep(
          (cost + gainHt * 0.55) * (1.0 + tvaPct / 100.0),
          roundingStep > 0 ? roundingStep : 5,
        );
        final wholesaleTtc = roundStep(
          (cost + gainHt * 0.35) * (1.0 + tvaPct / 100.0),
          roundingStep > 0 ? roundingStep : 5,
        );
        final minFloorTtc = roundStep(
          (cost * 1.05) * (1.0 + tvaPct / 100.0),
          1,
        );

        String paramLabel;
        String paramSuffix;
        switch (mode) {
          case _SellCalcMode.marginPct:
            paramLabel = 'Taux de Marge sur Coût (%)';
            paramSuffix = '%';
          case _SellCalcMode.markupPct:
            paramLabel = 'Taux de Marque sur CA HT (%)';
            paramSuffix = '%';
          case _SellCalcMode.foodCostPct:
            paramLabel = 'Objectif Food Cost (%)';
            paramSuffix = '%';
          case _SellCalcMode.gainMru:
            paramLabel = 'Gain Net souhaité (MRU HT)';
            paramSuffix = 'MRU';
        }

        return AlertDialog(
          backgroundColor: palette.surface,
          title: Row(
            children: [
              Icon(Icons.price_check_rounded, color: palette.success),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Aide au Calcul du Prix de Vente & Marges',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    if (articleName.trim().isNotEmpty)
                      Text(
                        articleName,
                        style: TextStyle(fontSize: 12, color: palette.textMuted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasDpa) ...[
                    Text(
                      'Base de Coût (Arbitrage PMP vs Dernier Achat)',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: palette.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: Text('PMP (${baseCostMru.toStringAsFixed(1)})'),
                          selected: costSource == 0,
                          onSelected: (_) => setD(() {
                            costSource = 0;
                            costCtrl.text = baseCostMru.toStringAsFixed(1);
                          }),
                        ),
                        ChoiceChip(
                          label: Text('Dernier Achat (${lastPurchaseCostMru.toStringAsFixed(1)})'),
                          selected: costSource == 1,
                          onSelected: (_) => setD(() {
                            costSource = 1;
                            costCtrl.text = lastPurchaseCostMru.toStringAsFixed(1);
                          }),
                        ),
                        ChoiceChip(
                          label: const Text('Max des 2 (Anti-Inflation)'),
                          selected: costSource == 2,
                          onSelected: (_) => setD(() {
                            costSource = 2;
                            final m = baseCostMru > lastPurchaseCostMru
                                ? baseCostMru
                                : lastPurchaseCostMru;
                            costCtrl.text = m.toStringAsFixed(1);
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: costCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText: isRestoDish
                                ? 'Coût Matière / Fiche Tech (MRU)'
                                : 'Coût d\'Achat Rendu (MRU)',
                            suffixText: 'MRU',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: tvaCtrl,
                          enabled: includeTva,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText: 'TVA (%)',
                            suffixIcon: Checkbox(
                              value: includeTva,
                              onChanged: (v) => setD(() => includeTva = v ?? false),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Méthode de calcul',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: palette.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Food Cost %'),
                        selected: mode == _SellCalcMode.foodCostPct,
                        onSelected: (_) => setD(() {
                          mode = _SellCalcMode.foodCostPct;
                          paramCtrl.text = '30';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('Marge %'),
                        selected: mode == _SellCalcMode.marginPct,
                        onSelected: (_) => setD(() {
                          mode = _SellCalcMode.marginPct;
                          paramCtrl.text = '50';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('Marque %'),
                        selected: mode == _SellCalcMode.markupPct,
                        onSelected: (_) => setD(() {
                          mode = _SellCalcMode.markupPct;
                          paramCtrl.text = '35';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('Gain MRU'),
                        selected: mode == _SellCalcMode.gainMru,
                        onSelected: (_) => setD(() {
                          mode = _SellCalcMode.gainMru;
                          paramCtrl.text = '100';
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: paramCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText: paramLabel,
                            suffixText: paramSuffix,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Wrap(
                        spacing: 4,
                        children: [0, 5, 10, 50].map((s) {
                          return ChoiceChip(
                            label: Text(
                              s == 0 ? 'Exact' : 'Arr.$s',
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: roundingStep == s,
                            onSelected: (_) => setD(() => roundingStep = s),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.success.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: palette.success.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('PRIX VENTE DÉTAIL TTC CONSEILLÉ :',
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                            Text(
                              '${retailTtc.toStringAsFixed(0)} MRU',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                                color: palette.success,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'HT : ${effHt.toStringAsFixed(1)} MRU · TVA (${tvaPct.toStringAsFixed(0)}%) : ${(retailTtc - effHt).toStringAsFixed(1)} MRU · Gain Net HT : +${gainHt.toStringAsFixed(1)} MRU',
                          style: TextStyle(fontSize: 11.5, color: palette.textMuted),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Food Cost : ${effFoodCostPct.toStringAsFixed(1)}% · Marge s/coût : +${effMarginPct.toStringAsFixed(1)}% · Coeff. : ×${coeff.toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        const Divider(height: 16),
                        const Text(
                          'Grille Multi-Tarifs suggérée & Sécurité',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _tierPill('VIP / Privilège', '${vipTtc.toStringAsFixed(0)} MRU', palette.primary),
                            _tierPill('Demi-Gros', '${semiWholesaleTtc.toStringAsFixed(0)} MRU', Colors.teal),
                            _tierPill('Gros B2B', '${wholesaleTtc.toStringAsFixed(0)} MRU', Colors.indigo),
                            _tierPill('🔒 Plancher Min', '${minFloorTtc.toStringAsFixed(0)} MRU', Colors.redAccent),
                          ],
                        ),
                        if (allowVipApply) ...[
                          const SizedBox(height: 8),
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: applyVip,
                            onChanged: (v) => setD(() => applyVip = v ?? false),
                            title: Text(
                              'Remplir aussi le Prix VIP (${vipTtc.toStringAsFixed(0)} MRU)',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer'),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              onPressed: retailTtc > 0
                  ? () => Navigator.of(ctx).pop(
                        SellingPriceAssistantResult(
                          retailPriceTtc: retailTtc,
                          vipPriceTtc: vipTtc,
                          semiWholesalePriceTtc: semiWholesaleTtc,
                          wholesalePriceTtc: wholesaleTtc,
                          minFloorPriceTtc: minFloorTtc,
                          applyVip: applyVip,
                        ),
                      )
                  : null,
              label: Text('Appliquer ${retailTtc.toStringAsFixed(0)} MRU'),
            ),
          ],
        );
      },
    ),
  );

  costCtrl.dispose();
  paramCtrl.dispose();
  tvaCtrl.dispose();
  return res;
}

Widget _tierPill(String label, String value, Color color) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
        Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
      ],
    ),
  );
}
