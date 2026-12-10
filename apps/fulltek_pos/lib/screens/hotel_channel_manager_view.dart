import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/hotel_i18n.dart';
import '../models/hotel_models.dart';
import '../services/hotel_store.dart';
import '../state/pos_store.dart';
import '../widgets/hotel_dialog_shell.dart';

/// Sprint 8 — Full·Tek Hotel Channel Manager (iCal 2-Voies & API OTA Temps Réel).
/// Luxury Navy & Gold interface: Booking.com, Expedia, Airbnb, Agoda, ARI Parity Grid,
/// RFC 5545 iCal Export/Import & Anti-Overbooking Guard.
class HotelChannelManagerView extends StatefulWidget {
  final PosStore store;
  const HotelChannelManagerView({super.key, required this.store});

  @override
  State<HotelChannelManagerView> createState() =>
      _HotelChannelManagerViewState();
}

class _HotelChannelManagerViewState extends State<HotelChannelManagerView>
    with SingleTickerProviderStateMixin {
  late final HotelStore _hotel;
  late final TabController _tabs;

  static const _gold = Color(0xFFD4AF37);
  static const _emerald = Color(0xFF0D9488);
  static const _navyCard = Color(0xFF101F38);
  static const _navyBorder = Color(0xFF223556);

  String _selectedRoomTypeId = '';
  int _ariDays = 7;
  String? _syncingMappingId;
  String _logFilter = 'ALL'; // ALL | OK | CONFLICT | ERROR

  @override
  void initState() {
    super.initState();
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_refresh);
    _tabs = TabController(length: 4, vsync: this);
    if (_hotel.roomTypes.isNotEmpty) {
      _selectedRoomTypeId = _hotel.roomTypes.first.id;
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

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    _toast('$label copié dans le presse-papiers.');
  }

  Color _channelColor(String code) {
    switch (code.toUpperCase()) {
      case 'BOOKING':
        return const Color(0xFF2563EB);
      case 'EXPEDIA':
        return const Color(0xFFF59E0B);
      case 'AIRBNB':
        return const Color(0xFFE11D48);
      case 'AGODA':
        return const Color(0xFF7C3AED);
      default:
        return _emerald;
    }
  }

  String _apiModeLabel(String mode) {
    switch (mode) {
      case 'OTA_API_REALTIME':
        return 'API Temps Réel (ARI)';
      case 'CHANNEX_GATEWAY':
        return 'Passerelle Channex / XML';
      default:
        return 'iCal Bidirectionnel (.ics)';
    }
  }

  // ==================== DIALOGS ====================

  Future<void> _openChannelConfigDialog(HotelOtaChannel ch) async {
    String status = ch.status;
    String apiMode = ch.apiMode;
    final propCtrl = TextEditingController(text: ch.propertyId);
    final keyCtrl = TextEditingController(text: ch.apiKeyMasked);
    final commCtrl =
        TextEditingController(text: ch.commissionPct.toStringAsFixed(1));
    final markupCtrl =
        TextEditingController(text: ch.rateMarkupPct.toStringAsFixed(1));
    final intervalCtrl =
        TextEditingController(text: ch.autoSyncMinutes.toString());
    bool stopSell = ch.stopSellGlobal;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => HotelDialogShell(
          icon: Icons.hub_outlined,
          iconColor: _channelColor(ch.code),
          title: 'Configuration Canal · ${ch.name}',
          subtitle: 'Paramètres API, commission OTA et majoration tarifaire',
          maxWidth: 620,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Enregistrer Canal'),
              onPressed: () {
                _hotel.upsertOtaChannel(ch.copyWith(
                  status: status,
                  apiMode: apiMode,
                  propertyId: propCtrl.text.trim(),
                  apiKeyMasked: keyCtrl.text.trim(),
                  commissionPct:
                      double.tryParse(commCtrl.text.replaceAll(',', '.')) ??
                          ch.commissionPct,
                  rateMarkupPct:
                      double.tryParse(markupCtrl.text.replaceAll(',', '.')) ??
                          ch.rateMarkupPct,
                  autoSyncMinutes:
                      int.tryParse(intervalCtrl.text.trim()) ?? 15,
                  stopSellGlobal: stopSell,
                ));
                Navigator.of(ctx).pop();
                _toast('Configuration ${ch.name} mise à jour.');
              },
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const HotelFormSectionLabel('Connexion & Protocole'),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: status,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Statut'),
                      items: const [
                        DropdownMenuItem(
                            value: 'CONNECTED', child: Text('Connecté (Actif)')),
                        DropdownMenuItem(
                            value: 'PAUSED', child: Text('En pause')),
                        DropdownMenuItem(
                            value: 'ERROR', child: Text('Erreur / À vérifier')),
                      ],
                      onChanged: (v) {
                        if (v != null) setD(() => status = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: apiMode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'Mode de Synchronisation'),
                      items: const [
                        DropdownMenuItem(
                            value: 'ICAL_2WAY',
                            child: Text('iCal Bidirectionnel (.ics)')),
                        DropdownMenuItem(
                            value: 'OTA_API_REALTIME',
                            child: Text('API Temps Réel (ARI)')),
                        DropdownMenuItem(
                            value: 'CHANNEX_GATEWAY',
                            child: Text('Passerelle Channex / XML')),
                      ],
                      onChanged: (v) {
                        if (v != null) setD(() => apiMode = v);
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
                      controller: propCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Property ID / Hotel ID OTA',
                        hintText: 'ex: 8492014',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: keyCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Clé API / Token (optionnel)',
                        hintText: 'chx_live_••••••',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const HotelFormSectionLabel('Tarification & Commission'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: commCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Commission OTA (%)',
                        hintText: '15',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: markupCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Majoration Tarif OTA (+%)',
                        hintText: '15',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: intervalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Fréquence Auto-Sync (minutes)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: HotelOptionCard(
                      value: stopSell,
                      title: 'Stop-Sell Global',
                      subtitle: 'Ferme toutes les ventes sur ce canal',
                      onChanged: (v) => setD(() => stopSell = v),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    propCtrl.dispose();
    keyCtrl.dispose();
    commCtrl.dispose();
    markupCtrl.dispose();
    intervalCtrl.dispose();
  }

  Future<void> _openMappingDialog({HotelOtaRoomMapping? existing}) async {
    if (_hotel.rooms.isEmpty) return;
    String channelCode = existing?.channelCode ??
        (_hotel.otaChannels.isNotEmpty ? _hotel.otaChannels.first.code : 'BOOKING');
    String roomId = existing?.roomId ?? _hotel.rooms.first.id;
    final extRoomCtrl = TextEditingController(
        text: existing?.externalRoomId ?? 'EXT-RM-${_hotel.roomNumberFor(roomId)}');
    final extPlanCtrl =
        TextEditingController(text: existing?.externalRatePlanId ?? 'BAR-FLEX');
    final urlCtrl = TextEditingController(text: existing?.importIcalUrl ?? '');
    final allotCtrl =
        TextEditingController(text: (existing?.allotment ?? 1).toString());
    bool stopSell = existing?.stopSell ?? false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => HotelDialogShell(
          icon: Icons.compare_arrows_rounded,
          title: existing == null
              ? 'Nouveau Mapping Chambre ↔ OTA'
              : 'Modifier Mapping · Ch. ${_hotel.roomNumberFor(roomId)}',
          subtitle: 'Lie une chambre locale à son annonce OTA et son flux iCal',
          maxWidth: 640,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Enregistrer Mapping'),
              onPressed: () {
                final rm = _hotel.roomById(roomId);
                final mp = HotelOtaRoomMapping(
                  id: existing?.id ??
                      'MAP-${DateTime.now().microsecondsSinceEpoch}',
                  channelCode: channelCode,
                  roomId: roomId,
                  roomTypeId: rm?.roomTypeId ?? '',
                  externalRoomId: extRoomCtrl.text.trim(),
                  externalRatePlanId: extPlanCtrl.text.trim(),
                  importIcalUrl: urlCtrl.text.trim(),
                  allotment: int.tryParse(allotCtrl.text.trim()) ?? 1,
                  stopSell: stopSell,
                  lastImportAt: existing?.lastImportAt ?? '',
                  lastImportedCount: existing?.lastImportedCount ?? 0,
                );
                _hotel.upsertOtaRoomMapping(mp);
                Navigator.of(ctx).pop();
                _toast('Mapping enregistré pour Ch. ${_hotel.roomNumberFor(roomId)}.');
              },
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const HotelFormSectionLabel('Association Chambre & Canal'),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: channelCode,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Canal OTA'),
                      items: _hotel.otaChannels
                          .map((c) => DropdownMenuItem(
                              value: c.code, child: Text(c.name)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => channelCode = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: roomId,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Chambre PMS'),
                      items: _hotel.rooms
                          .map((r) => DropdownMenuItem(
                                value: r.id,
                                child: Text(
                                    'Ch. ${r.number} · ${_hotel.roomTypeById(r.roomTypeId)?.name ?? ""}'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => roomId = v);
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
                      controller: extRoomCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ID Chambre / Annonce OTA',
                        hintText: 'ex: 102938401',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: extPlanCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Rate Plan ID OTA',
                        hintText: 'ex: BAR-FLEX / NON-REF',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const HotelFormSectionLabel('Lien Import iCal (.ics) & Allotement'),
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'URL Calendrier iCal à importer (Airbnb / Booking / Expedia)',
                  hintText: 'https://www.airbnb.com/calendar/ical/12345.ics?s=...',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: allotCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Allotement max',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: HotelOptionCard(
                      value: stopSell,
                      title: 'Stop-Sell Chambre',
                      subtitle: 'Bloque la vente sur ce canal uniquement',
                      onChanged: (v) => setD(() => stopSell = v),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    extRoomCtrl.dispose();
    extPlanCtrl.dispose();
    urlCtrl.dispose();
    allotCtrl.dispose();
  }

  Future<void> _openPasteIcalDialog(HotelOtaRoomMapping mp) async {
    final now = DateTime.tryParse(_hotel.businessDate) ?? DateTime.now();
    final d1 = _hotel.fmtYmd(now.add(const Duration(days: 4))).replaceAll('-', '');
    final d2 = _hotel.fmtYmd(now.add(const Duration(days: 6))).replaceAll('-', '');
    final ctrl = TextEditingController(
      text: '''BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//${mp.channelCode}//Calendar//EN
BEGIN:VEVENT
UID:${mp.channelCode.toLowerCase()}-${DateTime.now().millisecondsSinceEpoch}@ota.test
DTSTART;VALUE=DATE:$d1
DTEND;VALUE=DATE:$d2
SUMMARY:Reserved - Jean Dupont (${mp.channelCode})
STATUS:CONFIRMED
END:VEVENT
END:VCALENDAR''',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => HotelDialogShell(
        icon: Icons.file_download_outlined,
        title: 'Importer un flux iCal (.ics) · ${mp.channelCode}',
        subtitle:
            'Collez le contenu d\'un fichier .ics pour Ch. ${_hotel.roomNumberFor(mp.roomId)} (avec protection Anti-Overbooking)',
        maxWidth: 640,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.sync_rounded, size: 18),
            label: const Text('Analyser & Importer'),
            onPressed: () {
              final res = _hotel.importIcalContent(
                icsContent: ctrl.text,
                channelCode: mp.channelCode,
                roomId: mp.roomId,
                mappingId: mp.id,
              );
              Navigator.of(ctx).pop();
              _toast(res.message, isError: res.conflicts > 0);
            },
          ),
        ],
        child: TextField(
          controller: ctrl,
          maxLines: 12,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Contenu RFC 5545 (.ics)',
            alignLabelWithHint: true,
          ),
        ),
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openIcalPreviewDialog({String? roomId}) async {
    final ics = _hotel.exportIcalForRoom(roomId: roomId);
    final url = _hotel.icalExportUrl(
        roomNumber: roomId == null ? null : _hotel.roomNumberFor(roomId));
    await showDialog<void>(
      context: context,
      builder: (ctx) => HotelDialogShell(
        icon: Icons.calendar_month_outlined,
        title: roomId == null
            ? 'Flux Export iCal Global (Toutes Chambres)'
            : 'Flux Export iCal · Ch. ${_hotel.roomNumberFor(roomId)}',
        subtitle: 'Lien RFC 5545 à coller dans Booking.com, Airbnb ou Expedia',
        maxWidth: 660,
        actions: [
          OutlinedButton.icon(
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copier le contenu .ics'),
            onPressed: () => _copy(ics, 'Contenu .ics'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.link_rounded, size: 16),
            label: const Text('Copier l\'URL d\'abonnement'),
            onPressed: () {
              _copy(url, 'URL Export iCal');
              Navigator.of(ctx).pop();
            },
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1426),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _gold.withValues(alpha: 0.4)),
              ),
              child: SelectableText(
                url,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: _gold,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF08101E),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _navyBorder),
              ),
              child: SelectableText(
                ics,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openTestOtaPullDialog(HotelOtaChannel ch) async {
    if (_hotel.roomTypes.isEmpty) return;
    final guestCtrl = TextEditingController(text: 'Marc Lefèvre');
    final phoneCtrl = TextEditingController(text: '+33612345678');
    final vccCtrl = TextEditingController(text: '4821');
    String roomTypeId = _hotel.roomTypes.first.id;
    final baseDt = DateTime.tryParse(_hotel.businessDate) ?? DateTime.now();
    String checkIn = _hotel.fmtYmd(baseDt.add(const Duration(days: 1)));
    String checkOut = _hotel.fmtYmd(baseDt.add(const Duration(days: 3)));
    bool prepaidVcc = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => HotelDialogShell(
          icon: Icons.cloud_download_outlined,
          iconColor: _channelColor(ch.code),
          title: 'Simuler Réception Réservation · ${ch.name}',
          subtitle:
              'Teste le flux Webhook OTA temps réel avec calcul commission (${ch.commissionPct.toStringAsFixed(0)}%) & Carte Virtuelle (VCC)',
          maxWidth: 620,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.bolt_rounded, size: 18),
              label: const Text('Injecter dans le Rack PMS'),
              onPressed: () {
                final res = _hotel.pullOtaReservation(
                  channelCode: ch.code,
                  guestName: guestCtrl.text.trim().isEmpty
                      ? 'Client ${ch.name}'
                      : guestCtrl.text.trim(),
                  guestPhone: phoneCtrl.text.trim(),
                  roomTypeId: roomTypeId,
                  checkIn: checkIn,
                  checkOut: checkOut,
                  vccLast4: prepaidVcc ? vccCtrl.text.trim() : '',
                  prepaidByVcc: prepaidVcc,
                );
                Navigator.of(ctx).pop();
                if (res.error != null) {
                  _toast(res.error!, isError: true);
                } else {
                  _toast(
                      'Réservation ${res.reservation!.code} reçue de ${ch.name} et placée sur le Rack.');
                }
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
                      controller: guestCtrl,
                      decoration: const InputDecoration(labelText: 'Nom du voyageur'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(labelText: 'Téléphone / WhatsApp'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: roomTypeId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Catégorie réservée'),
                      items: _hotel.roomTypes
                          .map((rt) => DropdownMenuItem(
                              value: rt.id, child: Text(rt.name)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => roomTypeId = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: vccCtrl,
                      enabled: prepaidVcc,
                      decoration: const InputDecoration(
                        labelText: '4 derniers chiffres VCC',
                        hintText: '4821',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.login_rounded, size: 16),
                      label: Text('Arrivée : $checkIn'),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: DateTime.tryParse(checkIn) ?? baseDt,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2032),
                        );
                        if (d != null) {
                          setD(() {
                            checkIn = _hotel.fmtYmd(d);
                            if (checkOut.compareTo(checkIn) <= 0) {
                              checkOut = _hotel.fmtYmd(d.add(const Duration(days: 1)));
                            }
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: Text('Départ : $checkOut'),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: DateTime.tryParse(checkOut) ?? baseDt,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2032),
                        );
                        if (d != null) setD(() => checkOut = _hotel.fmtYmd(d));
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              HotelOptionCard(
                value: prepaidVcc,
                title: 'Prépayée par Carte Virtuelle OTA (VCC)',
                subtitle: 'Enregistre automatiquement le prépaiement sur le Folio A',
                onChanged: (v) => setD(() => prepaidVcc = v),
              ),
            ],
          ),
        ),
      ),
    );
    guestCtrl.dispose();
    phoneCtrl.dispose();
    vccCtrl.dispose();
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final connectedCount =
        _hotel.otaChannels.where((c) => c.status == 'CONNECTED').length;
    final conflictsCount =
        _hotel.channelSyncLogs.where((l) => l.status == 'CONFLICT').length;
    final otaCodes = _hotel.otaChannels.map((c) => c.code.toUpperCase()).toSet();
    final otaBookingsCount = _hotel.reservations
        .where((r) =>
            otaCodes.contains(r.companyName.toUpperCase()) ||
            r.notes.contains('Ref OTA:') ||
            r.notes.contains('Import iCal'))
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Executive KPI Strip
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            _kpiTile(
              icon: Icons.hub_outlined,
              label: 'Canaux OTA Connectés',
              value: '$connectedCount / ${_hotel.otaChannels.length}',
              accent: _gold,
            ),
            _kpiTile(
              icon: Icons.compare_arrows_rounded,
              label: 'Mappings Chambres',
              value: '${_hotel.otaRoomMappings.length} actifs',
              accent: _emerald,
            ),
            _kpiTile(
              icon: Icons.luggage_outlined,
              label: 'Réservations OTA',
              value: '$otaBookingsCount séjours',
              accent: const Color(0xFF3B82F6),
            ),
            _kpiTile(
              icon: Icons.shield_outlined,
              label: 'Conflits Anti-Overbooking',
              value: conflictsCount == 0 ? '0 conflit' : '$conflictsCount alerte(s)',
              accent: conflictsCount == 0 ? Colors.greenAccent : Colors.orangeAccent,
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Navigation Tabs + Global Push ARI Button
        Container(
          decoration: BoxDecoration(
            color: _navyCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _navyBorder),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: TabBar(
                  controller: _tabs,
                  isScrollable: true,
                  indicatorColor: _gold,
                  labelColor: _gold,
                  unselectedLabelColor: Colors.white70,
                  dividerColor: Colors.transparent,
                  labelStyle: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 12.5),
                  tabs: [
                    Tab(text: HotelI18n(widget.store.lang).tr('Canaux OTA', 'منصات الحجز OTA', 'OTA Channels')),
                    Tab(text: HotelI18n(widget.store.lang).tr('Sync iCal 2-Voies & Mapping', 'مزامنة iCal وربط الغرف', '2-Way iCal & Mapping')),
                    Tab(text: HotelI18n(widget.store.lang).tr('Grille ARI & Parité Tarifaire', 'جدول الأسعار والتوافر ARI', 'ARI & Rate Parity')),
                    Tab(text: HotelI18n(widget.store.lang).tr('Journal Sync & Webhook', 'سجل المزامنة و Webhook', 'Sync Log & Webhook')),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                label: const Text('Push ARI Global (14j)'),
                onPressed: () {
                  final n = _hotel.pushAriToChannels(days: 14);
                  _toast('Push ARI effectué : $n cellules tarifs/dispos synchronisées.');
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _buildChannelsTab(),
              _buildIcalMappingTab(),
              _buildAriParityTab(),
              _buildSyncLogsTab(),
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
      width: 220,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _navyCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.30)),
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
                const SizedBox(height: 2),
                Text(value,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== TAB 1 : CANAUX OTA ====================

  Widget _buildChannelsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Wrap(
        spacing: 14,
        runSpacing: 14,
        children: _hotel.otaChannels.map((ch) {
          final accent = _channelColor(ch.code);
          final isConn = ch.status == 'CONNECTED';
          final mappedCount = _hotel.otaRoomMappings
              .where((m) => m.channelCode == ch.code)
              .length;
          return Container(
            width: 360,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: _navyCard,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: ch.stopSellGlobal
                    ? Colors.redAccent.withValues(alpha: 0.65)
                    : accent.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: accent.withValues(alpha: 0.45)),
                      ),
                      child: Center(
                        child: Text(
                          ch.code.substring(0, 2),
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(ch.name,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w900)),
                          Text(_apiModeLabel(ch.apiMode),
                              style: const TextStyle(
                                  fontSize: 11.5, color: Color(0xFF94A3B8))),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: (isConn ? _emerald : Colors.orange)
                            .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: (isConn ? _emerald : Colors.orange)
                                .withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        isConn ? 'CONNECTÉ' : ch.status,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          color: isConn ? Colors.tealAccent : Colors.orangeAccent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _infoPill('Comm. ${ch.commissionPct.toStringAsFixed(1)}%'),
                    _infoPill('Markup +${ch.rateMarkupPct.toStringAsFixed(0)}%'),
                    _infoPill('$mappedCount ch. mappée(s)'),
                    _infoPill('${ch.totalSyncedBookings} résas'),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Property ID : ${ch.propertyId.isEmpty ? "Non défini" : ch.propertyId} · Dernière sync : ${ch.lastSyncAt.isEmpty ? "Jamais" : ch.lastSyncAt}',
                  style: const TextStyle(
                      fontSize: 11.5, color: Color(0xFF94A3B8)),
                ),
                if (ch.lastError.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Alerte : ${ch.lastError}',
                      style: const TextStyle(
                          fontSize: 11.5,
                          color: Colors.orangeAccent,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A1426),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _navyBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.block_rounded,
                          size: 16, color: Colors.redAccent),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('Stop-Sell Global Canal',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                      Switch(
                        value: ch.stopSellGlobal,
                        activeColor: Colors.redAccent,
                        onChanged: (v) {
                          _hotel.toggleChannelStopSell(ch.code, v);
                          _toast(v
                              ? 'Stop-Sell activé sur ${ch.name}.'
                              : 'Ventes rouvertes sur ${ch.name}.');
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.tune_rounded, size: 15),
                      label: const Text('Configurer'),
                      onPressed: () => _openChannelConfigDialog(ch),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.sync_rounded, size: 15),
                      label: const Text('Push ARI'),
                      onPressed: () {
                        final n =
                            _hotel.pushAriToChannels(channelCode: ch.code, days: 14);
                        _toast('${ch.name} synchronisé ($n cellules ARI).');
                      },
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.cloud_download_outlined, size: 15),
                      label: const Text('Tester Résa OTA'),
                      onPressed: () => _openTestOtaPullDialog(ch),
                    ),
                  ],
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _infoPill(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF152540),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _navyBorder),
        ),
        child: Text(text,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
      );

  // ==================== TAB 2 : ICAL 2-VOIES & MAPPING ====================

  Widget _buildIcalMappingTab() {
    final globalUrl = _hotel.icalExportUrl();
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Export iCal Box
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: _navyCard,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _gold.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.calendar_month_outlined,
                        color: _gold, size: 22),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Export iCal (.ics) en Temps Réel — Full·Tek → OTA',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            'Copiez le lien .ics d\'une chambre dans Booking.com Extranet, Airbnb ou Expedia pour bloquer automatiquement vos dates réservées.',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF94A3B8)),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.visibility_outlined, size: 16),
                      label: const Text('Voir .ics Global'),
                      onPressed: () => _openIcalPreviewDialog(),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copier Lien Global'),
                      onPressed: () => _copy(globalUrl, 'URL Export iCal Global'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _hotel.rooms.map((rm) {
                    final u = _hotel.icalExportUrl(roomNumber: rm.number);
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A1426),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _navyBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Ch. ${rm.number}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: _gold,
                                  fontSize: 12)),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () => _copy(u, 'iCal Ch. ${rm.number}'),
                            child: const Icon(Icons.copy_rounded,
                                size: 15, color: Colors.white70),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () => _openIcalPreviewDialog(roomId: rm.id),
                            child: const Icon(Icons.code_rounded,
                                size: 15, color: Colors.tealAccent),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Mappings Header
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Mappings Chambres & Import iCal (OTA → Full·Tek PMS)',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.add_link_rounded, size: 18),
                label: const Text('Nouveau Mapping'),
                onPressed: () => _openMappingDialog(),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (_hotel.otaRoomMappings.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: _navyCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _navyBorder),
              ),
              child: const Center(
                child: Text(
                  'Aucun mapping configuré. Cliquez sur « Nouveau Mapping » pour lier vos chambres à Booking.com, Airbnb ou Expedia.',
                  style: TextStyle(color: Color(0xFF94A3B8)),
                ),
              ),
            )
          else
            ..._hotel.otaRoomMappings.map((mp) {
              final rmNum = _hotel.roomNumberFor(mp.roomId);
              final accent = _channelColor(mp.channelCode);
              final isBusy = _syncingMappingId == mp.id;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _navyCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: mp.stopSell
                          ? Colors.redAccent.withValues(alpha: 0.6)
                          : _navyBorder),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: accent.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        mp.channelCode,
                        style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w900,
                            fontSize: 11.5),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ch. $rmNum  ↔  ${mp.externalRoomId}  (${mp.externalRatePlanId})',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13.5),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            mp.importIcalUrl.isEmpty
                                ? 'URL Import iCal : non renseignée (utilisez « Coller .ics » ou Modifiez)'
                                : 'Import iCal : ${mp.importIcalUrl}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11.5, color: Color(0xFF94A3B8)),
                          ),
                          if (mp.lastImportAt.isNotEmpty)
                            Text(
                              'Dernier import : ${mp.lastImportAt} (${mp.lastImportedCount} événement(s))',
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.tealAccent),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Stop-Sell Chambre sur ${mp.channelCode}',
                      child: Switch(
                        value: !mp.stopSell,
                        activeColor: _emerald,
                        onChanged: (open) =>
                            _hotel.toggleMappingStopSell(mp.id, !open),
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      icon: isBusy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync_rounded, size: 15),
                      label: const Text('Sync URL'),
                      onPressed: isBusy
                          ? null
                          : () async {
                              setState(() => _syncingMappingId = mp.id);
                              final r =
                                  await _hotel.syncMappingFromRemoteIcal(mp.id);
                              if (mounted) {
                                setState(() => _syncingMappingId = null);
                                _toast(r.message, isError: !r.ok);
                              }
                            },
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.file_download_outlined, size: 15),
                      label: const Text('Coller .ics'),
                      onPressed: () => _openPasteIcalDialog(mp),
                    ),
                    IconButton(
                      tooltip: 'Modifier',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _openMappingDialog(existing: mp),
                    ),
                    IconButton(
                      tooltip: 'Supprimer',
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 18, color: Colors.redAccent),
                      onPressed: () {
                        _hotel.deleteOtaRoomMapping(mp.id);
                        _toast('Mapping supprimé.');
                      },
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  // ==================== TAB 3 : GRILLE ARI & PARITÉ TARIFAIRE ====================

  Widget _buildAriParityTab() {
    if (_hotel.roomTypes.isEmpty) {
      return const Center(child: Text('Aucune catégorie de chambre configurée.'));
    }
    if (_selectedRoomTypeId.isEmpty ||
        !_hotel.roomTypes.any((rt) => rt.id == _selectedRoomTypeId)) {
      _selectedRoomTypeId = _hotel.roomTypes.first.id;
    }
    final grid = _hotel.computeAriParityGrid(
        roomTypeId: _selectedRoomTypeId, days: _ariDays);
    final activeChannels =
        _hotel.otaChannels.where((c) => c.status == 'CONNECTED').toList();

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
              SizedBox(
                width: 260,
                child: DropdownButtonFormField<String>(
                  value: _selectedRoomTypeId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'Catégorie de chambre'),
                  items: _hotel.roomTypes
                      .map((rt) =>
                          DropdownMenuItem(value: rt.id, child: Text(rt.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedRoomTypeId = v);
                  },
                ),
              ),
              ChoiceChip(
                label: const Text('7 jours'),
                selected: _ariDays == 7,
                onSelected: (_) => setState(() => _ariDays = 7),
              ),
              ChoiceChip(
                label: const Text('14 jours'),
                selected: _ariDays == 14,
                onSelected: (_) => setState(() => _ariDays = 14),
              ),
              const Text(
                'Parité intelligente : le tarif Direct (0 %) reste toujours le plus avantageux pour convertir vos clients en direct.',
                style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: _navyCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _navyBorder),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.vertical,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor:
                      WidgetStateProperty.all(const Color(0xFF0A1426)),
                  columns: [
                    const DataColumn(label: Text('Date')),
                    const DataColumn(label: Text('Dispo Réelle')),
                    const DataColumn(label: Text('Direct (0 %)')),
                    const DataColumn(label: Text('MinLOS')),
                    ...activeChannels.map(
                      (c) => DataColumn(
                        label: Text(
                          '${c.name}\n(+${c.rateMarkupPct.toStringAsFixed(0)}%)',
                          style: TextStyle(
                              color: _channelColor(c.code),
                              fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  ],
                  rows: grid.map((row) {
                    final avail = row['available'] as int;
                    final total = row['totalRooms'] as int;
                    final direct = row['directRateMru'] as double;
                    final minLos = row['minLos'] as int;
                    final rates = row['channelRates'] as Map<String, double>;
                    final stops = row['channelStopSell'] as Map<String, bool>;
                    return DataRow(
                      cells: [
                        DataCell(Text('${row['date']}',
                            style: const TextStyle(fontWeight: FontWeight.w800))),
                        DataCell(Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: (avail == 0 ? Colors.redAccent : _emerald)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$avail / $total libre(s)',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: avail == 0
                                  ? Colors.redAccent
                                  : Colors.tealAccent,
                            ),
                          ),
                        )),
                        DataCell(Text(
                          '${direct.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                              color: _gold, fontWeight: FontWeight.w900),
                        )),
                        DataCell(Text('${minLos}n')),
                        ...activeChannels.map((c) {
                          final r = rates[c.code] ?? direct;
                          final isStop = stops[c.code] == true;
                          return DataCell(
                            isStop
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.redAccent
                                          .withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: Colors.redAccent
                                              .withValues(alpha: 0.5)),
                                    ),
                                    child: const Text(
                                      'STOP-SELL',
                                      style: TextStyle(
                                          color: Colors.redAccent,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 10.5),
                                    ),
                                  )
                                : Text(
                                    '${r.toStringAsFixed(0)} MRU',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                          );
                        }),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==================== TAB 4 : JOURNAL SYNC & WEBHOOK ====================

  Widget _buildSyncLogsTab() {
    final webhookUrl = _hotel.otaWebhookUrl();
    final filtered = _hotel.channelSyncLogs.where((l) {
      if (_logFilter == 'ALL') return true;
      return l.status == _logFilter;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _navyCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _gold.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              const Icon(Icons.webhook_rounded, color: _gold, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Endpoint Webhook Temps Réel (Booking.com / Expedia / Channex)',
                      style:
                          TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(
                      webhookUrl,
                      style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          color: _gold),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Copier Webhook'),
                onPressed: () => _copy(webhookUrl, 'URL Webhook OTA'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final f in const [
              ('ALL', 'Tous'),
              ('OK', 'Succès'),
              ('CONFLICT', 'Conflits Overbooking'),
              ('ERROR', 'Erreurs'),
            ])
              ChoiceChip(
                label: Text(f.$2),
                selected: _logFilter == f.$1,
                onSelected: (_) => setState(() => _logFilter = f.$1),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: filtered.isEmpty
              ? Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: _navyCard,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _navyBorder),
                  ),
                  child: const Center(
                    child: Text(
                      'Aucune opération enregistrée dans le journal Channel Manager.',
                      style: TextStyle(color: Color(0xFF94A3B8)),
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final l = filtered[i];
                    final col = l.status == 'CONFLICT'
                        ? Colors.orangeAccent
                        : l.status == 'ERROR'
                            ? Colors.redAccent
                            : Colors.tealAccent;
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _navyCard,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: col.withValues(alpha: 0.35)),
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
                              '${l.channelCode} · ${l.direction}',
                              style: TextStyle(
                                  color: col,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 10.5),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(l.summary,
                                style: const TextStyle(fontSize: 12.5)),
                          ),
                          const SizedBox(width: 10),
                          Text(l.at,
                              style: const TextStyle(
                                  fontSize: 11, color: Color(0xFF94A3B8))),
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
