import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/hotel_models.dart';
import '../services/export_helper.dart';
import '../services/hotel_police_service.dart';
import '../services/hotel_store.dart';
import '../services/web_file_picker.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/whatsapp_share_chooser.dart';

/// 🏨 Full·Tek Hotel — PMS Complet (Phase 1) :
/// 1. Rack / Planning visuel interactif (7 / 14 / 30 jours)
/// 2. Front-Desk : Arrivées, Séjournants (In-House), Départs & Fiche Police
/// 3. Folio Chambre, Division Folio A / B (Split) & Check-Out + Facture A4 / WhatsApp
/// 4. Gouvernance (Housekeeping) & Maintenance + Paramétrage Chambres & Tarifs
/// 5. Night Audit (Clôture Journalière USALI : TO %, ADR, RevPAR, TRevPAR)
class HotelPmsView extends StatefulWidget {
  final PosStore store;
  final int? externalTab;
  final bool hideTopNav;
  final ValueChanged<int>? onRequestTab;
  const HotelPmsView({
    super.key,
    required this.store,
    this.externalTab,
    this.hideTopNav = false,
    this.onRequestTab,
  });

  @override
  State<HotelPmsView> createState() => _HotelPmsViewState();
}

class _HotelPmsViewState extends State<HotelPmsView> {
  late final HotelStore _hotel;
  int _tab = 0; // 0=Rack, 1=Front-Desk, 2=Folio, 3=Housekeeping, 4=Night Audit
  int _rackDays = 14;
  late DateTime _rackStart;
  String _rackSearch = '';
  String _rackFloorFilter = 'ALL';
  String _rackTypeFilter = 'ALL';
  String _rackHkFilter = 'ALL';
  String _frontFilter = 'IN_HOUSE'; // IN_HOUSE | ARRIVALS | DEPARTURES | ALL
  String _frontSearch = '';
  String? _selectedFolioResId;

