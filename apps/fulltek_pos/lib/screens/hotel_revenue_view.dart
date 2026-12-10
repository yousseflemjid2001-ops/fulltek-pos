import 'package:flutter/material.dart';
import '../models/hotel_models.dart';
import '../services/export_helper.dart';
import '../services/hotel_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/whatsapp_share_chooser.dart';

/// Full·Tek Hotel — Sprint 5 : Tarification Dynamique (Yield / RMS),
/// Calendrier Saisons & Restrictions (MinLOS / Stop-Sell), Codes Promo,
/// Moteur Multi-Devises (MRU / EUR / USD / MAD / XOF) & Déclaration Taxe de Séjour.
class HotelRevenueView extends StatefulWidget {
  final PosStore store;
  final int initialTab;
  const HotelRevenueView({super.key, required this.store, this.initialTab = 0});

  @override
  State<HotelRevenueView> createState() => _HotelRevenueViewState();
}

class _HotelRevenueViewState extends State<HotelRevenueView> {
  static const _gold = Color(0xFFD4AF37);
  static const _teal = Color(0xFF0D9488);

  late final HotelStore _hotel;
  late int _tab;

  // Dynamic Rate Simulator state
  late String _simRoomTypeId;
  String _simRatePlan = 'BB';
  late String _simCheckIn;
  late String _simCheckOut;
  int _simAdults = 2;
  String _simPromo = '';
  String _simCurrency = 'EUR';
  double? _simOverrideOcc;

  // Multi-Currency Reception Converter state
  String _convCurrency = 'EUR';
  final _convAmountCtrl = TextEditingController(text: '200');

