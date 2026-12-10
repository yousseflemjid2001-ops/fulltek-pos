import 'package:flutter/material.dart';
import '../models/hotel_models.dart';
import '../services/export_helper.dart';
import '../services/hotel_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/whatsapp_share_chooser.dart';

/// 🌙 Full·Tek Hotel — Sprint 6 : Assistant Night Audit Guidé en 5 Étapes,
/// Main Courante Hôtelière (PDF/Excel), Forecast 30/60/90j,
/// Budget Mensuel USALI vs Réalisé, Commissions OTAs & Journal d'Audit Anti-Fraude.
class HotelNightAuditProView extends StatefulWidget {
  final PosStore store;
  final int initialTab;
  const HotelNightAuditProView({
    super.key,
    required this.store,
    this.initialTab = 0,
  });

  @override
  State<HotelNightAuditProView> createState() => _HotelNightAuditProViewState();
}

class _HotelNightAuditProViewState extends State<HotelNightAuditProView> {
  static const _gold = Color(0xFFD4AF37);
  static const _teal = Color(0xFF0D9488);

  late final HotelStore _hotel;
  late int _tab;
  int _forecastHorizon = 30;
  String _auditFilter = 'ALL'; // ALL | ALERT | CREDIT_NOTE | NIGHT_AUDIT

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 3);
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_onChanged);
  }

  @override
  void dispose() {
    _hotel.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _buildMainCouranteHtml() {
    final rows = _hotel.inHouseReservations.map((r) {
      final roomRev = r.folioLines
          .where((l) => !l.isCredit && (l.kind == 'NIGHT' || l.kind == 'CITY_TAX'))
          .fold<double>(0, (s, l) => s + l.amountMru);
      final fbRev = r.folioLines
          .where((l) => !l.isCredit && (l.kind == 'POS_RESTO' || l.kind == 'MINIBAR'))
          .fold<double>(0, (s, l) => s + l.amountMru);
      final otherRev = r.totalChargesMru - roomRev - fbRev;
      return '''
<tr>
  <td style="border:1px solid #cbd5e1;padding:6px;font-weight:800;">${_hotel.roomNumberFor(r.roomId)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${r.guestName} (${r.code})</td>
  <td style="border:1px solid #cbd5e1;padding:6px;text-align:right;">${roomRev.toStringAsFixed(0)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;text-align:right;">${fbRev.toStringAsFixed(0)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;text-align:right;">${otherRev.toStringAsFixed(0)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;text-align:right;">${r.totalCreditsMru.toStringAsFixed(0)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;text-align:right;font-weight:900;">${r.balanceDueMru.toStringAsFixed(0)} MRU</td>
</tr>''';
    }).join('\n');

    final latest = _hotel.nightAudits.firstOrNull;
    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;max-width:820px;margin:0 auto;">
  <div style="background:#0a1426;color:#fff;padding:16px 20px;border-radius:10px;display:flex;justify-content:space-between;align-items:center;">
    <div>
      <div style="color:#d4af37;font-size:17px;font-weight:900;">MAIN COURANTE HÔTELIÈRE &amp; FLASH REPORT USALI</div>
      <div style="font-size:11px;color:#cbd5e1;">${widget.store.tenantName} · Business Date : ${_hotel.businessDate}</div>
    </div>
    <div style="text-align:right;font-size:11.5px;">
      TO : ${_hotel.currentOccupancyPct.toStringAsFixed(1)} % · In-House : ${_hotel.inHouseReservations.length} ch.
    </div>
  </div>
  ${latest != null ? '''
  <div style="display:flex;gap:8px;margin:12px 0;font-size:11.5px;">
    <div style="flex:1;border:1px solid #cbd5e1;border-radius:8px;padding:8px;"><b>Dernier Audit (${latest.businessDate})</b><br/>TO : ${latest.occupancyPct.toStringAsFixed(1)}%</div>
    <div style="flex:1;border:1px solid #cbd5e1;border-radius:8px;padding:8px;"><b>ADR</b><br/>${latest.adrMru.toStringAsFixed(0)} MRU</div>
    <div style="flex:1;border:1px solid #cbd5e1;border-radius:8px;padding:8px;"><b>RevPAR</b><br/>${latest.revParMru.toStringAsFixed(0)} MRU</div>
    <div style="flex:1;background:#0a1426;color:#d4af37;border-radius:8px;padding:8px;"><b>CA Total Jour</b><br/>${latest.totalRevenueMru.toStringAsFixed(0)} MRU</div>
  </div>''' : ''}
  <table style="width:100%;border-collapse:collapse;font-size:11.5px;margin-top:10px;">
    <thead>
      <tr style="background:#0a1426;color:#fff;">
        <th style="padding:6px;border:1px solid #0a1426;">Ch.</th>
        <th style="padding:6px;border:1px solid #0a1426;">Client / Réf.</th>
        <th style="padding:6px;border:1px solid #0a1426;">706 Héberg.</th>
        <th style="padding:6px;border:1px solid #0a1426;">701 F&amp;B</th>
        <th style="padding:6px;border:1px solid #0a1426;">708 Extras</th>
        <th style="padding:6px;border:1px solid #0a1426;">Réglé / Arrhes</th>
        <th style="padding:6px;border:1px solid #0a1426;">Solde 4111</th>
      </tr>
    </thead>
    <tbody>${rows.isEmpty ? '<tr><td colspan="7" style="padding:10px;text-align:center;">Aucune chambre occupée.</td></tr>' : rows}</tbody>
  </table>
</div>
''';
  }

  String _buildMainCouranteCsv() {
    final buf = StringBuffer('\uFEFF');
    buf.writeln('BusinessDate;Chambre;Code;Client;TotalCharges;TotalCredits;SoldeGuestLedger4111');
    for (final r in _hotel.inHouseReservations) {
      buf.writeln(
          '"${_hotel.businessDate}";"${_hotel.roomNumberFor(r.roomId)}";"${r.code}";"${r.guestName}";${r.totalChargesMru.toStringAsFixed(0)};${r.totalCreditsMru.toStringAsFixed(0)};${r.balanceDueMru.toStringAsFixed(0)}');
    }
    return buf.toString();
  }

  Future<void> _openEditBudgetDialog(String monthKey) async {
    final cur = _hotel.budgetForMonth(monthKey);
    final roomCtrl = TextEditingController(
        text: cur.targetRoomRevMru.toStringAsFixed(0));
    final fbCtrl =
        TextEditingController(text: cur.targetFbRevMru.toStringAsFixed(0));
    final othCtrl = TextEditingController(
        text: cur.targetOtherRevMru.toStringAsFixed(0));
    final occCtrl = TextEditingController(
        text: cur.targetOccupancyPct.toStringAsFixed(0));

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Budget Mensuel USALI · $monthKey',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: roomCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Objectif 706 Hébergement (MRU)',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: fbCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Objectif 701 Restauration & Minibar (MRU)',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: othCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Objectif 708 Spa / MICE / Parking (MRU)',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: occCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Objectif Taux d\'Occupation (%)',
                    border: OutlineInputBorder(),
                    isDense: true),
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
              _hotel.upsertMonthlyBudget(HotelMonthlyBudget(
                monthKey: monthKey,
                targetRoomRevMru: double.tryParse(roomCtrl.text.trim()) ?? 0,
                targetFbRevMru: double.tryParse(fbCtrl.text.trim()) ?? 0,
                targetOtherRevMru: double.tryParse(othCtrl.text.trim()) ?? 0,
                targetOccupancyPct: double.tryParse(occCtrl.text.trim()) ?? 75,
              ));
              Navigator.of(ctx).pop();
              _toast('✅ Budget mensuel $monthKey enregistré.');
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    roomCtrl.dispose();
    fbCtrl.dispose();
    othCtrl.dispose();
    occCtrl.dispose();
  }

  Future<void> _openAddOtaDialog() async {
    String channel = 'Booking.com';
    final resCtrl = TextEditingController();
    final grossCtrl = TextEditingController(text: '45000');
    final pctCtrl = TextEditingController(text: '15');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Enregistrer Commission OTA / Agence',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: channel,
                  decoration: const InputDecoration(
                      labelText: 'Canal OTA / Agence',
                      border: OutlineInputBorder(),
                      isDense: true),
                  items: const [
                    DropdownMenuItem(
                        value: 'Booking.com', child: Text('Booking.com (15%)')),
                    DropdownMenuItem(
                        value: 'Expedia', child: Text('Expedia (18%)')),
                    DropdownMenuItem(
                        value: 'Airbnb', child: Text('Airbnb (14%)')),
                    DropdownMenuItem(
                        value: 'Agoda', child: Text('Agoda (15%)')),
                    DropdownMenuItem(
                        value: 'Agence Locale',
                        child: Text('Agence Locale (10%)')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setD(() {
                      channel = v;
                      pctCtrl.text = v == 'Expedia'
                          ? '18'
                          : (v == 'Agence Locale'
                              ? '10'
                              : (v == 'Airbnb' ? '14' : '15'));
                    });
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: resCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Réf. Réservation (ex: RES-0001)',
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: grossCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Montant Brut (MRU)',
                            border: OutlineInputBorder(),
                            isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: pctCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Comm. (%)',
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
                final gross = double.tryParse(grossCtrl.text.trim()) ?? 0;
                final pct = double.tryParse(pctCtrl.text.trim()) ?? 15;
                if (gross <= 0) return;
                _hotel.addOtaCommission(
                  channel: channel,
                  reservationCode: resCtrl.text.trim().isEmpty
                      ? 'OTA-${DateTime.now().millisecond}'
                      : resCtrl.text.trim(),
                  grossAmountMru: gross,
                  commissionPct: pct,
                );
                Navigator.of(ctx).pop();
                _toast('✅ Commission $channel enregistrée.');
              },
              child: const Text('Ajouter'),
            ),
          ],
        ),
      ),
    );
    resCtrl.dispose();
    grossCtrl.dispose();
    pctCtrl.dispose();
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
                avatar: const Icon(Icons.nightlight_round, size: 16),
                label: const Text('Night Audit 5 Étapes & Main Courante'),
                onSelected: (_) => setState(() => _tab = 0),
              ),
              ChoiceChip(
                selected: _tab == 1,
                avatar: const Icon(Icons.show_chart_rounded, size: 16),
                label: const Text('Forecast 30/60/90j & Pick-Up'),
                onSelected: (_) => setState(() => _tab = 1),
              ),
              ChoiceChip(
                selected: _tab == 2,
                avatar: const Icon(Icons.pie_chart_rounded, size: 16),
                label: const Text('Budget USALI & Commissions OTA'),
                onSelected: (_) => setState(() => _tab = 2),
              ),
              ChoiceChip(
                selected: _tab == 3,
                avatar: const Icon(Icons.shield_rounded, size: 16),
                label: Text('Audit Trail Anti-Fraude (${_hotel.auditTrail.length})'),
                onSelected: (_) => setState(() => _tab = 3),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (_tab) {
              0 => _buildWizardTab(p),
              1 => _buildForecastTab(p),
              2 => _buildBudgetOtaTab(p),
              _ => _buildAuditTrailTab(p),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildWizardTab(PosPalette p) {
    final chk = _hotel.runPreNightAuditCheck();
    final staffName = widget.store.currentStaff?.name ?? 'Night Auditor';
    final latest = _hotel.nightAudits.firstOrNull;
    final flashMsg = latest == null
        ? 'Flash Report Direction - ${widget.store.tenantName} (${_hotel.businessDate})\nTO: ${_hotel.currentOccupancyPct.toStringAsFixed(1)}% | Chambres In-House: ${_hotel.inHouseReservations.length}'
        : 'Flash Report Night Audit (${latest.businessDate}) - ${widget.store.tenantName}\nTO: ${latest.occupancyPct.toStringAsFixed(1)}% (${latest.occupiedRooms}/${latest.availableRooms} ch.)\nADR: ${latest.adrMru.toStringAsFixed(0)} MRU | RevPAR: ${latest.revParMru.toStringAsFixed(0)} MRU\nCA Total: ${latest.totalRevenueMru.toStringAsFixed(0)} MRU';

    Widget stepCard({
      required int num,
      required String title,
      required String subtitle,
      required bool ok,
      Widget? trailing,
    }) {
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: p.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: ok ? _teal.withValues(alpha: 0.45) : Colors.amber,
          ),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor: (ok ? _teal : Colors.amber).withValues(alpha: 0.18),
              child: Text('$num',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: ok ? _teal : Colors.amber.shade800)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 13)),
                  Text(subtitle,
                      style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                ],
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Left: 5-Step Guided Night Audit Checklist
        Expanded(
          flex: 6,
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
                  Row(
                    children: [
                      const Icon(Icons.nightlight_round, color: _gold),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Assistant Night Audit Guidé · Journée ${_hotel.businessDate}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  stepCard(
                    num: 1,
                    title: 'Contrôle Arrivées en attente (${chk.pendingArrivalsCount})',
                    subtitle: chk.pendingArrivalsCount == 0
                        ? 'Toutes les arrivées du jour ont été traitées.'
                        : 'Effectuez Check-In ou marquez No-Show avant clôture.',
                    ok: chk.pendingArrivalsCount == 0,
                    trailing: chk.pendingArrivalsCount > 0
                        ? OutlinedButton(
                            onPressed: () {
                              for (final r in _hotel.arrivalsToday) {
                                _hotel.cancelReservation(r.id,
                                    noShow: true,
                                    penaltyMru: r.nightlyRateMru,
                                    reason: 'No-Show Night Audit');
                              }
                              _toast('Arrivées non venues marquées No-Show.');
                            },
                            child: const Text('Marquer No-Show',
                                style: TextStyle(fontSize: 11.5)),
                          )
                        : const Icon(Icons.check_circle_rounded, color: _teal),
                  ),
                  stepCard(
                    num: 2,
                    title: 'Contrôle Départs non clôturés (${chk.overdueDeparturesCount})',
                    subtitle: chk.overdueDeparturesCount == 0
                        ? 'Aucun départ en retard sur la journée.'
                        : 'Validez les Check-Out ou prolongez d\'une nuit.',
                    ok: chk.overdueDeparturesCount == 0,
                    trailing: chk.overdueDeparturesCount > 0
                        ? OutlinedButton(
                            onPressed: () {
                              for (final r in _hotel.departuresToday) {
                                _hotel.resizeReservationOnRack(r.id, 1);
                              }
                              _toast('Départs en retard prolongés de +1 nuit.');
                            },
                            child: const Text('Prolonger +1 nuit',
                                style: TextStyle(fontSize: 11.5)),
                          )
                        : const Icon(Icons.check_circle_rounded, color: _teal),
                  ),
                  stepCard(
                    num: 3,
                    title: 'Vérification Balances & Nuitées à poster (${chk.unpostedNightsCount})',
                    subtitle:
                        'Guest Ledger 4111 : ${chk.guestLedgerMru.toStringAsFixed(0)} MRU · Arrhes 4191 : ${chk.deposits4191Mru.toStringAsFixed(0)} MRU · Cautions : ${chk.heldCautionsMru.toStringAsFixed(0)} MRU',
                    ok: true,
                    trailing: const Icon(Icons.account_balance_wallet_rounded,
                        color: _teal),
                  ),
                  stepCard(
                    num: 4,
                    title: 'Poster Nuitées + Taxes & Basculer la Journée Commerciale',
                    subtitle:
                        'Verrouille ${_hotel.businessDate}, calcule TO / ADR / RevPAR / TRevPAR et passe au jour suivant.',
                    ok: true,
                    trailing: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: _gold,
                          foregroundColor: const Color(0xFF0A1426)),
                      icon: const Icon(Icons.lock_clock_rounded, size: 16),
                      label: const Text('Exécuter Night Audit',
                          style: TextStyle(fontWeight: FontWeight.w900)),
                      onPressed: () {
                        final rec = _hotel.runNightAudit(auditedBy: staffName);
                        _toast(
                            '🌙 Night Audit ${rec.businessDate} validé ! TO: ${rec.occupancyPct.toStringAsFixed(0)}% · RevPAR: ${rec.revParMru.toStringAsFixed(0)} MRU.');
                      },
                    ),
                  ),
                  stepCard(
                    num: 5,
                    title: 'Main Courante Hôtelière & Flash Report Direction',
                    subtitle:
                        'Exportez la Main Courante officielle (PDF A4 / Excel) ou envoyez le Flash Report au propriétaire.',
                    ok: true,
                    trailing: Wrap(
                      spacing: 6,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.picture_as_pdf_rounded,
                              size: 15),
                          label: const Text('Main Courante PDF',
                              style: TextStyle(fontSize: 11.5)),
                          onPressed: () => printReportA4Html(
                            'Main Courante ${_hotel.businessDate}',
                            _buildMainCouranteHtml(),
                          ),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.table_view_rounded, size: 15),
                          label: const Text('Excel',
                              style: TextStyle(fontSize: 11.5)),
                          onPressed: () {
                            downloadTextFile(
                              'Main_Courante_${_hotel.businessDate}.csv',
                              _buildMainCouranteCsv(),
                            );
                            _toast('📊 Main Courante Excel téléchargée.');
                          },
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              foregroundColor: Colors.white),
                          icon: const Icon(Icons.share_rounded, size: 15),
                          label: const Text('Flash WhatsApp',
                              style: TextStyle(fontSize: 11.5)),
                          onPressed: () => showWhatsAppShareChooser(
                            context: context,
                            title: 'Flash Report Direction',
                            messageText: flashMsg,
                            tenantCode: widget.store.tenantCode,
                            buildPdfHtml: _buildMainCouranteHtml,
                            buildCsvData: () => (
                              filename:
                                  'Main_Courante_${_hotel.businessDate}.csv',
                              content: _buildMainCouranteCsv(),
                            ),
                            onExportPdf: () => printReportA4Html(
                              'Main Courante',
                              _buildMainCouranteHtml(),
                            ),
                            onOpenWhatsApp: () => openExternalUrl(
                              'https://wa.me/?text=${Uri.encodeComponent(flashMsg)}',
                            ),
                          ),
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
        // Right: History of closed Night Audits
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
                Text('Historique Night Audits (${_hotel.nightAudits.length})',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 14)),
                const Divider(height: 16),
                Expanded(
                  child: _hotel.nightAudits.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun Night Audit clôturé.\nLancez l\'étape 4 pour clôturer la journée.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _hotel.nightAudits.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final a = _hotel.nightAudits[idx];
                            return Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: p.surfaceAlt,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('📅 ${a.businessDate}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 12.5)),
                                      Text(
                                        '${a.totalRevenueMru.toStringAsFixed(0)} MRU',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            color: _gold),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'TO: ${a.occupancyPct.toStringAsFixed(0)}% · ADR: ${a.adrMru.toStringAsFixed(0)} · RevPAR: ${a.revParMru.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                        fontSize: 11, color: p.textMuted),
                                  ),
                                  Text('Par : ${a.auditedBy}',
                                      style: TextStyle(
                                          fontSize: 10.5, color: p.textMuted)),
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

  Widget _buildForecastTab(PosPalette p) {
    final fc = _hotel.computeForecast(_forecastHorizon);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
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
                  for (final h in const [7, 30, 60, 90])
                    ChoiceChip(
                      selected: _forecastHorizon == h,
                      label: Text('Horizon ${h}j'),
                      onSelected: (_) => setState(() => _forecastHorizon = h),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  _miniKpi('Nuitées réservées',
                      '${fc.bookedRoomNights}/${fc.totalCapacityRoomNights}', _teal),
                  _miniKpi('TO Projeté',
                      '${fc.projectedOccupancyPct.toStringAsFixed(1)} %', _gold),
                  _miniKpi(
                      'CA Hébergement Projeté',
                      '${fc.projectedRoomRevenueMru.toStringAsFixed(0)} MRU',
                      const Color(0xFF4F46E5)),
                  _miniKpi('ADR Moyen',
                      '${fc.projectedAdrMru.toStringAsFixed(0)} MRU', Colors.blue),
                ],
              ),
            ],
          ),
          const Divider(height: 16),
          Expanded(
            child: ListView.separated(
              itemCount: fc.dailyBreakdown.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, idx) {
                final d = fc.dailyBreakdown[idx];
                final barCol = d.occPct >= 85
                    ? Colors.redAccent
                    : (d.occPct >= 60 ? _gold : _teal);
                return Row(
                  children: [
                    SizedBox(
                      width: 95,
                      child: Text(d.date,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: (d.occPct / 100.0).clamp(0.0, 1.0),
                        minHeight: 10,
                        borderRadius: BorderRadius.circular(5),
                        color: barCol,
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 150,
                      child: Text(
                        '${d.occupied} occ · ${d.free} lib (${d.occPct.toStringAsFixed(0)}%)',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    SizedBox(
                      width: 105,
                      child: Text(
                        '${d.revenueMru.toStringAsFixed(0)} MRU',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 12),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBudgetOtaTab(PosPalette p) {
    final monthKey = _hotel.businessDate.length >= 7
        ? _hotel.businessDate.substring(0, 7)
        : '2026-12';
    final budget = _hotel.budgetForMonth(monthKey);

    double actRoom = 0, actFb = 0, actOth = 0;
    for (final r in _hotel.reservations) {
      for (final l in r.folioLines) {
        if (l.isCredit) continue;
        if (l.kind == 'NIGHT' || l.kind == 'CITY_TAX') {
          actRoom += l.amountMru;
        } else if (l.kind == 'POS_RESTO' || l.kind == 'MINIBAR') {
          actFb += l.amountMru;
        } else {
          actOth += l.amountMru;
        }
      }
    }

    Widget budgetRow(String lbl, double actual, double target, Color c) {
      final ratio = target > 0 ? (actual / target).clamp(0.0, 1.0) : 0.0;
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(lbl,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 12.5)),
                Text(
                  '${actual.toStringAsFixed(0)} / ${target.toStringAsFixed(0)} MRU (${(ratio * 100).toStringAsFixed(0)}%)',
                  style: TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 12, color: c),
                ),
              ],
            ),
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: ratio,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: c,
            ),
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                    Expanded(
                      child: Text('Budget USALI vs Réalisé ($monthKey)',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14.5)),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit_rounded, size: 15),
                      label: const Text('Objectifs'),
                      onPressed: () => _openEditBudgetDialog(monthKey),
                    ),
                  ],
                ),
                const Divider(height: 18),
                budgetRow('706 · Hébergement', actRoom,
                    budget.targetRoomRevMru, _gold),
                budgetRow('701 · Restauration & Minibar', actFb,
                    budget.targetFbRevMru, _teal),
                budgetRow('708 · Spa, MICE & Parking', actOth,
                    budget.targetOtherRevMru, const Color(0xFF4F46E5)),
                budgetRow(
                  'TOTAL CA HÔTEL',
                  actRoom + actFb + actOth,
                  budget.targetTotalMru,
                  Colors.blueAccent,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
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
                      child: Text('Commissions OTAs & Rapprochement Net',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14.5)),
                    ),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('+ Commission OTA'),
                      onPressed: _openAddOtaDialog,
                    ),
                  ],
                ),
                const Divider(height: 16),
                Expanded(
                  child: _hotel.otaCommissions.isEmpty
                      ? Center(
                          child: Text(
                            'Aucune commission OTA enregistrée.\nAjoutez vos réservations Booking.com / Expedia pour suivre le net viré en banque.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _hotel.otaCommissions.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final o = _hotel.otaCommissions[idx];
                            return ListTile(
                              dense: true,
                              tileColor: p.surfaceAlt,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                              title: Text(
                                '${o.channel} · ${o.reservationCode}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w900, fontSize: 12.5),
                              ),
                              subtitle: Text(
                                'Brut: ${o.grossAmountMru.toStringAsFixed(0)} · Comm (${o.commissionPct.toStringAsFixed(0)}%): -${o.commissionMru.toStringAsFixed(0)} · Net Banque: ${o.netBankMru.toStringAsFixed(0)} MRU',
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: FilterChip(
                                selected: o.reconciled,
                                label: Text(
                                    o.reconciled ? 'Rapproché ✓' : 'À rapprocher',
                                    style: const TextStyle(fontSize: 11)),
                                onSelected: (_) =>
                                    _hotel.toggleOtaReconciled(o.id),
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

  Widget _buildAuditTrailTab(PosPalette p) {
    final logs = _hotel.auditTrail.where((e) {
      if (_auditFilter == 'ALERT') {
        return e.severity == 'ALERT' || e.severity == 'WARN';
      }
      if (_auditFilter != 'ALL' && e.action != _auditFilter) return false;
      return true;
    }).toList();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final f in const [
                ('ALL', 'Tout le journal'),
                ('ALERT', '🚨 Alertes & Avoirs'),
                ('CREDIT_NOTE', '🧾 Avoirs'),
                ('NIGHT_AUDIT', '🌙 Night Audits'),
              ])
                ChoiceChip(
                  selected: _auditFilter == f.$1,
                  label: Text(f.$2, style: const TextStyle(fontSize: 11.5)),
                  onSelected: (_) => setState(() => _auditFilter = f.$1),
                ),
            ],
          ),
          const Divider(height: 16),
          Expanded(
            child: logs.isEmpty
                ? Center(
                    child: Text('Aucune écriture dans le journal d\'audit.',
                        style: TextStyle(color: p.textMuted)))
                : ListView.separated(
                    itemCount: logs.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final e = logs[idx];
                      final c = e.severity == 'ALERT'
                          ? Colors.redAccent
                          : (e.severity == 'WARN' ? Colors.amber : _teal);
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          e.severity == 'ALERT'
                              ? Icons.warning_amber_rounded
                              : Icons.verified_user_rounded,
                          color: c,
                          size: 20,
                        ),
                        title: Text(e.summary,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12.5)),
                        subtitle: Text(
                          '${e.timestamp} · Par ${e.actor} · Action: ${e.action}${e.reason.isNotEmpty ? " · Motif: ${e.reason}" : ""}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _miniKpi(String lbl, String val, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.withValues(alpha: 0.35)),
        ),
        child: Text('$lbl : $val',
            style:
                TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: c)),
      );
}
