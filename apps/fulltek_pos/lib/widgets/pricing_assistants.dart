import 'package:flutter/material.dart';
import '../theme/fulltek_themes.dart';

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

        return AlertDialog(
          backgroundColor: palette.surface,
          title: Row(
            children: [
              Icon(Icons.calculate_rounded, color: palette.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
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
              ),
            ],
          ),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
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
                    '2. Frais d\'Approche (Conteneur, Douane, Transit, Port)',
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
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer'),
            ),
            if (hasExistingStock && projectedPmp > 0)
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(
                  double.parse(projectedPmp.toStringAsFixed(2)),
                ),
                child: Text('Appliquer PMP (${projectedPmp.toStringAsFixed(1)})'),
              ),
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