  // Fiscal Settings controllers
  late final TextEditingController _cityTaxCtrl;
  late final TextEditingController _tptCtrl;
  late final TextEditingController _vatCtrl;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 3);
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_onChanged);
    _simRoomTypeId =
        _hotel.roomTypes.isNotEmpty ? _hotel.roomTypes.first.id : 'RT-STD';
    final bdt = DateTime.tryParse(_hotel.businessDate) ?? DateTime.now();
    _simCheckIn = _hotel.fmtYmd(bdt);
    _simCheckOut = _hotel.fmtYmd(bdt.add(const Duration(days: 3)));
    _cityTaxCtrl = TextEditingController(
        text: _hotel.cityTaxPerNightMru.toStringAsFixed(0));
    _tptCtrl = TextEditingController(
        text: _hotel.tptPerNightMru.toStringAsFixed(0));
    _vatCtrl = TextEditingController(
        text: _hotel.vatRatePct.toStringAsFixed(1));
  }

  @override
  void dispose() {
    _hotel.removeListener(_onChanged);
    _convAmountCtrl.dispose();
    _cityTaxCtrl.dispose();
    _tptCtrl.dispose();
    _vatCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ==================== DIALOGS : SEASON, YIELD, PROMO ====================

  Future<void> _openSeasonDialog([HotelSeasonRule? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final multCtrl = TextEditingController(
        text: (existing?.priceMultiplierPct ?? 15).toStringAsFixed(0));
    final minLosCtrl =
        TextEditingController(text: '${existing?.minLos ?? 1}');
    String start = existing?.startDate ?? _hotel.businessDate;
    String end = existing?.endDate ??
        _hotel.fmtYmd((DateTime.tryParse(_hotel.businessDate) ?? DateTime.now())
            .add(const Duration(days: 15)));
    String rtId = existing?.roomTypeId ?? 'ALL';
    bool cta = existing?.cta ?? false;
    bool ctd = existing?.ctd ?? false;
    bool stopSell = existing?.stopSell ?? false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(
            existing == null
                ? 'Nouvelle Saison / Restriction'
                : 'Modifier Saison · ${existing.name}',
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
          ),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nom de la saison / événement *',
                      hintText: 'ex: Haute Saison, Ramadan, Congrès',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.date_range_rounded, size: 15),
                          label: Text('Début: $start'),
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate:
                                  DateTime.tryParse(start) ?? DateTime.now(),
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2032),
                            );
                            if (d != null) setD(() => start = _hotel.fmtYmd(d));
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.date_range_rounded, size: 15),
                          label: Text('Fin: $end'),
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate:
                                  DateTime.tryParse(end) ?? DateTime.now(),
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2032),
                            );
                            if (d != null) setD(() => end = _hotel.fmtYmd(d));
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: rtId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Catégorie concernée',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            const DropdownMenuItem(
                                value: 'ALL', child: Text('Toutes catégories')),
                            ..._hotel.roomTypes.map((rt) => DropdownMenuItem(
                                value: rt.id, child: Text(rt.name))),
                          ],
                          onChanged: (v) {
                            if (v != null) setD(() => rtId = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: multCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              signed: true),
                          decoration: const InputDecoration(
                            labelText: 'Ajustement Tarif (%)',
                            hintText: '+20 ou -15',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 95,
                        child: TextField(
                          controller: minLosCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'MinLOS',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: stopSell,
                    title: const Text('STOP-SELL (Fermer cette catégorie à la vente)',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.redAccent)),
                    onChanged: (v) => setD(() => stopSell = v ?? false),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: cta,
                          title: const Text('CTA (Fermé Arrivée)',
                              style: TextStyle(fontSize: 12)),
                          onChanged: (v) => setD(() => cta = v ?? false),
                        ),
                      ),
                      Expanded(
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: ctd,
                          title: const Text('CTD (Fermé Départ)',
                              style: TextStyle(fontSize: 12)),
                          onChanged: (v) => setD(() => ctd = v ?? false),
                        ),
                      ),
                    ],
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
                if (nameCtrl.text.trim().isEmpty) return;
                final rule = (existing ??
                        HotelSeasonRule(
                          id: 'SEA-${DateTime.now().microsecondsSinceEpoch}',
                          name: nameCtrl.text.trim(),
                          startDate: start,
                          endDate: end,
                        ))
                    .copyWith(
                  name: nameCtrl.text.trim(),
                  startDate: start,
                  endDate: end,
                  roomTypeId: rtId,
                  priceMultiplierPct:
                      double.tryParse(multCtrl.text.trim()) ?? 0,
                  minLos: int.tryParse(minLosCtrl.text.trim()) ?? 1,
                  cta: cta,
                  ctd: ctd,
                  stopSell: stopSell,
                );
                _hotel.upsertSeasonRule(rule);
                Navigator.of(ctx).pop();
                _toast('Saison "${rule.name}" enregistrée.');
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    multCtrl.dispose();
    minLosCtrl.dispose();
  }

  Future<void> _openYieldDialog([HotelYieldRule? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final minCtrl = TextEditingController(
        text: (existing?.minOccupancyPct ?? 75).toStringAsFixed(0));
    final maxCtrl = TextEditingController(
        text: (existing?.maxOccupancyPct ?? 100).toStringAsFixed(0));
    final adjCtrl = TextEditingController(
        text: (existing?.adjustmentPct ?? 15).toStringAsFixed(0));
    bool lastMin = existing?.lastMinuteOnly ?? false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Règle Yield Management (Occupation → Prix)',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Nom de la règle *',
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: minCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Occ. Min (%)',
                            border: OutlineInputBorder(),
                            isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: maxCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Occ. Max (%)',
                            border: OutlineInputBorder(),
                            isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: adjCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            signed: true),
                        decoration: const InputDecoration(
                            labelText: 'Ajust. (%)',
                            hintText: '+15 ou -10',
                            border: OutlineInputBorder(),
                            isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: lastMin,
                  title: const Text('Uniquement Last-Minute (Arrivée Jour J)',
                      style: TextStyle(fontSize: 12)),
                  onChanged: (v) => setD(() => lastMin = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                final rule = (existing ??
                        HotelYieldRule(
                          id: 'YLD-${DateTime.now().microsecondsSinceEpoch}',
                          name: nameCtrl.text.trim(),
                          minOccupancyPct: 70,
                          maxOccupancyPct: 100,
                          adjustmentPct: 10,
                        ))
                    .copyWith(
                  name: nameCtrl.text.trim(),
                  minOccupancyPct: double.tryParse(minCtrl.text.trim()) ?? 0,
                  maxOccupancyPct: double.tryParse(maxCtrl.text.trim()) ?? 100,
                  adjustmentPct: double.tryParse(adjCtrl.text.trim()) ?? 0,
                  lastMinuteOnly: lastMin,
                );
                _hotel.upsertYieldRule(rule);
                Navigator.of(ctx).pop();
                _toast('Règle Yield enregistrée.');
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    minCtrl.dispose();
    maxCtrl.dispose();
    adjCtrl.dispose();
  }

  Future<void> _openPromoDialog() async {
    final codeCtrl = TextEditingController();
    final lblCtrl = TextEditingController();
    final discCtrl = TextEditingController(text: '10');
    final freeCtrl = TextEditingController(text: '0');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nouveau Code Promo / Package',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(
                    labelText: 'Code Promo (ex: SUMMER20, BUSINESS) *',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: lblCtrl,
                decoration: const InputDecoration(
                    labelText: 'Libellé',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: discCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Remise (%)',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: freeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: '1 nuit offerte dès X nuits',
                          hintText: 'ex: 4',
                          border: OutlineInputBorder(),
                          isDense: true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              final c = codeCtrl.text.trim().toUpperCase();
              if (c.isEmpty) return;
              _hotel.upsertPromoCode(HotelPromoCode(
                id: 'PRM-${DateTime.now().microsecondsSinceEpoch}',
                code: c,
                label: lblCtrl.text.trim().isEmpty
                    ? 'Promo $c'
                    : lblCtrl.text.trim(),
                discountPct: double.tryParse(discCtrl.text.trim()) ?? 0,
                freeNightsThreshold: int.tryParse(freeCtrl.text.trim()) ?? 0,
              ));
              Navigator.of(ctx).pop();
              _toast('Code Promo $c créé.');
            },
            child: const Text('Créer'),
          ),
        ],
      ),
    );
    codeCtrl.dispose();
    lblCtrl.dispose();
    discCtrl.dispose();
    freeCtrl.dispose();
  }

  String _buildTaxDeclarationHtml() {
    final dec = _hotel.computeCityTaxDeclaration();
    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;max-width:740px;margin:0 auto;">
  <div style="background:#0a1426;color:#fff;padding:16px 20px;border-radius:10px;display:flex;justify-content:space-between;align-items:center;">
    <div>
      <div style="color:#d4af37;font-size:16px;font-weight:900;">DÉCLARATION TAXE DE SÉJOUR, TPT &amp; TVA HÔTELIÈRE</div>
      <div style="font-size:11px;color:#cbd5e1;">${widget.store.tenantName} · NIF: ${widget.store.storeNif.isEmpty ? '—' : widget.store.storeNif}</div>
    </div>
    <div style="font-size:12px;font-weight:800;">Date : ${_hotel.businessDate}</div>
  </div>
  <table style="width:100%;border-collapse:collapse;margin-top:16px;font-size:12.5px;">
    <tr><td style="border:1px solid #cbd5e1;padding:8px;"><b>Total Nuitées vendues</b></td><td style="border:1px solid #cbd5e1;padding:8px;text-align:right;font-weight:800;">${dec.totalNights} nuitées</td></tr>
    <tr><td style="border:1px solid #cbd5e1;padding:8px;"><b>Nuitées Adultes taxables</b></td><td style="border:1px solid #cbd5e1;padding:8px;text-align:right;font-weight:800;">${dec.totalTaxableAdultNights} pers./nuit</td></tr>
    <tr><td style="border:1px solid #cbd5e1;padding:8px;"><b>Taxe de Séjour (${_hotel.cityTaxPerNightMru.toStringAsFixed(0)} MRU / ${_hotel.cityTaxPerAdult ? "adulte" : "chambre"})</b></td><td style="border:1px solid #cbd5e1;padding:8px;text-align:right;font-weight:900;color:#0d9488;">${dec.totalCityTaxMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="border:1px solid #cbd5e1;padding:8px;"><b>TPT — Taxe Promotion Touristique (${_hotel.tptPerNightMru.toStringAsFixed(0)} MRU)</b></td><td style="border:1px solid #cbd5e1;padding:8px;text-align:right;font-weight:800;">${dec.totalTptMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="border:1px solid #cbd5e1;padding:8px;"><b>CA Hébergement Taxable</b></td><td style="border:1px solid #cbd5e1;padding:8px;text-align:right;">${dec.totalTaxableRoomRevMru.toStringAsFixed(0)} MRU</td></tr>
    <tr style="background:#f8fafc;"><td style="border:1px solid #cbd5e1;padding:8px;"><b>TVA Collectée Estimée (${_hotel.vatRatePct.toStringAsFixed(1)} %)</b></td><td style="border:1px solid #cbd5e1;padding:8px;text-align:right;font-weight:900;">${dec.estimatedVatMru.toStringAsFixed(0)} MRU</td></tr>
  </table>
</div>
''';
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                selected: _tab == 0,
                avatar: const Icon(Icons.trending_up_rounded, size: 16),
                label: const Text('Simulateur & Yield RMS'),
                onSelected: (_) => setState(() => _tab = 0),
              ),
              ChoiceChip(
                selected: _tab == 1,
                avatar: const Icon(Icons.calendar_month_rounded, size: 16),
                label: Text(
                    'Saisons, Restrictions & Promos (${_hotel.seasonRules.length})'),
                onSelected: (_) => setState(() => _tab = 1),
              ),
              ChoiceChip(
                selected: _tab == 2,
                avatar: const Icon(Icons.currency_exchange_rounded, size: 16),
                label: const Text('Multi-Devises (MRU/EUR/USD)'),
                onSelected: (_) => setState(() => _tab = 2),
              ),
              ChoiceChip(
                selected: _tab == 3,
                avatar: const Icon(Icons.account_balance_rounded, size: 16),
                label: const Text('Taxe de Séjour & TVA'),
                onSelected: (_) => setState(() => _tab = 3),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (_tab) {
              0 => _buildYieldSimulatorTab(p),
              1 => _buildSeasonsPromosTab(p),
              2 => _buildMultiCurrencyTab(p),
              _ => _buildFiscalTab(p),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildYieldSimulatorTab(PosPalette p) {
    final q = _hotel.quoteDynamicRate(
      roomTypeId: _simRoomTypeId,
      ratePlanCode: _simRatePlan,
      checkInDate: _simCheckIn,
      checkOutDate: _simCheckOut,
      adults: _simAdults,
      promoCode: _simPromo,
      currencyCode: _simCurrency,
      overrideOccupancyPct: _simOverrideOcc,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Left: Live Dynamic Pricing Simulator
        Expanded(
          flex: 5,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.show_chart_rounded, color: _gold),
                      SizedBox(width: 8),
                      Text('Simulateur Tarifaire Dynamique (RMS)',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14.5)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _hotel.roomTypes
                                  .any((r) => r.id == _simRoomTypeId)
                              ? _simRoomTypeId
                              : _hotel.roomTypes.first.id,
                          isExpanded: true,
                          decoration: const InputDecoration(
                              labelText: 'Catégorie',
                              isDense: true,
                              border: OutlineInputBorder()),
                          items: _hotel.roomTypes
                              .map((rt) => DropdownMenuItem(
                                  value: rt.id, child: Text(rt.name)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _simRoomTypeId = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _simRatePlan,
                          isExpanded: true,
                          decoration: const InputDecoration(
                              labelText: 'Plan Tarifaire',
                              isDense: true,
                              border: OutlineInputBorder()),
                          items: _hotel.ratePlans
                              .map((rp) => DropdownMenuItem(
                                  value: rp.code, child: Text(rp.name)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _simRatePlan = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: context,
                              initialDate:
                                  DateTime.tryParse(_simCheckIn) ?? DateTime.now(),
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2032),
                            );
                            if (d != null) {
                              setState(() {
                                _simCheckIn = _hotel.fmtYmd(d);
                                if (_simCheckOut.compareTo(_simCheckIn) <= 0) {
                                  _simCheckOut = _hotel
                                      .fmtYmd(d.add(const Duration(days: 2)));
                                }
                              });
                            }
                          },
                          child: Text('Du : $_simCheckIn'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: context,
                              initialDate: DateTime.tryParse(_simCheckOut) ??
                                  DateTime.now().add(const Duration(days: 2)),
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2032),
                            );
                            if (d != null) {
                              setState(() => _simCheckOut = _hotel.fmtYmd(d));
                            }
                          },
                          child: Text('Au : $_simCheckOut'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _simPromo,
                          isExpanded: true,
                          decoration: const InputDecoration(
                              labelText: 'Code Promo',
                              isDense: true,
                              border: OutlineInputBorder()),
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Aucun code promo')),
                            ..._hotel.promoCodes
                                .where((pr) => pr.active)
                                .map((pr) => DropdownMenuItem(
                                    value: pr.code,
                                    child: Text('${pr.code} · ${pr.label}'))),
                          ],
                          onChanged: (v) => setState(() => _simPromo = v ?? ''),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 110,
                        child: DropdownButtonFormField<String>(
                          value: _simCurrency,
                          isExpanded: true,
                          decoration: const InputDecoration(
                              labelText: 'Devise',
                              isDense: true,
                              border: OutlineInputBorder()),
                          items: _hotel.currencyRates
                              .map((c) => DropdownMenuItem(
                                  value: c.code,
                                  child: Text('${c.code} (${c.symbol})')))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _simCurrency = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        'Simulation Occupation : ${(q.occupancyPctUsed).toStringAsFixed(0)} %',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                      Expanded(
                        child: Slider(
                          value: q.occupancyPctUsed.clamp(0, 100),
                          min: 0,
                          max: 100,
                          activeColor: _gold,
                          onChanged: (v) =>
                              setState(() => _simOverrideOcc = v),
                        ),
                      ),
                    ],
                  ),
                  if (q.restrictionBlock != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.redAccent),
                      ),
                      child: Text('${q.restrictionBlock!}',
                          style: const TextStyle(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.w900,
                              fontSize: 12)),
                    ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A1426),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _gold.withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Saison : ${q.appliedSeasonName}',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 11.5)),
                        Text('Yield : ${q.appliedYieldName}',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 11.5)),
                        const Divider(color: Colors.white24, height: 14),
                        Text(
                          'Tarif Nuitée Dynamique : ${q.finalNightlyMru.toStringAsFixed(0)} MRU / nuit',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 14),
                        ),
                        if (q.promoDiscountMru > 0)
                          Text(
                            'Remise Promo : -${q.promoDiscountMru.toStringAsFixed(0)} MRU',
                            style: const TextStyle(
                                color: Color(0xFF34D399),
                                fontWeight: FontWeight.w800,
                                fontSize: 12),
                          ),
                        const SizedBox(height: 6),
                        Text(
                          'TOTAL SÉJOUR : ${q.grandTotalMru.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                              color: _gold,
                              fontWeight: FontWeight.w900,
                              fontSize: 17),
                        ),
                        if (_simCurrency != 'MRU')
                          Text(
                            '≈ ${q.grandTotalForeign.toStringAsFixed(2)} ${q.currencySymbol} ($_simCurrency)',
                            style: const TextStyle(
                                color: Color(0xFF38BDF8),
                                fontWeight: FontWeight.w900,
                                fontSize: 14),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Right: Yield Rules List
        Expanded(
          flex: 5,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Règles Yield Automatiques',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14.5)),
                    ),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('+ Règle Yield'),
                      onPressed: () => _openYieldDialog(),
                    ),
                  ],
                ),
                const Divider(height: 16),
                Expanded(
                  child: ListView.separated(
                    itemCount: _hotel.yieldRules.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final y = _hotel.yieldRules[idx];
                      final isPos = y.adjustmentPct >= 0;
                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: (isPos ? _teal : Colors.orange)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${isPos ? "+" : ""}${y.adjustmentPct.toStringAsFixed(0)} %',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: isPos ? _teal : Colors.orange),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(y.name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5)),
                                  Text(
                                    'Occupation ${y.minOccupancyPct.toStringAsFixed(0)}% → ${y.maxOccupancyPct.toStringAsFixed(0)}%${y.lastMinuteOnly ? " · Last-Minute J-0" : ""}',
                                    style: TextStyle(
                                        fontSize: 11, color: p.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: y.active,
                              onChanged: (v) =>
                                  _hotel.upsertYieldRule(y.copyWith(active: v)),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 18, color: Colors.redAccent),
                              onPressed: () => _hotel.deleteYieldRule(y.id),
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
        ),
      ],
    );
  }

  Widget _buildSeasonsPromosTab(PosPalette p) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 6,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Calendrier Saisons & Restrictions',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14.5)),
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('+ Saison / Stop-Sell'),
                      onPressed: () => _openSeasonDialog(),
                    ),
                  ],
                ),
                const Divider(height: 16),
                Expanded(
                  child: ListView.separated(
                    itemCount: _hotel.seasonRules.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final s = _hotel.seasonRules[idx];
                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: s.stopSell ? Colors.redAccent : p.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${s.name} (${s.priceMultiplierPct >= 0 ? "+" : ""}${s.priceMultiplierPct.toStringAsFixed(0)}%)',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13),
                                  ),
                                  Text(
                                    '${s.startDate} → ${s.endDate} · MinLOS: ${s.minLos}n${s.stopSell ? " · STOP-SELL" : ""}${s.cta ? " · CTA" : ""}${s.ctd ? " · CTD" : ""}',
                                    style: TextStyle(
                                        fontSize: 11.5, color: p.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit_rounded, size: 18),
                              onPressed: () => _openSeasonDialog(s),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 18, color: Colors.redAccent),
                              onPressed: () => _hotel.deleteSeasonRule(s.id),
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
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 4,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Codes Promo & Packages',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14.5)),
                    ),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.local_offer_rounded, size: 15),
                      label: const Text('+ Code'),
                      onPressed: _openPromoDialog,
                    ),
                  ],
                ),
                const Divider(height: 16),
                Expanded(
                  child: ListView.separated(
                    itemCount: _hotel.promoCodes.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final pr = _hotel.promoCodes[idx];
                      return ListTile(
                        dense: true,
                        tileColor: p.surfaceAlt,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        title: Text(pr.code,
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, color: _gold)),
                        subtitle: Text(pr.label,
                            style: const TextStyle(fontSize: 11.5)),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 18, color: Colors.redAccent),
                          onPressed: () => _hotel.deletePromoCode(pr.id),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMultiCurrencyTab(PosPalette p) {
    final foreignAmt = double.tryParse(_convAmountCtrl.text.trim()) ?? 0;
    final mruEq = _hotel.convertToMru(foreignAmt, _convCurrency);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 6,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Taux de Change Officiels Hôtel (1 Devise = X MRU)',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
                const Divider(height: 16),
                Expanded(
                  child: ListView.separated(
                    itemCount: _hotel.currencyRates.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final c = _hotel.currencyRates[idx];
                      return ListTile(
                        tileColor: p.surfaceAlt,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        leading: CircleAvatar(
                          backgroundColor: _gold.withValues(alpha: 0.18),
                          child: Text(c.symbol,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: _gold)),
                        ),
                        title: Text('${c.code} (${c.symbol})',
                            style:
                                const TextStyle(fontWeight: FontWeight.w900)),
                        subtitle: Text('Mis à jour : ${c.updatedAt}',
                            style: const TextStyle(fontSize: 11)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '1 ${c.code} = ${c.rateToMru} MRU',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 13),
                            ),
                            if (c.code != 'MRU')
                              IconButton(
                                icon: const Icon(Icons.edit_rounded, size: 18),
                                onPressed: () async {
                                  final ctrl = TextEditingController(
                                      text: '${c.rateToMru}');
                                  final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: Text('Taux ${c.code} → MRU'),
                                      content: TextField(
                                        controller: ctrl,
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                                decimal: true),
                                        decoration: InputDecoration(
                                            labelText: '1 ${c.code} = ? MRU',
                                            border: const OutlineInputBorder()),
                                      ),
                                      actions: [
                                        TextButton(
                                            onPressed: () =>
                                                Navigator.of(ctx).pop(false),
                                            child: const Text('Annuler')),
                                        FilledButton(
                                            onPressed: () =>
                                                Navigator.of(ctx).pop(true),
                                            child: const Text('Valider')),
                                      ],
                                    ),
                                  );
                                  if (ok == true) {
                                    final v =
                                        double.tryParse(ctrl.text.trim()) ?? 0;
                                    if (v > 0) {
                                      _hotel.updateCurrencyRate(c.code, v);
                                      _toast('Taux ${c.code} mis à jour.');
                                    }
                                  }
                                  ctrl.dispose();
                                },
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
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 4,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Convertisseur Réception (Encaissement Devises)',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _convCurrency,
                  decoration: const InputDecoration(
                      labelText: 'Devise remise par le client',
                      border: OutlineInputBorder(),
                      isDense: true),
                  items: _hotel.currencyRates
                      .where((c) => c.code != 'MRU')
                      .map((c) => DropdownMenuItem(
                          value: c.code,
                          child: Text('${c.code} (${c.symbol})')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _convCurrency = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _convAmountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Montant en $_convCurrency',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A1426),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _gold.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Équivalent Comptable Légal (MRU) :',
                          style:
                              TextStyle(color: Colors.white70, fontSize: 11.5)),
                      const SizedBox(height: 4),
                      Text(
                        '${mruEq.toStringAsFixed(0)} MRU',
                        style: const TextStyle(
                            color: _gold,
                            fontWeight: FontWeight.w900,
                            fontSize: 22),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFiscalTab(PosPalette p) {
    final dec = _hotel.computeCityTaxDeclaration();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Paramétrage Taxe de Séjour, TPT & TVA Hôtelière',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _cityTaxCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Taxe de Séjour / Nuitée (MRU)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _tptCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'TPT Promotion Touristique (MRU)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _vatCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'TVA Hôtelière (%)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: _hotel.cityTaxPerAdult,
                      onChanged: (v) => _hotel.updateFiscalSettings(
                        cityTaxMru:
                            double.tryParse(_cityTaxCtrl.text.trim()) ?? 0,
                        tptMru: double.tryParse(_tptCtrl.text.trim()) ?? 0,
                        vatPct: double.tryParse(_vatCtrl.text.trim()) ?? 16,
                        perAdult: v ?? true,
                        exemptChildren: _hotel.cityTaxExemptChildren,
                      ),
                    ),
                    const Text('Calculer par adulte / nuitée',
                        style: TextStyle(fontSize: 12.5)),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: _hotel.cityTaxExemptChildren,
                      onChanged: (v) => _hotel.updateFiscalSettings(
                        cityTaxMru:
                            double.tryParse(_cityTaxCtrl.text.trim()) ?? 0,
                        tptMru: double.tryParse(_tptCtrl.text.trim()) ?? 0,
                        vatPct: double.tryParse(_vatCtrl.text.trim()) ?? 16,
                        perAdult: _hotel.cityTaxPerAdult,
                        exemptChildren: v ?? true,
                      ),
                    ),
                    const Text('Exonérer les enfants automatiquement',
                        style: TextStyle(fontSize: 12.5)),
                  ],
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.save_rounded, size: 16),
                  label: const Text('Enregistrer Taux Fiscaux'),
                  onPressed: () {
                    _hotel.updateFiscalSettings(
                      cityTaxMru:
                          double.tryParse(_cityTaxCtrl.text.trim()) ?? 0,
                      tptMru: double.tryParse(_tptCtrl.text.trim()) ?? 0,
                      vatPct: double.tryParse(_vatCtrl.text.trim()) ?? 16,
                      perAdult: _hotel.cityTaxPerAdult,
                      exemptChildren: _hotel.cityTaxExemptChildren,
                    );
                    _toast('Paramètres fiscaux hôtel enregistrés.');
                  },
                ),
              ],
            ),
            const Divider(height: 24),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _statBox('Nuitées Taxables', '${dec.totalNights}', _teal, p),
                _statBox('Taxe de Séjour Due',
                    '${dec.totalCityTaxMru.toStringAsFixed(0)} MRU', _gold, p),
                _statBox('TPT Due', '${dec.totalTptMru.toStringAsFixed(0)} MRU',
                    const Color(0xFF4F46E5), p),
                _statBox(
                    'TVA Collectée Estimée',
                    '${dec.estimatedVatMru.toStringAsFixed(0)} MRU',
                    Colors.blueAccent,
                    p),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text('Imprimer Déclaration PDF A4'),
                  onPressed: () => printReportA4Html(
                    'Déclaration Taxe Séjour ${_hotel.businessDate}',
                    _buildTaxDeclarationHtml(),
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.share_rounded, size: 16),
                  label: const Text('WhatsApp PDF'),
                  onPressed: () {
                    final msg =
                        'Déclaration Taxe de Séjour - ${widget.store.tenantName}\nNuitées: ${dec.totalNights} | Taxe Séjour: ${dec.totalCityTaxMru.toStringAsFixed(0)} MRU | TVA estimée: ${dec.estimatedVatMru.toStringAsFixed(0)} MRU';
                    showWhatsAppShareChooser(
                      context: context,
                      title: 'Déclaration Fiscale Hôtel',
                      messageText: msg,
                      tenantCode: widget.store.tenantCode,
                      buildPdfHtml: _buildTaxDeclarationHtml,
                      onExportPdf: () => printReportA4Html(
                        'Déclaration Taxe Séjour',
                        _buildTaxDeclarationHtml(),
                      ),
                      onOpenWhatsApp: () => openExternalUrl(
                        'https://wa.me/?text=${Uri.encodeComponent(msg)}',
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statBox(String lbl, String val, Color c, PosPalette p) => Container(
        width: 195,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(lbl, style: TextStyle(fontSize: 11, color: p.textMuted)),
            const SizedBox(height: 4),
            Text(val,
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w900, color: c)),
          ],
        ),
      );
}
