import 'package:flutter/material.dart';
import '../services/hotel_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/fulltek_logo.dart';
import 'hotel_channel_manager_view.dart';
import 'hotel_crm_view.dart';
import 'hotel_direct_portal_view.dart';
import 'hotel_finance_view.dart';
import 'hotel_housekeeping_pro_view.dart';
import 'hotel_intelligence_hub_view.dart';
import 'hotel_lifestyle_mice_view.dart';
import 'hotel_night_audit_pro_view.dart';
import 'hotel_pms_view.dart';
import 'hotel_revenue_view.dart';
import 'hotel_services_view.dart';
import 'pos_register_view.dart';

/// Dedicated 5-Star SaaS Hotel PMS Workspace Shell for `hotel.full-tek.com`.
/// Organized like Mews / Cloudbeds: calm dark-navy vertical sidebar, executive
/// Hotel Dashboard as default landing screen, direct 1-click access to Rack,
/// Front-Desk, Folios, Housekeeping, Night Audit, Room-Service POS, Parking & ERP.
class HotelShellScreen extends StatefulWidget {
  final PosStore store;
  const HotelShellScreen({super.key, required this.store});

  @override
  State<HotelShellScreen> createState() => _HotelShellScreenState();
}

class _HotelShellScreenState extends State<HotelShellScreen> {
  late final HotelStore _hotel;
  /// dashboard | rack | front_desk | folios | housekeeping | night_audit | pos_resto | parking | backoffice
  String _section = 'dashboard';

  static const _navyBg = Color(0xFF091326);
  static const _navySurface = Color(0xFF101F38);
  static const _gold = Color(0xFFD4AF37);
  static const _emerald = Color(0xFF0D9488);

