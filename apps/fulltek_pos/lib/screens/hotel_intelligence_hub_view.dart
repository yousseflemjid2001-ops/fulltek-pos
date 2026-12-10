import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/hotel_i18n.dart';
import '../models/hotel_models.dart';
import '../services/export_helper.dart';
import '../services/hotel_store.dart';
import '../state/pos_store.dart';
import '../widgets/hotel_dialog_shell.dart';

/// Sprint 10 — Full·Tek Hotel Intelligence Hub:
/// 1) Smart Pricing (Yield) & Anti-Fraud Audit Scanner
/// 2) Automated WhatsApp Concierge 24/7 (FR / AR / EN)
/// 3) Multi-Property Group Dashboard (Chains & Shared VIP/Corporate)
/// 4) Connected RFID / Mobile Key Locks (TTLock, Salto, Assa Abloy, Onity)
class HotelIntelligenceHubView extends StatefulWidget {
  final PosStore store;
  final int initialTab;

  const HotelIntelligenceHubView({
    super.key,
    required this.store,
    this.initialTab = 0,
  });

  @override
  State<HotelIntelligenceHubView> createState() =>
      _HotelIntelligenceHubViewState();
}

class _HotelIntelligenceHubViewState extends State<HotelIntelligenceHubView>
    with SingleTickerProviderStateMixin {
  late final HotelStore _hotel;
  late final TabController _tabs;

  static const _gold = Color(0xFFD4AF37);
  static const _emerald = Color(0xFF0D9488);
  static const _navyCard = Color(0xFF101F38);
  static const _navyBorder = Color(0xFF223556);

  // Concierge simulator state
  final _simCtrl = TextEditingController(
      text: 'Bonjour, avez-vous une chambre disponible ce soir et quel est le tarif ?');
  String _simLang = 'FR';
  String _simRoom = '101';
  final List<({bool isGuest, String text, String meta})> _simChat = [];

  // RFID lock provider state
  String _lockProvider = 'TTLOCK';

  @override
  void initState() {
    super.initState();
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_refresh);
    _tabs = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 3),
    );
  }

  @override
  void dispose() {
    _hotel.removeListener(_refresh);
    _tabs.dispose();
    _simCtrl.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : _emerald,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ==================== DIALOG : ADD GROUP PROPERTY ====================

  Future<void> _openAddPropertyDialog() async {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final cityCtrl = TextEditingController(text: 'Nouadhibou');
    final roomsCtrl = TextEditingController(text: '24');
    final occCtrl = TextEditingController(text: '16');
    final adrCtrl = TextEditingController(text: '19500');
    final monthCtrl = TextEditingController(text: '7800000');
    bool shareVip = true;
    bool shareCorp = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => HotelDialogShell(
          icon: Icons.apartment_outlined,
          title: 'Ajouter un Établissement au Groupe Multi-Hôtels',
          subtitle: 'Consolidation TO, ADR, RevPAR, CA & partage des profils VIP / Corporate',
          maxWidth: 640,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Ajouter au Groupe'),
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                final occ = int.tryParse(occCtrl.text.trim()) ?? 0;
                final adr = double.tryParse(adrCtrl.text.replaceAll(',', '.')) ?? 0;
                _hotel.upsertGroupProperty(HotelGroupProperty(
                  id: 'PROP-${DateTime.now().microsecondsSinceEpoch}',
                  code: codeCtrl.text.trim().isEmpty
                      ? 'HTL-${_hotel.groupProperties.length + 2}'
                      : codeCtrl.text.trim().toUpperCase(),
                  name: nameCtrl.text.trim(),
                  city: cityCtrl.text.trim(),
                  totalRooms: int.tryParse(roomsCtrl.text.trim()) ?? 20,
                  occupiedRooms: occ,
                  adrMru: adr,
                  todayRevenueMru: occ * adr,
                  monthlyRevenueMru:
                      double.tryParse(monthCtrl.text.replaceAll(',', '.')) ?? 0,
                  shareVipBlacklist: shareVip,
                  shareCorporateAccounts: shareCorp,
                ));
                Navigator.of(ctx).pop();
                _toast('Établissement ajouté au tableau de bord consolidé.');
              },
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Nom de l\'hôtel *',
                          hintText: 'ex: Hôtel Atlantic Nouadhibou'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Code Tenant / Filiale',
                          hintText: 'HTL-NDB'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: cityCtrl,
                      decoration: const InputDecoration(labelText: 'Ville'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: roomsCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Nombre de chambres'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: occCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Chambres occupées'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: adrCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'ADR Moyen (MRU)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: monthCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Chiffre d\'Affaires Mensuel (MRU)'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: HotelOptionCard(
                      value: shareVip,
                      title: 'Partage VIP & Blacklist',
                      subtitle: 'Synchronise les alertes clients sur le groupe',
                      onChanged: (v) => setD(() => shareVip = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: HotelOptionCard(
                      value: shareCorp,
                      title: 'Partage Contrats Corporate',
                      subtitle: 'Partage les tarifs négociés Ambassades / ONG',
                      onChanged: (v) => setD(() => shareCorp = v),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    codeCtrl.dispose();
    cityCtrl.dispose();
    roomsCtrl.dispose();
    occCtrl.dispose();
    adrCtrl.dispose();
    monthCtrl.dispose();
  }

  // ==================== DIALOG : ENCODE RFID KEY ====================

  Future<void> _openEncodeRfidDialog() async {
    final activeRes = _hotel.reservations
        .where((r) => r.status == 'IN_HOUSE' || r.status == 'CONFIRMED')
        .toList();
    if (activeRes.isEmpty) {
      _toast('Aucune réservation confirmée ou en séjour à encoder.',
          isError: true);
      return;
    }
    String selectedResId = activeRes.first.id;
    String provider = _lockProvider;
    bool genPin = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => HotelDialogShell(
          icon: Icons.nfc_rounded,
          title: 'Encoder une Carte RFID / Clé Mobile',
          subtitle:
              'Programmation automatique aux dates exactes du séjour + désactivation au Check-Out',
          maxWidth: 620,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.key_outlined, size: 18),
              label: const Text('Encoder la Carte'),
              onPressed: () {
                final res = _hotel.encodeRfidKeyCard(
                  reservationId: selectedResId,
                  provider: provider,
                  generateMobilePin: genPin,
                );
                Navigator.of(ctx).pop();
                if (res.error != null) {
                  _toast(res.error!, isError: true);
                } else {
                  _toast(
                      'Carte ${res.card!.cardUid} encodée pour Ch. ${res.card!.roomNumber}${res.card!.mobileKeyPin.isNotEmpty ? " · PIN Mobile ${res.card!.mobileKeyPin}" : ""}.');
                }
              },
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: selectedResId,
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'Séjour / Chambre à encoder'),
                items: activeRes
                    .map((r) => DropdownMenuItem(
                          value: r.id,
                          child: Text(
                              'Ch. ${_hotel.roomNumberFor(r.roomId)} · ${r.guestName} (${r.checkInDate} → ${r.checkOutDate})'),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setD(() => selectedResId = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: provider,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Passerelle Serrure Connectée'),
                items: const [
                  DropdownMenuItem(value: 'TTLOCK', child: Text('TTLock (BLE / Wi-Fi / RFID)')),
                  DropdownMenuItem(value: 'SALTO', child: Text('Salto Space / KS')),
                  DropdownMenuItem(
                      value: 'ASSA_ABLOY', child: Text('Assa Abloy VingCard')),
                  DropdownMenuItem(value: 'ONITY', child: Text('Onity DirectKey')),
                ],
                onChanged: (v) {
                  if (v != null) setD(() => provider = v);
                },
              ),
              const SizedBox(height: 12),
              HotelOptionCard(
                value: genPin,
                title: 'Générer un Code PIN Clé Mobile (6 chiffres)',
                subtitle: 'Permet l\'envoi du code d\'accès par WhatsApp avant l\'arrivée',
                onChanged: (v) => setD(() => genPin = v),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final openFraud = _hotel.fraudAlerts.where((a) => !a.resolved).length;
    final activeKeys =
        _hotel.rfidKeyCards.where((k) => k.status == 'ACTIVE').length;
    final grp = _hotel.consolidatedGroupKpis(widget.store.tenantName);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            _kpiTile(
              icon: Icons.trending_up_rounded,
              label: 'Smart Pricing (Yield)',
              value: '${_hotel.smartPricingRecs.length} recos',
              accent: _gold,
            ),
            _kpiTile(
              icon: Icons.shield_outlined,
              label: 'Alertes Anti-Fraude',
              value: openFraud == 0 ? 'Aucune alerte' : '$openFraud à vérifier',
              accent: openFraud == 0 ? Colors.tealAccent : Colors.orangeAccent,
            ),
            _kpiTile(
              icon: Icons.apartment_outlined,
              label: 'Groupe Multi-Hôtels',
              value:
                  '${grp.propertiesCount} hôtel(s) · TO ${grp.consolidatedOccupancyPct.toStringAsFixed(0)}%',
              accent: const Color(0xFF3B82F6),
            ),
            _kpiTile(
              icon: Icons.nfc_rounded,
              label: 'Clés RFID / Mobile Actives',
              value: '$activeKeys carte(s)',
              accent: _emerald,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: _navyCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _navyBorder),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: TabBar(
            controller: _tabs,
            isScrollable: true,
            indicatorColor: _gold,
            labelColor: _gold,
            unselectedLabelColor: Colors.white70,
            dividerColor: Colors.transparent,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
            tabs: [
              Tab(text: HotelI18n(widget.store.lang).tr('Smart Pricing & Anti-Fraude', 'التسعير الذكي ومكافحة الاحتيال', 'Smart Pricing & Anti-Fraud')),
              Tab(text: HotelI18n(widget.store.lang).tr('Concierge WhatsApp 24/7', 'كونسيرج واتساب 24/7', '24/7 WhatsApp Concierge')),
              Tab(text: HotelI18n(widget.store.lang).tr('Multi-Hôtels (Groupe)', 'إدارة المجموعة (فنادق متعددة)', 'Multi-Hotel Group')),
              Tab(text: HotelI18n(widget.store.lang).tr('Serrures RFID & Mobile Key', 'أقفال RFID والمفتاح الرقمي', 'RFID & Mobile Keys')),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _buildYieldAndFraudTab(),
              _buildConciergeTab(),
              _buildMultiHotelTab(),
              _buildRfidTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kpiTile({
    required IconData icon,
    required String label,
    required String value,
    required Color accent,
  }) {
    return Container(
      width: 230,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _navyCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accent, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF94A3B8))),
                Text(value,
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== TAB 1 : SMART PRICING & ANTI-FRAUDE ====================

  Widget _buildYieldAndFraudTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Smart Pricing Section
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _navyCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _gold.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.trending_up_rounded,
                        color: _gold, size: 22),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Smart Pricing — Recommandations Tarifaires (Yield)',
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w900)),
                          Text(
                            'Analyse quotidienne du Pick-Up, de l\'occupation et des week-ends pour optimiser votre RevPAR.',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF94A3B8)),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.analytics_outlined, size: 17),
                      label: const Text('Analyser 7 jours'),
                      onPressed: () {
                        final recs =
                            _hotel.generateSmartPricingRecommendations(days: 7);
                        _toast(
                            '${recs.length} recommandation(s) tarifaire(s) calculée(s).');
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_hotel.smartPricingRecs.isEmpty)
                  const Text(
                    'Cliquez sur « Analyser 7 jours » pour générer les recommandations tarifaires basées sur votre taux d\'occupation réel.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                  )
                else
                  ..._hotel.smartPricingRecs.take(10).map((rec) {
                    final up = rec.deltaPct > 0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A1426),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _navyBorder),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(
                              color: (up ? _emerald : Colors.orangeAccent)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${up ? "+" : ""}${rec.deltaPct.toStringAsFixed(0)}%',
                              style: TextStyle(
                                color:
                                    up ? Colors.tealAccent : Colors.orangeAccent,
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${rec.date} · ${rec.roomTypeName} · ${rec.currentRateMru.toStringAsFixed(0)} → ${rec.recommendedRateMru.toStringAsFixed(0)} MRU',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13),
                                ),
                                Text(rec.reason,
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF94A3B8))),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          rec.applied
                              ? const Chip(
                                  label: Text('Appliqué'),
                                )
                              : FilledButton(
                                  onPressed: () {
                                    _hotel.applySmartPricingRecommendation(
                                        rec.id);
                                    _toast(
                                        'Tarif ${rec.roomTypeName} (${rec.date}) mis à jour.');
                                  },
                                  child: const Text('Appliquer'),
                                ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Anti-Fraud Audit Section
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _navyCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.shield_outlined,
                        color: Colors.orangeAccent, size: 22),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Audit Anti-Fraude & Contrôle Interne',
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w900)),
                          Text(
                            'Détecte automatiquement : chambres occupées sans nuitée, avoirs élevés, soldes impayés critiques et clients Blacklist actifs.',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF94A3B8)),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.security_rounded, size: 17),
                      label: const Text('Lancer Audit Anti-Fraude'),
                      onPressed: () {
                        final list = _hotel.runAntiFraudScan();
                        _toast(list.isEmpty
                            ? 'Audit terminé : 0 anomalie détectée.'
                            : '${list.length} alerte(s) de contrôle détectée(s).');
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_hotel.fraudAlerts.isEmpty)
                  const Text(
                    'Aucune anomalie en cours. Lancez un scan à tout moment avant le Night Audit.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                  )
                else
                  ..._hotel.fraudAlerts.map((a) {
                    final col = a.resolved
                        ? Colors.tealAccent
                        : (a.severity == 'CRITIQUE'
                            ? Colors.redAccent
                            : Colors.orangeAccent);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A1426),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: col.withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: col.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${a.code} · ${a.severity}',
                              style: TextStyle(
                                  color: col,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 10.5),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(a.summary,
                                style: const TextStyle(fontSize: 12.5)),
                          ),
                          const SizedBox(width: 8),
                          a.resolved
                              ? const Chip(label: Text('Vérifié'))
                              : OutlinedButton(
                                  onPressed: () =>
                                      _hotel.resolveFraudAlert(a.id),
                                  child: const Text('Marquer Résolu'),
                                ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== TAB 2 : CONCIERGE WHATSAPP 24/7 ====================

  Widget _buildConciergeTab() {
    final cfg = _hotel.aiConciergeConfig;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left: Settings
        Expanded(
          flex: 4,
          child: SingleChildScrollView(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _navyCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _navyBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Paramètres Concierge WhatsApp 24/7',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 12),
                  HotelOptionCard(
                    value: cfg.enabled,
                    title: 'Activer Réponses Automatiques 24/7',
                    subtitle:
                        'Connecté en temps réel aux disponibilités et tarifs du PMS',
                    onChanged: (v) =>
                        _hotel.updateAiConciergeConfig(cfg.copyWith(enabled: v)),
                  ),
                  const SizedBox(height: 10),
                  HotelOptionCard(
                    value: cfg.autoCreateHousekeepingTicket,
                    title: 'Création Auto Tickets Gouvernance',
                    subtitle:
                        'Crée une demande PMS dès qu\'un client demande serviettes ou ménage',
                    onChanged: (v) => _hotel.updateAiConciergeConfig(
                        cfg.copyWith(autoCreateHousekeepingTicket: v)),
                  ),
                  const SizedBox(height: 12),
                  const Text('Langues prises en charge',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilterChip(
                        label: const Text('Français'),
                        selected: cfg.langFr,
                        onSelected: (v) => _hotel
                            .updateAiConciergeConfig(cfg.copyWith(langFr: v)),
                      ),
                      FilterChip(
                        label: const Text('العربية'),
                        selected: cfg.langAr,
                        onSelected: (v) => _hotel
                            .updateAiConciergeConfig(cfg.copyWith(langAr: v)),
                      ),
                      FilterChip(
                        label: const Text('English'),
                        selected: cfg.langEn,
                        onSelected: (v) => _hotel
                            .updateAiConciergeConfig(cfg.copyWith(langEn: v)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: cfg.wifiDetails,
                    decoration: const InputDecoration(
                        labelText: 'Nom réseau Wi-Fi communiqué aux clients'),
                    onChanged: (v) => _hotel
                        .updateAiConciergeConfig(cfg.copyWith(wifiDetails: v)),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        // Right: Live PMS-Connected Simulator
        Expanded(
          flex: 6,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _navyCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _gold.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.forum_outlined, color: _gold, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('Simulateur Live Connecté au PMS',
                          style: TextStyle(
                              fontSize: 14.5, fontWeight: FontWeight.w900)),
                    ),
                    for (final l in const ['FR', 'AR', 'EN'])
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          label: Text(l),
                          selected: _simLang == l,
                          onSelected: (_) => setState(() => _simLang = l),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF08101E),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _navyBorder),
                    ),
                    child: _simChat.isEmpty
                        ? const Center(
                            child: Text(
                              'Testez une question client (disponibilités, tarif, Wi-Fi ou demande de serviettes en chambre) pour voir la réponse instantanée.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Color(0xFF94A3B8), fontSize: 12.5),
                            ),
                          )
                        : ListView.builder(
                            itemCount: _simChat.length,
                            itemBuilder: (_, i) {
                              final m = _simChat[i];
                              return Align(
                                alignment: m.isGuest
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(10),
                                  constraints:
                                      const BoxConstraints(maxWidth: 460),
                                  decoration: BoxDecoration(
                                    color: m.isGuest
                                        ? _emerald.withValues(alpha: 0.25)
                                        : const Color(0xFF152540),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                        color: m.isGuest
                                            ? _emerald.withValues(alpha: 0.5)
                                            : _gold.withValues(alpha: 0.35)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(m.text,
                                          style: const TextStyle(fontSize: 12.5)),
                                      if (m.meta.isNotEmpty)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(top: 4),
                                          child: Text(m.meta,
                                              style: const TextStyle(
                                                  fontSize: 10.5,
                                                  color: _gold,
                                                  fontWeight: FontWeight.w700)),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _simCtrl,
                        decoration: const InputDecoration(
                          hintText:
                              'Ex: Avez-vous des chambres libres ? / Besoin de serviettes Ch. 101',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: const Text('Tester'),
                      onPressed: () {
                        final q = _simCtrl.text.trim();
                        if (q.isEmpty) return;
                        final r = _hotel.simulateConciergeReply(
                          q,
                          lang: _simLang,
                          roomNumber: _simRoom,
                        );
                        setState(() {
                          _simChat.add((isGuest: true, text: q, meta: 'Client ($_simLang)'));
                          _simChat.add((
                            isGuest: false,
                            text: r.reply,
                            meta: r.ticketCreated
                                ? 'Concierge 24/7 · Ticket Gouvernance créé automatiquement'
                                : 'Concierge 24/7 · Données PMS en direct',
                          ));
                          _simCtrl.clear();
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ==================== TAB 3 : MULTI-HÔTELS ====================

  Widget _buildMultiHotelTab() {
    final current = _hotel.currentPropertySnapshot(widget.store.tenantName);
    final all = [current, ..._hotel.groupProperties];
    final kpis = _hotel.consolidatedGroupKpis(widget.store.tenantName);

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _navyCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _gold.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 24,
                    runSpacing: 10,
                    children: [
                      _miniMetric('Parc Groupe',
                          '${kpis.occupiedRooms} / ${kpis.totalRooms} ch.'),
                      _miniMetric('TO Consolidé',
                          '${kpis.consolidatedOccupancyPct.toStringAsFixed(1)} %'),
                      _miniMetric('ADR Moyen Groupe',
                          '${kpis.consolidatedAdrMru.toStringAsFixed(0)} MRU'),
                      _miniMetric('RevPAR Consolidé',
                          '${kpis.consolidatedRevParMru.toStringAsFixed(0)} MRU'),
                      _miniMetric('CA Mensuel Consolidé',
                          '${kpis.consolidatedMonthRevMru.toStringAsFixed(0)} MRU'),
                    ],
                  ),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add_business_outlined, size: 18),
                  label: const Text('Ajouter un Hôtel'),
                  onPressed: _openAddPropertyDialog,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ...all.map((p) {
            final isCur = p.id == 'PROP-CURRENT';
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _navyCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: isCur ? _gold.withValues(alpha: 0.6) : _navyBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: (isCur ? _gold : _emerald).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(Icons.apartment_outlined,
                        color: isCur ? _gold : Colors.tealAccent),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(p.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w900, fontSize: 15)),
                            const SizedBox(width: 8),
                            if (isCur)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _gold.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text('ÉTABLISSEMENT ACTIF',
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: _gold,
                                        fontWeight: FontWeight.w900)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${p.code} · ${p.city} · Partage VIP/Blacklist : ${p.shareVipBlacklist ? "Actif" : "Non"} · Partage Corporate : ${p.shareCorporateAccounts ? "Actif" : "Non"}',
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF94A3B8)),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 16,
                    children: [
                      _miniMetric('TO', '${p.occupancyPct.toStringAsFixed(0)}%'),
                      _miniMetric('ADR', '${p.adrMru.toStringAsFixed(0)} MRU'),
                      _miniMetric(
                          'RevPAR', '${p.revParMru.toStringAsFixed(0)} MRU'),
                      _miniMetric('CA Mois',
                          '${p.monthlyRevenueMru.toStringAsFixed(0)} MRU'),
                    ],
                  ),
                  if (!isCur)
                    IconButton(
                      tooltip: 'Retirer du groupe',
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: Colors.redAccent),
                      onPressed: () => _hotel.deleteGroupProperty(p.id),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _miniMetric(String label, String val) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8))),
          Text(val,
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w900, color: _gold)),
        ],
      );

  // ==================== TAB 4 : SERRURES RFID & MOBILE KEY ====================

  Widget _buildRfidTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _navyCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _navyBorder),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Système de Serrures :',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              for (final p in const ['TTLOCK', 'SALTO', 'ASSA_ABLOY', 'ONITY'])
                ChoiceChip(
                  label: Text(p),
                  selected: _lockProvider == p,
                  onSelected: (_) => setState(() => _lockProvider = p),
                ),
              FilledButton.icon(
                icon: const Icon(Icons.nfc_rounded, size: 18),
                label: const Text('Encoder une Carte / Clé Mobile'),
                onPressed: _openEncodeRfidDialog,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _hotel.rfidKeyCards.isEmpty
              ? Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: _navyCard,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _navyBorder),
                  ),
                  child: const Center(
                    child: Text(
                      'Aucune carte RFID encodée. Cliquez sur « Encoder une Carte / Clé Mobile » pour programmer une carte aux dates exactes du séjour (désactivation automatique au Check-Out).',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF94A3B8)),
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: _hotel.rfidKeyCards.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final k = _hotel.rfidKeyCards[i];
                    final isActive = k.status == 'ACTIVE';
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _navyCard,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: isActive
                                ? _emerald.withValues(alpha: 0.45)
                                : _navyBorder),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: (isActive ? _emerald : Colors.grey)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Ch. ${k.roomNumber}',
                              style: TextStyle(
                                color: isActive
                                    ? Colors.tealAccent
                                    : Colors.white54,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${k.guestName} · UID ${k.cardUid} (${k.provider})',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5),
                                ),
                                Text(
                                  'Valide : ${k.validFrom} → ${k.validUntil}${k.mobileKeyPin.isNotEmpty ? " · Code PIN Mobile : ${k.mobileKeyPin}" : ""}',
                                  style: const TextStyle(
                                      fontSize: 11.5, color: Color(0xFF94A3B8)),
                                ),
                              ],
                            ),
                          ),
                          if (isActive && k.mobileKeyPin.isNotEmpty) ...[
                            OutlinedButton.icon(
                              icon: const Icon(Icons.copy_rounded, size: 15),
                              label: const Text('Copier PIN'),
                              onPressed: () {
                                Clipboard.setData(
                                    ClipboardData(text: k.mobileKeyPin));
                                _toast('PIN Mobile ${k.mobileKeyPin} copié.');
                              },
                            ),
                            const SizedBox(width: 6),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.share_outlined, size: 15),
                              label: const Text('WhatsApp PIN'),
                              onPressed: () {
                                final txt = Uri.encodeComponent(
                                    'Bienvenue à ${widget.store.tenantName}. Votre code d\'accès Mobile Key pour la Chambre ${k.roomNumber} est : ${k.mobileKeyPin} (valide du ${k.validFrom} au ${k.validUntil}).');
                                openExternalUrl('https://wa.me/?text=$txt');
                              },
                            ),
                          ],
                          const SizedBox(width: 8),
                          isActive
                              ? OutlinedButton(
                                  onPressed: () {
                                    _hotel.revokeRfidKeyCard(k.id);
                                    _toast('Carte ${k.cardUid} désactivée.');
                                  },
                                  child: const Text('Révoquer'),
                                )
                              : Chip(label: Text(k.status)),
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