  @override
  void initState() {
    super.initState();
    if (widget.externalTab != null) _tab = widget.externalTab!;
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_onHotelChanged);
    _hotel.syncFromCloudIfNeeded();
    final bdt = DateTime.tryParse(_hotel.businessDate) ?? DateTime.now();
    _rackStart = DateTime(bdt.year, bdt.month, bdt.day).subtract(const Duration(days: 1));
    if (_hotel.inHouseReservations.isNotEmpty) {
      _selectedFolioResId = _hotel.inHouseReservations.first.id;
    } else if (_hotel.reservations.isNotEmpty) {
      _selectedFolioResId = _hotel.reservations.first.id;
    }
  }

  @override
  void didUpdateWidget(covariant HotelPmsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.externalTab != null && widget.externalTab != _tab) {
      setState(() => _tab = widget.externalTab!);
    }
  }

  @override
  void dispose() {
    _hotel.removeListener(_onHotelChanged);
    super.dispose();
  }

  void _onHotelChanged() {
    if (mounted) setState(() {});
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Color _statusColor(String st, PosPalette p) {
    switch (st) {
      case 'IN_HOUSE':
        return const Color(0xFF059669);
      case 'CONFIRMED':
        return const Color(0xFF2563EB);
      case 'OPTION':
        return const Color(0xFFD97706);
      case 'CHECKED_OUT':
        return Colors.blueGrey;
      case 'NO_SHOW':
      case 'CANCELLED':
        return p.danger;
      default:
        return p.primary;
    }
  }

  String _statusLabel(String st) {
    switch (st) {
      case 'IN_HOUSE':
        return 'En séjour';
      case 'CONFIRMED':
        return 'Confirmée';
      case 'OPTION':
        return 'Option';
      case 'CHECKED_OUT':
        return 'Parti (Check-Out)';
      case 'NO_SHOW':
        return 'No-Show';
      case 'CANCELLED':
        return 'Annulée';
      default:
        return st;
    }
  }

  Color _hkColor(String hk) {
    switch (hk) {
      case 'PROPRE':
        return const Color(0xFF16A34A);
      case 'SALE':
        return const Color(0xFFDC2626);
      case 'EN_COURS':
        return const Color(0xFF2563EB);
      case 'A_INSPECTER':
        return const Color(0xFFD97706);
      case 'OOO':
        return Colors.grey.shade700;
      default:
        return Colors.blueGrey;
    }
  }

  String _hkLabel(String hk) {
    switch (hk) {
      case 'PROPRE':
        return 'Propre';
      case 'SALE':
        return 'Sale';
      case 'EN_COURS':
        return 'En cours';
      case 'A_INSPECTER':
        return 'À inspecter';
      case 'OOO':
        return 'Hors-Service (OOO)';
      default:
        return hk;
    }
  }

  // ==================== DIALOGS ====================

  Future<void> _openNewReservationDialog({
    String? prefillRoomId,
    String? prefillCheckIn,
  }) async {
    if (_hotel.rooms.isEmpty) {
      _toast('Ajoutez au moins une chambre dans Paramètres Chambres.');
      return;
    }
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final idCtrl = TextEditingController();
    final natCtrl = TextEditingController(text: 'Mauritanie');
    final compCtrl = TextEditingController();
    final depositCtrl = TextEditingController(text: '0');
    final notesCtrl = TextEditingController();

    String roomId = prefillRoomId ?? _hotel.rooms.first.id;
    String ratePlan = _hotel.ratePlans.isNotEmpty ? _hotel.ratePlans.first.code : 'BB';
    String status = 'CONFIRMED';
    String depositMethod = 'Espèces';
    int adults = 1;
    int children = 0;
    bool noPost = false;
    bool autoRouteB = false;
    bool isDayUse = false;
    String dayUseSlot = '09:00 - 18:00';

    final startDt = DateTime.tryParse(prefillCheckIn ?? _hotel.businessDate) ?? DateTime.now();
    String checkIn = _hotel.fmtYmd(startDt);
    String checkOut = _hotel.fmtYmd(startDt.add(const Duration(days: 2)));

    double computeDefaultNightly(String rId, String planCode) {
      final rm = _hotel.roomById(rId);
      final rt = rm != null ? _hotel.roomTypeById(rm.roomTypeId) : null;
      final base = rt?.baseRateMru ?? 15000;
      final rp = _hotel.ratePlans.where((p) => p.code == planCode);
      final supp = rp.isNotEmpty ? rp.first.supplementPerNightMru : 0;
      return base + supp;
    }

    final rateCtrl = TextEditingController(
      text: computeDefaultNightly(roomId, ratePlan).toStringAsFixed(0),
    );
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.hotel_rounded, color: Color(0xFF0D9488)),
              SizedBox(width: 8),
              Text('Nouvelle Réservation Hôtel',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            ],
          ),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (err != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(err!,
                          style: const TextStyle(
                              color: Colors.red, fontWeight: FontWeight.w700)),
                    ),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: nameCtrl,
                          onChanged: (_) => setD(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Nom complet du client *',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: phoneCtrl,
                          onChanged: (_) => setD(() {}),
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Téléphone / WhatsApp',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Builder(builder: (_) {
                    final matched = _hotel.findGuestProfile(
                      name: nameCtrl.text,
                      phone: phoneCtrl.text,
                    );
                    if (matched == null) return const SizedBox.shrink();
                    if (matched.isBlacklist) {
                      return Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.redAccent),
                        ),
                        child: Text(
                          '🚫 ALERTE BLACKLIST : ${matched.fullName} — ${matched.blacklistReason.isEmpty ? "Client signalé à la direction" : matched.blacklistReason}',
                          style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900),
                        ),
                      );
                    }
                    if (matched.isVip || matched.preferences.isNotEmpty) {
                      return Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD4AF37).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFD4AF37)),
                        ),
                        child: Text(
                          '⭐ CLIENT CONNU (${matched.vipTier}) · Préférences : ${matched.preferences.isEmpty ? "Aucune" : matched.preferences}',
                          style: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w800),
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  }),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: idCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Passeport / CNI / NNIE',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: natCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nationalité',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: compCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Société / ONG (B2B)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: roomId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Chambre',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: _hotel.rooms.map((rm) {
                            final rt = _hotel.roomTypeById(rm.roomTypeId);
                            return DropdownMenuItem(
                              value: rm.id,
                              child: Text(
                                  'Ch. ${rm.number} · ${rt?.name ?? ''} (${_hkLabel(rm.housekeepingStatus)})'),
                            );
                          }).toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setD(() {
                              roomId = v;
                              rateCtrl.text =
                                  computeDefaultNightly(roomId, ratePlan)
                                      .toStringAsFixed(0);
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: ratePlan,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Plan Tarifaire',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: _hotel.ratePlans
                              .map((rp) => DropdownMenuItem(
                                    value: rp.code,
                                    child: Text(rp.name),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setD(() {
                              ratePlan = v;
                              rateCtrl.text =
                                  computeDefaultNightly(roomId, ratePlan)
                                      .toStringAsFixed(0);
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Day-Use (Usage Journée) Switch
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: isDayUse
                          ? const Color(0xFF7C3AED).withValues(alpha: 0.12)
                          : Colors.grey.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isDayUse
                            ? const Color(0xFF7C3AED).withValues(alpha: 0.5)
                            : Colors.grey.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.wb_sunny_rounded,
                            size: 18, color: Color(0xFF7C3AED)),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Day-Use (Usage Journée)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800, fontSize: 12.5)),
                              Text('Arrivée & départ le même jour (tarif journée)',
                                  style: TextStyle(fontSize: 10.5, color: Colors.grey)),
                            ],
                          ),
                        ),
                        if (isDayUse)
                          DropdownButton<String>(
                            value: dayUseSlot,
                            underline: const SizedBox.shrink(),
                            items: const [
                              '08:00 - 16:00',
                              '09:00 - 18:00',
                              '10:00 - 19:00',
                              '12:00 - 20:00',
                            ]
                                .map((s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(s, style: const TextStyle(fontSize: 11.5))))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => dayUseSlot = v);
                            },
                          ),
                        Switch(
                          value: isDayUse,
                          activeColor: const Color(0xFF7C3AED),
                          onChanged: (v) {
                            setD(() {
                              isDayUse = v;
                              if (isDayUse) {
                                checkOut = checkIn;
                                final half = (computeDefaultNightly(roomId, ratePlan) * 0.5)
                                    .round();
                                rateCtrl.text = '$half';
                              } else {
                                final inDt = DateTime.tryParse(checkIn) ?? DateTime.now();
                                checkOut = _hotel.fmtYmd(inDt.add(const Duration(days: 1)));
                                rateCtrl.text = computeDefaultNightly(roomId, ratePlan)
                                    .toStringAsFixed(0);
                              }
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate:
                                  DateTime.tryParse(checkIn) ?? DateTime.now(),
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2032),
                            );
                            if (d != null) {
                              setD(() {
                                checkIn = _hotel.fmtYmd(d);
                                if (isDayUse) {
                                  checkOut = checkIn;
                                } else if (checkOut.compareTo(checkIn) <= 0) {
                                  checkOut = _hotel
                                      .fmtYmd(d.add(const Duration(days: 1)));
                                }
                              });
                            }
                          },
                          icon: const Icon(Icons.login_rounded, size: 16),
                          label: Text(isDayUse ? 'Date Day-Use : $checkIn' : 'Arrivée : $checkIn'),
                        ),
                      ),
                      if (!isDayUse) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final inDt =
                                  DateTime.tryParse(checkIn) ?? DateTime.now();
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate: DateTime.tryParse(checkOut) ??
                                    inDt.add(const Duration(days: 1)),
                                firstDate: inDt.add(const Duration(days: 1)),
                                lastDate: DateTime(2032),
                              );
                              if (d != null) {
                                setD(() => checkOut = _hotel.fmtYmd(d));
                              }
                            },
                            icon: const Icon(Icons.logout_rounded, size: 16),
                            label: Text('Départ : $checkOut'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: rateCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Tarif / Nuit (MRU)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: depositCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Arrhes / Acompte (MRU)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: depositMethod,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Mode Acompte',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            'Espèces',
                            ...widget.store.activeWallets,
                            'Virement Bancaire',
                          ]
                              .toSet()
                              .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setD(() => depositMethod = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final st in const [
                        ('CONFIRMED', 'Confirmée'),
                        ('OPTION', 'Option'),
                        ('IN_HOUSE', 'Check-In immédiat'),
                      ])
                        ChoiceChip(
                          selected: status == st.$1,
                          label: Text(st.$2, style: const TextStyle(fontSize: 11.5)),
                          onSelected: (_) => setD(() => status = st.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: autoRouteB,
                          title: const Text('Router Extras (Resto/Minibar) → Folio B',
                              style: TextStyle(fontSize: 12)),
                          onChanged: (v) => setD(() => autoRouteB = v ?? false),
                        ),
                      ),
                      Expanded(
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: noPost,
                          title: const Text('Bloquer "No Post" (Resto)',
                              style: TextStyle(fontSize: 12)),
                          onChanged: (v) => setD(() => noPost = v ?? false),
                        ),
                      ),
                    ],
                  ),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Notes / Préférences client (optionnel)',
                      isDense: true,
                      border: OutlineInputBorder(),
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
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 17),
              label: const Text('Enregistrer Réservation'),
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) {
                  setD(() => err = 'Veuillez saisir le nom du client.');
                  return;
                }
                if (!_hotel.isRoomAvailable(
                  roomId,
                  checkIn,
                  checkOut,
                  isDayUse: isDayUse,
                )) {
                  setD(() => err =
                      'La chambre ${_hotel.roomNumberFor(roomId)} est déjà occupée ou hors-service sur ces dates.');
                  return;
                }
                final nightly = double.tryParse(rateCtrl.text.trim()) ?? 15000;
                final deposit = double.tryParse(depositCtrl.text.trim()) ?? 0;
                final created = _hotel.createReservation(
                  guestName: nameCtrl.text.trim(),
                  guestPhone: phoneCtrl.text.trim(),
                  idNumber: idCtrl.text.trim(),
                  nationality: natCtrl.text.trim(),
                  companyName: compCtrl.text.trim(),
                  roomId: roomId,
                  ratePlanCode: ratePlan,
                  checkInDate: checkIn,
                  checkOutDate: isDayUse ? checkIn : checkOut,
                  adults: adults,
                  children: children,
                  nightlyRateMru: nightly,
                  status: status == 'IN_HOUSE' ? 'CONFIRMED' : status,
                  noPost: noPost,
                  autoRouteExtrasToFolioB: autoRouteB,
                  depositMru: deposit,
                  depositPayMethod: depositMethod,
                  notes: notesCtrl.text.trim(),
                  isDayUse: isDayUse,
                  dayUseSlot: dayUseSlot,
                );
                if (deposit > 0) {
                  widget.store.recordDirectServiceSale(
                    serviceTag: 'HOTEL',
                    ticketId: '${created.code}-DEP',
                    itemLabel:
                        'Arrhes Hôtel Ch. ${_hotel.roomNumberFor(roomId)} (${created.guestName})',
                    amountMru: deposit,
                    paymentMethodLabel: depositMethod,
                  );
                }
                if (status == 'IN_HOUSE') {
                  _hotel.checkIn(created.id);
                }
                _selectedFolioResId = created.id;
                Navigator.of(ctx).pop();
                _toast('✅ Réservation ${created.code} enregistrée.');
              },
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    idCtrl.dispose();
    natCtrl.dispose();
    compCtrl.dispose();
    depositCtrl.dispose();
    notesCtrl.dispose();
    rateCtrl.dispose();
  }

  Future<void> _openRoomsSettingsDialog() async {
    final rtNameCtrl = TextEditingController();
    final rtPriceCtrl = TextEditingController(text: '18000');
    final rmNumCtrl = TextEditingController();
    final rmFloorCtrl = TextEditingController(text: '1er Étage');
    final taxCtrl =
        TextEditingController(text: _hotel.cityTaxPerNightMru.toStringAsFixed(0));
    String selRtId = _hotel.roomTypes.isNotEmpty ? _hotel.roomTypes.first.id : '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.meeting_room_rounded, color: Color(0xFF0D9488)),
              SizedBox(width: 8),
              Text('Paramétrage Chambres, Catégories & Taxe de Séjour',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
            ],
          ),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Taxe de séjour
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Taxe de séjour forfaitaire / nuit (MRU) :',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: taxCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            isDense: true,
                            suffixText: 'MRU',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) {
                            final t = double.tryParse(v.trim());
                            if (t != null) _hotel.updateCityTax(t);
                          },
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  const Text('1. Catégories de Chambres',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: rtNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nom catégorie (ex: Suite Junior)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: rtPriceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Tarif / nuit (MRU)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          final n = rtNameCtrl.text.trim();
                          final pr = double.tryParse(rtPriceCtrl.text.trim());
                          if (n.isEmpty || pr == null) return;
                          final rt = HotelRoomType(
                            id: 'RT-${DateTime.now().millisecondsSinceEpoch}',
                            name: n,
                            baseRateMru: pr,
                          );
                          _hotel.upsertRoomType(rt);
                          selRtId = rt.id;
                          rtNameCtrl.clear();
                          setD(() {});
                        },
                        child: const Text('+ Ajouter'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _hotel.roomTypes
                        .map((rt) => Chip(
                              label: Text(
                                  '${rt.name} · ${rt.baseRateMru.toStringAsFixed(0)} MRU'),
                              onDeleted: _hotel.roomTypes.length > 1
                                  ? () {
                                      _hotel.deleteRoomType(rt.id);
                                      setD(() {});
                                    }
                                  : null,
                            ))
                        .toList(),
                  ),
                  const Divider(height: 22),
                  const Text('2. Chambres & Étages',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: rmNumCtrl,
                          decoration: const InputDecoration(
                            labelText: 'N° Ch.',
                            hintText: '302',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 130,
                        child: TextField(
                          controller: rmFloorCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Étage',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _hotel.roomTypes.any((r) => r.id == selRtId)
                              ? selRtId
                              : _hotel.roomTypes.first.id,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Catégorie',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: _hotel.roomTypes
                              .map((rt) => DropdownMenuItem(
                                    value: rt.id,
                                    child: Text(rt.name),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setD(() => selRtId = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          final numStr = rmNumCtrl.text.trim();
                          if (numStr.isEmpty) return;
                          _hotel.upsertRoom(HotelRoom(
                            id: 'RM-$numStr-${DateTime.now().millisecondsSinceEpoch}',
                            number: numStr,
                            floor: rmFloorCtrl.text.trim().isEmpty
                                ? '1er Étage'
                                : rmFloorCtrl.text.trim(),
                            roomTypeId: selRtId.isNotEmpty
                                ? selRtId
                                : _hotel.roomTypes.first.id,
                          ));
                          rmNumCtrl.clear();
                          setD(() {});
                        },
                        child: const Text('+ Chambre'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _hotel.rooms
                        .map((rm) => Chip(
                              label: Text(
                                  'Ch. ${rm.number} (${rm.floor}) · ${_hotel.roomTypeById(rm.roomTypeId)?.name ?? ''}'),
                              onDeleted: () {
                                _hotel.deleteRoom(rm.id);
                                setD(() {});
                              },
                            ))
                        .toList(),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer')),
          ],
        ),
      ),
    );
    rtNameCtrl.dispose();
    rtPriceCtrl.dispose();
    rmNumCtrl.dispose();
    rmFloorCtrl.dispose();
    taxCtrl.dispose();
  }

  // ==================== EXPORTS : FICHE POLICE, FACTURE FOLIO, NIGHT AUDIT ====================

  String _buildPoliceFormHtml(HotelReservation r) {
    const esc = HtmlEscape();
    return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:14px;">
  <div style="display:flex;justify-content:space-between;border-bottom:2px solid #0f172a;padding-bottom:8px;margin-bottom:14px;">
    <div>
      <h2 style="margin:0;">FICHE INDIVIDUELLE DE POLICE (REGISTRE HÔTEL)</h2>
      <div style="font-size:12px;color:#475569;">${esc.convert(widget.store.tenantName)} · Réservation ${esc.convert(r.code)}</div>
    </div>
    <div style="text-align:right;font-size:12px;">
      <b>Chambre N° ${_hotel.roomNumberFor(r.roomId)}</b><br/>
      Du ${r.checkInDate} au ${r.checkOutDate} (${r.nightsCount} nuit(s))
    </div>
  </div>
  <table border="1" cellspacing="0" cellpadding="8" style="width:100%;border-collapse:collapse;font-size:12px;">
    <tr><td style="width:35%;background:#f8fafc;font-weight:800;">Nom &amp; Prénom</td><td><b>${esc.convert(r.guestName)}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">N° Passeport / CNI / NNIE</td><td><b>${esc.convert(r.idNumber.isEmpty ? '_________________________' : r.idNumber)}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Nationalité</td><td>${esc.convert(r.nationality)}</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Téléphone</td><td>${esc.convert(r.guestPhone)}</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Société / Organisme</td><td>${esc.convert(r.companyName.isEmpty ? '—' : r.companyName)}</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Occupants</td><td>${r.adults} adulte(s) · ${r.children} enfant(s)</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Date d'arrivée / Départ prévu</td><td>${r.checkInDate} → ${r.checkOutDate}</td></tr>
  </table>
  <div style="display:flex;justify-content:space-between;margin-top:36px;font-size:12px;">
    <div>Signature du Client :<br/><br/><br/>___________________________</div>
    <div>Cachet &amp; Signature Réception (${esc.convert(widget.store.tenantName)}) :<br/><br/><br/>___________________________</div>
  </div>
</div>''';
  }

  String _buildFolioInvoiceHtml(HotelReservation r, {String? folioFilter}) {
    const esc = HtmlEscape();
    final lines = r.folioLines
        .where((l) => folioFilter == null || l.folioCode == folioFilter)
        .toList();
    final totalChg = r.totalChargesFor(folioFilter);
    final totalCred = r.totalCreditsFor(folioFilter);
    final bal = r.balanceDueFor(folioFilter);
    final trs = lines
        .map((l) => '<tr>'
            '<td>${esc.convert(l.date)}</td>'
            '<td style="text-align:center;"><b>Folio ${esc.convert(l.folioCode)}</b></td>'
            '<td>${esc.convert(l.label)}${l.detail.isNotEmpty ? '<div style="font-size:10px;color:#64748b;">${esc.convert(l.detail)}</div>' : ''}</td>'
            '<td style="text-align:right;">${l.isCredit ? '—' : '${l.amountMru.toStringAsFixed(0)} MRU'}</td>'
            '<td style="text-align:right;color:#059669;">${l.isCredit ? '${l.amountMru.toStringAsFixed(0)} MRU' : '—'}</td>'
            '</tr>')
        .join('');
    final folioTitle = folioFilter == null
        ? 'FACTURE SÉJOUR HÔTEL (COMPLET)'
        : 'FACTURE HÔTEL — FOLIO $folioFilter';
    return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:12px;">
  <div style="display:flex;justify-content:space-between;border-bottom:2px solid #0f172a;padding-bottom:8px;margin-bottom:12px;">
    <div>
      <h2 style="margin:0;color:#0f172a;">$folioTitle</h2>
      <div style="font-size:12px;color:#475569;">${esc.convert(widget.store.tenantName)} · Pièce ${esc.convert(r.code)}</div>
    </div>
    <div style="text-align:right;font-size:12px;">
      <b>Chambre ${_hotel.roomNumberFor(r.roomId)}</b> · Plan ${esc.convert(r.ratePlanCode)}<br/>
      Séjour : ${r.checkInDate} → ${r.checkOutDate}
    </div>
  </div>
  <div style="margin-bottom:10px;font-size:12px;">
    <b>Client :</b> ${esc.convert(r.guestName)} ${r.companyName.isNotEmpty ? '(${esc.convert(r.companyName)})' : ''}<br/>
    ${r.guestPhone.isNotEmpty ? '<b>Tél :</b> ${esc.convert(r.guestPhone)} · ' : ''}${r.idNumber.isNotEmpty ? '<b>Pièce ID :</b> ${esc.convert(r.idNumber)}' : ''}
  </div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead style="background:#e2e8f0;font-weight:800;">
      <tr><th>Date</th><th>Folio</th><th>Désignation / Prestation</th><th style="text-align:right;">Débit (Facturé)</th><th style="text-align:right;">Crédit (Réglé)</th></tr>
    </thead>
    <tbody>${trs.isEmpty ? '<tr><td colspan="5" style="text-align:center;">Aucune écriture</td></tr>' : trs}</tbody>
    <tfoot style="background:#f1f5f9;font-weight:900;">
      <tr>
        <td colspan="3">TOTAUX</td>
        <td style="text-align:right;">${totalChg.toStringAsFixed(0)} MRU</td>
        <td style="text-align:right;color:#059669;">${totalCred.toStringAsFixed(0)} MRU</td>
      </tr>
      <tr>
        <td colspan="3">SOLDE RESTANT À PAYER</td>
        <td colspan="2" style="text-align:right;font-size:14px;color:${bal > 0.01 ? '#dc2626' : '#059669'};">${bal.toStringAsFixed(0)} MRU</td>
      </tr>
    </tfoot>
  </table>
</div>''';
  }

  // ==================== BUILD MAIN SHELL ====================

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final inHouse = _hotel.inHouseReservations;
    final totalGuestLedger =
        inHouse.fold<double>(0, (s, r) => s + (r.balanceDueMru > 0 ? r.balanceDueMru : 0));

    return Scaffold(
      backgroundColor: p.bg,
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top bar: Navigation + KPIs + Quick Actions
            if (!widget.hideTopNav) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in [
                        (0, '📅 Rack / Planning'),
                        (1, '🛎️ Front-Desk (${inHouse.length})'),
                        (2, '🧾 Folio & Check-Out'),
                        (3, '🧹 Gouvernance'),
                        (4, '🌙 Night Audit & KPIs'),
                      ])
                        ChoiceChip(
                          key: Key('hotel_subtab_${t.$1}'),
                          selected: _tab == t.$1,
                          label: Text(t.$2,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 12)),
                          onSelected: (_) => setState(() => _tab = t.$1),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _kpiBadge('Date Hôtel', _hotel.businessDate, p.textPrimary, p),
                      _kpiBadge(
                        'Occupation',
                        '${_hotel.currentOccupancyPct.toStringAsFixed(0)} % (${inHouse.length}/${_hotel.availableRoomsCount})',
                        const Color(0xFF0D9488),
                        p,
                      ),
                      _kpiBadge(
                        'Guest Ledger (4111)',
                        '${totalGuestLedger.toStringAsFixed(0)} MRU',
                        Colors.indigo,
                        p,
                      ),
                      OutlinedButton.icon(
                        onPressed: _openRoomsSettingsDialog,
                        icon: const Icon(Icons.meeting_room_outlined, size: 16),
                        label: const Text('Chambres & Tarifs'),
                      ),
                      FilledButton.icon(
                        key: const Key('hotel_new_res_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0D9488),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _openNewReservationDialog(),
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text('Nouvelle Réservation'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ] else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: _openRoomsSettingsDialog,
                    icon: const Icon(Icons.meeting_room_outlined, size: 16),
                    label: const Text('Chambres & Tarifs'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('hotel_new_res_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9488),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _openNewReservationDialog(),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('Nouvelle Réservation'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.025),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey('hotel_tab_body_$_tab'),
                  child: switch (_tab) {
                    0 => _buildRackTab(p),
                    1 => _buildFrontDeskTab(p),
                    2 => _buildFolioTab(p),
                    3 => _buildHousekeepingTab(p),
                    _ => _buildNightAuditTab(p),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kpiBadge(String lbl, String val, Color c, PosPalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$lbl : ', style: TextStyle(fontSize: 11, color: p.textMuted)),
          Text(val,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w900, color: c)),
        ],
      ),
    );
  }

  // ==================== RACK PRO DIALOGS : QUICK ACTIONS, UPGRADE, NO-SHOW, GROUPES ====================

  Future<void> _openRackQuickActions(HotelReservation res) async {
    final rm = _hotel.roomById(res.roomId);
    final rt = rm != null ? _hotel.roomTypeById(rm.roomTypeId) : null;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _statusColor(res.status, FullTekThemes.paletteOf(context)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Ch. ${_hotel.roomNumberFor(res.roomId)}',
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(res.guestName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w900)),
                  Text(
                    '${res.code} · ${rt?.name ?? ''} · ${res.isDayUse ? "Day-Use (${res.dayUseSlot})" : "${res.checkInDate} → ${res.checkOutDate} (${res.nightsCount}n)"}',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 470,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Chip(
                    avatar: const Icon(Icons.payments_rounded, size: 15),
                    label: Text(
                        'Tarif: ${res.nightlyRateMru.toStringAsFixed(0)} MRU${res.isDayUse ? " (Jour)" : "/nuit"}',
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                  Chip(
                    avatar: const Icon(Icons.account_balance_wallet_rounded, size: 15),
                    label: Text(
                        'Solde dû: ${res.balanceDueMru.toStringAsFixed(0)} MRU',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ),
                  if (res.isDayUse)
                    const Chip(
                      backgroundColor: Color(0xFFEDE9FE),
                      label: Text('☀️ DAY-USE',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF6D28D9))),
                    ),
                  if (res.isGroupBooking)
                    Chip(
                      backgroundColor: const Color(0xFFE0E7FF),
                      label: Text(
                          '👥 ${res.groupName}${res.isGroupMaster ? " (MASTER)" : ""}',
                          style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF3730A3))),
                    ),
                  if (res.isUpgraded)
                    Chip(
                      backgroundColor: const Color(0xFFFEF3C7),
                      label: Text(
                          res.upgradeComplimentary
                              ? '⬆️ UPGRADE VIP OFFERT'
                              : '⬆️ UPGRADE +${res.upgradeSupplementMru.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF92400E))),
                    ),
                ],
              ),
              const Divider(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.receipt_long_rounded, size: 16),
                    label: const Text('Ouvrir Folio & Facture'),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      setState(() {
                        _selectedFolioResId = res.id;
                        _tab = 2;
                      });
                    },
                  ),
                  if (res.status == 'CONFIRMED' || res.status == 'OPTION')
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.login_rounded, size: 16),
                      label: const Text('Check-In Express'),
                      onPressed: () {
                        _hotel.checkIn(res.id);
                        Navigator.of(ctx).pop();
                        _toast('✅ Check-In effectué — Ch. ${_hotel.roomNumberFor(res.roomId)}');
                      },
                    ),
                  if (res.status == 'IN_HOUSE')
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: const Text('Check-Out'),
                      onPressed: () {
                        _hotel.checkOut(res.id);
                        Navigator.of(ctx).pop();
                        _toast('✅ Check-Out terminé — Ch. ${_hotel.roomNumberFor(res.roomId)} passée SALE.');
                      },
                    ),
                  if (!res.isDayUse && res.isActiveOnRack) ...[
                    OutlinedButton.icon(
                      icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                      label: const Text('+1 nuit'),
                      onPressed: () {
                        final err = _hotel.resizeReservationOnRack(res.id, 1);
                        Navigator.of(ctx).pop();
                        _toast(err ?? '✅ Séjour prolongé de +1 nuit.');
                      },
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.remove_circle_outline_rounded, size: 16),
                      label: const Text('-1 nuit'),
                      onPressed: () {
                        final err = _hotel.resizeReservationOnRack(res.id, -1);
                        Navigator.of(ctx).pop();
                        _toast(err ?? '✅ Séjour raccourci de -1 nuit.');
                      },
                    ),
                  ],
                  if (res.isActiveOnRack)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.upgrade_rounded,
                          size: 16, color: Color(0xFFD97706)),
                      label: const Text('Surclasser (Upgrade)'),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _openUpgradeDialog(res);
                      },
                    ),
                  if (res.status == 'CONFIRMED' || res.status == 'OPTION')
                    OutlinedButton.icon(
                      icon: const Icon(Icons.person_off_rounded,
                          size: 16, color: Colors.redAccent),
                      label: const Text('Marquer No-Show'),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _openNoShowDialog(res);
                      },
                    ),
                  if (res.isActiveOnRack)
                    TextButton.icon(
                      icon: const Icon(Icons.cancel_outlined,
                          size: 16, color: Colors.red),
                      label: const Text('Annuler Résa',
                          style: TextStyle(color: Colors.red)),
                      onPressed: () {
                        _hotel.cancelReservation(res.id,
                            reason: 'Annulation réception');
                        Navigator.of(ctx).pop();
                        _toast('Réservation ${res.code} annulée.');
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                '💡 Astuce : vous pouvez aussi glisser-déposer (Drag & Drop) cette barre directement sur une autre chambre ou date du Rack.',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer')),
        ],
      ),
    );
  }

  Future<void> _openUpgradeDialog(
    HotelReservation res, {
    String? preselectedRoomId,
  }) async {
    final curRm = _hotel.roomById(res.roomId);
    final curRt = curRm != null ? _hotel.roomTypeById(curRm.roomTypeId) : null;
    final candidates = _hotel.rooms.where((rm) {
      if (rm.id == res.roomId || rm.isOutOfOrder) return false;
      return _hotel.isRoomAvailable(
        rm.id,
        res.checkInDate,
        res.checkOutDate,
        ignoreReservationId: res.id,
        isDayUse: res.isDayUse,
      );
    }).toList();

    if (candidates.isEmpty) {
      _toast('Aucune autre chambre disponible aux dates de ce séjour.');
      return;
    }

    String targetRoomId = (preselectedRoomId != null &&
            candidates.any((c) => c.id == preselectedRoomId))
        ? preselectedRoomId
        : candidates.first.id;
    bool complimentary = false;
    double suggestedDiff(String rmId) {
      final tRm = _hotel.roomById(rmId);
      final tRt = tRm != null ? _hotel.roomTypeById(tRm.roomTypeId) : null;
      final diff = (tRt?.baseRateMru ?? 0) - (curRt?.baseRateMru ?? 0);
      return diff > 0 ? diff : 0;
    }

    final supCtrl =
        TextEditingController(text: suggestedDiff(targetRoomId).toStringAsFixed(0));
    final noteCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.upgrade_rounded, color: Color(0xFFD97706)),
              SizedBox(width: 8),
              Text('Surclassement (Upgrade Chambre)',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
            ],
          ),
          content: SizedBox(
            width: 450,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Client : ${res.guestName} · Actuelle : Ch. ${curRm?.number ?? ''} (${curRt?.name ?? ''})',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: targetRoomId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Nouvelle chambre cible',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: candidates.map((rm) {
                    final rt = _hotel.roomTypeById(rm.roomTypeId);
                    return DropdownMenuItem(
                      value: rm.id,
                      child: Text(
                          'Ch. ${rm.number} · ${rt?.name ?? ''} (${rt?.baseRateMru.toStringAsFixed(0) ?? '0'} MRU/nuit)'),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setD(() {
                      targetRoomId = v;
                      supCtrl.text = suggestedDiff(v).toStringAsFixed(0);
                    });
                  },
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: complimentary,
                  activeColor: const Color(0xFFD97706),
                  title: const Text('Surclassement Offert (Geste VIP — 0 MRU)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                  subtitle: const Text(
                      'Déplace le client sans supplément tout en gardant la trace sur la fiche.',
                      style: TextStyle(fontSize: 11)),
                  onChanged: (v) => setD(() => complimentary = v),
                ),
                if (!complimentary) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: supCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Supplément Upgrade / Nuit (MRU)',
                      helperText:
                          'Total ajouté au Folio A : ${((double.tryParse(supCtrl.text) ?? 0) * res.nightsCount).toStringAsFixed(0)} MRU (${res.nightsCount} nuit(s))',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setD(() {}),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Motif / Note (ex: Client fidèle, Anniversaire, Demande client)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler')),
            FilledButton.icon(
              icon: const Icon(Icons.upgrade_rounded, size: 17),
              label: const Text('Valider Surclassement'),
              onPressed: () {
                final err = _hotel.upgradeReservation(
                  res.id,
                  newRoomId: targetRoomId,
                  complimentary: complimentary,
                  supplementPerNightMru: double.tryParse(supCtrl.text.trim()) ?? 0,
                  note: noteCtrl.text.trim(),
                );
                Navigator.of(ctx).pop();
                _toast(err ??
                    '⬆️ Surclassement validé → Ch. ${_hotel.roomNumberFor(targetRoomId)}');
              },
            ),
          ],
        ),
      ),
    );
    supCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _openNoShowDialog(HotelReservation res) async {
    final penaltyCtrl =
        TextEditingController(text: res.nightlyRateMru.toStringAsFixed(0));
    final reasonCtrl =
        TextEditingController(text: 'Client non présenté à la date prévue');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.person_off_rounded, color: Colors.redAccent),
              SizedBox(width: 8),
              Text('Déclarer No-Show & Pénalité',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900)),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${res.code} · ${res.guestName} · Ch. ${_hotel.roomNumberFor(res.roomId)}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
                const SizedBox(height: 4),
                Text(
                  'Acompte déjà versé : ${res.depositMru.toStringAsFixed(0)} MRU · Tarif nuitée : ${res.nightlyRateMru.toStringAsFixed(0)} MRU',
                  style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: const Text('Sans frais (0 MRU)'),
                      onPressed: () => setD(() => penaltyCtrl.text = '0'),
                    ),
                    ActionChip(
                      label: Text(
                          '1 Nuitée (${res.nightlyRateMru.toStringAsFixed(0)} MRU)'),
                      onPressed: () => setD(
                          () => penaltyCtrl.text = res.nightlyRateMru.toStringAsFixed(0)),
                    ),
                    if (res.depositMru > 0)
                      ActionChip(
                        label: Text(
                            'Conserver Acompte (${res.depositMru.toStringAsFixed(0)} MRU)'),
                        onPressed: () => setD(
                            () => penaltyCtrl.text = res.depositMru.toStringAsFixed(0)),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: penaltyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Pénalité No-Show à facturer sur Folio A (MRU)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Motif / Observation',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler')),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              icon: const Icon(Icons.person_off_rounded, size: 17),
              label: const Text('Confirmer No-Show'),
              onPressed: () {
                final pen = double.tryParse(penaltyCtrl.text.trim()) ?? 0;
                _hotel.cancelReservation(
                  res.id,
                  noShow: true,
                  penaltyMru: pen,
                  reason: reasonCtrl.text.trim(),
                );
                Navigator.of(ctx).pop();
                _toast(
                    '⚠️ ${res.code} marqué NO-SHOW${pen > 0 ? " (pénalité ${pen.toStringAsFixed(0)} MRU postée)" : ""}.');
              },
            ),
          ],
        ),
      ),
    );
    penaltyCtrl.dispose();
    reasonCtrl.dispose();
  }

  Future<void> _openGroupBlockDialog() async {
    final nameCtrl = TextEditingController();
    final compCtrl = TextEditingController();
    final contactCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final roomingCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    final startDt = DateTime.tryParse(_hotel.businessDate) ?? DateTime.now();
    String checkIn = _hotel.fmtYmd(startDt);
    String checkOut = _hotel.fmtYmd(startDt.add(const Duration(days: 2)));
    String cutoff = _hotel.fmtYmd(startDt.add(const Duration(days: 1)));
    String ratePlan = _hotel.ratePlans.isNotEmpty ? _hotel.ratePlans.first.code : 'BB';
    String status = 'CONFIRMED';
    bool masterRouting = true;
    final selectedRooms = <String>{};
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final availRooms = _hotel.rooms
              .where((rm) =>
                  !rm.isOutOfOrder &&
                  _hotel.isRoomAvailable(rm.id, checkIn, checkOut))
              .toList();
          selectedRooms.removeWhere((id) => !availRooms.any((r) => r.id == id));

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.groups_rounded, color: Color(0xFF4F46E5)),
                SizedBox(width: 8),
                Text('Nouveau Bloc Groupe / Délégation',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              ],
            ),
            content: SizedBox(
              width: 600,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (err != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(err!,
                            style: const TextStyle(
                                color: Colors.red, fontWeight: FontWeight.w700)),
                      ),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Nom du Groupe / Événement *',
                              hintText: 'ex: Délégation SNIM / Sommet UEMOA',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: compCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Société / ONG / Ministère',
                              isDense: true,
                              border: OutlineInputBorder(),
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
                            controller: contactCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Responsable / Chef de Groupe',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Téléphone / WhatsApp',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate:
                                    DateTime.tryParse(checkIn) ?? DateTime.now(),
                                firstDate: DateTime(2024),
                                lastDate: DateTime(2032),
                              );
                              if (d != null) {
                                setD(() {
                                  checkIn = _hotel.fmtYmd(d);
                                  if (checkOut.compareTo(checkIn) <= 0) {
                                    checkOut = _hotel
                                        .fmtYmd(d.add(const Duration(days: 1)));
                                  }
                                });
                              }
                            },
                            icon: const Icon(Icons.login_rounded, size: 15),
                            label: Text('Arrivée: $checkIn',
                                style: const TextStyle(fontSize: 11.5)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final inDt =
                                  DateTime.tryParse(checkIn) ?? DateTime.now();
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate: DateTime.tryParse(checkOut) ??
                                    inDt.add(const Duration(days: 1)),
                                firstDate: inDt.add(const Duration(days: 1)),
                                lastDate: DateTime(2032),
                              );
                              if (d != null) {
                                setD(() => checkOut = _hotel.fmtYmd(d));
                              }
                            },
                            icon: const Icon(Icons.logout_rounded, size: 15),
                            label: Text('Départ: $checkOut',
                                style: const TextStyle(fontSize: 11.5)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate:
                                    DateTime.tryParse(cutoff) ?? DateTime.now(),
                                firstDate: DateTime(2024),
                                lastDate: DateTime(2032),
                              );
                              if (d != null) {
                                setD(() => cutoff = _hotel.fmtYmd(d));
                              }
                            },
                            icon: const Icon(Icons.timer_outlined, size: 15),
                            label: Text('Cutoff: $cutoff',
                                style: const TextStyle(fontSize: 11.5)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: ratePlan,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Plan Tarifaire',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: _hotel.ratePlans
                                .map((rp) => DropdownMenuItem(
                                    value: rp.code, child: Text(rp.name)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => ratePlan = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: status,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Statut initial du bloc',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(
                                  value: 'CONFIRMED', child: Text('Confirmé')),
                              DropdownMenuItem(
                                  value: 'OPTION',
                                  child: Text('Option (avec Cutoff Date)')),
                            ],
                            onChanged: (v) {
                              if (v != null) setD(() => status = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Sélectionnez les chambres du bloc (${selectedRooms.length} sélectionnée(s) / ${availRooms.length} disponibles) :',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: availRooms.map((rm) {
                        final rt = _hotel.roomTypeById(rm.roomTypeId);
                        final picked = selectedRooms.contains(rm.id);
                        return FilterChip(
                          selected: picked,
                          selectedColor:
                              const Color(0xFF4F46E5).withValues(alpha: 0.22),
                          label: Text(
                            'Ch. ${rm.number} (${rt?.name.split(' ').last ?? ''})',
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                          onSelected: (v) => setD(() {
                            if (v) {
                              selectedRooms.add(rm.id);
                            } else {
                              selectedRooms.remove(rm.id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: roomingCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Rooming List (1 nom par ligne, optionnel)',
                        hintText: 'M. Sidi Ould Ahmed\nMme Fatou Diop\nM. Jean-Luc Moreau',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: masterRouting,
                      title: const Text(
                        'Routage Master Folio : Hébergement sur Folio A Groupe · Extras sur Folio B Client',
                        style: TextStyle(fontSize: 12),
                      ),
                      onChanged: (v) => setD(() => masterRouting = v ?? true),
                    ),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Notes Groupe / Conditions contractuelles',
                        border: OutlineInputBorder(),
                        isDense: true,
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
              FilledButton.icon(
                icon: const Icon(Icons.groups_rounded, size: 17),
                label: Text('Créer Bloc (${selectedRooms.length} ch.)'),
                onPressed: () {
                  if (nameCtrl.text.trim().isEmpty) {
                    setD(() => err = 'Saisissez le nom du groupe.');
                    return;
                  }
                  if (selectedRooms.isEmpty) {
                    setD(() => err = 'Sélectionnez au moins 1 chambre disponible.');
                    return;
                  }
                  final names = roomingCtrl.text
                      .split('\n')
                      .map((e) => e.trim())
                      .where((e) => e.isNotEmpty)
                      .toList();
                  final grp = _hotel.createGroupBlock(
                    name: nameCtrl.text.trim(),
                    companyName: compCtrl.text.trim(),
                    contactName: contactCtrl.text.trim(),
                    contactPhone: phoneCtrl.text.trim(),
                    checkInDate: checkIn,
                    checkOutDate: checkOut,
                    cutoffDate: cutoff,
                    ratePlanCode: ratePlan,
                    roomIds: selectedRooms.toList(),
                    roomingGuestNames: names,
                    masterFolioRouting: masterRouting,
                    status: status,
                    notes: notesCtrl.text.trim(),
                  );
                  Navigator.of(ctx).pop();
                  _toast(
                      '👥 Bloc ${grp.code} (${selectedRooms.length} chambres) créé sur le Rack !');
                },
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
    compCtrl.dispose();
    contactCtrl.dispose();
    phoneCtrl.dispose();
    roomingCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _openGroupsManagerDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.groups_rounded, color: Color(0xFF4F46E5)),
              const SizedBox(width: 8),
              Text('Gestion des Groupes & Blocs (${_hotel.groupBlocks.length})',
                  style: const TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.w900)),
              const Spacer(),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Nouveau Bloc'),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _openGroupBlockDialog();
                },
              ),
            ],
          ),
          content: SizedBox(
            width: 680,
            height: 440,
            child: _hotel.groupBlocks.isEmpty
                ? const Center(
                    child: Text(
                      'Aucun bloc groupe pour le moment.\nCréez un bloc pour gérer délégations, ONG, mariages et Master Folio.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.separated(
                    itemCount: _hotel.groupBlocks.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final g = _hotel.groupBlocks[idx];
                      final members = _hotel.groupReservations(g.id);
                      final master = members
                          .where((r) => r.isGroupMaster)
                          .firstOrNull ??
                          members.firstOrNull;
                      final totalCharges = members.fold<double>(
                          0, (s, r) => s + r.totalChargesMru);
                      final totalDue = members.fold<double>(
                          0, (s, r) => s + r.balanceDueMru);
                      final hasOptions =
                          members.any((r) => r.status == 'OPTION');
                      return Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF4F46E5)
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(g.code,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 11.5,
                                            color: Color(0xFF4F46E5))),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${g.name}${g.companyName.isNotEmpty ? " · ${g.companyName}" : ""}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13.5),
                                    ),
                                  ),
                                  Text(
                                    '${members.length} ch. · ${g.checkInDate} → ${g.checkOutDate}',
                                    style: const TextStyle(
                                        fontSize: 11.5, color: Colors.grey),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: members
                                    .map((m) => Chip(
                                          visualDensity: VisualDensity.compact,
                                          label: Text(
                                            'Ch.${_hotel.roomNumberFor(m.roomId)} · ${m.guestName} (${_statusLabel(m.status)})',
                                            style: const TextStyle(fontSize: 10.5),
                                          ),
                                        ))
                                    .toList(),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Text(
                                    'Cutoff: ${g.cutoffDate.isEmpty ? "—" : g.cutoffDate} · Facturé: ${totalCharges.toStringAsFixed(0)} MRU · Solde: ${totalDue.toStringAsFixed(0)} MRU',
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700),
                                  ),
                                  const Spacer(),
                                  Wrap(
                                    spacing: 6,
                                    children: [
                                      if (members.any((m) =>
                                          m.status == 'CONFIRMED' ||
                                          m.status == 'OPTION'))
                                        FilledButton.tonalIcon(
                                          icon: const Icon(Icons.login_rounded,
                                              size: 14),
                                          label: const Text('Check-In Groupe',
                                              style: TextStyle(fontSize: 11)),
                                          onPressed: () {
                                            final n = _hotel.checkInGroup(g.id);
                                            setD(() {});
                                            _toast(
                                                '✅ $n chambre(s) du groupe ${g.code} passées en séjour !');
                                          },
                                        ),
                                      OutlinedButton.icon(
                                        icon: const Icon(
                                            Icons.merge_type_rounded,
                                            size: 14),
                                        label: const Text('Consolider Master Folio',
                                            style: TextStyle(fontSize: 11)),
                                        onPressed: () {
                                          final n = _hotel
                                              .consolidateGroupToMasterFolio(g.id);
                                          setD(() {});
                                          _toast(n > 0
                                              ? '✅ $n ligne(s) consolidées sur le Master Folio !'
                                              : 'Toutes les lignes Folio A sont déjà consolidées.');
                                        },
                                      ),
                                      if (hasOptions)
                                        TextButton(
                                          onPressed: () {
                                            final n =
                                                _hotel.releaseGroupOptions(g.id);
                                            setD(() {});
                                            _toast(
                                                '🔓 $n option(s) relâchée(s) sur le Rack.');
                                          },
                                          child: const Text('Relâcher Options',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.redAccent)),
                                        ),
                                      if (master != null)
                                        FilledButton(
                                          onPressed: () {
                                            Navigator.of(ctx).pop();
                                            setState(() {
                                              _selectedFolioResId = master.id;
                                              _tab = 2;
                                            });
                                          },
                                          child: const Text('Master Folio',
                                              style: TextStyle(fontSize: 11)),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer')),
          ],
        ),
      ),
    );
  }

  // ==================== TAB 0 : RACK / TAPE CHART INTERACTIF (DRAG & DROP) ====================

  Widget _buildRackTab(PosPalette p) {
    final days = List.generate(
      _rackDays,
      (i) => _rackStart.add(Duration(days: i)),
    );
    const double roomColW = 170;
    const double dayColW = 84;

    final floors = <String>{'ALL', ..._hotel.rooms.map((r) => r.floor)}.toList();
    final q = _rackSearch.trim().toLowerCase();

    final filteredRooms = _hotel.rooms.where((rm) {
      if (_rackFloorFilter != 'ALL' && rm.floor != _rackFloorFilter) return false;
      if (_rackTypeFilter != 'ALL' && rm.roomTypeId != _rackTypeFilter) {
        return false;
      }
      if (_rackHkFilter != 'ALL' && rm.housekeepingStatus != _rackHkFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final matchRoom = rm.number.toLowerCase().contains(q) ||
            (_hotel.roomTypeById(rm.roomTypeId)?.name.toLowerCase().contains(q) ??
                false);
        final matchGuest = _hotel.reservations.any((r) =>
            r.isActiveOnRack &&
            r.roomId == rm.id &&
            (r.guestName.toLowerCase().contains(q) ||
                r.code.toLowerCase().contains(q) ||
                r.groupName.toLowerCase().contains(q) ||
                r.guestPhone.toLowerCase().contains(q)));
        if (!matchRoom && !matchGuest) return false;
      }
      return true;
    }).toList();

    HotelReservation? resForCell(String roomId, String ymd) {
      for (final r in _hotel.reservations) {
        if (!r.isActiveOnRack) continue;
        if (r.roomId != roomId) continue;
        if (r.isDayUse) {
          if (ymd == r.checkInDate) return r;
        } else if (ymd.compareTo(r.checkInDate) >= 0 &&
            ymd.compareTo(r.checkOutDate) < 0) {
          return r;
        }
      }
      return null;
    }

    Color barColorFor(HotelReservation res) {
      if (res.isDayUse) return const Color(0xFF7C3AED);
      if (res.isGroupBooking && res.status != 'IN_HOUSE') {
        return const Color(0xFF4F46E5);
      }
      return _statusColor(res.status, p);
    }

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Row 1: Navigation + Period + Pro Actions (Groupes / Day-Use)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Reculer 7 jours',
                    onPressed: () => setState(() => _rackStart =
                        _rackStart.subtract(const Duration(days: 7))),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      final bdt = DateTime.tryParse(_hotel.businessDate) ??
                          DateTime.now();
                      setState(() => _rackStart = DateTime(
                              bdt.year, bdt.month, bdt.day)
                          .subtract(const Duration(days: 1)));
                    },
                    child: const Text('Aujourd\'hui'),
                  ),
                  IconButton(
                    tooltip: 'Avancer 7 jours',
                    onPressed: () => setState(() =>
                        _rackStart = _rackStart.add(const Duration(days: 7))),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                  const SizedBox(width: 6),
                  for (final d in const [7, 14, 30])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ChoiceChip(
                        selected: _rackDays == d,
                        label: Text('${d}j', style: const TextStyle(fontSize: 11.5)),
                        onSelected: (_) => setState(() => _rackDays = d),
                      ),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.groups_rounded, size: 16),
                    label: Text(
                      '+ Groupe / Bloc (${_hotel.groupBlocks.length})',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: _openGroupsManagerDialog,
                  ),
                  const _LegendDot(color: Color(0xFF059669), label: 'En séjour'),
                  const _LegendDot(color: Color(0xFF2563EB), label: 'Confirmée'),
                  const _LegendDot(color: Color(0xFFD97706), label: 'Option'),
                  const _LegendDot(color: Color(0xFF7C3AED), label: 'Day-Use'),
                  const _LegendDot(color: Color(0xFF4F46E5), label: 'Groupe'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Row 2: Search + Floor / Category / Cleanliness Filters + Drag & Drop hint
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 220,
                height: 34,
                child: TextField(
                  onChanged: (v) => setState(() => _rackSearch = v),
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Rechercher client, ch., groupe...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 16),
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
              SizedBox(
                height: 34,
                child: DropdownButtonHideUnderline(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: p.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: DropdownButton<String>(
                      value: floors.contains(_rackFloorFilter)
                          ? _rackFloorFilter
                          : 'ALL',
                      style: TextStyle(fontSize: 11.5, color: p.textPrimary),
                      items: floors
                          .map((f) => DropdownMenuItem(
                                value: f,
                                child: Text(f == 'ALL' ? 'Tous étages' : f),
                              ))
                          .toList(),
                      onChanged: (v) =>
                          setState(() => _rackFloorFilter = v ?? 'ALL'),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 34,
                child: DropdownButtonHideUnderline(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: p.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: DropdownButton<String>(
                      value: _rackTypeFilter,
                      style: TextStyle(fontSize: 11.5, color: p.textPrimary),
                      items: [
                        const DropdownMenuItem(
                            value: 'ALL', child: Text('Toutes catégories')),
                        ..._hotel.roomTypes.map((rt) => DropdownMenuItem(
                              value: rt.id,
                              child: Text(rt.name),
                            )),
                      ],
                      onChanged: (v) =>
                          setState(() => _rackTypeFilter = v ?? 'ALL'),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 34,
                child: DropdownButtonHideUnderline(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: p.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: DropdownButton<String>(
                      value: _rackHkFilter,
                      style: TextStyle(fontSize: 11.5, color: p.textPrimary),
                      items: const [
                        DropdownMenuItem(value: 'ALL', child: Text('Tout état')),
                        DropdownMenuItem(value: 'PROPRE', child: Text('🟢 Propres')),
                        DropdownMenuItem(value: 'SALE', child: Text('🔴 Sales')),
                        DropdownMenuItem(value: 'OOO', child: Text('⚫ Hors-Service')),
                      ],
                      onChanged: (v) =>
                          setState(() => _rackHkFilter = v ?? 'ALL'),
                    ),
                  ),
                ),
              ),
              Text(
                '🖱️ Glissez-déposez une barre pour déplacer chambre/dates · Cliquez pour actions rapides',
                style: TextStyle(fontSize: 11, color: p.textMuted),
              ),
            ],
          ),
          const Divider(height: 14),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: roomColW + dayColW * days.length,
                child: Column(
                  children: [
                    // Header dates + Live Free Rooms & % Occupancy row
                    Row(
                      children: [
                        Container(
                          width: roomColW,
                          height: 52,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: p.surfaceAlt,
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Chambres (${filteredRooms.length})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w900, fontSize: 11.5),
                              ),
                              Text(
                                'Dispo / % Occ.',
                                style:
                                    TextStyle(fontSize: 10, color: p.textMuted),
                              ),
                            ],
                          ),
                        ),
                        ...days.map((d) {
                          final ymd = _hotel.fmtYmd(d);
                          final isToday = ymd == _hotel.businessDate;
                          final free = _hotel.freeRoomsCountForDate(ymd);
                          final occPct = _hotel.occupancyPctForDate(ymd);
                          final occColor = occPct >= 90
                              ? Colors.redAccent
                              : (occPct >= 70
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF059669));
                          const wdNames = [
                            'Lun',
                            'Mar',
                            'Mer',
                            'Jeu',
                            'Ven',
                            'Sam',
                            'Dim'
                          ];
                          final wd = wdNames[(d.weekday - 1).clamp(0, 6)];
                          return Container(
                            width: dayColW,
                            height: 52,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isToday
                                  ? const Color(0xFFD4AF37).withValues(alpha: 0.18)
                                  : p.surfaceAlt,
                              border: Border.all(
                                color: isToday
                                    ? const Color(0xFFD4AF37)
                                    : p.border,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '$wd ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}',
                                  style: TextStyle(
                                    fontWeight: isToday
                                        ? FontWeight.w900
                                        : FontWeight.w700,
                                    fontSize: 11,
                                    color: isToday
                                        ? const Color(0xFFD4AF37)
                                        : p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: occColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '$free lib · ${occPct.toStringAsFixed(0)}%',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: occColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                    // Room rows with DragTarget + Draggable reservation bars
                    Expanded(
                      child: ListView.builder(
                        itemCount: filteredRooms.length,
                        itemBuilder: (_, idx) {
                          final rm = filteredRooms[idx];
                          final rt = _hotel.roomTypeById(rm.roomTypeId);
                          return Row(
                            children: [
                              Container(
                                width: roomColW,
                                height: 50,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                decoration: BoxDecoration(
                                  border: Border.all(color: p.border),
                                  color: rm.isOutOfOrder
                                      ? Colors.grey.withValues(alpha: 0.14)
                                      : p.surface,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 9,
                                      height: 9,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: _hkColor(rm.housekeepingStatus),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text('Ch. ${rm.number}',
                                                  style: const TextStyle(
                                                      fontWeight: FontWeight.w900,
                                                      fontSize: 12)),
                                              const SizedBox(width: 4),
                                              if (rm.isOutOfOrder)
                                                const Text('OOO',
                                                    style: TextStyle(
                                                        fontSize: 9,
                                                        fontWeight: FontWeight.w900,
                                                        color: Colors.redAccent)),
                                            ],
                                          ),
                                          Text(
                                            '${rt?.name ?? ''} · ${rm.floor}',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 9.8,
                                                color: p.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ...days.map((d) {
                                final ymd = _hotel.fmtYmd(d);
                                final res = resForCell(rm.id, ymd);
                                final isStart =
                                    res != null && res.checkInDate == ymd;
                                final isEnd = res != null &&
                                    (res.isDayUse ||
                                        _hotel.fmtYmd(d.add(
                                                const Duration(days: 1))) ==
                                            res.checkOutDate);

                                return DragTarget<HotelReservation>(
                                  onWillAcceptWithDetails: (details) =>
                                      !rm.isOutOfOrder &&
                                      (details.data.roomId != rm.id ||
                                          details.data.checkInDate != ymd),
                                  onAcceptWithDetails: (details) {
                                    final dragged = details.data;
                                    final oldRm = _hotel.roomById(dragged.roomId);
                                    final oldRt = oldRm != null
                                        ? _hotel.roomTypeById(oldRm.roomTypeId)
                                        : null;
                                    final newRt =
                                        _hotel.roomTypeById(rm.roomTypeId);
                                    final isHigherCat = oldRt != null &&
                                        newRt != null &&
                                        newRt.baseRateMru > oldRt.baseRateMru &&
                                        dragged.checkInDate == ymd;
                                    if (isHigherCat) {
                                      _openUpgradeDialog(
                                        dragged,
                                        preselectedRoomId: rm.id,
                                      );
                                      return;
                                    }
                                    final err = _hotel.moveReservationOnRack(
                                      dragged.id,
                                      newRoomId: rm.id,
                                      newCheckInDate: ymd,
                                    );
                                    _toast(err ??
                                        '✅ ${dragged.guestName} déplacé → Ch. ${rm.number} ($ymd)');
                                  },
                                  builder: (ctx, candidateData, rejectedData) {
                                    final isHovering = candidateData.isNotEmpty;
                                    bool canDrop = false;
                                    if (isHovering) {
                                      final dragged = candidateData.first!;
                                      final newOut = dragged.isDayUse
                                          ? ymd
                                          : _hotel.fmtYmd(d.add(Duration(
                                              days: dragged.nightsCount)));
                                      canDrop = _hotel.isRoomAvailable(
                                        rm.id,
                                        ymd,
                                        newOut,
                                        ignoreReservationId: dragged.id,
                                        isDayUse: dragged.isDayUse,
                                      );
                                    }

                                    Widget barWidget() {
                                      final r = res!;
                                      final bg = barColorFor(r);
                                      final prefix = r.isDayUse
                                          ? '☀️ '
                                          : (r.isGroupBooking
                                              ? '👥 '
                                              : (r.isUpgraded ? '⬆️ ' : ''));
                                      final bar = Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 5),
                                        alignment: Alignment.centerLeft,
                                        decoration: BoxDecoration(
                                          color: bg,
                                          borderRadius:
                                              BorderRadius.horizontal(
                                            left: isStart
                                                ? const Radius.circular(6)
                                                : Radius.zero,
                                            right: isEnd
                                                ? const Radius.circular(6)
                                                : Radius.zero,
                                          ),
                                          border: r.isUpgraded
                                              ? Border.all(
                                                  color:
                                                      const Color(0xFFFBBF24),
                                                  width: 1.2)
                                              : null,
                                        ),
                                        child: Text(
                                          isStart
                                              ? '$prefix${r.guestName}'
                                              : '· ${r.code}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      );
                                      return Draggable<HotelReservation>(
                                        data: r,
                                        feedback: Material(
                                          color: Colors.transparent,
                                          child: Container(
                                            width: 170,
                                            height: 36,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10),
                                            alignment: Alignment.centerLeft,
                                            decoration: BoxDecoration(
                                              color: bg.withValues(alpha: 0.94),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              boxShadow: const [
                                                BoxShadow(
                                                    color: Colors.black38,
                                                    blurRadius: 10,
                                                    offset: Offset(0, 4)),
                                              ],
                                            ),
                                            child: Text(
                                              '$prefix${r.guestName} (${r.nightsCount}n)',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                        ),
                                        childWhenDragging: Opacity(
                                          opacity: 0.35,
                                          child: bar,
                                        ),
                                        child: bar,
                                      );
                                    }

                                    return InkWell(
                                      onTap: () {
                                        if (res != null) {
                                          _openRackQuickActions(res);
                                        } else if (!rm.isOutOfOrder) {
                                          _openNewReservationDialog(
                                            prefillRoomId: rm.id,
                                            prefillCheckIn: ymd,
                                          );
                                        }
                                      },
                                      child: Container(
                                        width: dayColW,
                                        height: 50,
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: isHovering
                                                ? (canDrop
                                                    ? const Color(0xFF10B981)
                                                    : Colors.redAccent)
                                                : p.border
                                                    .withValues(alpha: 0.55),
                                            width: isHovering ? 2 : 1,
                                          ),
                                          color: isHovering
                                              ? (canDrop
                                                  ? const Color(0xFF10B981)
                                                      .withValues(alpha: 0.18)
                                                  : Colors.redAccent
                                                      .withValues(alpha: 0.18))
                                              : (rm.isOutOfOrder
                                                  ? Colors.grey
                                                      .withValues(alpha: 0.10)
                                                  : null),
                                        ),
                                        child: res == null
                                            ? const SizedBox.shrink()
                                            : barWidget(),
                                      ),
                                    );
                                  },
                                );
                              }),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==================== PILIER 2 DIALOGS : FICHE POLICE + OCR MRZ + SIGNATURE + CAUTIONS ====================

  Future<void> _openPoliceFicheDialog(HotelReservation initialRes) async {
    HotelReservation current() => _hotel.reservations
        .firstWhere((r) => r.id == initialRes.id, orElse: () => initialRes);
    final r0 = current();

    final mrzCtrl = TextEditingController(text: r0.idMrzRaw);
    final nameCtrl = TextEditingController(text: r0.guestName);
    final phoneCtrl = TextEditingController(text: r0.guestPhone);
    final natCtrl = TextEditingController(text: r0.nationality);
    final idNumCtrl = TextEditingController(text: r0.idNumber);
    final idIssueDateCtrl = TextEditingController(text: r0.idIssueDate);
    final idIssuePlaceCtrl = TextEditingController(text: r0.idIssuePlace);
    final birthDateCtrl = TextEditingController(text: r0.birthDate);
    final birthPlaceCtrl = TextEditingController(text: r0.birthPlace);
    final profCtrl = TextEditingController(text: r0.profession);
    final fromCtrl = TextEditingController(text: r0.comingFrom);
    final toCtrl = TextEditingController(text: r0.goingTo);
    final plateCtrl = TextEditingController(text: r0.vehiclePlate);

    String docType = const [
      'PASSEPORT',
      'CNI',
      'NNI',
      'TITRE_SEJOUR',
      'PERMIS'
    ].contains(r0.idDocType)
        ? r0.idDocType
        : 'PASSEPORT';
    String scanDataUrl = r0.idScanDataUrl;
    String sigDataUrl = r0.signatureDataUrl;
    final sigCtrl = HotelSignaturePadController();
    String? mrzFeedback;

    Future<HotelReservation> saveFiche() async {
      if (!sigCtrl.isEmpty) {
        final exported = await sigCtrl.exportPngDataUrl();
        if (exported != null && exported.isNotEmpty) {
          sigDataUrl = exported;
        }
      }
      _hotel.updatePoliceFiche(
        r0.id,
        guestName: nameCtrl.text.trim(),
        guestPhone: phoneCtrl.text.trim(),
        nationality: natCtrl.text.trim(),
        idDocType: docType,
        idNumber: idNumCtrl.text.trim(),
        idIssueDate: idIssueDateCtrl.text.trim(),
        idIssuePlace: idIssuePlaceCtrl.text.trim(),
        birthDate: birthDateCtrl.text.trim(),
        birthPlace: birthPlaceCtrl.text.trim(),
        profession: profCtrl.text.trim(),
        comingFrom: fromCtrl.text.trim(),
        goingTo: toCtrl.text.trim(),
        vehiclePlate: plateCtrl.text.trim(),
        idScanDataUrl: scanDataUrl,
        idMrzRaw: mrzCtrl.text.trim(),
        signatureDataUrl: sigDataUrl,
      );
      return current();
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Uint8List? scanBytes;
          if (scanDataUrl.contains('base64,')) {
            try {
              scanBytes = base64Decode(scanDataUrl.split('base64,').last);
            } catch (_) {}
          }
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.badge_rounded, color: Color(0xFFD4AF37)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Fiche de Police & Scan Passeport · Ch. ${_hotel.roomNumberFor(r0.roomId)}',
                        style: const TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        '${r0.code} · Sûreté / Gendarmerie · Signature digitale tablette',
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 680,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Section 1: Scan Photo Passeport / CNI + OCR MRZ Decoder
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: const Color(0xFF0D9488).withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.document_scanner_rounded,
                                  size: 18, color: Color(0xFF0D9488)),
                              const SizedBox(width: 6),
                              const Expanded(
                                child: Text(
                                  'Scan Passeport / CNI & Décodeur OCR MRZ (ICAO 9303)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w900, fontSize: 12.5),
                                ),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.camera_alt_outlined,
                                    size: 15),
                                label: Text(
                                  scanBytes != null
                                      ? 'Changer Photo ID'
                                      : 'Importer Photo Passeport/CNI',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                onPressed: () async {
                                  final picked = await pickLogoImageDataUrl(
                                      maxBytes: 900000);
                                  if (picked != null && picked.isNotEmpty) {
                                    setD(() => scanDataUrl = picked);
                                  }
                                },
                              ),
                            ],
                          ),
                          if (scanBytes != null) ...[
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(
                                scanBytes,
                                height: 110,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          TextField(
                            controller: mrzCtrl,
                            maxLines: 2,
                            style: const TextStyle(
                                fontFamily: 'monospace', fontSize: 11.5),
                            decoration: const InputDecoration(
                              labelText:
                                  'Zones MRZ (2 lignes en bas du passeport) — Collez ou scannez',
                              hintText:
                                  'P<MRTOULD<SALEM<<AHMED<<<<<<<<<<<<<<<<<<<<<<\nA123456789MRT8804123M3005012<<<<<<<<<<<<<<<4',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton.tonalIcon(
                                icon: const Icon(Icons.auto_fix_high_rounded,
                                    size: 15),
                                label: const Text('Décoder OCR MRZ → Remplir Fiche',
                                    style: TextStyle(fontSize: 11.5)),
                                onPressed: () {
                                  final parsed =
                                      HotelPoliceService.parseMrz(mrzCtrl.text);
                                  if (parsed == null) {
                                    setD(() => mrzFeedback =
                                        'Format MRZ non reconnu (2 lignes de 20+ caractères requises).');
                                    return;
                                  }
                                  setD(() {
                                    if (parsed.guestName.isNotEmpty) {
                                      nameCtrl.text = parsed.guestName;
                                    }
                                    if (parsed.idNumber.isNotEmpty) {
                                      idNumCtrl.text = parsed.idNumber;
                                    }
                                    if (parsed.nationality.isNotEmpty) {
                                      natCtrl.text = parsed.nationality;
                                    }
                                    if (parsed.birthDate.isNotEmpty) {
                                      birthDateCtrl.text = parsed.birthDate;
                                    }
                                    docType = parsed.idDocType;
                                    mrzFeedback =
                                        '✅ MRZ décodé : ${parsed.guestName} · ${parsed.idNumber} (${parsed.nationality})';
                                  });
                                },
                              ),
                              TextButton(
                                onPressed: () {
                                  setD(() {
                                    mrzCtrl.text =
                                        'P<MRTOULD<SALEM<<AHMED<<<<<<<<<<<<<<<<<<<<<<\nB458912034MRT8804123M3205012<<<<<<<<<<<<<<<4';
                                  });
                                },
                                child: const Text('Tester exemple MRZ',
                                    style: TextStyle(fontSize: 11)),
                              ),
                              if (mrzFeedback != null)
                                Text(
                                  mrzFeedback!,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: mrzFeedback!.startsWith('✅')
                                        ? const Color(0xFF059669)
                                        : Colors.redAccent,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Section 2: Identity & Legal Police fields
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Nom & Prénom(s) *',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: natCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Nationalité',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: phoneCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Téléphone / WhatsApp',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: docType,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Type Pièce',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                  value: 'PASSEPORT', child: Text('Passeport')),
                              DropdownMenuItem(value: 'CNI', child: Text('CNI')),
                              DropdownMenuItem(value: 'NNI', child: Text('NNI')),
                              DropdownMenuItem(
                                  value: 'TITRE_SEJOUR',
                                  child: Text('Titre Séjour')),
                              DropdownMenuItem(
                                  value: 'PERMIS', child: Text('Permis')),
                            ],
                            onChanged: (v) {
                              if (v != null) setD(() => docType = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: idNumCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Numéro de Pièce (Passeport/CNI/NNI) *',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: idIssueDateCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Délivré le',
                              hintText: 'YYYY-MM-DD',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: idIssuePlaceCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Lieu délivrance',
                              border: OutlineInputBorder(),
                              isDense: true,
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
                            controller: birthDateCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Date de naissance',
                              hintText: 'YYYY-MM-DD',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: birthPlaceCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Lieu de naissance',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: profCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Profession',
                              border: OutlineInputBorder(),
                              isDense: true,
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
                            controller: fromCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Venant de (Provenance)',
                              hintText: 'ex: Dakar / Paris / Nouadhibou',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: toCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Allant à (Destination)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: plateCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Immatriculation Véhicule',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Section 3: Interactive Tablet Signature Pad
                    const Text(
                      'Signature Digitale du Voyageur (Tablette / Tactile / Souris) :',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    HotelSignaturePad(
                      controller: sigCtrl,
                      height: 130,
                      existingDataUrl: sigDataUrl,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Fermer')),
              OutlinedButton.icon(
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                label: const Text('PDF A4'),
                onPressed: () async {
                  final saved = await saveFiche();
                  final html = HotelPoliceService.buildPoliceFicheHtml(
                    hotelName: widget.store.tenantName,
                    hotelAddress: widget.store.storeAddress,
                    hotelPhone: widget.store.storePhone,
                    roomNumber: _hotel.roomNumberFor(saved.roomId),
                    res: saved,
                  );
                  printReportA4Html('Fiche Police ${saved.code}', html);
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.share_rounded, size: 16),
                label: const Text('WhatsApp PDF'),
                onPressed: () async {
                  final saved = await saveFiche();
                  final html = HotelPoliceService.buildPoliceFicheHtml(
                    hotelName: widget.store.tenantName,
                    hotelAddress: widget.store.storeAddress,
                    hotelPhone: widget.store.storePhone,
                    roomNumber: _hotel.roomNumberFor(saved.roomId),
                    res: saved,
                  );
                  final msg =
                      'Fiche de Police - ${widget.store.tenantName}\nClient : ${saved.guestName}\nChambre : ${_hotel.roomNumberFor(saved.roomId)}\nPièce : ${saved.idDocType} ${saved.idNumber}\nSéjour : ${saved.checkInDate} -> ${saved.checkOutDate}';
                  final digits = saved.guestPhone.replaceAll(RegExp(r'\D'), '');
                  if (!ctx.mounted) return;
                  await showWhatsAppShareChooser(
                    context: ctx,
                    title: 'Fiche de Police ${saved.code}',
                    messageText: msg,
                    phone: digits,
                    tenantCode: widget.store.tenantCode,
                    buildPdfHtml: () => html,
                    onExportPdf: () =>
                        printReportA4Html('Fiche Police ${saved.code}', html),
                    onOpenWhatsApp: () => openExternalUrl(
                      'https://wa.me/$digits?text=${Uri.encodeComponent(msg)}',
                    ),
                  );
                },
              ),
              FilledButton.icon(
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('Enregistrer Fiche Police'),
                onPressed: () async {
                  await saveFiche();
                  if (!ctx.mounted) return;
                  Navigator.of(ctx).pop();
                  _toast('✅ Fiche de Police enregistrée (Ch. ${_hotel.roomNumberFor(r0.roomId)}).');
                },
              ),
            ],
          );
        },
      ),
    );
    mrzCtrl.dispose();
    nameCtrl.dispose();
    phoneCtrl.dispose();
    natCtrl.dispose();
    idNumCtrl.dispose();
    idIssueDateCtrl.dispose();
    idIssuePlaceCtrl.dispose();
    birthDateCtrl.dispose();
    birthPlaceCtrl.dispose();
    profCtrl.dispose();
    fromCtrl.dispose();
    toCtrl.dispose();
    plateCtrl.dispose();
    sigCtrl.dispose();
  }

  Future<void> _openPoliceRegisterDialog() async {
    final rows = _hotel.policeRegisterEntries;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.local_police_rounded, color: Color(0xFFD4AF37)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Registre Officiel de Police (${rows.length} voyageurs)',
                style:
                    const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 720,
          height: 380,
          child: rows.isEmpty
              ? const Center(
                  child: Text('Aucun voyageur enregistré sur la journée.',
                      style: TextStyle(color: Colors.grey)))
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, idx) {
                    final r = rows[idx];
                    return ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: r.isPoliceComplete
                            ? const Color(0xFF059669).withValues(alpha: 0.16)
                            : Colors.amber.withValues(alpha: 0.18),
                        child: Text(
                          _hotel.roomNumberFor(r.roomId),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            color: r.isPoliceComplete
                                ? const Color(0xFF059669)
                                : Colors.amber.shade800,
                          ),
                        ),
                      ),
                      title: Text(
                        '${r.guestName} · ${r.nationality}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                      subtitle: Text(
                        '${r.idDocType} ${r.idNumber.isEmpty ? "MANQUANT" : r.idNumber} · Né(e): ${r.birthDate.isEmpty ? "—" : r.birthDate} · ${r.checkInDate} → ${r.checkOutDate}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: TextButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openPoliceFicheDialog(r);
                        },
                        child: Text(r.isPoliceComplete ? 'Modifier' : 'Compléter'),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer')),
          OutlinedButton.icon(
            icon: const Icon(Icons.table_view_rounded, size: 16),
            label: const Text('Export Excel (.csv)'),
            onPressed: () {
              final csv = HotelPoliceService.generatePoliceRegisterCsv(
                rows: rows,
                roomNumberOf: _hotel.roomNumberFor,
              );
              downloadTextFile(
                'Registre_Police_${_hotel.businessDate}.csv',
                csv,
              );
              _toast('📊 Registre de Police Excel téléchargé.');
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.share_rounded, size: 16),
            label: const Text('WhatsApp PDF / Excel'),
            onPressed: () async {
              final html = HotelPoliceService.buildPoliceRegisterHtml(
                hotelName: widget.store.tenantName,
                businessDate: _hotel.businessDate,
                rows: rows,
                roomNumberOf: _hotel.roomNumberFor,
              );
              final csv = HotelPoliceService.generatePoliceRegisterCsv(
                rows: rows,
                roomNumberOf: _hotel.roomNumberFor,
              );
              final msg =
                  'Registre Officiel de Police - ${widget.store.tenantName}\nDate : ${_hotel.businessDate}\nVoyageurs : ${rows.length}';
              await showWhatsAppShareChooser(
                context: ctx,
                title: 'Registre Police ${_hotel.businessDate}',
                messageText: msg,
                tenantCode: widget.store.tenantCode,
                buildPdfHtml: () => html,
                buildCsvData: () => (
                  filename: 'Registre_Police_${_hotel.businessDate}.csv',
                  content: csv,
                ),
                onExportPdf: () => printReportA4Html(
                    'Registre Police ${_hotel.businessDate}', html),
                onExportCsv: () => downloadTextFile(
                    'Registre_Police_${_hotel.businessDate}.csv', csv),
                onOpenWhatsApp: () => openExternalUrl(
                  'https://wa.me/?text=${Uri.encodeComponent(msg)}',
                ),
              );
            },
          ),
          FilledButton.icon(
            icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
            label: const Text('Imprimer Registre PDF A4'),
            onPressed: () {
              final html = HotelPoliceService.buildPoliceRegisterHtml(
                hotelName: widget.store.tenantName,
                businessDate: _hotel.businessDate,
                rows: rows,
                roomNumberOf: _hotel.roomNumberFor,
              );
              printReportA4Html('Registre Police ${_hotel.businessDate}', html);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openSecurityDepositDialog(HotelReservation initialRes) async {
    HotelReservation current() => _hotel.reservations
        .firstWhere((r) => r.id == initialRes.id, orElse: () => initialRes);
    final r0 = current();

    final amountCtrl = TextEditingController(
        text: r0.securityDepositMru > 0
            ? r0.securityDepositMru.toStringAsFixed(0)
            : '10000');
    final retainedCtrl = TextEditingController(text: '0');
    final noteCtrl = TextEditingController(text: r0.securityDepositNote);
    final methods = [
      'Espèces',
      ...widget.store.activeWallets,
      'Pré-autorisation Carte',
    ].toSet().toList();
    String method = methods.contains(r0.securityDepositMethod)
        ? r0.securityDepositMethod
        : methods.first;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final r = current();
          final isHeld = r.hasHeldDeposit;
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.lock_rounded, color: Color(0xFF0D9488)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Caution / Dépôt de Garantie · Ch. ${_hotel.roomNumberFor(r.roomId)}',
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 470,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${r.code} · ${r.guestName} · Séparée du chiffre d\'affaires Folio',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 12),
                  if (!isHeld) ...[
                    if (r.securityDepositStatus != 'NONE')
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF059669).withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Dernière caution (${r.securityDepositMru.toStringAsFixed(0)} MRU · ${r.securityDepositMethod}) : ${r.securityDepositStatus} · Retenu: ${r.securityDepositRetainedMru.toStringAsFixed(0)} MRU · Restitué: ${r.securityDepositRefundedMru.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: amountCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Montant Caution (MRU)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: method,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Mode de garantie',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: methods
                                .map((m) =>
                                    DropdownMenuItem(value: m, child: Text(m)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => method = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Référence / Note (ex: N° pré-autorisation, reçu)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: const Color(0xFF0D9488).withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '🔒 CAUTION BLOQUÉE : ${r.securityDepositMru.toStringAsFixed(0)} MRU',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 14,
                                color: Color(0xFF0D9488)),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Mode : ${r.securityDepositMethod} · Date : ${r.securityDepositDate}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: retainedCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText:
                            'Montant à RETENIR (0 = Restitution 100 % au client)',
                        helperText:
                            'Net restitué au client : ${(r.securityDepositMru - (double.tryParse(retainedCtrl.text) ?? 0).clamp(0, r.securityDepositMru)).toStringAsFixed(0)} MRU',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setD(() {}),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText:
                            'Motif de retenue (ex: Clé perdue, Minibar, Dégât)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Fermer')),
              if (r.securityDepositMru > 0)
                OutlinedButton.icon(
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text('Reçu PDF A4'),
                  onPressed: () {
                    final html = HotelPoliceService.buildCautionReceiptHtml(
                      hotelName: widget.store.tenantName,
                      hotelAddress: widget.store.storeAddress,
                      hotelPhone: widget.store.storePhone,
                      roomNumber: _hotel.roomNumberFor(r.roomId),
                      res: r,
                    );
                    printReportA4Html('Reçu Caution ${r.code}', html);
                  },
                ),
              if (!isHeld)
                FilledButton.icon(
                  icon: const Icon(Icons.lock_rounded, size: 16),
                  label: const Text('Encaisser Caution'),
                  onPressed: () {
                    final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                    if (amt <= 0) return;
                    _hotel.collectSecurityDeposit(
                      r.id,
                      amountMru: amt,
                      method: method,
                      note: noteCtrl.text.trim(),
                    );
                    setD(() {});
                    _toast(
                        '🔒 Caution de ${amt.toStringAsFixed(0)} MRU enregistrée ($method).');
                  },
                )
              else
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF059669)),
                  icon: const Icon(Icons.lock_open_rounded, size: 16),
                  label: Text(
                    (double.tryParse(retainedCtrl.text.trim()) ?? 0) > 0
                        ? 'Retenir & Restituer Solde'
                        : 'Restituer 100 % Caution',
                  ),
                  onPressed: () {
                    final ret = double.tryParse(retainedCtrl.text.trim()) ?? 0;
                    _hotel.settleSecurityDeposit(
                      r.id,
                      retainedMru: ret,
                      note: noteCtrl.text.trim(),
                    );
                    Navigator.of(ctx).pop();
                    _toast(ret > 0
                        ? '✅ Caution réglée : ${ret.toStringAsFixed(0)} MRU retenu(s) sur Folio B.'
                        : '✅ Caution restituée intégralement au client.');
                  },
                ),
            ],
          );
        },
      ),
    );
    amountCtrl.dispose();
    retainedCtrl.dispose();
    noteCtrl.dispose();
  }

  // ==================== TAB 1 : FRONT-DESK (ARRIVÉES / IN-HOUSE / DÉPARTS / POLICE / CAUTIONS) ====================

  Widget _buildFrontDeskTab(PosPalette p) {
    final q = _frontSearch.trim().toLowerCase();
    final list = _hotel.reservations.where((r) {
      if (_frontFilter == 'IN_HOUSE' && r.status != 'IN_HOUSE') return false;
      if (_frontFilter == 'ARRIVALS' &&
          !((r.status == 'CONFIRMED' || r.status == 'OPTION') &&
              r.checkInDate == _hotel.businessDate)) {
        return false;
      }
      if (_frontFilter == 'DEPARTURES' &&
          !(r.status == 'IN_HOUSE' && r.checkOutDate == _hotel.businessDate)) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${r.code} ${r.guestName} ${r.guestPhone} ${r.companyName} ${r.idNumber} ${r.groupName} ${_hotel.roomNumberFor(r.roomId)}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    final policeEntries = _hotel.policeRegisterEntries;
    final policeDone = policeEntries.where((r) => r.isPoliceComplete).length;

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      padding: const EdgeInsets.all(12),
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
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final f in [
                    ('IN_HOUSE', '🟢 Séjournants (${_hotel.inHouseReservations.length})'),
                    ('ARRIVALS', '📥 Arrivées jour (${_hotel.arrivalsToday.length})'),
                    ('DEPARTURES', '📤 Départs jour (${_hotel.departuresToday.length})'),
                    ('ALL', '📋 Toutes (${_hotel.reservations.length})'),
                  ])
                    ChoiceChip(
                      selected: _frontFilter == f.$1,
                      label: Text(f.$2, style: const TextStyle(fontSize: 12)),
                      onSelected: (_) => setState(() => _frontFilter = f.$1),
                    ),
                  SizedBox(
                    width: 210,
                    height: 36,
                    child: TextField(
                      onChanged: (v) => setState(() => _frontSearch = v),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search, size: 17),
                        hintText: 'Client, ch., passeport...',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '🔒 Cautions bloquées : ${_hotel.totalHeldDepositsMru.toStringAsFixed(0)} MRU',
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0D9488)),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.local_police_rounded, size: 16),
                    label: Text(
                      'Registre Police ($policeDone/${policeEntries.length})',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: _openPoliceRegisterDialog,
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD4AF37),
                      foregroundColor: const Color(0xFF0A1426),
                    ),
                    icon: const Icon(Icons.flash_on_rounded, size: 16),
                    label: const Text('Walk-In Express',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w900)),
                    onPressed: () {
                      final nextDay = _hotel.fmtYmd(
                        (DateTime.tryParse(_hotel.businessDate) ??
                                DateTime.now())
                            .add(const Duration(days: 1)),
                      );
                      final cleanFree = _hotel.rooms.where((rm) =>
                          rm.housekeepingStatus == 'PROPRE' &&
                          _hotel.isRoomAvailable(
                              rm.id, _hotel.businessDate, nextDay));
                      final anyFree = _hotel.rooms.where((rm) =>
                          !rm.isOutOfOrder &&
                          _hotel.isRoomAvailable(
                              rm.id, _hotel.businessDate, nextDay));
                      final chosen = cleanFree.isNotEmpty
                          ? cleanFree.first
                          : (anyFree.isNotEmpty ? anyFree.first : null);
                      if (chosen == null) {
                        _toast('Aucune chambre libre aujourd\'hui.');
                        return;
                      }
                      _openNewReservationDialog(
                        prefillRoomId: chosen.id,
                        prefillCheckIn: _hotel.businessDate,
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          const Divider(height: 16),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Text('Aucune réservation dans ce filtre.',
                        style: TextStyle(color: p.textMuted)),
                  )
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final r = list[idx];
                      final rmNum = _hotel.roomNumberFor(r.roomId);
                      final stCol = _statusColor(r.status, p);
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: stCol.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'Ch. $rmNum · ${_statusLabel(r.status)}',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 11.5,
                                            color: stCol),
                                      ),
                                    ),
                                    Text('${r.code} · ${r.guestName}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 14)),
                                    if (r.companyName.isNotEmpty)
                                      Text('(${r.companyName})',
                                          style: TextStyle(
                                              fontSize: 12, color: p.textMuted)),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: (r.isPoliceComplete
                                                ? const Color(0xFF059669)
                                                : const Color(0xFFD97706))
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        r.isPoliceComplete
                                            ? '🛂 Police OK${r.signatureDataUrl.isNotEmpty ? " ✍️" : ""}'
                                            : '⚠️ Police incomplète',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: r.isPoliceComplete
                                              ? const Color(0xFF059669)
                                              : const Color(0xFFD97706),
                                        ),
                                      ),
                                    ),
                                    if (r.hasHeldDeposit)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF0D9488)
                                              .withValues(alpha: 0.15),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                        child: Text(
                                          '🔒 Caution ${r.securityDepositMru.toStringAsFixed(0)} MRU',
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF0D9488),
                                          ),
                                        ),
                                      ),
                                    if (r.isDayUse)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF7C3AED)
                                              .withValues(alpha: 0.15),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                        child: const Text('☀️ DAY-USE',
                                            style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF7C3AED))),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${r.checkInDate} → ${r.checkOutDate} (${r.nightsCount} nuit(s)) · Plan ${r.ratePlanCode} · ${r.nightlyRateMru.toStringAsFixed(0)} MRU/nuit · Solde Folio : ${r.balanceDueMru.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                      fontSize: 12, color: p.textMuted),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (r.status == 'CONFIRMED' ||
                                    r.status == 'OPTION')
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF059669),
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: () {
                                      _hotel.checkIn(r.id);
                                      _toast(
                                          '✅ Check-In effectué pour ${r.guestName} (Ch. $rmNum).');
                                    },
                                    icon: const Icon(Icons.login_rounded,
                                        size: 16),
                                    label: const Text('Check-In'),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: () => _openPoliceFicheDialog(r),
                                  icon: const Icon(Icons.badge_outlined,
                                      size: 16),
                                  label: const Text('Police & Scan'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => _openSecurityDepositDialog(r),
                                  icon: Icon(
                                    r.hasHeldDeposit
                                        ? Icons.lock_rounded
                                        : Icons.lock_open_rounded,
                                    size: 16,
                                  ),
                                  label: Text(r.hasHeldDeposit
                                      ? 'Caution (${r.securityDepositMru.toStringAsFixed(0)})'
                                      : 'Caution'),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: () => setState(() {
                                    _selectedFolioResId = r.id;
                                    _tab = 2;
                                  }),
                                  icon: const Icon(Icons.receipt_long_rounded,
                                      size: 16),
                                  label: const Text('Folio & Check-Out'),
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
      ),
    );
  }

  // ==================== TAB 2 : FOLIO CHAMBRE, SPLIT A/B & CHECK-OUT ====================

  Widget _buildFolioTab(PosPalette p) {
    HotelReservation? res;
    if (_selectedFolioResId != null) {
      for (final r in _hotel.reservations) {
        if (r.id == _selectedFolioResId) {
          res = r;
          break;
        }
      }
    }
    res ??= _hotel.inHouseReservations.isNotEmpty
        ? _hotel.inHouseReservations.first
        : (_hotel.reservations.isNotEmpty ? _hotel.reservations.first : null);

    if (res == null) {
      return Center(
        child: Text('Aucune réservation active. Créez une réservation.',
            style: TextStyle(color: p.textMuted)),
      );
    }

    final currentRes = res;
    final rmNum = _hotel.roomNumberFor(currentRes.roomId);

    Future<void> openAddExtraDialog() async {
      String kind = 'MINIBAR';
      String folio = currentRes.autoRouteExtrasToFolioB ? 'B' : 'A';
      final lblCtrl = TextEditingController(text: 'Consommation Minibar');
      final amtCtrl = TextEditingController(text: '500');
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text('Ajouter Extra · Ch. $rmNum'),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: kind,
                    decoration: const InputDecoration(
                        labelText: 'Type de prestation',
                        isDense: true,
                        border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'MINIBAR', child: Text('Minibar')),
                      DropdownMenuItem(value: 'LAUNDRY', child: Text('Blanchisserie / Pressing')),
                      DropdownMenuItem(value: 'SPA', child: Text('Spa / Piscine / Hammam')),
                      DropdownMenuItem(value: 'POS_RESTO', child: Text('Room Service / Resto')),
                      DropdownMenuItem(value: 'CITY_TAX', child: Text('Taxe de séjour / Divers')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setD(() {
                          kind = v;
                          lblCtrl.text = v == 'MINIBAR'
                              ? 'Consommation Minibar'
                              : (v == 'LAUNDRY'
                                  ? 'Blanchisserie / Pressing'
                                  : (v == 'SPA'
                                      ? 'Spa / Hammam'
                                      : (v == 'POS_RESTO'
                                          ? 'Room Service'
                                          : 'Taxe de séjour')));
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: lblCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Désignation',
                        isDense: true,
                        border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Montant (MRU)',
                        isDense: true,
                        border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        selected: folio == 'A',
                        label: const Text('Folio A (Principal)'),
                        onSelected: (_) => setD(() => folio = 'A'),
                      ),
                      ChoiceChip(
                        selected: folio == 'B',
                        label: const Text('Folio B (Extras)'),
                        onSelected: (_) => setD(() => folio = 'B'),
                      ),
                      ChoiceChip(
                        selected: folio == 'C',
                        label: const Text('Folio C (Tiers/Agence)'),
                        onSelected: (_) => setD(() => folio = 'C'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Annuler')),
              FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Poster sur Folio')),
            ],
          ),
        ),
      );
      if (ok == true) {
        final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
        if (amt > 0) {
          final err = _hotel.postRoomCharge(
            reservationId: currentRes.id,
            kind: kind,
            label: lblCtrl.text.trim(),
            amountMru: amt,
            forceFolioCode: folio,
          );
          if (err != null) {
            _toast('⚠️ $err');
          } else {
            _toast('✅ Prestation ajoutée sur Folio $folio.');
          }
        }
      }
      lblCtrl.dispose();
      amtCtrl.dispose();
    }

    Future<void> openPayFolioDialog(String folioCode) async {
      final due = currentRes.balanceDueFor(folioCode);
      final amtCtrl = TextEditingController(
          text: (due > 0 ? due : 0).toStringAsFixed(0));
      String method = 'Espèces';
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text('Encaisser Folio $folioCode · Ch. $rmNum'),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Montant encaissé (MRU)',
                      suffixText: 'MRU',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      'Espèces',
                      ...widget.store.activeWallets,
                      'Virement Bancaire',
                      'City Ledger (Facture B2B 4112)',
                    ].toSet().map((m) {
                      return ChoiceChip(
                        selected: method == m,
                        label: Text(m, style: const TextStyle(fontSize: 11.5)),
                        onSelected: (_) => setD(() => method = m),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Annuler')),
              FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Encaisser')),
            ],
          ),
        ),
      );
      if (ok == true) {
        final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
        if (amt > 0) {
          _hotel.addFolioPayment(
            reservationId: currentRes.id,
            folioCode: folioCode,
            amountMru: amt,
            payMethod: method,
          );
          if (!method.startsWith('City Ledger')) {
            widget.store.recordDirectServiceSale(
              serviceTag: 'HOTEL',
              ticketId: '${currentRes.code}-F$folioCode',
              itemLabel:
                  'Hôtel Ch. $rmNum Folio $folioCode (${currentRes.guestName})',
              amountMru: amt,
              paymentMethodLabel: method,
            );
          }
          _toast('✅ Règlement ${amt.toStringAsFixed(0)} MRU enregistré ($method).');
        }
      }
      amtCtrl.dispose();
    }

    Future<void> openSplitLineDialog(HotelFolioLine line) async {
      final half = (line.amountMru / 2).round();
      final amtCtrl = TextEditingController(text: '$half');
      String targetFolio = line.folioCode == 'A' ? 'B' : 'A';
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.call_split_rounded, color: Color(0xFF0D9488)),
                SizedBox(width: 8),
                Text('Fractionner Ligne Folio',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
              ],
            ),
            content: SizedBox(
              width: 410,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${line.label} (${line.amountMru.toStringAsFixed(0)} MRU)',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 12.5)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: [
                      ActionChip(
                        label: Text('50 / 50 ($half MRU)'),
                        onPressed: () => setD(() => amtCtrl.text = '$half'),
                      ),
                      ActionChip(
                        label: Text(
                            '25 % (${(line.amountMru * 0.25).round()} MRU)'),
                        onPressed: () => setD(() => amtCtrl.text =
                            '${(line.amountMru * 0.25).round()}'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Montant à transférer (Part 2 en MRU)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in const ['A', 'B', 'C'])
                        ChoiceChip(
                          selected: targetFolio == f,
                          label: Text('Vers Folio $f'),
                          onSelected: (_) => setD(() => targetFolio = f),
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
                  final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                  final err = _hotel.splitFolioLine(
                    currentRes.id,
                    line.id,
                    splitAmountMru: amt,
                    targetFolioCode: targetFolio,
                  );
                  Navigator.of(ctx).pop();
                  _toast(err ??
                      '✅ Ligne fractionnée (${amt.toStringAsFixed(0)} MRU → Folio $targetFolio).');
                },
                child: const Text('Fractionner'),
              ),
            ],
          ),
        ),
      );
      amtCtrl.dispose();
    }

    Future<void> openTransferLineDialog(HotelFolioLine line) async {
      final otherRooms = _hotel.reservations
          .where((r) => r.id != currentRes.id && r.isActiveOnRack)
          .toList();
      if (otherRooms.isEmpty) {
        _toast('Aucune autre chambre active disponible pour transfert.');
        return;
      }
      String targetResId = otherRooms.first.id;
      String targetFolio = 'A';
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.drive_file_move_rounded, color: Color(0xFF4F46E5)),
                SizedBox(width: 8),
                Text('Transférer vers une autre Chambre',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${line.label} · ${line.amountMru.toStringAsFixed(0)} MRU',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 12.5)),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: targetResId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Chambre / Client destinataire',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: otherRooms
                        .map((r) => DropdownMenuItem(
                              value: r.id,
                              child: Text(
                                  'Ch. ${_hotel.roomNumberFor(r.roomId)} · ${r.guestName} (${r.code})'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => targetResId = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in const ['A', 'B', 'C'])
                        ChoiceChip(
                          selected: targetFolio == f,
                          label: Text('Folio $f'),
                          onSelected: (_) => setD(() => targetFolio = f),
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
              FilledButton.icon(
                icon: const Icon(Icons.send_rounded, size: 16),
                label: const Text('Transférer'),
                onPressed: () {
                  final err = _hotel.transferFolioLineToRoom(
                    currentRes.id,
                    line.id,
                    targetResId,
                    targetFolioCode: targetFolio,
                  );
                  Navigator.of(ctx).pop();
                  _toast(err ?? '✅ Ligne transférée vers l\'autre chambre.');
                },
              ),
            ],
          ),
        ),
      );
    }

    Future<void> openCreditNoteDialog({HotelFolioLine? refLine}) async {
      String folio = refLine?.folioCode ?? 'A';
      final amtCtrl = TextEditingController(
          text: refLine != null ? refLine.amountMru.toStringAsFixed(0) : '');
      final reasonCtrl = TextEditingController();
      String? err;
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.assignment_return_rounded, color: Colors.redAccent),
                SizedBox(width: 8),
                Text('Émettre un Avoir / Note de Crédit',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Conformité comptable : les lignes facturées ne sont jamais effacées silencieusement — un Avoir tracé est généré.',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 6),
                    Text(err!,
                        style: const TextStyle(
                            color: Colors.red,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700)),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in const ['A', 'B', 'C'])
                        ChoiceChip(
                          selected: folio == f,
                          label: Text('Folio $f'),
                          onSelected: (_) => setD(() => folio = f),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Montant de l\'Avoir (MRU) *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Motif comptable obligatoire *',
                      hintText: 'ex: Erreur de saisie, Geste commercial Direction',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler')),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('Valider Avoir'),
                onPressed: () {
                  final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                  final resErr = _hotel.postCreditNote(
                    currentRes.id,
                    folioCode: folio,
                    amountMru: amt,
                    reason: reasonCtrl.text.trim(),
                    refLineLabel: refLine?.label ?? '',
                  );
                  if (resErr != null) {
                    setD(() => err = resErr);
                    return;
                  }
                  Navigator.of(ctx).pop();
                  _toast(
                      '🧾 Avoir de ${amt.toStringAsFixed(0)} MRU émis sur Folio $folio.');
                },
              ),
            ],
          ),
        ),
      );
      amtCtrl.dispose();
      reasonCtrl.dispose();
    }

    Future<void> openRoutingRulesDialog() async {
      final rules = Map<String, String>.from(currentRes.routingRules);
      final payerA = TextEditingController(
          text: currentRes.folioPayers['A'] ??
              (currentRes.companyName.isNotEmpty
                  ? currentRes.companyName
                  : 'Principal / Entreprise'));
      final payerB = TextEditingController(
          text: currentRes.folioPayers['B'] ?? 'Client Personnel');
      final payerC = TextEditingController(
          text: currentRes.folioPayers['C'] ?? 'Tiers / Agence / Divers');
      bool noPost = currentRes.noPost;
      final limitCtrl = TextEditingController(
          text: currentRes.creditLimitMru.toStringAsFixed(0));

      const categories = [
        ('NIGHT', 'Hébergement / Nuitées'),
        ('CITY_TAX', 'Taxe de séjour'),
        ('POS_RESTO', 'Restaurant & Room Service POS'),
        ('MINIBAR', 'Minibar'),
        ('LAUNDRY', 'Blanchisserie / Pressing'),
        ('SPA', 'Spa / Piscine / Transferts'),
        ('PARKING', 'Parking & Valet'),
      ];

      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.alt_route_rounded, color: Color(0xFFD4AF37)),
                SizedBox(width: 8),
                Text('Routage Automatique, Payeurs & Sécurité Room Charge',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
              ],
            ),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('1. Payeurs par Folio (affichés sur les factures) :',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 12)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: payerA,
                            decoration: const InputDecoration(
                                labelText: 'Payeur Folio A',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: payerB,
                            decoration: const InputDecoration(
                                labelText: 'Payeur Folio B',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: payerC,
                            decoration: const InputDecoration(
                                labelText: 'Payeur Folio C',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                        '2. Routage Automatique des Prestations (POS / Extras → Folio) :',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 12)),
                    const SizedBox(height: 6),
                    for (final cat in categories)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Expanded(
                                child: Text(cat.$2,
                                    style: const TextStyle(fontSize: 12))),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(value: 'A', label: Text('A')),
                                ButtonSegment(value: 'B', label: Text('B')),
                                ButtonSegment(value: 'C', label: Text('C')),
                              ],
                              selected: {
                                rules[cat.$1] ??
                                    (currentRes.autoRouteExtrasToFolioB &&
                                            cat.$1 != 'NIGHT' &&
                                            cat.$1 != 'CITY_TAX'
                                        ? 'B'
                                        : 'A')
                              },
                              onSelectionChanged: (s) =>
                                  setD(() => rules[cat.$1] = s.first),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 16),
                    const Text('3. Sécurité Anti-Fraude Room Charge POS :',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 12)),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: noPost,
                      title: const Text('Bloquer "No Post" (Interdit report Resto/Parking sur chambre)',
                          style: TextStyle(fontSize: 12)),
                      onChanged: (v) => setD(() => noPost = v),
                    ),
                    TextField(
                      controller: limitCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Plafond Crédit Chambre (MRU · 0 = Illimité)',
                        border: OutlineInputBorder(),
                        isDense: true,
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
              FilledButton.icon(
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('Enregistrer Routage'),
                onPressed: () {
                  _hotel.updateFolioRouting(
                    currentRes.id,
                    routingRules: rules,
                    folioPayers: {
                      'A': payerA.text.trim(),
                      'B': payerB.text.trim(),
                      'C': payerC.text.trim(),
                    },
                  );
                  _hotel.updateFolioControls(
                    currentRes.id,
                    noPost: noPost,
                    creditLimitMru: double.tryParse(limitCtrl.text.trim()) ?? 0,
                  );
                  Navigator.of(ctx).pop();
                  _toast('✅ Règles de routage & sécurité Folio enregistrées.');
                },
              ),
            ],
          ),
        ),
      );
      payerA.dispose();
      payerB.dispose();
      payerC.dispose();
      limitCtrl.dispose();
    }

    Widget buildFolioPane(String code, String title, Color accent) {
      final lines = currentRes.folioLines
          .where((l) => l.folioCode == code)
          .toList();
      final bal = currentRes.balanceDueFor(code);
      return Container(
        decoration: BoxDecoration(
          color: p.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          color: accent)),
                ),
                Text(
                  '${bal.toStringAsFixed(0)} MRU',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: bal > 0.01 ? p.danger : p.success),
                ),
              ],
            ),
            const Divider(height: 12),
            Expanded(
              child: lines.isEmpty
                  ? Center(
                      child: Text('Aucune écriture sur Folio $code',
                          style: TextStyle(fontSize: 12, color: p.textMuted)),
                    )
                  : ListView.separated(
                      itemCount: lines.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final l = lines[i];
                        final isAvoir = l.kind == 'CREDIT_NOTE';
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(l.label,
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11.8,
                                  color: isAvoir ? Colors.redAccent : null)),
                          subtitle: Text(
                            '${l.date}${l.detail.isNotEmpty ? ' · ${l.detail}' : ''}',
                            style: const TextStyle(fontSize: 10),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${l.isCredit ? '-' : '+'}${l.amountMru.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11.5,
                                  color: isAvoir
                                      ? Colors.redAccent
                                      : (l.isCredit
                                          ? p.success
                                          : p.textPrimary),
                                ),
                              ),
                              PopupMenuButton<String>(
                                tooltip: 'Actions ligne Folio',
                                icon: const Icon(Icons.more_vert_rounded,
                                    size: 17),
                                onSelected: (action) {
                                  if (action.startsWith('MOVE_')) {
                                    final dst = action.substring(5);
                                    _hotel.moveFolioLine(
                                        currentRes.id, l.id, dst);
                                    _toast('Ligne déplacée vers Folio $dst.');
                                  } else if (action == 'SPLIT') {
                                    openSplitLineDialog(l);
                                  } else if (action == 'TRANSFER') {
                                    openTransferLineDialog(l);
                                  } else if (action == 'AVOIR') {
                                    openCreditNoteDialog(refLine: l);
                                  }
                                },
                                itemBuilder: (_) => [
                                  for (final dst in const ['A', 'B', 'C'])
                                    if (dst != code)
                                      PopupMenuItem(
                                        value: 'MOVE_$dst',
                                        child: Text('↔️ Déplacer → Folio $dst',
                                            style: const TextStyle(fontSize: 12)),
                                      ),
                                  if (!l.isCredit)
                                    const PopupMenuItem(
                                      value: 'SPLIT',
                                      child: Text('✂️ Fractionner (50/50 / MRU)',
                                          style: TextStyle(fontSize: 12)),
                                    ),
                                  const PopupMenuItem(
                                    value: 'TRANSFER',
                                    child: Text('🏨 Transférer vers autre chambre',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                  if (!l.isCredit)
                                    const PopupMenuItem(
                                      value: 'AVOIR',
                                      child: Text('🧾 Émettre Avoir / Crédit',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.redAccent)),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => openPayFolioDialog(code),
                  icon: const Icon(Icons.payments_rounded, size: 15),
                  label: Text('Encaisser $code'),
                ),
                OutlinedButton.icon(
                  onPressed: () => printReportA4Html(
                    'Facture Hôtel ${currentRes.code} Folio $code',
                    _buildFolioInvoiceHtml(currentRes, folioFilter: code),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                  label: Text('PDF $code'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final digits = currentRes.guestPhone.replaceAll(RegExp(r'[^0-9]'), '');
    final fullPhone = digits.length == 8 ? '222$digits' : digits;
    final waMsg = '''*Facture Séjour Hôtel ${currentRes.code}* — ${widget.store.tenantName}
Client : ${currentRes.guestName} · Chambre $rmNum
Séjour : ${currentRes.checkInDate} -> ${currentRes.checkOutDate}
Total Prestations : *${currentRes.totalChargesMru.toStringAsFixed(0)} MRU*
Total Réglé : ${currentRes.totalCreditsMru.toStringAsFixed(0)} MRU
Solde Restant : *${currentRes.balanceDueMru.toStringAsFixed(0)} MRU*''';

    final payerALbl = currentRes.folioPayers['A']?.trim().isNotEmpty == true
        ? currentRes.folioPayers['A']!
        : (currentRes.companyName.isNotEmpty
            ? currentRes.companyName
            : 'Principal / Entreprise');
    final payerBLbl = currentRes.folioPayers['B']?.trim().isNotEmpty == true
        ? currentRes.folioPayers['B']!
        : 'Extras / Personnel';
    final payerCLbl = currentRes.folioPayers['C']?.trim().isNotEmpty == true
        ? currentRes.folioPayers['C']!
        : 'Tiers / Agence';

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 310,
                child: DropdownButtonFormField<String>(
                  value: currentRes.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Sélectionner Chambre / Réservation',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: _hotel.reservations
                      .map((r) => DropdownMenuItem(
                            value: r.id,
                            child: Text(
                              'Ch. ${_hotel.roomNumberFor(r.roomId)} · ${r.guestName} (${_statusLabel(r.status)})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _selectedFolioResId = v),
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: currentRes.isInHouse ? openAddExtraDialog : null,
                    icon: const Icon(Icons.add_shopping_cart_rounded, size: 15),
                    label: const Text('+ Extra'),
                  ),
                  OutlinedButton.icon(
                    onPressed: openRoutingRulesDialog,
                    icon: const Icon(Icons.alt_route_rounded, size: 15),
                    label: Text(
                      currentRes.noPost
                          ? 'Routage · 🚫 No-Post'
                          : 'Routage & Payeurs',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => openCreditNoteDialog(),
                    icon: const Icon(Icons.assignment_return_rounded,
                        size: 15, color: Colors.redAccent),
                    label: const Text('Avoir'),
                  ),
                  if (currentRes.isGroupBooking)
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.merge_type_rounded, size: 15),
                      label: const Text('Consolider Groupe'),
                      onPressed: () {
                        final n = _hotel
                            .consolidateGroupToMasterFolio(currentRes.groupId);
                        _toast(n > 0
                            ? '✅ $n ligne(s) consolidées sur le Master Folio !'
                            : 'Master Folio déjà à jour.');
                      },
                    ),
                  OutlinedButton.icon(
                    onPressed: () => printReportA4Html(
                      'Facture Complète ${currentRes.code}',
                      _buildFolioInvoiceHtml(currentRes),
                    ),
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                    label: const Text('Facture A4'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => showWhatsAppShareChooser(
                      context: context,
                      title: 'Facture Hôtel ${currentRes.code}',
                      onOpenWhatsApp: () => openExternalUrl(fullPhone.isNotEmpty
                          ? 'https://wa.me/$fullPhone?text=${Uri.encodeComponent(waMsg)}'
                          : 'https://wa.me/?text=${Uri.encodeComponent(waMsg)}'),
                      onExportPdf: () => printReportA4Html(
                        'Facture Complète ${currentRes.code}',
                        _buildFolioInvoiceHtml(currentRes),
                      ),
                      messageText: waMsg,
                      phone: fullPhone,
                      tenantCode: widget.store.tenantCode,
                      buildPdfHtml: () => _buildFolioInvoiceHtml(currentRes),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 15),
                    label: const Text('WhatsApp'),
                  ),
                  if (currentRes.isInHouse)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.indigo,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        _hotel.checkOut(currentRes.id);
                        _toast(
                            '✅ Check-Out validé pour Ch. $rmNum (marquée SALE pour Gouvernance).');
                      },
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: const Text('Check-Out'),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: buildFolioPane(
                    'A',
                    'Folio A · $payerALbl',
                    const Color(0xFF1E3A8A),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: buildFolioPane(
                    'B',
                    'Folio B · $payerBLbl',
                    const Color(0xFF0D9488),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: buildFolioPane(
                    'C',
                    'Folio C · $payerCLbl',
                    const Color(0xFF7C3AED),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== TAB 3 : GOUVERNANCE (HOUSEKEEPING) ====================

  Widget _buildHousekeepingTab(PosPalette p) {
    final floors = _hotel.rooms.map((r) => r.floor).toSet().toList()..sort();
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      padding: const EdgeInsets.all(12),
      child: ListView(
        children: floors.map((fl) {
          final flRooms = _hotel.rooms.where((r) => r.floor == fl).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('🏢 $fl (${flRooms.length} chambres)',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 14)),
              ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: flRooms.map((rm) {
                  final c = _hkColor(rm.housekeepingStatus);
                  final rt = _hotel.roomTypeById(rm.roomTypeId);
                  final occ = _hotel.inHouseReservations
                      .where((r) => r.roomId == rm.id)
                      .toList();
                  return Container(
                    width: 245,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.surfaceAlt,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.withValues(alpha: 0.6), width: 1.4),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Chambre ${rm.number}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w900, fontSize: 14)),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: c.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(_hkLabel(rm.housekeepingStatus),
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: c)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${rt?.name ?? ''}${occ.isNotEmpty ? ' · 🟢 ${occ.first.guestName}' : ' · Libre'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final st in const [
                              ('PROPRE', 'Propre'),
                              ('SALE', 'Sale'),
                              ('EN_COURS', 'En cours'),
                              ('A_INSPECTER', 'Inspecter'),
                              ('OOO', 'OOO'),
                            ])
                              ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                selected: rm.housekeepingStatus == st.$1,
                                label: Text(st.$2,
                                    style: const TextStyle(fontSize: 10.5)),
                                onSelected: (_) =>
                                    _hotel.updateHousekeeping(rm.id, st.$1),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
            ],
          );
        }).toList(),
      ),
    );
  }

  // ==================== TAB 4 : NIGHT AUDIT & KPIS USALI ====================

  Widget _buildNightAuditTab(PosPalette p) {
    final latest =
        _hotel.nightAudits.isNotEmpty ? _hotel.nightAudits.first : null;

    String buildFlashReportHtml(HotelNightAuditRecord na) {
      const esc = HtmlEscape();
      return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:12px;">
  <h2 style="margin:0 0 4px;">FLASH REPORT DIRECTION — NIGHT AUDIT (${esc.convert(na.businessDate)})</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:12px;">${esc.convert(widget.store.tenantName)} · Clôturé par ${esc.convert(na.auditedBy)}</div>
  <table border="1" cellspacing="0" cellpadding="7" style="width:100%;border-collapse:collapse;font-size:12px;">
    <tr><td style="background:#f8fafc;font-weight:800;">Taux d'Occupation (TO %)</td><td style="text-align:right;font-weight:900;">${na.occupancyPct.toStringAsFixed(1)} % (${na.occupiedRooms}/${na.availableRooms} ch.)</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">ADR (Prix Moyen Chambre)</td><td style="text-align:right;font-weight:900;">${na.adrMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">RevPAR</td><td style="text-align:right;font-weight:900;">${na.revParMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">TRevPAR (Total / Chambre disp.)</td><td style="text-align:right;font-weight:900;">${na.trevParMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="background:#ecfdf5;font-weight:800;">CA Hébergement (706)</td><td style="text-align:right;font-weight:900;">${na.roomRevenueMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="background:#ecfdf5;font-weight:800;">CA Restauration &amp; Minibar (701)</td><td style="text-align:right;font-weight:900;">${na.fbRevenueMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="background:#ecfdf5;font-weight:800;">CA Autres Services (Parking/Spa/Jeux)</td><td style="text-align:right;font-weight:900;">${na.otherRevenueMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="background:#0f172a;color:#fff;font-weight:900;">CA TOTAL JOURNÉE</td><td style="background:#0f172a;color:#fff;text-align:right;font-weight:900;">${na.totalRevenueMru.toStringAsFixed(0)} MRU</td></tr>
  </table>
</div>''';
    }

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '🌙 Clôture Journalière Hôtel (Night Audit) · ${_hotel.businessDate}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 15),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Poste automatiquement la nuitée de chaque chambre en séjour (${_hotel.inHouseReservations.length} ch.), verrouille la journée et bascule la Business Date.',
                      style: const TextStyle(
                          color: Color(0xFFCBD5E1), fontSize: 12),
                    ),
                  ],
                ),
                FilledButton.icon(
                  key: const Key('hotel_run_night_audit_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                  ),
                  onPressed: () {
                    final rec = _hotel.runNightAudit(
                      auditedBy: widget.store.currentStaff?.name ?? 'Réception',
                    );
                    _toast(
                        '🌙 Night Audit ${rec.businessDate} validé (${rec.nightsPostedCount} nuitée(s) postée(s) · CA ${rec.totalRevenueMru.toStringAsFixed(0)} MRU).');
                  },
                  icon: const Icon(Icons.nightlight_round, size: 18),
                  label: const Text('Lancer Night Audit 1-Clic',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (latest != null) ...[
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                _kpiBadge('Dernier Audit', latest.businessDate, p.textPrimary, p),
                _kpiBadge('TO %', '${latest.occupancyPct.toStringAsFixed(1)} %',
                    const Color(0xFF0D9488), p),
                _kpiBadge('ADR', '${latest.adrMru.toStringAsFixed(0)} MRU',
                    Colors.blue, p),
                _kpiBadge('RevPAR', '${latest.revParMru.toStringAsFixed(0)} MRU',
                    Colors.indigo, p),
                _kpiBadge(
                    'TRevPAR',
                    '${latest.trevParMru.toStringAsFixed(0)} MRU',
                    Colors.purple,
                    p),
                _kpiBadge(
                    'CA Total',
                    '${latest.totalRevenueMru.toStringAsFixed(0)} MRU',
                    const Color(0xFF16A34A),
                    p),
              ],
            ),
            const SizedBox(height: 12),
          ],
          const Text('Historique des Night Audits (Flash Reports USALI)',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5)),
          const Divider(height: 12),
          Expanded(
            child: _hotel.nightAudits.isEmpty
                ? Center(
                    child: Text(
                      'Aucun Night Audit clôturé. Cliquez sur "Lancer Night Audit 1-Clic" en fin de journée.',
                      style: TextStyle(color: p.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: _hotel.nightAudits.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final na = _hotel.nightAudits[idx];
                      final waTxt =
                          '''*Flash Report Night Audit (${na.businessDate})* — ${widget.store.tenantName}
• Occupation : *${na.occupancyPct.toStringAsFixed(1)} %* (${na.occupiedRooms}/${na.availableRooms} ch.)
• ADR : ${na.adrMru.toStringAsFixed(0)} MRU · RevPAR : *${na.revParMru.toStringAsFixed(0)} MRU*
• Hébergement : ${na.roomRevenueMru.toStringAsFixed(0)} MRU
• Resto / Minibar : ${na.fbRevenueMru.toStringAsFixed(0)} MRU
• *CA Total Jour : ${na.totalRevenueMru.toStringAsFixed(0)} MRU*''';
                      return ListTile(
                        tileColor: p.surfaceAlt,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: p.border)),
                        title: Text(
                          'Night Audit ${na.businessDate} · TO ${na.occupancyPct.toStringAsFixed(1)} % · CA ${na.totalRevenueMru.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        subtitle: Text(
                          'ADR: ${na.adrMru.toStringAsFixed(0)} · RevPAR: ${na.revParMru.toStringAsFixed(0)} · Héberg: ${na.roomRevenueMru.toStringAsFixed(0)} · F&B: ${na.fbRevenueMru.toStringAsFixed(0)} MRU',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => printReportA4Html(
                                'Flash Report ${na.businessDate}',
                                buildFlashReportHtml(na),
                              ),
                              icon: const Icon(Icons.picture_as_pdf_rounded,
                                  size: 15),
                              label: const Text('PDF'),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => showWhatsAppShareChooser(
                                context: context,
                                title: 'Flash Report ${na.businessDate}',
                                onOpenWhatsApp: () => openExternalUrl(
                                    'https://wa.me/?text=${Uri.encodeComponent(waTxt)}'),
                                onExportPdf: () => printReportA4Html(
                                  'Flash Report ${na.businessDate}',
                                  buildFlashReportHtml(na),
                                ),
                                messageText: waTxt,
                                tenantCode: widget.store.tenantCode,
                                buildPdfHtml: () => buildFlashReportHtml(na),
                              ),
                              icon: const Icon(Icons.share_rounded, size: 15),
                              label: const Text('WhatsApp'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
      ],
    );
  }
}