  @override
  void initState() {
    super.initState();
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_refresh);
    _hotel.syncFromCloudIfNeeded();
  }

  @override
  void dispose() {
    _hotel.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  (String title, String subtitle) _headerMeta() {
    switch (_section) {
      case 'rack':
        return (
          'Rack & Planning des Chambres',
          'Calendrier interactif 7 / 14 / 30 jours · cliquez sur une case pour réserver ou ouvrir un folio'
        );
      case 'front_desk':
        return (
          'Réception · Arrivées, Séjournants & Départs',
          'Check-In Express, Fiche Individuelle de Police & gestion quotidienne Front-Desk'
        );
      case 'folios':
        return (
          'Folios Chambres, Division A/B & Check-Out',
          'Notes de chambre, Folio A (Entreprise) / Folio B (Client), Factures A4 PDF & WhatsApp'
        );
      case 'housekeeping':
        return (
          'Gouvernance (Housekeeping) & Maintenance',
          'Statut propreté en temps réel par étage & chambres Hors-Service (OOO)'
        );
      case 'crm_clients':
        return (
          'CRM Clients 360°, Corporate (B2B) & WhatsApp',
          'Fiches clients VIP / Blacklist, contrats Ambassades/ONG (Exonéré TVA), Balance âgée & Parcours WhatsApp'
        );
      case 'night_audit':
        return (
          'Night Audit & KPIs Direction (USALI)',
          'Clôture journalière 1-clic · Taux d\'Occupation, ADR, RevPAR, TRevPAR & Flash Report WhatsApp'
        );
      case 'direct_portal':
        return (
          'Moteur de Réservation Direct (0 %) & Portail Client QR',
          'Lien réservation en ligne sans commission, Chevalets QR Chambres & Boîte de réception demandes clients'
        );
      case 'channel_manager':
        return (
          'Channel Manager OTA · Booking.com, Expedia & Airbnb',
          'Synchronisation iCal 2-voies (.ics), Push ARI temps réel, parité tarifaire & protection anti-overbooking'
        );
      case 'room_service':
        return (
          'Room Service, Minibar, Pressing & Spa',
          'Sélectionnez une chambre occupée et postez directement sur son Folio (ou encaissez un visiteur)'
        );
      case 'spa_wellness':
        return (
          'Spa, Piscine & Bien-Être',
          'Planning cabines, Hammam, Day-Pass visiteurs, Gym & report 1-clic sur Folio chambre'
        );
      case 'concierge':
        return (
          'Conciergerie, Transferts Aéroport & Excursions',
          'Suivi des vols, Pancarte Accueil A4, chauffeurs, locations véhicules & commissions hôtel'
        );
      case 'mice':
        return (
          'Salles de Conférence, Banquets & BEO (MICE Pro)',
          'Calendrier visuel des salles 7j, fiches BEO Cuisine / Salle / Technique en PDF A4 & WhatsApp'
        );
      case 'valet_parking':
        return (
          'Parking Hôtel & Service Valet',
          'Résidents hôtel (inclus), report sur Folio Chambre, ou visiteurs externes'
        );
      case 'pos_resto_full':
        return (
          'Caisse Restaurant Complet (POS)',
          'Mode restaurant complet relié aux chambres via « Note de Chambre »'
        );
      case 'revenue_rms':
        return (
          'Tarification Dynamique (Yield / RMS), Devises & Taxes',
          'Saisons, Restrictions (MinLOS / Stop-Sell), Codes Promo, Taux MRU/EUR/USD & Déclaration Taxe de Séjour'
        );
      case 'intelligence_hub':
        return (
          'Pilotage Intelligent, Multi-Hôtels & Serrures RFID',
          'Smart Pricing Yield, Audit Anti-Fraude, Concierge WhatsApp 24/7 (FR/AR/EN), Chaînes Multi-Hôtels & Serrures Connectées'
        );
      case 'hotel_finance':
        return (
          'Finance Hôtel & Comptabilité Analytique (USALI)',
          'CA par département (706 Hébergement · 701 F&B · 708 Services), GOP, Trésorerie & PDF WhatsApp'
        );
      case 'city_ledger':
        return (
          'City Ledger (4112), Entreprises & Arrhes (4191)',
          'Créances sociétés / ONG, acomptes reçus avant séjour et suivi de trésorerie'
        );
      default:
        return (
          'Tableau de Bord Hôtel',
          'Vue d\'ensemble des opérations · ${_hotel.businessDate}'
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final meta = _headerMeta();
    final inHouse = _hotel.inHouseReservations;
    final arrivals = _hotel.arrivalsToday;
    final departures = _hotel.departuresToday;
    final dirtyCount =
        _hotel.rooms.where((r) => r.housekeepingStatus == 'SALE').length;
    final cleanCount =
        _hotel.rooms.where((r) => r.housekeepingStatus == 'PROPRE').length;
    final guestLedger = inHouse.fold<double>(
        0, (s, r) => s + (r.balanceDueMru > 0 ? r.balanceDueMru : 0));

    return Scaffold(
      backgroundColor: p.bg,
      body: Row(
        children: [
          // ==================== LEFT LUXURY HOTEL SIDEBAR ====================
          Container(
            width: 256,
            decoration: BoxDecoration(
              color: _navyBg,
              border: Border(
                right: BorderSide(color: _gold.withValues(alpha: 0.22)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Brand Header
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 18, 16, 14),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FullTekLogo(
                        size: 38,
                        variant: 'Hotel',
                        forceDarkBackground: true,
                        animate: false,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        store.tenantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: _gold.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                              border:
                                  Border.all(color: _gold.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              '${_hotel.businessDate}',
                              style: const TextStyle(
                                color: _gold,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${_hotel.currentOccupancyPct.toStringAsFixed(0)}% occ.',
                            style: const TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Scrollable Navigation Groups
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 10),
                    children: [
                      _navGroupLabel('OPÉRATIONS HÔTEL'),
                      _navItem(
                        id: 'dashboard',
                        icon: Icons.dashboard_rounded,
                        label: 'Tableau de Bord',
                      ),
                      _navItem(
                        id: 'rack',
                        icon: Icons.calendar_view_month_rounded,
                        label: 'Rack / Planning',
                      ),
                      _navItem(
                        id: 'front_desk',
                        icon: Icons.room_service_outlined,
                        label: 'Réception & Séjours',
                        badge: '${inHouse.length}',
                      ),
                      _navItem(
                        id: 'folios',
                        icon: Icons.receipt_long_rounded,
                        label: 'Folios & Check-Out',
                      ),
                      _navItem(
                        id: 'housekeeping',
                        icon: Icons.cleaning_services_rounded,
                        label: 'Gouvernance',
                        badge: dirtyCount > 0 ? '$dirtyCount' : null,
                        badgeColor: Colors.redAccent,
                      ),
                      _navItem(
                        id: 'crm_clients',
                        icon: Icons.people_alt_rounded,
                        label: 'CRM Clients & Corporate',
                        badge: '${_hotel.guestProfiles.length}',
                      ),
                      _navItem(
                        id: 'night_audit',
                        icon: Icons.nightlight_round,
                        label: 'Night Audit USALI',
                      ),
                      const SizedBox(height: 12),
                      _navGroupLabel('SERVICES HÔTELIERS'),
                      _navItem(
                        id: 'direct_portal',
                        icon: Icons.qr_code_2_rounded,
                        label: 'Booking Direct & QR',
                        badge: _hotel.pendingGuestRequestsCount > 0
                            ? '${_hotel.pendingGuestRequestsCount}'
                            : null,
                        badgeColor: Colors.redAccent,
                      ),
                      _navItem(
                        id: 'channel_manager',
                        icon: Icons.hub_outlined,
                        label: 'Channel Manager OTA',
                        badge:
                            '${_hotel.otaChannels.where((c) => c.status == 'CONNECTED').length}',
                      ),
                      _navItem(
                        id: 'room_service',
                        icon: Icons.room_service_rounded,
                        label: 'Room Service & Extras',
                      ),
                      _navItem(
                        id: 'spa_wellness',
                        icon: Icons.spa_outlined,
                        label: 'Spa, Piscine & Gym',
                      ),
                      _navItem(
                        id: 'concierge',
                        icon: Icons.flight_land_outlined,
                        label: 'Conciergerie & Vols',
                      ),
                      _navItem(
                        id: 'mice',
                        icon: Icons.groups_rounded,
                        label: 'MICE & Fiches BEO',
                      ),
                      _navItem(
                        id: 'valet_parking',
                        icon: Icons.local_parking_rounded,
                        label: 'Parking & Valet Hôtel',
                      ),
                      const SizedBox(height: 12),
                      _navGroupLabel('FINANCE & COMPTA USALI'),
                      _navItem(
                        id: 'revenue_rms',
                        icon: Icons.trending_up_rounded,
                        label: 'Tarifs, Yield & Devises',
                      ),
                      _navItem(
                        id: 'intelligence_hub',
                        icon: Icons.shield_outlined,
                        label: 'Pilotage, Groupe & RFID',
                      ),
                      _navItem(
                        id: 'hotel_finance',
                        icon: Icons.analytics_rounded,
                        label: 'Finance Hôtel & USALI',
                      ),
                      _navItem(
                        id: 'city_ledger',
                        icon: Icons.account_balance_rounded,
                        label: 'City Ledger & Arrhes',
                      ),
                    ],
                  ),
                ),

                // Footer controls
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: ['fr', 'ar', 'en'].map((code) {
                          final sel = store.lang == code;
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => store.setLanguage(code),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? _emerald
                                      : Colors.white.withValues(alpha: 0.07),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  code.toUpperCase(),
                                  style: TextStyle(
                                    color: sel
                                        ? Colors.white
                                        : const Color(0xFF94A3B8),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFCBD5E1),
                                side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.16)),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                              ),
                              onPressed: () => store.logoutAccount(),
                              icon: const Icon(Icons.logout_rounded, size: 15),
                              label: const Text('Déconnexion',
                                  style: TextStyle(fontSize: 11.5)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ==================== MAIN WORKSPACE AREA ====================
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Clean Luxury Top Header
                Container(
                  height: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: p.surface,
                    border: Border(bottom: BorderSide(color: p.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              meta.$1,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              meta.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _headerStatChip(
                        'Chambres',
                        '${inHouse.length}/${_hotel.availableRoomsCount}',
                        _emerald,
                      ),
                      const SizedBox(width: 8),
                      _headerStatChip(
                        'Folios 4111',
                        '${guestLedger.toStringAsFixed(0)} MRU',
                        Colors.indigo,
                      ),
                      const SizedBox(width: 10),
                      if (_section != 'rack')
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: _emerald,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => setState(() => _section = 'rack'),
                          icon: const Icon(Icons.calendar_view_month_rounded,
                              size: 16),
                          label: const Text('Rack Chambres'),
                        ),
                    ],
                  ),
                ),

                // Animated Content Area
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutCubic,
                    child: KeyedSubtree(
                      key: ValueKey('hotel_shell_$_section'),
                      child: switch (_section) {
                        'dashboard' => _buildExecutiveDashboard(
                            p,
                            inHouseCount: inHouse.length,
                            arrivalsCount: arrivals.length,
                            departuresCount: departures.length,
                            guestLedger: guestLedger,
                            cleanCount: cleanCount,
                            dirtyCount: dirtyCount,
                          ),
                        'rack' => HotelPmsView(
                            store: store, externalTab: 0, hideTopNav: true),
                        'front_desk' => HotelPmsView(
                            store: store, externalTab: 1, hideTopNav: true),
                        'folios' => HotelPmsView(
                            store: store, externalTab: 2, hideTopNav: true),
                        'housekeeping' =>
                            HotelHousekeepingProView(store: store, initialTab: 0),
                        'crm_clients' => HotelCrmView(store: store),
                        'night_audit' =>
                            HotelNightAuditProView(store: store, initialTab: 0),
                        'direct_portal' =>
                            HotelDirectPortalView(store: store, initialTab: 0),
                        'channel_manager' =>
                            HotelChannelManagerView(store: store),
                        'room_service' => HotelServicesView(
                            store: store,
                            initialTab: 0,
                            onOpenFullRestaurantPos: () =>
                                setState(() => _section = 'pos_resto_full'),
                          ),
                        'spa_wellness' =>
                            HotelLifestyleMiceView(store: store, initialTab: 0),
                        'concierge' =>
                            HotelLifestyleMiceView(store: store, initialTab: 1),
                        'mice' =>
                            HotelLifestyleMiceView(store: store, initialTab: 2),
                        'valet_parking' => HotelServicesView(
                            store: store,
                            initialTab: 2,
                          ),
                        'pos_resto_full' => PosRegisterView(
                            store: store,
                            onOpenFloorPlan: () =>
                                setState(() => _section = 'rack'),
                          ),
                        'revenue_rms' =>
                            HotelRevenueView(store: store, initialTab: 0),
                        'intelligence_hub' =>
                            HotelIntelligenceHubView(store: store, initialTab: 0),
                        'hotel_finance' =>
                            HotelFinanceView(store: store, initialTab: 0),
                        'city_ledger' =>
                            HotelFinanceView(store: store, initialTab: 1),
                        _ => _buildExecutiveDashboard(
                            p,
                            inHouseCount: inHouse.length,
                            arrivalsCount: arrivals.length,
                            departuresCount: departures.length,
                            guestLedger: guestLedger,
                            cleanCount: cleanCount,
                            dirtyCount: dirtyCount,
                          ),
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _navGroupLabel(String txt) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Text(
        txt,
        style: const TextStyle(
          color: Color(0xFF64748B),
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _navItem({
    required String id,
    required IconData icon,
    required String label,
    String? badge,
    Color badgeColor = _emerald,
  }) {
    final active = _section == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: active ? _navySurface : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _section = id),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: active
                  ? Border.all(color: _gold.withValues(alpha: 0.45))
                  : null,
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: active ? _gold : const Color(0xFF94A3B8),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: active ? Colors.white : const Color(0xFFCBD5E1),
                      fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                      fontSize: 12.8,
                    ),
                  ),
                ),
                if (badge != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badge,
                      style: TextStyle(
                        color: badgeColor == Colors.redAccent
                            ? Colors.red.shade300
                            : const Color(0xFF34D399),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _headerStatChip(String lbl, String val, Color c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$lbl : ',
              style: const TextStyle(fontSize: 11, color: Colors.blueGrey)),
          Text(val,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w900, color: c)),
        ],
      ),
    );
  }

  // ==================== EXECUTIVE HOTEL DASHBOARD ====================

  Widget _buildExecutiveDashboard(
    PosPalette p, {
    required int inHouseCount,
    required int arrivalsCount,
    required int departuresCount,
    required double guestLedger,
    required int cleanCount,
    required int dirtyCount,
  }) {
    final inHouse = _hotel.inHouseReservations;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 4 Executive KPI Cards
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _execKpiCard(
                p: p,
                icon: Icons.hotel_rounded,
                title: 'Taux d\'Occupation',
                value: '${_hotel.currentOccupancyPct.toStringAsFixed(0)} %',
                subtitle: '$inHouseCount / ${_hotel.availableRoomsCount} chambres occupées',
                color: _emerald,
                onTap: () => setState(() => _section = 'rack'),
              ),
              _execKpiCard(
                p: p,
                icon: Icons.flight_land_rounded,
                title: 'Arrivées / Départs',
                value: '$arrivalsCount / $departuresCount',
                subtitle: 'Mouvements prévus le ${_hotel.businessDate}',
                color: const Color(0xFF2563EB),
                onTap: () => setState(() => _section = 'front_desk'),
              ),
              _execKpiCard(
                p: p,
                icon: Icons.account_balance_wallet_rounded,
                title: 'Guest Ledger (4111)',
                value: '${guestLedger.toStringAsFixed(0)} MRU',
                subtitle: 'En-cours séjournants (Chambres + Extras)',
                color: Colors.indigo,
                onTap: () => setState(() => _section = 'folios'),
              ),
              _execKpiCard(
                p: p,
                icon: Icons.cleaning_services_rounded,
                title: 'Gouvernance',
                value: '$cleanCount Propres',
                subtitle: '$dirtyCount chambre(s) à nettoyer (Sale)',
                color: dirtyCount > 0 ? Colors.orange : const Color(0xFF16A34A),
                onTap: () => setState(() => _section = 'housekeeping'),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Quick Actions Strip
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF091326), Color(0xFF122846)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _gold.withValues(alpha: 0.35)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Accès Rapide Opérations Hôtel',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Gérez vos chambres, reportez les notes du restaurant sur les folios et clôturez votre Night Audit en 1 clic.',
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _emerald,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => setState(() => _section = 'rack'),
                      icon: const Icon(Icons.calendar_view_month_rounded,
                          size: 16),
                      label: const Text('Ouvrir le Rack'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _gold,
                        foregroundColor: const Color(0xFF091326),
                      ),
                      onPressed: () => setState(() => _section = 'room_service'),
                      icon: const Icon(Icons.room_service_rounded, size: 16),
                      label: const Text('Room Service & Extras'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.3)),
                      ),
                      onPressed: () => setState(() => _section = 'night_audit'),
                      icon: const Icon(Icons.nightlight_round, size: 16),
                      label: const Text('Night Audit'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Live In-House Rooms List
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Clients actuellement en séjour (${inHouse.length})',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14.5,
                        color: p.textPrimary,
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _section = 'folios'),
                      child: const Text('Voir tous les Folios →'),
                    ),
                  ],
                ),
                const Divider(height: 16),
                if (inHouse.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Center(
                      child: Text(
                        'Aucune chambre occupée pour le moment. Cliquez sur "Ouvrir le Rack" pour créer une réservation ou faire un Check-In.',
                        style: TextStyle(color: p.textMuted),
                      ),
                    ),
                  )
                else
                  ...inHouse.map((r) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: _emerald.withValues(alpha: 0.14),
                          child: Text(
                            _hotel.roomNumberFor(r.roomId),
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                              color: _emerald,
                            ),
                          ),
                        ),
                        title: Text(
                          '${r.guestName}${r.companyName.isNotEmpty ? ' · ${r.companyName}' : ''}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 13.5),
                        ),
                        subtitle: Text(
                          '${r.code} · Départ prévu : ${r.checkOutDate} · Plan ${r.ratePlanCode} · ${r.nightlyRateMru.toStringAsFixed(0)} MRU/nuit',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: () => setState(() => _section = 'folios'),
                          child: Text(
                              'Solde : ${r.balanceDueMru.toStringAsFixed(0)} MRU'),
                        ),
                      )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _execKpiCard({
    required PosPalette p,
    required IconData icon,
    required String title,
    required String value,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: 255,
      child: Material(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textMuted,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(icon, size: 18, color: color),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
