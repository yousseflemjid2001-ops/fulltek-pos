import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/hotel_models.dart';
import '../services/export_helper.dart';
import '../services/hotel_store.dart';
import '../services/web_file_picker.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// Full·Tek Hotel — Sprint 3 : Gouvernance (Housekeeping Pro : Task Sheets,
/// Départ vs Recouche, DND, Minibar chambre), Maintenance GMAO (Tickets Panne + Photo + OOO/OOS)
/// & Registre Objets Trouvés (Lost & Found).
class HotelHousekeepingProView extends StatefulWidget {
  final PosStore store;
  final int initialTab;
  const HotelHousekeepingProView({
    super.key,
    required this.store,
    this.initialTab = 0,
  });

  @override
  State<HotelHousekeepingProView> createState() =>
      _HotelHousekeepingProViewState();
}

class _HotelHousekeepingProViewState extends State<HotelHousekeepingProView> {
  static const _gold = Color(0xFFD4AF37);
  static const _teal = Color(0xFF0D9488);

  late final HotelStore _hotel;
  late int _tab;
  String _floorFilter = 'ALL';
  String _statusFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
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

  Color _hkColor(String st) {
    switch (st) {
      case 'PROPRE':
        return const Color(0xFF059669);
      case 'SALE':
        return Colors.redAccent;
      case 'EN_COURS':
        return const Color(0xFF2563EB);
      case 'A_INSPECTER':
        return const Color(0xFFD97706);
      case 'OOO':
        return Colors.blueGrey;
      default:
        return Colors.grey;
    }
  }

  String _hkLabel(String st) {
    switch (st) {
      case 'PROPRE':
        return 'Propre';
      case 'SALE':
        return 'Sale';
      case 'EN_COURS':
        return 'En nettoyage';
      case 'A_INSPECTER':
        return 'À inspecter';
      case 'OOO':
        return 'Hors-Service (OOO)';
      default:
        return st;
    }
  }

  String _roomServiceType(HotelRoom rm) {
    final inHouse = _hotel.reservations
        .where((r) => r.isInHouse && r.roomId == rm.id)
        .firstOrNull;
    if (inHouse != null) {
      if (inHouse.checkOutDate == _hotel.businessDate) return 'Départ (Checkout)';
      return 'Recouche (Stayover)';
    }
    final arrival = _hotel.arrivalsToday
        .where((r) => r.roomId == rm.id)
        .firstOrNull;
    if (arrival != null) return 'Arrivée prévue';
    return 'Libre';
  }

  // ==================== DIALOGS ====================

