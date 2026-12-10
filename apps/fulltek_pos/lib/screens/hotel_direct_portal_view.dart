import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/hotel_models.dart';
import '../services/export_helper.dart';
import '../services/hotel_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// 🌐 Full·Tek Hotel — Sprint 7 : Moteur de Réservation Direct (0 % Commission),
/// Chevalets QR Codes Chambres (Portail Client Sans App) & Boîte de Réception Demandes QR.
class HotelDirectPortalView extends StatefulWidget {
  final PosStore store;
  final int initialTab;
  const HotelDirectPortalView({
    super.key,
    required this.store,
    this.initialTab = 0,
  });

  @override
  State<HotelDirectPortalView> createState() => _HotelDirectPortalViewState();
}

class _HotelDirectPortalViewState extends State<HotelDirectPortalView> {
  static const _gold = Color(0xFFD4AF37);
  static const _teal = Color(0xFF0D9488);

  late final HotelStore _hotel;
  late int _tab;
  bool _syncing = false;

  late final TextEditingController _taglineCtrl;
  late final TextEditingController _wifiSsidCtrl;
  late final TextEditingController _wifiPassCtrl;
  late final TextEditingController _breakfastCtrl;
  late final TextEditingController _waCtrl;
  late final TextEditingController _depositCtrl;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_onChanged);
    final s = _hotel.directBookingSettings;
    _taglineCtrl = TextEditingController(text: s.tagline);
    _wifiSsidCtrl = TextEditingController(text: s.wifiSsid);
    _wifiPassCtrl = TextEditingController(text: s.wifiPassword);
    _breakfastCtrl = TextEditingController(text: s.breakfastHours);
    _waCtrl = TextEditingController(
      text: s.whatsappNumber.isNotEmpty
          ? s.whatsappNumber
          : widget.store.storePhone,
    );
    _depositCtrl = TextEditingController(text: s.depositPct.toStringAsFixed(0));
  }

  @override
  void dispose() {
    _hotel.removeListener(_onChanged);
    _taglineCtrl.dispose();
    _wifiSsidCtrl.dispose();
    _wifiPassCtrl.dispose();
    _breakfastCtrl.dispose();
    _waCtrl.dispose();
    _depositCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _buildRoomQrPosterHtml(String roomNumber, String url) {
    final s = _hotel.directBookingSettings;
    final qrImg =
        'https://api.qrserver.com/v1/create-qr-code/?size=260x260&data=${Uri.encodeComponent(url)}';
    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;max-width:480px;margin:20px auto;background:#091428;color:#fff;border:3px solid #d4af37;border-radius:20px;padding:28px;text-align:center;">
  <div style="color:#d4af37;font-size:12px;font-weight:900;letter-spacing:2px;text-transform:uppercase;">Portail Client Digital · Sans App</div>
  <h1 style="margin:8px 0 4px;font-size:24px;">${widget.store.tenantName}</h1>
  <div style="font-size:18px;font-weight:900;color:#d4af37;margin-bottom:16px;">CHAMBRE $roomNumber</div>
  <div style="background:#fff;display:inline-block;padding:14px;border-radius:16px;">
    <img src="$qrImg" width="230" height="230" alt="QR Chambre $roomNumber"/>
  </div>
  <div style="margin-top:16px;font-size:13px;color:#e2e8f0;line-height:1.6;">
    Scannez ce QR Code pour :<br/>
    <b>Room Service · Serviettes · Ménage · Maintenance · Check-Out Express</b>
  </div>
  <div style="margin-top:16px;padding:12px;background:rgba(255,255,255,0.08);border-radius:12px;font-size:13px;">
    📶 Wi-Fi : <b>${s.wifiSsid}</b> &nbsp;|&nbsp; 🔑 Code : <b>${s.wifiPassword}</b><br/>
    ☕ Petit-Déjeuner : <b>${s.breakfastHours}</b>
  </div>
  <div style="margin-top:10px;font-size:10px;color:#94a3b8;">$url</div>
</div>
''';
  }

  String _buildDirectBookingPosterHtml(String url) {
    final qrImg =
        'https://api.qrserver.com/v1/create-qr-code/?size=260x260&data=${Uri.encodeComponent(url)}';
    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;max-width:520px;margin:20px auto;background:#091428;color:#fff;border:3px solid #d4af37;border-radius:20px;padding:30px;text-align:center;">
  <div style="color:#d4af37;font-size:12px;font-weight:900;letter-spacing:2px;text-transform:uppercase;">Réservation Directe · Meilleur Tarif Garanti</div>
  <h1 style="margin:10px 0 6px;font-size:26px;">${widget.store.tenantName}</h1>
  <div style="font-size:13px;color:#cbd5e1;margin-bottom:18px;">${_hotel.directBookingSettings.tagline}</div>
  <div style="background:#fff;display:inline-block;padding:16px;border-radius:16px;">
    <img src="$qrImg" width="240" height="240" alt="QR Booking Direct"/>
  </div>
  <div style="margin-top:16px;font-size:14px;font-weight:800;color:#34d399;">0 % Commission · Confirmation Immédiate</div>
  <div style="margin-top:8px;font-size:11px;color:#94a3b8;">$url</div>
</div>
''';
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final pending = _hotel.pendingGuestRequestsCount;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    selected: _tab == 0,
                    avatar: const Icon(Icons.language_rounded, size: 16),
                    label: const Text('Booking Engine Direct (0 %)'),
                    onSelected: (_) => setState(() => _tab = 0),
                  ),
                  ChoiceChip(
                    selected: _tab == 1,
                    avatar: const Icon(Icons.qr_code_2_rounded, size: 16),
                    label: Text('QR Codes Chambres (${_hotel.rooms.length})'),
                    onSelected: (_) => setState(() => _tab = 1),
                  ),
                  ChoiceChip(
                    selected: _tab == 2,
                    avatar: const Icon(Icons.inbox_rounded, size: 16),
                    label: Text('Demandes QR Clients ($pending en attente)'),
                    onSelected: (_) => setState(() => _tab = 2),
                  ),
                ],
              ),
              FilledButton.tonalIcon(
                icon: _syncing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.cloud_sync_rounded, size: 16),
                label: const Text('Synchroniser Cloud'),
                onPressed: _syncing
                    ? null
                    : () async {
                        setState(() => _syncing = true);
                        final ok = await _hotel.syncFromCloudForce();
                        if (!mounted) return;
                        setState(() => _syncing = false);
                        _toast(ok
                            ? '✅ Réservations Web & Demandes QR synchronisées !'
                            : 'Mode local / hors-ligne actif.');
                      },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (_tab) {
              0 => _buildBookingEngineTab(p),
              1 => _buildRoomQrGridTab(p),
              _ => _buildGuestRequestsInboxTab(p),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBookingEngineTab(PosPalette p) {
    final url = _hotel.directBookingPublicUrl;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Left: Live Direct Booking URL & Share
        Expanded(
          flex: 5,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF0A1426),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _gold.withValues(alpha: 0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _gold.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text('MOTEUR DE RÉSERVATION DIRECT · 0 % COMMISSION',
                      style: TextStyle(
                          color: _gold,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 12),
                Text(
                  widget.store.tenantName,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Partagez ce lien sur votre bio Instagram, Facebook, Google Maps ou WhatsApp Business. Chaque réservation client s\'injecte automatiquement dans votre Rack PMS !',
                  style: TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.link_rounded, color: _gold, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SelectableText(
                          url,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copier le lien',
                        icon: const Icon(Icons.copy_rounded,
                            color: _gold, size: 18),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: url));
                          _toast('🔗 Lien Booking Direct copié !');
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: _gold,
                          foregroundColor: const Color(0xFF0A1426)),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('Ouvrir Page Directe',
                          style: TextStyle(fontWeight: FontWeight.w900)),
                      onPressed: () => openExternalUrl(url),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: Colors.white),
                      icon: const Icon(Icons.share_rounded, size: 16),
                      label: const Text('Partager sur WhatsApp'),
                      onPressed: () {
                        final msg =
                            'Réservez votre séjour en direct à *${widget.store.tenantName}* au meilleur tarif garanti (0% commission) :\n$url';
                        openExternalUrl(
                            'https://wa.me/?text=${Uri.encodeComponent(msg)}');
                      },
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38)),
                      icon: const Icon(Icons.qr_code_rounded, size: 16),
                      label: const Text('Affiche QR Réservation A4'),
                      onPressed: () => printReportA4Html(
                        'Affiche QR Booking Direct',
                        _buildDirectBookingPosterHtml(url),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Right: Settings Form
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
                  const Text('Configuration Portail Client & Booking Direct',
                      style: TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 14.5)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _taglineCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Slogan Page de Réservation',
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _wifiSsidCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Nom Wi-Fi (SSID)',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _wifiPassCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Mot de passe Wi-Fi',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _breakfastCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Horaires Petit-Déjeuner',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _depositCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Acompte demandé (%)',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _waCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Numéro WhatsApp Réception',
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    icon: const Icon(Icons.save_rounded, size: 16),
                    label: const Text('Enregistrer & Synchroniser Portail'),
                    onPressed: () {
                      _hotel.updateDirectBookingSettings(
                        _hotel.directBookingSettings.copyWith(
                          tagline: _taglineCtrl.text.trim(),
                          wifiSsid: _wifiSsidCtrl.text.trim(),
                          wifiPassword: _wifiPassCtrl.text.trim(),
                          breakfastHours: _breakfastCtrl.text.trim(),
                          whatsappNumber: _waCtrl.text.trim(),
                          depositPct:
                              double.tryParse(_depositCtrl.text.trim()) ?? 30,
                        ),
                      );
                      _toast('✅ Paramètres Booking Direct & QR Portail enregistrés.');
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRoomQrGridTab(PosPalette p) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: GridView.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 280,
          childAspectRatio: 1.55,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
        ),
        itemCount: _hotel.rooms.length,
        itemBuilder: (_, idx) {
          final rm = _hotel.rooms[idx];
          final rt = _hotel.roomTypeById(rm.roomTypeId);
          final url = _hotel.guestPortalRoomUrl(rm.number);
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _gold.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.qr_code_2_rounded, color: _gold),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('Chambre ${rm.number}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14)),
                    ),
                    Text(rm.floor,
                        style: TextStyle(fontSize: 10.5, color: p.textMuted)),
                  ],
                ),
                Text(rt?.name ?? '',
                    style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                const Spacer(),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.open_in_new_rounded, size: 14),
                        label: const Text('Tester',
                            style: TextStyle(fontSize: 11)),
                        onPressed: () => openExternalUrl(url),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.print_rounded, size: 14),
                        label: const Text('Chevalet QR',
                            style: TextStyle(fontSize: 11)),
                        onPressed: () => printReportA4Html(
                          'QR Chambre ${rm.number}',
                          _buildRoomQrPosterHtml(rm.number, url),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildGuestRequestsInboxTab(PosPalette p) {
    final staffName = widget.store.currentStaff?.name ?? 'Réception';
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
          Row(
            children: [
              Expanded(
                child: Text(
                  'Boîte de Réception Demandes QR (${_hotel.guestPortalRequests.length})',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 14.5),
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.add_alert_rounded, size: 15),
                label: const Text('Simuler Demande QR'),
                onPressed: () {
                  final rm = _hotel.rooms.isNotEmpty
                      ? _hotel.rooms.first.number
                      : '101';
                  _hotel.addGuestPortalRequest(
                    roomNumber: rm,
                    category: 'HOUSEKEEPING',
                    title: 'Serviettes supplémentaires & 2 bouteilles d\'eau',
                    details: 'Envoyé depuis le QR Code Chambre $rm',
                  );
                  _toast('🔔 Nouvelle demande QR ajoutée (Ch. $rm).');
                },
              ),
            ],
          ),
          const Divider(height: 16),
          Expanded(
            child: _hotel.guestPortalRequests.isEmpty
                ? Center(
                    child: Text(
                      'Aucune demande client QR pour le moment.\nDès qu\'un client scanne le QR Code de sa chambre, sa demande apparaît ici !',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: _hotel.guestPortalRequests.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final r = _hotel.guestPortalRequests[idx];
                      final stColor = r.status == 'DONE'
                          ? _teal
                          : (r.status == 'IN_PROGRESS'
                              ? Colors.amber
                              : Colors.redAccent);
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: r.status == 'NEW'
                                  ? Colors.redAccent.withValues(alpha: 0.6)
                                  : p.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: stColor.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text('Ch. ${r.roomNumber}',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: stColor)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${r.category} · ${r.title}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13)),
                                  Text(
                                    '${r.createdAt}${r.guestName.isNotEmpty ? " · ${r.guestName}" : ""}${r.details.isNotEmpty ? " · ${r.details}" : ""}',
                                    style: TextStyle(
                                        fontSize: 11.5, color: p.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            if (r.status == 'NEW')
                              FilledButton.tonal(
                                onPressed: () => _hotel.updateGuestRequestStatus(
                                    r.id, 'IN_PROGRESS',
                                    handledBy: staffName),
                                child: const Text('Prendre en charge'),
                              ),
                            if (r.status != 'DONE') ...[
                              const SizedBox(width: 6),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                    backgroundColor: _teal),
                                onPressed: () => _hotel.updateGuestRequestStatus(
                                    r.id, 'DONE',
                                    handledBy: staffName),
                                child: const Text('Terminé ✓'),
                              ),
                            ] else
                              const Chip(label: Text('Terminé ✓')),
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
