import 'package:flutter/material.dart';
import '../l10n/hotel_i18n.dart';
import '../models/hotel_models.dart';
import '../services/export_helper.dart';
import '../services/hotel_store.dart';
import '../state/pos_store.dart';
import '../widgets/hotel_dialog_shell.dart';
import '../widgets/whatsapp_share_chooser.dart';

/// Sprint 9 — Spa / Piscine, Conciergerie Transferts Aéroport & MICE Pro (BEO).
/// Maximizes TRevPAR with 1-click Room Charge, Airport Welcome Sign A4,
/// Concierge Commission tracking & Banquet Event Order (BEO) A4 PDF / WhatsApp.
class HotelLifestyleMiceView extends StatefulWidget {
  final PosStore store;
  final int initialTab; // 0: Spa/Piscine | 1: Conciergerie | 2: MICE BEO

  const HotelLifestyleMiceView({
    super.key,
    required this.store,
    this.initialTab = 0,
  });

  @override
  State<HotelLifestyleMiceView> createState() => _HotelLifestyleMiceViewState();
}

class _HotelLifestyleMiceViewState extends State<HotelLifestyleMiceView>
    with SingleTickerProviderStateMixin {
  late final HotelStore _hotel;
  late final TabController _tabs;

  static const _gold = Color(0xFFD4AF37);
  static const _emerald = Color(0xFF0D9488);
  static const _navyCard = Color(0xFF101F38);
  static const _navyBorder = Color(0xFF223556);

  static const _spaCabins = [
    'Cabine 1 · Jasmin',
    'Cabine 2 · Dunes',
    'Hammam Royal',
    'Piscine Extérieure',
    'Salle Fitness',
  ];

  static const _miceHalls = [
    'Salle Plénière Atlas',
    'Salon Mauritanie',
    'Terrasse Panoramique',
    'Salle Conseil VIP',
  ];

  @override
  void initState() {
    super.initState();
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_refresh);
    _tabs = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
  }

  @override
  void didUpdateWidget(covariant HotelLifestyleMiceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tabs.animateTo(widget.initialTab.clamp(0, 2));
    }
  }

  @override
  void dispose() {
    _hotel.removeListener(_refresh);
    _tabs.dispose();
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

  String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  // ==================== DIALOG 1 : SPA / PISCINE ====================

  Future<void> _openNewSpaDialog() async {
    String date = _hotel.businessDate;
    String timeSlot = '10:00';
    String serviceType = 'MASSAGE';
    String cabin = _spaCabins.first;
    String selectedResId = '';
    final serviceCtrl = TextEditingController(text: 'Massage Relaxant 60 min');
    final guestCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final therapistCtrl = TextEditingController(text: 'Aïcha');
    final amountCtrl = TextEditingController(text: '4500');
    final inHouse = _hotel.inHouseReservations;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => HotelDialogShell(
          icon: Icons.spa_outlined,
          title: 'Nouvelle Prestation Spa / Piscine / Gym',
          subtitle: 'Planification cabine, praticien & report Folio ou encaissement visiteur',
          maxWidth: 660,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Enregistrer RDV'),
              onPressed: () {
                if (guestCtrl.text.trim().isEmpty) return;
                String roomId = '';
                if (selectedResId.isNotEmpty) {
                  final match =
                      inHouse.where((r) => r.id == selectedResId).toList();
                  if (match.isNotEmpty) roomId = match.first.roomId;
                }
                final res = _hotel.createSpaAppointment(
                  date: date,
                  timeSlot: timeSlot,
                  serviceType: serviceType,
                  serviceName: serviceCtrl.text.trim().isEmpty
                      ? serviceType
                      : serviceCtrl.text.trim(),
                  cabinOrZone: cabin,
                  therapistName: therapistCtrl.text.trim(),
                  guestName: guestCtrl.text.trim(),
                  guestPhone: phoneCtrl.text.trim(),
                  roomId: roomId,
                  reservationId: selectedResId,
                  amountMru:
                      double.tryParse(amountCtrl.text.replaceAll(',', '.')) ??
                          0,
                );
                if (res.error != null) {
                  _toast(res.error!, isError: true);
                  return;
                }
                Navigator.of(ctx).pop();
                _toast('Prestation ${res.appointment!.code} enregistrée.');
              },
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const HotelFormSectionLabel('Client (Résident Hôtel ou Visiteur Externe)'),
              if (inHouse.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  value: selectedResId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'Lier à une chambre occupée (optionnel)'),
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Visiteur externe (hors hôtel)')),
                    ...inHouse.map((r) => DropdownMenuItem(
                          value: r.id,
                          child: Text(
                              'Ch. ${_hotel.roomNumberFor(r.roomId)} · ${r.guestName}'),
                        )),
                  ],
                  onChanged: (v) {
                    setD(() {
                      selectedResId = v ?? '';
                      if (selectedResId.isNotEmpty) {
                        final r =
                            inHouse.firstWhere((x) => x.id == selectedResId);
                        guestCtrl.text = r.guestName;
                        phoneCtrl.text = r.guestPhone;
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: guestCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Nom du client *'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Téléphone / WhatsApp'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const HotelFormSectionLabel('Prestation, Cabine & Créneau'),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: serviceType,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Type de prestation'),
                      items: const [
                        DropdownMenuItem(
                            value: 'MASSAGE', child: Text('Massage & Soin')),
                        DropdownMenuItem(
                            value: 'HAMMAM', child: Text('Hammam Royal')),
                        DropdownMenuItem(
                            value: 'PISCINE_DAYPASS',
                            child: Text('Accès Piscine (Day-Pass)')),
                        DropdownMenuItem(
                            value: 'GYM_ABO',
                            child: Text('Fitness / Abonnement Gym')),
                        DropdownMenuItem(
                            value: 'SOIN_VISAGE', child: Text('Soin Visage')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setD(() {
                          serviceType = v;
                          if (v == 'PISCINE_DAYPASS') {
                            cabin = 'Piscine Extérieure';
                            serviceCtrl.text = 'Accès Piscine Journée (Day-Pass)';
                            amountCtrl.text = '2000';
                          } else if (v == 'HAMMAM') {
                            cabin = 'Hammam Royal';
                            serviceCtrl.text = 'Hammam Traditionnel & Gommage';
                            amountCtrl.text = '3500';
                          } else if (v == 'GYM_ABO') {
                            cabin = 'Salle Fitness';
                            serviceCtrl.text = 'Abonnement Fitness Mensuel';
                            amountCtrl.text = '6000';
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: cabin,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Cabine / Zone'),
                      items: _spaCabins
                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => cabin = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: serviceCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Libellé du soin'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: therapistCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Praticien / Maître-nageur'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today_outlined, size: 16),
                      label: Text('Date : $date'),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: DateTime.tryParse(date) ?? DateTime.now(),
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2032),
                        );
                        if (d != null) setD(() => date = _hotel.fmtYmd(d));
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: timeSlot,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Heure'),
                      items: const [
                        '09:00',
                        '10:00',
                        '11:00',
                        '12:00',
                        '14:00',
                        '15:00',
                        '16:00',
                        '17:00',
                        '18:00',
                        '19:00',
                      ]
                          .map((h) => DropdownMenuItem(value: h, child: Text(h)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => timeSlot = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Tarif (MRU)'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    serviceCtrl.dispose();
    guestCtrl.dispose();
    phoneCtrl.dispose();
    therapistCtrl.dispose();
    amountCtrl.dispose();
  }

  // ==================== DIALOG 2 : CONCIERGERIE & TRANSFERT ====================

  Future<void> _openNewTransferDialog() async {
    String kind = 'ARRIVEE_AEROPORT';
    String date = _hotel.businessDate;
    String selectedResId = '';
    final timeCtrl = TextEditingController(text: '14:30');
    final flightCtrl = TextEditingController(text: 'AF718');
    final guestCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final roomCtrl = TextEditingController();
    final pickupCtrl =
        TextEditingController(text: 'Aéroport International Nouakchott (NKC)');
    final dropoffCtrl = TextEditingController(text: widget.store.tenantName);
    final driverCtrl = TextEditingController(text: 'Mohamed · Navette VIP');
    final vehicleCtrl = TextEditingController(text: 'Toyota Prado Noir');
    final signCtrl = TextEditingController();
    final priceCtrl = TextEditingController(text: '2500');
    final commCtrl = TextEditingController(text: '15');
    final inHouse = _hotel.inHouseReservations;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => HotelDialogShell(
          icon: Icons.flight_land_outlined,
          title: 'Transfert Aéroport, Excursion ou Location Véhicule',
          subtitle: 'Suivi vol, pancarte accueil A4, chauffeur & commission hôtel',
          maxWidth: 680,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Enregistrer Prestation'),
              onPressed: () {
                if (guestCtrl.text.trim().isEmpty) return;
                final tr = _hotel.createConciergeTransfer(
                  kind: kind,
                  date: date,
                  time: timeCtrl.text.trim(),
                  flightNumber: flightCtrl.text.trim(),
                  guestName: guestCtrl.text.trim(),
                  guestPhone: phoneCtrl.text.trim(),
                  roomNumber: roomCtrl.text.trim(),
                  reservationId: selectedResId,
                  pickupLocation: pickupCtrl.text.trim(),
                  dropoffLocation: dropoffCtrl.text.trim(),
                  driverOrVendor: driverCtrl.text.trim(),
                  vehicleInfo: vehicleCtrl.text.trim(),
                  signBoardText: signCtrl.text.trim(),
                  priceMru:
                      double.tryParse(priceCtrl.text.replaceAll(',', '.')) ?? 0,
                  hotelCommissionPct:
                      double.tryParse(commCtrl.text.replaceAll(',', '.')) ?? 15,
                );
                Navigator.of(ctx).pop();
                _toast('Prestation conciergerie ${tr.code} créée.');
              },
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const HotelFormSectionLabel('Type & Vol'),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: kind,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Service'),
                      items: const [
                        DropdownMenuItem(
                            value: 'ARRIVEE_AEROPORT',
                            child: Text('Transfert Arrivée Aéroport')),
                        DropdownMenuItem(
                            value: 'DEPART_AEROPORT',
                            child: Text('Transfert Départ Aéroport')),
                        DropdownMenuItem(
                            value: 'EXCURSION',
                            child: Text('Excursion / Visite Guidée')),
                        DropdownMenuItem(
                            value: 'LOCATION_VEHICULE',
                            child: Text('Location Véhicule / 4x4')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setD(() {
                          kind = v;
                          if (v == 'DEPART_AEROPORT') {
                            pickupCtrl.text = widget.store.tenantName;
                            dropoffCtrl.text =
                                'Aéroport International Nouakchott (NKC)';
                          } else if (v == 'EXCURSION') {
                            pickupCtrl.text = widget.store.tenantName;
                            dropoffCtrl.text = 'Excursion Banc d\'Arguin / Adrar';
                            priceCtrl.text = '18000';
                            commCtrl.text = '20';
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: flightCtrl,
                      decoration: const InputDecoration(
                          labelText: 'N° de Vol (si aéroport)',
                          hintText: 'AF718 / AT511 / L6102'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.date_range_outlined, size: 16),
                      label: Text('Date : $date'),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: DateTime.tryParse(date) ?? DateTime.now(),
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2032),
                        );
                        if (d != null) setD(() => date = _hotel.fmtYmd(d));
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: timeCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Heure atterrissage / RDV'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const HotelFormSectionLabel('Client & Chambre'),
              if (inHouse.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  value: selectedResId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'Client résident (optionnel)'),
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Saisie libre / Arrivée à venir')),
                    ...inHouse.map((r) => DropdownMenuItem(
                          value: r.id,
                          child: Text(
                              'Ch. ${_hotel.roomNumberFor(r.roomId)} · ${r.guestName}'),
                        )),
                  ],
                  onChanged: (v) {
                    setD(() {
                      selectedResId = v ?? '';
                      if (selectedResId.isNotEmpty) {
                        final r =
                            inHouse.firstWhere((x) => x.id == selectedResId);
                        guestCtrl.text = r.guestName;
                        phoneCtrl.text = r.guestPhone;
                        roomCtrl.text = _hotel.roomNumberFor(r.roomId);
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: guestCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Nom du client *'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Téléphone / WhatsApp'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: roomCtrl,
                      decoration:
                          const InputDecoration(labelText: 'N° Chambre (optionnel)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: signCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Texte Pancarte Accueil Aéroport',
                          hintText: 'Laisser vide = Nom du client'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const HotelFormSectionLabel('Logistique Chauffeur & Commission'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: pickupCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Lieu de prise en charge'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: dropoffCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Destination'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: driverCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Chauffeur / Prestataire'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: vehicleCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Véhicule / Immatriculation'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: priceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Tarif Client (MRU)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: commCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Commission Hôtel (%)'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    timeCtrl.dispose();
    flightCtrl.dispose();
    guestCtrl.dispose();
    phoneCtrl.dispose();
    roomCtrl.dispose();
    pickupCtrl.dispose();
    dropoffCtrl.dispose();
    driverCtrl.dispose();
    vehicleCtrl.dispose();
    signCtrl.dispose();
    priceCtrl.dispose();
    commCtrl.dispose();
  }

  // ==================== DIALOG 3 : MICE & BEO ====================

  Future<void> _openNewMiceDialog({String? prefillHall, String? prefillDate, String? prefillSlot}) async {
    String hall = prefillHall ?? _miceHalls.first;
    String date = prefillDate ?? _hotel.businessDate;
    String slot = prefillSlot ?? 'JOURNEE_COMPLETE';
    String layout = 'EN_U';
    final titleCtrl = TextEditingController(text: 'Séminaire Direction Générale');
    final clientCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final compCtrl = TextEditingController();
    final paxCtrl = TextEditingController(text: '45');
    final totalCtrl = TextEditingController(text: '145000');
    final depCtrl = TextEditingController(text: '50000');
    final cateringCtrl = TextEditingController(
        text: '10h30 Pause café & viennoiseries · 13h00 Déjeuner buffet 3 plats · 16h00 Thé menthe & dattes');
    final avCtrl = TextEditingController(
        text: 'Vidéoprojecteur 4K + Écran 3m, 2 Micros HF, Pupitre sonorisé, Wi-Fi Fibre dédié');
    final setupCtrl = TextEditingController(
        text: 'Blocs-notes & stylos hôtel, bouteilles eau minérale, drapeau + signalétique hall');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => HotelDialogShell(
          icon: Icons.groups_outlined,
          title: 'Nouvel Événement MICE & Fiche BEO',
          subtitle:
              'Banquet Event Order opérationnel : Cuisine, Mise en Place Salle & Audiovisuel',
          maxWidth: 700,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Créer Événement & BEO'),
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty ||
                    clientCtrl.text.trim().isEmpty) {
                  _toast('Renseignez le titre et le contact client.',
                      isError: true);
                  return;
                }
                final res = _hotel.createMiceEvent(
                  title: titleCtrl.text.trim(),
                  clientName: clientCtrl.text.trim(),
                  clientPhone: phoneCtrl.text.trim(),
                  companyName: compCtrl.text.trim(),
                  hallName: hall,
                  eventDate: date,
                  slot: slot,
                  paxCount: int.tryParse(paxCtrl.text.trim()) ?? 30,
                  layoutStyle: layout,
                  cateringNotes: cateringCtrl.text.trim(),
                  avTechNotes: avCtrl.text.trim(),
                  setupNotes: setupCtrl.text.trim(),
                  totalAmountMru:
                      double.tryParse(totalCtrl.text.replaceAll(',', '.')) ?? 0,
                  depositMru:
                      double.tryParse(depCtrl.text.replaceAll(',', '.')) ?? 0,
                );
                if (res.error != null) {
                  _toast(res.error!, isError: true);
                  return;
                }
                Navigator.of(ctx).pop();
                _toast('Événement ${res.event!.code} enregistré.');
              },
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const HotelFormSectionLabel('Événement & Organisateur'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Titre de l\'événement *'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: compCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Société / Ministère / ONG'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: clientCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Contact responsable *'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Téléphone / WhatsApp'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const HotelFormSectionLabel('Salle, Créneau & Disposition'),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: hall,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Salle'),
                      items: _miceHalls
                          .map((h) => DropdownMenuItem(value: h, child: Text(h)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => hall = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.date_range_outlined, size: 16),
                      label: Text('Date : $date'),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: DateTime.tryParse(date) ?? DateTime.now(),
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2032),
                        );
                        if (d != null) setD(() => date = _hotel.fmtYmd(d));
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: slot,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Créneau'),
                      items: const [
                        DropdownMenuItem(value: 'MATIN', child: Text('Matin (08h-13h)')),
                        DropdownMenuItem(
                            value: 'APRES_MIDI', child: Text('Après-midi (14h-18h)')),
                        DropdownMenuItem(value: 'SOIREE', child: Text('Soirée / Gala')),
                        DropdownMenuItem(
                            value: 'JOURNEE_COMPLETE',
                            child: Text('Journée Complète')),
                      ],
                      onChanged: (v) {
                        if (v != null) setD(() => slot = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: layout,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Disposition'),
                      items: const [
                        DropdownMenuItem(value: 'THEATRE', child: Text('Théâtre')),
                        DropdownMenuItem(value: 'EN_U', child: Text('En U')),
                        DropdownMenuItem(value: 'BANQUET', child: Text('Banquet Rond')),
                        DropdownMenuItem(value: 'CLASSE', child: Text('Salle de Classe')),
                        DropdownMenuItem(value: 'COCKTAIL', child: Text('Cocktail Debout')),
                      ],
                      onChanged: (v) {
                        if (v != null) setD(() => layout = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: paxCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Participants (PAX)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: totalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Forfait Total (MRU)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: depCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Acompte (MRU)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const HotelFormSectionLabel('Consignes BEO (Cuisine, Technique & Salle)'),
              TextField(
                controller: cateringCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                    labelText: 'Volet Cuisine (Pauses-café, Déjeuner, Menus)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: avCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                    labelText: 'Volet Technique (Son, Micros, Vidéoprojecteur, Wi-Fi)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: setupCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                    labelText: 'Volet Salle (Mise en place, Signalétique, Mobilier)'),
              ),
            ],
          ),
        ),
      ),
    );
    titleCtrl.dispose();
    clientCtrl.dispose();
    phoneCtrl.dispose();
    compCtrl.dispose();
    paxCtrl.dispose();
    totalCtrl.dispose();
    depCtrl.dispose();
    cateringCtrl.dispose();
    avCtrl.dispose();
    setupCtrl.dispose();
  }

  // ==================== A4 PRINT & WHATSAPP HELPERS ====================

  void _printAirportSignA4(HotelConciergeTransfer tr) {
    final html = '''
<div style="font-family:'Segoe UI',Arial,sans-serif;background:#091326;color:#f8fafc;min-height:92vh;padding:48px;border:8px solid #d4af37;border-radius:18px;display:flex;flex-direction:column;justify-content:space-between;text-align:center;">
  <div>
    <div style="letter-spacing:4px;font-size:15px;color:#d4af37;font-weight:900;text-transform:uppercase;">BIENVENUE · WELCOME · مرحباً بكم</div>
    <h2 style="margin:10px 0 0;font-size:28px;font-weight:900;color:#ffffff;">${_esc(widget.store.tenantName)}</h2>
  </div>
  <div style="padding:36px 20px;border-top:2px solid rgba(212,175,55,0.45);border-bottom:2px solid rgba(212,175,55,0.45);">
    <div style="font-size:16px;color:#94a3b8;letter-spacing:2px;text-transform:uppercase;margin-bottom:14px;">VIP GUEST</div>
    <div style="font-size:56px;font-weight:900;color:#d4af37;line-height:1.15;">${_esc(tr.signBoardText)}</div>
    ${tr.flightNumber.isNotEmpty ? '<div style="margin-top:20px;font-size:24px;font-weight:800;color:#e2e8f0;">VOL / FLIGHT : ${_esc(tr.flightNumber)} · ${_esc(tr.time)}</div>' : ''}
  </div>
  <div style="font-size:14px;color:#94a3b8;">
    Chauffeur : ${_esc(tr.driverOrVendor)} · ${_esc(tr.vehicleInfo)} · Ref ${_esc(tr.code)}
  </div>
</div>
''';
    printReportA4Html('Pancarte Accueil ${tr.code}', html);
  }

  String _buildBeoHtml(HotelMiceEvent ev) {
    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;max-width:780px;margin:0 auto;padding:24px;">
  <div style="display:flex;justify-content:space-between;align-items:center;border-bottom:3px solid #091326;padding-bottom:14px;margin-bottom:18px;">
    <div>
      <div style="font-size:11px;font-weight:800;letter-spacing:2px;color:#b48a1e;text-transform:uppercase;">BANQUET EVENT ORDER (BEO)</div>
      <h1 style="margin:4px 0 0;font-size:22px;font-weight:900;color:#091326;">${_esc(ev.title)}</h1>
      <div style="font-size:13px;color:#475569;">${_esc(widget.store.tenantName)} · Référence ${_esc(ev.code)}</div>
    </div>
    <div style="text-align:right;background:#091326;color:#d4af37;padding:10px 16px;border-radius:10px;">
      <div style="font-size:11px;text-transform:uppercase;">Date & Créneau</div>
      <div style="font-size:16px;font-weight:900;">${_esc(ev.eventDate)}</div>
      <div style="font-size:12px;color:#e2e8f0;">${_esc(ev.slot)}</div>
    </div>
  </div>

  <table style="width:100%;border-collapse:collapse;margin-bottom:18px;font-size:13px;">
    <tr>
      <td style="border:1px solid #cbd5e1;padding:8px;background:#f8fafc;width:25%;"><b>Client / Société</b></td>
      <td style="border:1px solid #cbd5e1;padding:8px;width:25%;">${_esc(ev.clientName)}${ev.companyName.isNotEmpty ? ' (${_esc(ev.companyName)})' : ''}</td>
      <td style="border:1px solid #cbd5e1;padding:8px;background:#f8fafc;width:25%;"><b>Salle Assignée</b></td>
      <td style="border:1px solid #cbd5e1;padding:8px;width:25%;"><b>${_esc(ev.hallName)}</b></td>
    </tr>
    <tr>
      <td style="border:1px solid #cbd5e1;padding:8px;background:#f8fafc;"><b>Participants (PAX)</b></td>
      <td style="border:1px solid #cbd5e1;padding:8px;"><b>${ev.paxCount} personnes</b></td>
      <td style="border:1px solid #cbd5e1;padding:8px;background:#f8fafc;"><b>Disposition Salle</b></td>
      <td style="border:1px solid #cbd5e1;padding:8px;"><b>${_esc(ev.layoutStyle)}</b></td>
    </tr>
    <tr>
      <td style="border:1px solid #cbd5e1;padding:8px;background:#f8fafc;"><b>Forfait Total</b></td>
      <td style="border:1px solid #cbd5e1;padding:8px;"><b>${ev.totalAmountMru.toStringAsFixed(0)} MRU</b></td>
      <td style="border:1px solid #cbd5e1;padding:8px;background:#f8fafc;"><b>Acompte / Solde</b></td>
      <td style="border:1px solid #cbd5e1;padding:8px;">Acompte : ${ev.depositMru.toStringAsFixed(0)} MRU · Solde : <b>${ev.balanceDueMru.toStringAsFixed(0)} MRU</b></td>
    </tr>
  </table>

  <div style="border:1px solid #cbd5e1;border-left:5px solid #0d9488;border-radius:8px;padding:12px 14px;margin-bottom:12px;">
    <div style="font-size:12px;font-weight:900;color:#0d9488;text-transform:uppercase;margin-bottom:4px;">1. Volet Cuisine & Restauration (F&B)</div>
    <div style="font-size:13px;line-height:1.5;">${_esc(ev.cateringNotes.isEmpty ? 'Aucune prestation F&B spécifique.' : ev.cateringNotes)}</div>
  </div>

  <div style="border:1px solid #cbd5e1;border-left:5px solid #2563eb;border-radius:8px;padding:12px 14px;margin-bottom:12px;">
    <div style="font-size:12px;font-weight:900;color:#2563eb;text-transform:uppercase;margin-bottom:4px;">2. Volet Audiovisuel & Technique (IT / AV)</div>
    <div style="font-size:13px;line-height:1.5;">${_esc(ev.avTechNotes.isEmpty ? 'Configuration standard.' : ev.avTechNotes)}</div>
  </div>

  <div style="border:1px solid #cbd5e1;border-left:5px solid #b48a1e;border-radius:8px;padding:12px 14px;margin-bottom:22px;">
    <div style="font-size:12px;font-weight:900;color:#b48a1e;text-transform:uppercase;margin-bottom:4px;">3. Volet Mise en Place Salle & Banquets</div>
    <div style="font-size:13px;line-height:1.5;">${_esc(ev.setupNotes.isEmpty ? 'Mise en place standard.' : ev.setupNotes)}</div>
  </div>

  <div style="display:flex;justify-content:space-between;margin-top:28px;font-size:12px;color:#475569;">
    <div>Visa Direction Banquets : ______________________</div>
    <div>Visa Chef de Cuisine : ______________________</div>
    <div>Visa Technique : ______________________</div>
  </div>
</div>
''';
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final spaRev = _hotel.totalSpaRevenueMru;
    final trfComm = _hotel.totalConciergeCommissionMru;
    final miceRev = _hotel.miceEvents
        .where((e) => e.status != 'ANNULE')
        .fold(0.0, (s, e) => s + e.totalAmountMru);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            _kpiCard(
              icon: Icons.spa_outlined,
              label: 'CA Spa, Piscine & Gym',
              value: '${spaRev.toStringAsFixed(0)} MRU',
              sub: '${_hotel.spaAppointments.length} prestation(s)',
              accent: _emerald,
            ),
            _kpiCard(
              icon: Icons.flight_land_outlined,
              label: 'Commissions Conciergerie',
              value: '${trfComm.toStringAsFixed(0)} MRU',
              sub: '${_hotel.conciergeTransfers.length} transfert(s)/excursion(s)',
              accent: _gold,
            ),
            _kpiCard(
              icon: Icons.groups_outlined,
              label: 'Portefeuille MICE & Banquets',
              value: '${miceRev.toStringAsFixed(0)} MRU',
              sub: '${_hotel.miceEvents.length} fiche(s) BEO',
              accent: const Color(0xFF3B82F6),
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
              Tab(text: HotelI18n(widget.store.lang).tr('Spa, Piscine & Bien-Être', 'السبا والمسبح واللياقة', 'Spa, Pool & Wellness')),
              Tab(text: HotelI18n(widget.store.lang).tr('Conciergerie & Transferts Aéroport', 'الكونسيرج وتوصيل المطار', 'Concierge & Airport Transfers')),
              Tab(text: HotelI18n(widget.store.lang).tr('MICE Pro & Fiches BEO', 'القاعات وأوامر التشغيل BEO', 'MICE Pro & BEO Sheets')),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _buildSpaTab(),
              _buildConciergeTab(),
              _buildMiceBeoTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kpiCard({
    required IconData icon,
    required String label,
    required String value,
    required String sub,
    required Color accent,
  }) {
    return Container(
      width: 260,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _navyCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF94A3B8))),
                Text(value,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w900)),
                Text(sub,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF94A3B8))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== TAB 1 : SPA & PISCINE ====================

  Widget _buildSpaTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Planning Cabines Spa, Hammam, Accès Piscine & Fitness',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Nouveau RDV / Day-Pass'),
              onPressed: _openNewSpaDialog,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _hotel.spaAppointments.isEmpty
              ? _emptyState(
                  'Aucune prestation Spa / Piscine planifiée. Cliquez sur « Nouveau RDV / Day-Pass » pour enregistrer un soin ou un accès piscine.')
              : ListView.separated(
                  itemCount: _hotel.spaAppointments.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final ap = _hotel.spaAppointments[i];
                    final isSettled =
                        ap.billedToFolio || ap.paidMethod.isNotEmpty;
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _navyCard,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: isSettled
                                ? _emerald.withValues(alpha: 0.45)
                                : _navyBorder),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: _gold.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              children: [
                                Text(ap.timeSlot,
                                    style: const TextStyle(
                                        color: _gold,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14)),
                                Text(ap.date,
                                    style: const TextStyle(
                                        fontSize: 10.5,
                                        color: Color(0xFF94A3B8))),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${ap.code} · ${ap.serviceName} (${ap.cabinOrZone})',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Client : ${ap.guestName}${ap.roomId.isNotEmpty ? " · Ch. ${_hotel.roomNumberFor(ap.roomId)}" : " (Visiteur)"} · Praticien : ${ap.therapistName.isEmpty ? "—" : ap.therapistName}',
                                  style: const TextStyle(
                                      fontSize: 12, color: Color(0xFF94A3B8)),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${ap.amountMru.toStringAsFixed(0)} MRU',
                                style: const TextStyle(
                                    color: _gold,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14.5),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                ap.billedToFolio
                                    ? 'Reporté Folio Chambre'
                                    : (ap.paidMethod.isNotEmpty
                                        ? 'Payé (${ap.paidMethod})'
                                        : ap.status),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: isSettled
                                      ? Colors.tealAccent
                                      : Colors.amberAccent,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 12),
                          if (!isSettled && ap.status != 'ANNULE') ...[
                            if (ap.roomId.isNotEmpty ||
                                ap.reservationId.isNotEmpty)
                              FilledButton.icon(
                                icon: const Icon(Icons.bed_outlined, size: 15),
                                label: const Text('Report Chambre'),
                                onPressed: () {
                                  final err = _hotel.billSpaToRoomFolio(ap.id);
                                  if (err != null) {
                                    _toast(err, isError: true);
                                  } else {
                                    _toast(
                                        '${ap.code} reporté sur le Folio chambre.');
                                  }
                                },
                              ),
                            const SizedBox(width: 6),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.payments_outlined,
                                  size: 15),
                              label: const Text('Encaisser'),
                              onPressed: () {
                                _hotel.paySpaDirect(ap.id, 'Espèces');
                                _toast('${ap.code} encaissé en direct.');
                              },
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ==================== TAB 2 : CONCIERGERIE & TRANSFERTS ====================

  Widget _buildConciergeTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Registre Transferts Aéroport, Excursions & Locations Véhicules',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Nouveau Transfert / Excursion'),
              onPressed: _openNewTransferDialog,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _hotel.conciergeTransfers.isEmpty
              ? _emptyState(
                  'Aucun transfert aéroport ou excursion enregistré. Ajoutez une prise en charge pour générer la Pancarte Accueil A4 et suivre la commission hôtel.')
              : ListView.separated(
                  itemCount: _hotel.conciergeTransfers.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final tr = _hotel.conciergeTransfers[i];
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _navyCard,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _navyBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: _gold.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  '${tr.code} · ${tr.kind}${tr.flightNumber.isNotEmpty ? " · VOL ${tr.flightNumber}" : ""}',
                                  style: const TextStyle(
                                      color: _gold,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 11.5),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${tr.guestName}${tr.roomNumber.isNotEmpty ? " (Ch. ${tr.roomNumber})" : ""}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 14),
                                ),
                              ),
                              Text(
                                '${tr.date} à ${tr.time}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: Colors.tealAccent,
                                    fontSize: 12.5),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Trajet : ${tr.pickupLocation} → ${tr.dropoffLocation} · Chauffeur : ${tr.driverOrVendor.isEmpty ? "À assigner" : tr.driverOrVendor} (${tr.vehicleInfo})',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF94A3B8)),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Chip(
                                label: Text(
                                    'Tarif : ${tr.priceMru.toStringAsFixed(0)} MRU · Comm. Hôtel (${tr.hotelCommissionPct.toStringAsFixed(0)}%) : ${tr.hotelCommissionMru.toStringAsFixed(0)} MRU'),
                              ),
                              for (final st in const [
                                'PLANIFIE',
                                'EN_ROUTE',
                                'TERMINE'
                              ])
                                ChoiceChip(
                                  label: Text(st),
                                  selected: tr.status == st,
                                  onSelected: (_) => _hotel
                                      .updateConciergeTransferStatus(tr.id, st),
                                ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.print_outlined, size: 15),
                                label: const Text('Pancarte A4'),
                                onPressed: () => _printAirportSignA4(tr),
                              ),
                              if (!tr.billedToFolio &&
                                  (tr.roomNumber.isNotEmpty ||
                                      tr.reservationId.isNotEmpty))
                                FilledButton.icon(
                                  icon:
                                      const Icon(Icons.bed_outlined, size: 15),
                                  label: const Text('Report Folio'),
                                  onPressed: () {
                                    final err =
                                        _hotel.billTransferToRoomFolio(tr.id);
                                    if (err != null) {
                                      _toast(err, isError: true);
                                    } else {
                                      _toast(
                                          '${tr.code} reporté sur le Folio chambre.');
                                    }
                                  },
                                ),
                            ],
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

  // ==================== TAB 3 : MICE PRO & BEO ====================

  Widget _buildMiceBeoTab() {
    final startDt = DateTime.tryParse(_hotel.businessDate) ?? DateTime.now();
    final days = List.generate(7, (i) => _hotel.fmtYmd(startDt.add(Duration(days: i))));

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Calendrier des Salles de Conférence & Banquets (7 jours)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                ),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Nouvel Événement & BEO'),
                onPressed: _openNewMiceDialog,
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Visual Hall Calendar
          Container(
            decoration: BoxDecoration(
              color: _navyCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _navyBorder),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor:
                    WidgetStateProperty.all(const Color(0xFF0A1426)),
                columns: [
                  const DataColumn(label: Text('Salle MICE')),
                  ...days.map((d) => DataColumn(
                        label: Text(d.substring(5),
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                      )),
                ],
                rows: _miceHalls.map((hall) {
                  return DataRow(
                    cells: [
                      DataCell(Text(hall,
                          style: const TextStyle(fontWeight: FontWeight.w800))),
                      ...days.map((d) {
                        final matches = _hotel.miceEvents
                            .where((e) =>
                                e.status != 'ANNULE' &&
                                e.hallName == hall &&
                                e.eventDate == d)
                            .toList();
                        if (matches.isEmpty) {
                          return DataCell(
                            InkWell(
                              onTap: () => _openNewMiceDialog(
                                  prefillHall: hall, prefillDate: d),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: _emerald.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text('Libre +',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.tealAccent,
                                        fontWeight: FontWeight.w700)),
                              ),
                            ),
                          );
                        }
                        final ev = matches.first;
                        return DataCell(
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: _gold.withValues(alpha: 0.20),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: _gold.withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              '${ev.code} (${ev.paxCount}p)',
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: _gold,
                                  fontWeight: FontWeight.w900),
                            ),
                          ),
                        );
                      }),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 16),

          const Text(
            'Fiches Opérationnelles BEO (Cuisine · Salle · Technique)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),

          if (_hotel.miceEvents.isEmpty)
            _emptyState(
                'Aucun événement MICE programmé. Cliquez sur une case libre du calendrier ou sur « Nouvel Événement & BEO ».')
          else
            ..._hotel.miceEvents.map((ev) {
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _navyCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _gold.withValues(alpha: 0.30)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: _gold.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            '${ev.code} · ${ev.hallName}',
                            style: const TextStyle(
                                color: _gold,
                                fontWeight: FontWeight.w900,
                                fontSize: 11.5),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${ev.title} (${ev.paxCount} PAX · ${ev.layoutStyle})',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 14.5),
                          ),
                        ),
                        Text(
                          '${ev.totalAmountMru.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                              color: _gold,
                              fontWeight: FontWeight.w900,
                              fontSize: 15),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Date : ${ev.eventDate} (${ev.slot}) · Contact : ${ev.clientName}${ev.companyName.isNotEmpty ? " · ${ev.companyName}" : ""} · Acompte : ${ev.depositMru.toStringAsFixed(0)} MRU · Solde : ${ev.balanceDueMru.toStringAsFixed(0)} MRU',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF94A3B8)),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          icon: const Icon(Icons.picture_as_pdf_outlined,
                              size: 16),
                          label: const Text('Imprimer Fiche BEO A4'),
                          onPressed: () => printReportA4Html(
                              'BEO ${ev.code} - ${ev.title}',
                              _buildBeoHtml(ev)),
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.share_outlined, size: 16),
                          label: const Text('WhatsApp BEO (PDF)'),
                          onPressed: () {
                            final msg =
                                'BEO ${ev.code} — ${ev.title} (${ev.hallName}, ${ev.eventDate}, ${ev.paxCount} PAX, ${ev.layoutStyle}). Cuisine: ${ev.cateringNotes}';
                            final cleanPhone = ev.clientPhone
                                .replaceAll(RegExp(r'[^0-9+]'), '');
                            showWhatsAppShareChooser(
                              context: context,
                              title: 'BEO ${ev.code} · ${ev.title}',
                              onOpenWhatsApp: () {
                                final q = Uri.encodeComponent(msg);
                                final url = cleanPhone.isNotEmpty
                                    ? 'https://wa.me/$cleanPhone?text=$q'
                                    : 'https://wa.me/?text=$q';
                                openExternalUrl(url);
                              },
                              onExportPdf: () => printReportA4Html(
                                  'BEO ${ev.code} - ${ev.title}',
                                  _buildBeoHtml(ev)),
                              messageText: msg,
                              phone: cleanPhone,
                              tenantCode: widget.store.tenantCode,
                              buildPdfHtml: () => _buildBeoHtml(ev),
                            );
                          },
                        ),
                        for (final st in const [
                          'OPTION',
                          'CONFIRME',
                          'EN_COURS',
                          'CLOTURE'
                        ])
                          ChoiceChip(
                            label: Text(st),
                            selected: ev.status == st,
                            onSelected: (_) =>
                                _hotel.updateMiceEventStatus(ev.id, st),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _emptyState(String text) => Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: _navyCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _navyBorder),
        ),
        child: Center(
          child: Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13)),
        ),
      );
}