  Future<void> _openAutoAssignDialog() async {
    final ctrl = TextEditingController(text: 'Fatima, Mariem, Aïssata');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.assignment_ind_rounded, color: _gold),
            SizedBox(width: 8),
            Text('Répartition Automatique Étages',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'Femmes de chambre (séparées par des virgules)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              final names = ctrl.text.split(',');
              final n = _hotel.bulkAutoAssignHousekeeping(names);
              Navigator.of(ctx).pop();
              _toast('$n chambre(s) répartie(s) sur les feuilles de tâches.');
            },
            child: const Text('Répartir'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openRoomMinibarDialog(HotelRoom rm) async {
    const presets = [
      ('Eau minérale 50cl', 200.0),
      ('Soda / Coca-Cola', 300.0),
      ('Jus de fruit frais', 450.0),
      ('Café Nespresso', 350.0),
      ('Chocolat / Snack', 500.0),
      ('Amandes / Noix', 600.0),
    ];
    final customLbl = TextEditingController();
    final customAmt = TextEditingController(text: '300');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.kitchen_rounded, color: _teal),
            const SizedBox(width: 8),
            Text('Minibar Chambre ${rm.number} (Report sur Folio)',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: presets.map((item) {
                  return ActionChip(
                    label: Text(
                      '${item.$1} (${item.$2.toStringAsFixed(0)} MRU)',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () {
                      final err = _hotel.postRoomMinibarFromHousekeeping(
                        roomId: rm.id,
                        itemLabel: item.$1,
                        amountMru: item.$2,
                      );
                      _toast(err ??
                          'Minibar "${item.$1}" facturé sur Folio Ch. ${rm.number}.');
                    },
                  );
                }).toList(),
              ),
              const Divider(height: 18),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: customLbl,
                      decoration: const InputDecoration(
                          labelText: 'Autre article Minibar',
                          isDense: true,
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: customAmt,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'MRU',
                          isDense: true,
                          border: OutlineInputBorder()),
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
              child: const Text('Fermer')),
          FilledButton(
            onPressed: () {
              final lbl = customLbl.text.trim();
              final amt = double.tryParse(customAmt.text.trim()) ?? 0;
              if (lbl.isEmpty || amt <= 0) return;
              final err = _hotel.postRoomMinibarFromHousekeeping(
                roomId: rm.id,
                itemLabel: lbl,
                amountMru: amt,
              );
              Navigator.of(ctx).pop();
              _toast(err ?? 'Minibar "$lbl" facturé sur Folio Ch. ${rm.number}.');
            },
            child: const Text('Poster article libre'),
          ),
        ],
      ),
    );
    customLbl.dispose();
    customAmt.dispose();
  }

  Future<void> _openNewMaintenanceDialog() async {
    if (_hotel.rooms.isEmpty) return;
    String roomId = _hotel.rooms.first.id;
    String category = 'CLIMATISATION';
    String priority = 'HAUTE';
    String blockMode = 'NONE';
    String photoUrl = '';
    final descCtrl = TextEditingController();
    final techCtrl = TextEditingController(text: 'Technicien Maintenance');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Uint8List? photoBytes;
          if (photoUrl.contains('base64,')) {
            try {
              photoBytes = base64Decode(photoUrl.split('base64,').last);
            } catch (_) {}
          }
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.build_rounded, color: Colors.orange),
                SizedBox(width: 8),
                Text('Nouveau Ticket Maintenance / Panne',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
              ],
            ),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: roomId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Chambre',
                                isDense: true,
                                border: OutlineInputBorder()),
                            items: _hotel.rooms
                                .map((r) => DropdownMenuItem(
                                    value: r.id,
                                    child: Text('Ch. ${r.number} (${r.floor})')))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => roomId = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: category,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Catégorie',
                                isDense: true,
                                border: OutlineInputBorder()),
                            items: const [
                              DropdownMenuItem(
                                  value: 'CLIMATISATION',
                                  child: Text('Climatisation')),
                              DropdownMenuItem(
                                  value: 'PLOMBERIE', child: Text('Plomberie')),
                              DropdownMenuItem(
                                  value: 'ELECTRICITE',
                                  child: Text('Électricité')),
                              DropdownMenuItem(
                                  value: 'TV_WIFI', child: Text('TV / Wi-Fi')),
                              DropdownMenuItem(
                                  value: 'SERRURE', child: Text('Serrure')),
                              DropdownMenuItem(
                                  value: 'MOBILIER', child: Text('Mobilier')),
                            ],
                            onChanged: (v) {
                              if (v != null) setD(() => category = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: priority,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Priorité',
                                isDense: true,
                                border: OutlineInputBorder()),
                            items: const [
                              DropdownMenuItem(
                                  value: 'CRITIQUE', child: Text('Critique')),
                              DropdownMenuItem(
                                  value: 'HAUTE', child: Text('Haute')),
                              DropdownMenuItem(
                                  value: 'NORMALE', child: Text('Normale')),
                            ],
                            onChanged: (v) {
                              if (v != null) setD(() => priority = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: blockMode,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Blocage Chambre',
                                isDense: true,
                                border: OutlineInputBorder()),
                            items: const [
                              DropdownMenuItem(
                                  value: 'NONE', child: Text('Aucun blocage')),
                              DropdownMenuItem(
                                  value: 'OOS',
                                  child: Text('OOS (Temporaire)')),
                              DropdownMenuItem(
                                  value: 'OOO',
                                  child: Text('OOO (Hors-Service / Hors RevPAR)')),
                            ],
                            onChanged: (v) {
                              if (v != null) setD(() => blockMode = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: descCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Description de la panne *',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: techCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Technicien assigné',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.camera_alt_outlined, size: 16),
                          label: Text(
                              photoBytes != null ? 'Changer Photo' : 'Photo Panne'),
                          onPressed: () async {
                            final picked = await pickLogoImageDataUrl(
                                maxBytes: 800000);
                            if (picked != null && picked.isNotEmpty) {
                              setD(() => photoUrl = picked);
                            }
                          },
                        ),
                      ],
                    ),
                    if (photoBytes != null) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(photoBytes,
                            height: 110, fit: BoxFit.contain),
                      ),
                    ],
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
                label: const Text('Créer Ticket'),
                onPressed: () {
                  if (descCtrl.text.trim().isEmpty) return;
                  final t = _hotel.createMaintenanceTicket(
                    roomId: roomId,
                    category: category,
                    priority: priority,
                    description: descCtrl.text.trim(),
                    photoDataUrl: photoUrl,
                    assignedTech: techCtrl.text.trim(),
                    blockMode: blockMode,
                  );
                  Navigator.of(ctx).pop();
                  _toast(
                      'Ticket ${t.code} créé${blockMode == "OOO" ? " — Ch. ${t.roomNumber} basculée OOO" : ""}.');
                },
              ),
            ],
          );
        },
      ),
    );
    descCtrl.dispose();
    techCtrl.dispose();
  }

  Future<void> _openNewLostFoundDialog() async {
    final rmCtrl = TextEditingController(
        text: _hotel.rooms.isNotEmpty ? _hotel.rooms.first.number : '101');
    final descCtrl = TextEditingController();
    final foundByCtrl = TextEditingController(text: 'Gouvernante');
    final locCtrl = TextEditingController(text: 'Coffre Réception');
    String photoUrl = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Uint8List? photoBytes;
          if (photoUrl.contains('base64,')) {
            try {
              photoBytes = base64Decode(photoUrl.split('base64,').last);
            } catch (_) {}
          }
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.inventory_2_rounded, color: _gold),
                SizedBox(width: 8),
                Text('Déclarer un Objet Trouvé (Lost & Found)',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
              ],
            ),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: rmCtrl,
                          decoration: const InputDecoration(
                              labelText: 'N° Chambre *',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: foundByCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Trouvé par',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Description de l\'objet *',
                        hintText: 'ex: Chargeur iPhone, Passeport, Montre...',
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: locCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Lieu de stockage',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.camera_alt_outlined, size: 16),
                        label: const Text('Photo'),
                        onPressed: () async {
                          final picked =
                              await pickLogoImageDataUrl(maxBytes: 800000);
                          if (picked != null && picked.isNotEmpty) {
                            setD(() => photoUrl = picked);
                          }
                        },
                      ),
                    ],
                  ),
                  if (photoBytes != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(photoBytes,
                          height: 100, fit: BoxFit.contain),
                    ),
                  ],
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
                  if (descCtrl.text.trim().isEmpty) return;
                  final item = _hotel.addLostFoundItem(
                    roomNumber: rmCtrl.text.trim(),
                    description: descCtrl.text.trim(),
                    foundBy: foundByCtrl.text.trim(),
                    photoDataUrl: photoUrl,
                    storageLocation: locCtrl.text.trim(),
                  );
                  Navigator.of(ctx).pop();
                  _toast('Objet ${item.code} enregistré au registre Lost & Found.');
                },
                child: const Text('Enregistrer'),
              ),
            ],
          );
        },
      ),
    );
    rmCtrl.dispose();
    descCtrl.dispose();
    foundByCtrl.dispose();
    locCtrl.dispose();
  }

  String _buildTaskSheetHtml() {
    final rows = _hotel.rooms.map((rm) {
      return '''
<tr>
  <td style="border:1px solid #cbd5e1;padding:6px;font-weight:800;">Ch. ${rm.number}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${rm.floor}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${_roomServiceType(rm)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;font-weight:700;">${_hkLabel(rm.housekeepingStatus)}${rm.doNotDisturb ? " (DND)" : ""}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${rm.assignedHousekeeper.isEmpty ? "—" : rm.assignedHousekeeper}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">[ ] Fait &nbsp; [ ] Inspecté</td>
</tr>''';
    }).join('\n');
    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;">
  <h2 style="margin:0 0 6px;">FEUILLE DE TRAVAIL GOUVERNANCE — ${widget.store.tenantName}</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:12px;">Date : ${_hotel.businessDate} · Total chambres : ${_hotel.rooms.length}</div>
  <table style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead>
      <tr style="background:#0a1426;color:#fff;">
        <th style="padding:6px;border:1px solid #0a1426;">Chambre</th>
        <th style="padding:6px;border:1px solid #0a1426;">Étage</th>
        <th style="padding:6px;border:1px solid #0a1426;">Type Ménage</th>
        <th style="padding:6px;border:1px solid #0a1426;">Statut Actuel</th>
        <th style="padding:6px;border:1px solid #0a1426;">Femme de Chambre</th>
        <th style="padding:6px;border:1px solid #0a1426;">Contrôle</th>
      </tr>
    </thead>
    <tbody>$rows</tbody>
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
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    selected: _tab == 0,
                    avatar: const Icon(Icons.cleaning_services_rounded, size: 16),
                    label: Text('Gouvernance & Étages (${_hotel.rooms.length})'),
                    onSelected: (_) => setState(() => _tab = 0),
                  ),
                  ChoiceChip(
                    selected: _tab == 1,
                    avatar: const Icon(Icons.build_rounded, size: 16),
                    label: Text(
                        'Maintenance OOO/OOS (${_hotel.openMaintenanceCount} ouverts)'),
                    onSelected: (_) => setState(() => _tab = 1),
                  ),
                  ChoiceChip(
                    selected: _tab == 2,
                    avatar: const Icon(Icons.inventory_2_rounded, size: 16),
                    label: Text(
                        'Objets Trouvés (${_hotel.lostFoundItems.length})'),
                    onSelected: (_) => setState(() => _tab = 2),
                  ),
                ],
              ),
              if (_tab == 0)
                Wrap(
                  spacing: 6,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.assignment_ind_rounded, size: 15),
                      label: const Text('Répartition Auto'),
                      onPressed: _openAutoAssignDialog,
                    ),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.print_rounded, size: 15),
                      label: const Text('Feuille Étages PDF'),
                      onPressed: () => printReportA4Html(
                        'Feuille Gouvernance ${_hotel.businessDate}',
                        _buildTaskSheetHtml(),
                      ),
                    ),
                  ],
                )
              else if (_tab == 1)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: Colors.orange,
                      foregroundColor: Colors.white),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Nouveau Ticket Panne'),
                  onPressed: _openNewMaintenanceDialog,
                )
              else
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: _gold,
                      foregroundColor: const Color(0xFF0A1426)),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Déclarer Objet Trouvé',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                  onPressed: _openNewLostFoundDialog,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (_tab) {
              0 => _buildHousekeepingBoard(p),
              1 => _buildMaintenanceTab(p),
              _ => _buildLostFoundTab(p),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHousekeepingBoard(PosPalette p) {
    final floors = <String>{'ALL', ..._hotel.rooms.map((r) => r.floor)}.toList();
    final filtered = _hotel.rooms.where((rm) {
      if (_floorFilter != 'ALL' && rm.floor != _floorFilter) return false;
      if (_statusFilter != 'ALL' && rm.housekeepingStatus != _statusFilter) {
        return false;
      }
      return true;
    }).toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final st in const [
                ('ALL', 'Toutes'),
                ('SALE', 'Sales'),
                ('EN_COURS', 'En nettoyage'),
                ('A_INSPECTER', 'À inspecter'),
                ('PROPRE', 'Propres'),
                ('OOO', 'Hors-Service (OOO)'),
              ])
                ChoiceChip(
                  selected: _statusFilter == st.$1,
                  label: Text(st.$2, style: const TextStyle(fontSize: 11.5)),
                  onSelected: (_) => setState(() => _statusFilter = st.$1),
                ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: floors.contains(_floorFilter) ? _floorFilter : 'ALL',
                underline: const SizedBox.shrink(),
                items: floors
                    .map((f) => DropdownMenuItem(
                          value: f,
                          child: Text(f == 'ALL' ? 'Tous étages' : f,
                              style: const TextStyle(fontSize: 12)),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _floorFilter = v ?? 'ALL'),
              ),
            ],
          ),
          const Divider(height: 14),
          Expanded(
            child: ListView.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final rm = filtered[idx];
                final c = _hkColor(rm.housekeepingStatus);
                final svc = _roomServiceType(rm);
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.withValues(alpha: 0.4)),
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
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: c.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Ch. ${rm.number} · ${_hkLabel(rm.housekeepingStatus)}',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                      color: c),
                                ),
                              ),
                              Text('${rm.floor} · $svc',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5)),
                              if (rm.doNotDisturb)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.purple.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: const Text('DND — NE PAS DÉRANGER',
                                      style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.purpleAccent)),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Agent assigné : ${rm.assignedHousekeeper.isEmpty ? "Non assigné" : rm.assignedHousekeeper}${rm.note.isNotEmpty ? " · Note : ${rm.note}" : ""}',
                            style: TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final st in const [
                            ('SALE', 'Sale'),
                            ('EN_COURS', 'En cours'),
                            ('A_INSPECTER', 'Inspecter'),
                            ('PROPRE', 'Propre'),
                          ])
                            ChoiceChip(
                              selected: rm.housekeepingStatus == st.$1,
                              label: Text(st.$2,
                                  style: const TextStyle(fontSize: 11)),
                              onSelected: (_) =>
                                  _hotel.updateHousekeeping(rm.id, st.$1),
                            ),
                          OutlinedButton.icon(
                            icon: Icon(
                              rm.doNotDisturb
                                  ? Icons.do_not_disturb_on_rounded
                                  : Icons.do_not_disturb_off_outlined,
                              size: 15,
                            ),
                            label: const Text('DND',
                                style: TextStyle(fontSize: 11)),
                            onPressed: () => _hotel.assignHousekeeper(
                              rm.id,
                              doNotDisturb: !rm.doNotDisturb,
                            ),
                          ),
                          FilledButton.tonalIcon(
                            icon: const Icon(Icons.kitchen_rounded, size: 15),
                            label: const Text('Minibar',
                                style: TextStyle(fontSize: 11)),
                            onPressed: () => _openRoomMinibarDialog(rm),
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

  Widget _buildMaintenanceTab(PosPalette p) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: _hotel.maintenanceTickets.isEmpty
          ? Center(
              child: Text(
                'Aucun ticket de maintenance actif.\nCréez un ticket panne avec photo et blocage OOO/OOS si nécessaire.',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textMuted),
              ),
            )
          : ListView.separated(
              itemCount: _hotel.maintenanceTickets.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final t = _hotel.maintenanceTickets[idx];
                final isRes = t.status == 'RESOLVED';
                final col = isRes
                    ? _teal
                    : (t.priority == 'CRITIQUE'
                        ? Colors.redAccent
                        : Colors.orange);
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: col.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.build_circle_rounded, color: col, size: 28),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${t.code} · Ch. ${t.roomNumber} · ${t.category} (${t.priority})${t.blockMode != "NONE" ? " · ${t.blockMode}" : ""}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 13),
                            ),
                            Text(t.description,
                                style: const TextStyle(fontSize: 12)),
                            Text(
                              'Créé : ${t.createdAt} · Technicien : ${t.assignedTech.isEmpty ? "—" : t.assignedTech}',
                              style:
                                  TextStyle(fontSize: 11, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                      if (!isRes) ...[
                        if (t.status == 'OPEN')
                          OutlinedButton(
                            onPressed: () => _hotel
                                .updateMaintenanceTicketStatus(t.id, 'IN_PROGRESS'),
                            child: const Text('En cours'),
                          ),
                        const SizedBox(width: 6),
                        FilledButton(
                          style:
                              FilledButton.styleFrom(backgroundColor: _teal),
                          onPressed: () {
                            _hotel.updateMaintenanceTicketStatus(
                                t.id, 'RESOLVED');
                            _toast(
                                'Ticket ${t.code} résolu${t.blockMode == "OOO" ? " — Ch. ${t.roomNumber} repassée SALE pour ménage" : ""}.');
                          },
                          child: const Text('Clôturer / Résolu'),
                        ),
                      ] else
                        const Chip(label: Text('Résolu')),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildLostFoundTab(PosPalette p) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: _hotel.lostFoundItems.isEmpty
          ? Center(
              child: Text(
                'Aucun objet trouvé enregistré.\nDéclarez tout objet oublié en chambre pour notifier le client en 1 clic.',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textMuted),
              ),
            )
          : ListView.separated(
              itemCount: _hotel.lostFoundItems.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final item = _hotel.lostFoundItems[idx];
                final digits =
                    item.guestPhone.replaceAll(RegExp(r'\D'), '');
                final fullPhone = digits.length == 8 ? '222$digits' : digits;
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.inventory_2_rounded,
                          color: _gold, size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${item.code} · Ch. ${item.roomNumber} · ${item.description}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 13),
                            ),
                            Text(
                              'Date : ${item.date} · Stockage : ${item.storageLocation} · Client lié : ${item.guestName.isEmpty ? "Inconnu" : item.guestName} · Statut : ${item.status}',
                              style:
                                  TextStyle(fontSize: 11.5, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                      if (fullPhone.isNotEmpty && item.status != 'RESTITUE')
                        OutlinedButton.icon(
                          icon: const Icon(Icons.chat_rounded, size: 15),
                          label: const Text('WhatsApp Client'),
                          onPressed: () {
                            final msg =
                                'Bonjour ${item.guestName}, notre équipe de ${widget.store.tenantName} a retrouvé un objet (${item.description}) dans votre chambre ${item.roomNumber}. Il est conservé en sécurité au ${item.storageLocation}.';
                            _hotel.updateLostFoundStatus(item.id, 'CONTACTE');
                            openExternalUrl(
                                'https://wa.me/$fullPhone?text=${Uri.encodeComponent(msg)}');
                          },
                        ),
                      const SizedBox(width: 6),
                      if (item.status != 'RESTITUE')
                        FilledButton(
                          style:
                              FilledButton.styleFrom(backgroundColor: _teal),
                          onPressed: () =>
                              _hotel.updateLostFoundStatus(item.id, 'RESTITUE'),
                          child: const Text('Restitué'),
                        )
                      else
                        const Chip(label: Text('Restitué')),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
