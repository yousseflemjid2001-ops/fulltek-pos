import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/local_storage.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/touch_numpad.dart';
import 'shift_handover_dialog.dart';

class FloorPlanView extends StatefulWidget {
  final PosStore store;
  final VoidCallback onTableSelected;

  const FloorPlanView({
    super.key,
    required this.store,
    required this.onTableSelected,
  });

  @override
  State<FloorPlanView> createState() => _FloorPlanViewState();
}

class _FloorPlanViewState extends State<FloorPlanView> {
  String _selectedZoneId = 'all';
  bool _visualMapMode = true;
  bool _is3dFloorMode = false;
  bool _editLayoutMode = false;
  final Map<String, Offset> _dragOverrides = {};
  Timer? _chronoTimer;

  @override
  void initState() {
    super.initState();
    _is3dFloorMode = localStorageRead('fulltek_floor_3d_mode_v1') == 'true';
    _chronoTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _chronoTimer?.cancel();
    super.dispose();
  }

  String _formatHm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  String _formatChrono(DateTime since) {
    final diff = DateTime.now().difference(since);
    final mins = diff.inMinutes < 0 ? 0 : diff.inMinutes;
    if (mins < 60) return '${mins}m';
    final h = mins ~/ 60;
    final m = mins % 60;
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  Future<void> _openNewReservationDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: '+222 ');
    final timeCtrl = TextEditingController(text: '21:00');
    final arbounCtrl = TextEditingController(text: '1500');
    String selectedTableId = widget.store.tables.last.id;
    int guests = 6;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.store.i18n.t('new_reservation')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nom client / Famille'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(labelText: 'Téléphone'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: selectedTableId,
                  decoration: const InputDecoration(labelText: 'Table / Khaima'),
                  items: widget.store.tables
                      .map((t) => DropdownMenuItem(
                            value: t.id,
                            child: Text('${t.code} (${t.capacity} places)'),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setD(() => selectedTableId = v);
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: timeCtrl,
                        decoration: const InputDecoration(labelText: 'Heure'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: arbounCtrl,
                        keyboardType: TextInputType.number,
                        onTap: () => showTouchNumpad(
                          context: ctx,
                          controller: arbounCtrl,
                          title: widget.store.i18n.t('arboun'),
                          showQuickBills: true,
                        ),
                        decoration: InputDecoration(
                          labelText: widget.store.i18n.t('arboun'),
                          suffixText: 'MRU',
                          suffixIcon:
                              const Icon(Icons.dialpad_rounded, size: 19),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(widget.store.i18n.t('cancel')),
            ),
            ElevatedButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                widget.store.addVipReservation(
                  customerName: nameCtrl.text,
                  phone: phoneCtrl.text,
                  tableId: selectedTableId,
                  guests: guests,
                  timeSlot: timeCtrl.text,
                  arbounMru: double.tryParse(arbounCtrl.text.trim()) ?? 0,
                );
                Navigator.of(ctx).pop(true);
              },
              child: Text(widget.store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    timeCtrl.dispose();
    arbounCtrl.dispose();
    if (created == true && mounted) setState(() {});
  }

  Future<void> _openTransferMergeDialog() async {
    final store = widget.store;
    final occupied = store.tables
        .where((t) =>
            t.activeOrderId != null &&
            store.orderForTable(t.id) != null)
        .toList();
    if (occupied.isEmpty) return;

    String fromId = occupied.first.id;
    String toId = store.tables.firstWhere((t) => t.id != fromId).id;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final targetTable = store.tables.firstWhere((t) => t.id == toId);
          final isMerge = targetTable.activeOrderId != null &&
              store.orderForTable(targetTable.id) != null;
          return AlertDialog(
            title: const Text('Transférer ou Fusionner une table'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  key: const Key('transfer_from_dropdown'),
                  initialValue: fromId,
                  decoration: const InputDecoration(labelText: 'Table source (occupée)'),
                  items: occupied
                      .map((t) => DropdownMenuItem(
                            value: t.id,
                            child: Text(t.code),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setD(() {
                        fromId = v;
                        if (toId == fromId) {
                          toId = store.tables
                              .firstWhere((t) => t.id != fromId)
                              .id;
                        }
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('transfer_to_dropdown'),
                  initialValue: toId,
                  decoration: const InputDecoration(labelText: 'Table destination'),
                  items: store.tables
                      .where((t) => t.id != fromId)
                      .map((t) {
                        final occ = store.orderForTable(t.id) != null;
                        return DropdownMenuItem(
                          value: t.id,
                          child: Text('${t.code} (${occ ? "Occupée → Fusion" : "Libre → Transfert"})'),
                        );
                      })
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setD(() => toId = v);
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(store.i18n.t('cancel')),
              ),
              ElevatedButton.icon(
                key: const Key('confirm_transfer_merge_btn'),
                onPressed: () {
                  final ok = isMerge
                      ? store.mergeTables(fromId, toId)
                      : store.transferTable(fromId, toId);
                  Navigator.of(ctx).pop();
                  if (ok && mounted) {
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(isMerge
                            ? 'Tables fusionnées avec succès.'
                            : 'Table transférée avec succès.'),
                      ),
                    );
                  }
                },
                icon: Icon(isMerge ? Icons.merge_type_rounded : Icons.swap_horiz_rounded),
                label: Text(isMerge ? 'Fusionner' : 'Transférer'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openNewZoneDialog() async {
    final store = widget.store;
    final frCtrl = TextEditingController();
    final arCtrl = TextEditingController();
    bool isVip = false;
    bool isSaving = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Nouvelle zone de salle'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(err!,
                      style: const TextStyle(color: Colors.redAccent)),
                ),
              TextField(
                key: const Key('new_zone_name_input'),
                controller: frCtrl,
                enabled: !isSaving,
                decoration: const InputDecoration(
                    labelText: 'Nom de la zone (Français) *',
                    hintText: 'Ex: Étage, Jardin, Salon VIP...'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: arCtrl,
                enabled: !isSaving,
                decoration:
                    const InputDecoration(labelText: 'Nom (Arabe / عربي)'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Zone VIP / Khaima'),
                value: isVip,
                onChanged: isSaving ? null : (v) => setD(() => isVip = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('save_zone_btn'),
              onPressed: isSaving
                  ? null
                  : () async {
                      setD(() {
                        isSaving = true;
                        err = null;
                      });
                      final res = await store.addDiningZone(
                        nameFr: frCtrl.text,
                        nameAr: arCtrl.text,
                        isVip: isVip,
                      );
                      if (res != null) {
                        if (ctx.mounted) {
                          setD(() {
                            isSaving = false;
                            err = res;
                          });
                        }
                        return;
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    frCtrl.dispose();
    arCtrl.dispose();
    if (mounted) setState(() {});
  }

  Future<void> _openEditZoneDialog(DiningZone zone) async {
    final store = widget.store;
    final frCtrl = TextEditingController(text: zone.nameFr);
    final arCtrl = TextEditingController(text: zone.nameAr);
    bool isVip = zone.isVip;
    bool isSaving = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Modifier la zone « ${zone.nameFr} »'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!,
                        style: const TextStyle(color: Colors.redAccent)),
                  ),
                TextField(
                  key: const Key('edit_zone_name_input'),
                  controller: frCtrl,
                  enabled: !isSaving,
                  decoration: const InputDecoration(
                    labelText: 'Nom de la zone (Français) *',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: arCtrl,
                  enabled: !isSaving,
                  decoration:
                      const InputDecoration(labelText: 'Nom (Arabe / عربي)'),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Zone VIP / Khaima'),
                  value: isVip,
                  onChanged: isSaving ? null : (v) => setD(() => isVip = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('confirm_edit_zone_btn'),
              onPressed: isSaving
                  ? null
                  : () async {
                      setD(() {
                        isSaving = true;
                        err = null;
                      });
                      final res = await store.renameDiningZone(
                        zoneId: zone.id,
                        nameFr: frCtrl.text,
                        nameAr: arCtrl.text,
                        isVip: isVip,
                      );
                      if (res != null) {
                        if (ctx.mounted) {
                          setD(() {
                            isSaving = false;
                            err = res;
                          });
                        }
                        return;
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
              child: Text(store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    frCtrl.dispose();
    arCtrl.dispose();
    if (mounted) setState(() {});
  }

  Future<void> _openManageZonesDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    String? feedbackErr;
    String? feedbackOk;
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final seen = <String>{};
          int duplicateEmptyCount = 0;
          for (final z in store.zones) {
            if (!seen.add(z.nameFr.trim().toLowerCase())) {
              if (!store.tables.any((t) => t.zoneId == z.id)) {
                duplicateEmptyCount++;
              }
            }
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.layers_outlined, color: p.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Gérer les zones de salle',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (feedbackErr != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.danger.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.danger),
                        ),
                        child: Text(
                          feedbackErr!,
                          style: TextStyle(
                              color: p.danger,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700),
                        ),
                      ),
                    if (feedbackOk != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.success.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.success),
                        ),
                        child: Text(
                          feedbackOk!,
                          style: TextStyle(
                              color: p.success,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700),
                        ),
                      ),
                    if (duplicateEmptyCount > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: ElevatedButton.icon(
                          key: const Key('cleanup_duplicate_zones_btn'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: p.warning,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: busy
                              ? null
                              : () async {
                                  setD(() {
                                    busy = true;
                                    feedbackErr = null;
                                    feedbackOk = null;
                                  });
                                  final removed =
                                      await store.cleanupDuplicateEmptyZones();
                                  if (!store.zones
                                      .any((z) => z.id == _selectedZoneId)) {
                                    _selectedZoneId = 'all';
                                  }
                                  if (ctx.mounted) {
                                    setD(() {
                                      busy = false;
                                      feedbackOk =
                                          '$removed zone(s) doublon(s) vide(s) supprimée(s).';
                                    });
                                  }
                                },
                          icon: const Icon(Icons.cleaning_services_rounded,
                              size: 18),
                          label: Text(
                            'Nettoyer $duplicateEmptyCount doublon(s) vide(s) en 1 clic',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                    ...store.zones.map((z) {
                      final tableCount =
                          store.tables.where((t) => t.zoneId == z.id).length;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${z.isVip ? '👑 ' : ''}${z.nameFr}',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '$tableCount table(s) · ID ${z.id}',
                                    style: TextStyle(
                                        fontSize: 11.5, color: p.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              key: Key('rename_zone_btn_${z.id}'),
                              tooltip: 'Renommer / Modifier',
                              onPressed: busy
                                  ? null
                                  : () async {
                                      await _openEditZoneDialog(z);
                                      if (ctx.mounted) setD(() {});
                                    },
                              icon: Icon(Icons.edit_outlined,
                                  color: p.primary, size: 20),
                            ),
                            IconButton(
                              key: Key('delete_zone_btn_${z.id}'),
                              tooltip: 'Supprimer cette zone',
                              onPressed: busy
                                  ? null
                                  : () async {
                                      final confirm = await showDialog<bool>(
                                        context: ctx,
                                        builder: (c2) => AlertDialog(
                                          title: const Text(
                                              'Supprimer la zone ?'),
                                          content: Text(
                                            'Confirmez-vous la suppression de la zone « ${z.nameFr} » ($tableCount table(s)) ?',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.of(c2).pop(false),
                                              child: Text(
                                                  store.i18n.t('cancel')),
                                            ),
                                            ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor:
                                                    Colors.redAccent,
                                                foregroundColor: Colors.white,
                                              ),
                                              onPressed: () =>
                                                  Navigator.of(c2).pop(true),
                                              child: const Text('Supprimer'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirm != true) return;
                                      setD(() {
                                        busy = true;
                                        feedbackErr = null;
                                        feedbackOk = null;
                                      });
                                      final err =
                                          await store.deleteDiningZone(z.id);
                                      if (_selectedZoneId == z.id) {
                                        _selectedZoneId = 'all';
                                      }
                                      if (ctx.mounted) {
                                        setD(() {
                                          busy = false;
                                          feedbackErr = err;
                                          if (err == null) {
                                            feedbackOk =
                                                'Zone « ${z.nameFr} » supprimée.';
                                          }
                                        });
                                      }
                                    },
                              icon: Icon(Icons.delete_outline_rounded,
                                  color: p.danger, size: 20),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
            actions: [
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  await _openNewZoneDialog();
                },
                icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                label: const Text('+ Nouvelle zone'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openTableDialog({DiningTable? existing}) async {
    final store = widget.store;
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final capCtrl =
        TextEditingController(text: '${existing?.capacity ?? 4}');
    String zoneId = existing?.zoneId ??
        (store.zones.isNotEmpty ? store.zones.first.id : 'salle');
    if (!store.zones.any((z) => z.id == zoneId) && store.zones.isNotEmpty) {
      zoneId = store.zones.first.id;
    }
    TableShape shape = existing?.shape ?? TableShape.square;
    String? err;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null
              ? 'Nouvelle table'
              : 'Modifier table ${existing.code}'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isSaving) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 8),
                  ],
                  if (err != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(err!,
                          style: const TextStyle(color: Colors.redAccent)),
                    ),
                  TextField(
                    key: const Key('table_code_input'),
                    controller: codeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Numéro / Code table *',
                      hintText: 'Ex: T7, VIP-4, TER-5...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('table_capacity_input'),
                    controller: capCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Nombre de places (couverts) *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (store.zones.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: zoneId,
                      decoration: const InputDecoration(labelText: 'Zone'),
                      items: store.zones
                          .map((z) => DropdownMenuItem(
                                value: z.id,
                                child: Text(z.label(store.lang)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => zoneId = v);
                      },
                    ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<TableShape>(
                    initialValue: shape,
                    decoration: const InputDecoration(labelText: 'Forme'),
                    items: const [
                      DropdownMenuItem(
                          value: TableShape.square, child: Text('Carrée')),
                      DropdownMenuItem(
                          value: TableShape.round, child: Text('Ronde')),
                      DropdownMenuItem(
                          value: TableShape.khaima, child: Text('Khaima VIP')),
                    ],
                    onChanged: (v) {
                      if (v != null) setD(() => shape = v);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (existing != null)
              TextButton.icon(
                key: const Key('delete_table_btn'),
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: ctx,
                    builder: (c2) => AlertDialog(
                      title: const Row(
                        children: [
                          Icon(Icons.warning_amber_rounded,
                              color: Colors.redAccent),
                          SizedBox(width: 8),
                          Expanded(child: Text('Supprimer la table')),
                        ],
                      ),
                      content: Text(
                        'Voulez-vous vraiment supprimer la table « ${existing.code} » ?\nCette action est irréversible.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(c2).pop(false),
                          child: Text(store.i18n.t('cancel')),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => Navigator.of(c2).pop(true),
                          child: const Text('Supprimer'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true) return;
                  final res = await store.deleteDiningTable(existing.id);
                  if (res != null) {
                    setD(() => err = res);
                    return;
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                icon: const Icon(Icons.delete_outline_rounded,
                    color: Colors.redAccent, size: 18),
                label: const Text('Supprimer',
                    style: TextStyle(color: Colors.redAccent)),
              ),
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('save_table_btn'),
              onPressed: isSaving
                  ? null
                  : () async {
                      setD(() {
                        isSaving = true;
                        err = null;
                      });
                      final cap = int.tryParse(capCtrl.text.trim()) ?? 4;
                      final res = await store.saveDiningTable(
                        existingId: existing?.id,
                        code: codeCtrl.text,
                        zoneId: zoneId,
                        capacity: cap,
                        shape: shape,
                      );
                      if (res != null) {
                        if (ctx.mounted) {
                          setD(() {
                            isSaving = false;
                            err = res;
                          });
                        }
                        return;
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    capCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final i18n = store.i18n;
    final p = FullTekThemes.paletteOf(context);

    final visibleTables = store.tables
        .where((t) => _selectedZoneId == 'all' || t.zoneId == _selectedZoneId)
        .toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Zone Filter + New Reservation button
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    selected: _selectedZoneId == 'all',
                    onSelected: (_) => setState(() => _selectedZoneId = 'all'),
                    label: Text(i18n.t('floor_all')),
                  ),
                  ...store.zones.map((z) => ChoiceChip(
                        selected: _selectedZoneId == z.id,
                        onSelected: (_) =>
                            setState(() => _selectedZoneId = z.id),
                        label: Text(
                            '${z.isVip ? '👑 ' : ''}${z.label(store.lang)}'),
                      )),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (store.canCurrent(PosPermission.voidOrComp) ||
                      store.canCurrent(PosPermission.manageMenuStock)) ...[
                    OutlinedButton.icon(
                      key: const Key('add_zone_btn'),
                      onPressed: _openNewZoneDialog,
                      icon: const Icon(Icons.add_location_alt_outlined,
                          size: 17),
                      label: const Text('+ Zone'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('manage_zones_btn'),
                      onPressed: _openManageZonesDialog,
                      icon: const Icon(Icons.layers_outlined, size: 17),
                      label: const Text('⚙ Zones'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('add_table_btn'),
                      onPressed: () => _openTableDialog(),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('+ Table'),
                    ),
                  ],
                  if (store.tables.any((t) => store.orderForTable(t.id) != null))
                    OutlinedButton.icon(
                      key: const Key('open_transfer_merge_btn'),
                      onPressed: _openTransferMergeDialog,
                      icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                      label: const Text('Transférer / Fusionner'),
                    ),
                  OutlinedButton.icon(
                    key: const Key('shift_transfer_btn'),
                    onPressed: () async {
                      await showShiftHandoverDialog(context, store);
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.swap_horizontal_circle_outlined,
                        size: 18),
                    label: const Text('Transfert Service'),
                  ),
                  ElevatedButton.icon(
                    key: const Key('new_vip_res_btn'),
                    onPressed: _openNewReservationDialog,
                    icon: const Icon(Icons.event_available_rounded, size: 18),
                    label: Text(i18n.t('new_reservation')),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Active "Tables en cours" live bar (Montant, Serveur, Heure d'ouverture & Chrono occupé)
          Builder(
            builder: (context) {
              final activeTables = store.tables.where((t) {
                final o = store.orderForTable(t.id);
                return o != null && o.items.isNotEmpty;
              }).toList();
              if (activeTables.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: p.warning.withValues(alpha: 0.55), width: 1.2),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '🔥 Tables en cours (${activeTables.length}) — Touchez pour consulter ou modifier à la caisse',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: p.warning),
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: activeTables.map((t) {
                            final o = store.orderForTable(t.id)!;
                            final since = t.occupiedSince ?? o.createdAt;
                            final srv =
                                o.serverName ?? t.serverName ?? o.staffName;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  store.openOrSelectTable(t.id);
                                  widget.onTableSelected();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: p.surfaceAlt,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: p.border),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Table ${t.code}',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12.5,
                                            color: p.textPrimary),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '${o.netTotal.toStringAsFixed(0)} MRU',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12.5,
                                            color: p.primary),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '👤 $srv · 🕒 ${_formatHm(since)} · ⏱ ${_formatChrono(since)}',
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // Color Legend + Visual Plan / Grid toggle + Drag & Drop Edit Layout button
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _statusLegendChip('Libre', p.success, p),
                    _statusLegendChip('En attente / Occupée', p.warning, p),
                    _statusLegendChip('Note sortie', p.primary, p),
                    _statusLegendChip('Réservée VIP', p.vipGold, p),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const Key('floor_mode_visual_btn'),
                      selected: _visualMapMode && !_is3dFloorMode,
                      onSelected: (_) {
                        setState(() {
                          _visualMapMode = true;
                          _is3dFloorMode = false;
                        });
                        localStorageWrite('fulltek_floor_3d_mode_v1', 'false');
                      },
                      avatar: const Icon(Icons.map_outlined, size: 16),
                      label: const Text('Plan 2D',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    ChoiceChip(
                      key: const Key('floor_mode_3d_btn'),
                      selected: _visualMapMode && _is3dFloorMode,
                      selectedColor: const Color(0xFF059669),
                      onSelected: (_) {
                        setState(() {
                          _visualMapMode = true;
                          _is3dFloorMode = true;
                        });
                        localStorageWrite('fulltek_floor_3d_mode_v1', 'true');
                      },
                      avatar: Icon(
                        Icons.view_in_ar_rounded,
                        size: 16,
                        color: (_visualMapMode && _is3dFloorMode)
                            ? Colors.white
                            : const Color(0xFF059669),
                      ),
                      label: Text(
                        '🧊 Vue 3D',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: (_visualMapMode && _is3dFloorMode)
                              ? Colors.white
                              : null,
                        ),
                      ),
                    ),
                    ChoiceChip(
                      key: const Key('floor_mode_grid_btn'),
                      selected: !_visualMapMode,
                      onSelected: (_) {
                        setState(() {
                          _visualMapMode = false;
                          _is3dFloorMode = false;
                          _editLayoutMode = false;
                        });
                        localStorageWrite('fulltek_floor_3d_mode_v1', 'false');
                      },
                      avatar: const Icon(Icons.grid_view_rounded, size: 16),
                      label: const Text('Grille',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    if (_visualMapMode &&
                        (store.canCurrent(PosPermission.voidOrComp) ||
                            store.canCurrent(PosPermission.manageMenuStock)))
                      ElevatedButton.icon(
                        key: const Key('edit_floor_layout_btn'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              _editLayoutMode ? p.success : p.surfaceAlt,
                          foregroundColor:
                              _editLayoutMode ? Colors.white : p.textPrimary,
                          side: BorderSide(
                              color: _editLayoutMode ? p.success : p.border),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                        ),
                        onPressed: () => setState(
                            () => _editLayoutMode = !_editLayoutMode),
                        icon: Icon(
                          _editLayoutMode
                              ? Icons.check_rounded
                              : Icons.open_with_rounded,
                          size: 17,
                        ),
                        label: Text(
                          _editLayoutMode
                              ? 'Terminer l\'agencement'
                              : 'Déplacer les tables',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (_visualMapMode && _editLayoutMode)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.primary, width: 1.4),
              ),
              child: Row(
                children: [
                  Icon(Icons.touch_app_rounded, color: p.primary, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Mode agencement actif : glissez-déposez chaque table à sa position réelle dans votre restaurant (sauvegarde automatique).',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= 820;
                final tablesArea = _visualMapMode
                    ? _buildVisualFloorCanvas(store, visibleTables, p)
                    : _buildTablesGrid(store, visibleTables, p);
                final vipList = _buildReservationsPanel(store, p);
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 65, child: tablesArea),
                      const SizedBox(width: 16),
                      SizedBox(width: 340, child: vipList),
                    ],
                  );
                }
                return Column(
                  children: [
                    Expanded(flex: 55, child: tablesArea),
                    const SizedBox(height: 12),
                    Expanded(flex: 45, child: vipList),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTablesGrid(
      PosStore store, List<DiningTable> visibleTables, PosPalette p) {
    final i18n = store.i18n;
    return GridView.builder(
      itemCount: visibleTables.length,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 210,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.25,
      ),
      itemBuilder: (context, idx) {
        final t = visibleTables[idx];
        final order = store.orderForTable(t.id);
        final hasActiveOrder =
            (order != null && order.items.isNotEmpty) || t.arbounMru > 0;
        final effectiveStatus = (t.status == TableStatus.occupied && !hasActiveOrder)
            ? TableStatus.free
            : ((t.status == TableStatus.free && hasActiveOrder)
                ? TableStatus.occupied
                : t.status);
        final since = t.occupiedSince ?? order?.createdAt;
        final srv = order?.serverName ?? t.serverName;

        final statusColor = switch (effectiveStatus) {
          TableStatus.free => p.success,
          TableStatus.occupied => p.warning,
          TableStatus.reserved => p.vipGold,
          TableStatus.billRequested => p.primary,
        };
        final statusText = switch (effectiveStatus) {
          TableStatus.free => i18n.t('status_free'),
          TableStatus.occupied =>
              (order?.status == 'waiting_kitchen' ||
                      (order?.items.any((i) => i.sentToKitchen) ?? false))
                  ? '⏳ En attente'
                  : i18n.t('status_occupied'),
          TableStatus.reserved => i18n.t('status_reserved'),
          TableStatus.billRequested => '🧾 Note',
        };

        final shapeIcon = switch (t.shape) {
          TableShape.round => Icons.circle_outlined,
          TableShape.khaima => Icons.villa_rounded,
          TableShape.square => Icons.crop_square_rounded,
        };
        final isRound = t.shape == TableShape.round;

        return Material(
          color: effectiveStatus == TableStatus.free
              ? p.surface
              : Color.alphaBlend(
                  statusColor.withValues(alpha: 0.14), p.surface),
          borderRadius: BorderRadius.circular(isRound ? 999 : p.radius),
          child: InkWell(
            key: Key('table_card_${t.id}'),
            onTap: () {
              store.openOrSelectTable(t.id);
              widget.onTableSelected();
            },
            borderRadius: BorderRadius.circular(isRound ? 999 : p.radius),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(isRound ? 999 : p.radius),
                border: Border.all(
                  color: effectiveStatus == TableStatus.free
                      ? p.border
                      : statusColor,
                  width: effectiveStatus == TableStatus.free ? 1 : 2.2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(shapeIcon, size: 14, color: statusColor),
                          const SizedBox(width: 4),
                          Text(
                            t.code,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          statusText,
                          style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: statusColor),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '👥 ${t.guests > 0 ? t.guests : t.capacity} ${i18n.t('guests')}${hasActiveOrder && srv != null ? ' · 👤 $srv' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                  if (hasActiveOrder && since != null)
                    Text(
                      '🕒 ${_formatHm(since)} · ⏱ ${_formatChrono(since)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: p.warning,
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        (order != null && order.items.isNotEmpty)
                            ? '${order.netTotal.toStringAsFixed(0)} ${i18n.t('mru')} (${order.items.length})'
                            : '—',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: p.primary),
                      ),
                      if (store.canCurrent(PosPermission.voidOrComp) ||
                          store.canCurrent(PosPermission.manageMenuStock))
                        InkWell(
                          key: Key('edit_table_${t.id}'),
                          onTap: () => _openTableDialog(existing: t),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(Icons.edit_outlined,
                                size: 16, color: p.textMuted),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildReservationsPanel(PosStore store, PosPalette p) {
    final i18n = store.i18n;
    // Hide completed/cancelled reservations and seated ones whose table is already free
    final visibleReservations = store.reservations.where((r) {
      if (r.status == 'completed' || r.status == 'cancelled') return false;
      if (r.status == 'seated') {
        final tbl = store.tables.where((t) => t.id == r.tableId).firstOrNull;
        return tbl != null && tbl.status != TableStatus.free;
      }
      return true;
    }).toList();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.workspace_premium_rounded, color: p.vipGold, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${i18n.t('vip_reservations')} (${visibleReservations.length})',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: p.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: visibleReservations.isEmpty
                ? Center(
                    child: Text(
                      'Aucune réservation en attente.',
                      style: TextStyle(fontSize: 12.5, color: p.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: visibleReservations.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, idx) {
                      final r = visibleReservations[idx];
                      final table = store.tables.firstWhere(
                        (t) => t.id == r.tableId,
                        orElse: () => store.tables.first,
                      );
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              r.customerName,
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: p.textPrimary),
                            ),
                          ),
                          Text(
                            r.timeSlot,
                            style: TextStyle(
                                fontWeight: FontWeight.w800, color: p.vipGold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${table.code} · ${r.guests} ${i18n.t('guests')} · ${i18n.t('arboun')}: ${r.arbounMru.toStringAsFixed(0)} MRU',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                      if (r.note != null && r.note!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(r.note!,
                            style: TextStyle(fontSize: 11.5, color: p.accent)),
                      ],
                      const SizedBox(height: 8),
                      if (r.status == 'confirmed')
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                key: Key('seat_res_${r.id}'),
                                onPressed: () {
                                  store.seatReservation(r.id);
                                  widget.onTableSelected();
                                },
                                icon: const Icon(Icons.login_rounded, size: 15),
                                label: Text(i18n.t('seat_guests')),
                              ),
                            ),
                            const SizedBox(width: 6),
                            OutlinedButton(
                              key: Key('cancel_res_${r.id}'),
                              onPressed: () {
                                store.cancelReservation(r.id);
                                setState(() {});
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: p.danger,
                                side: BorderSide(color: p.danger),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                              ),
                              child: const Icon(Icons.close_rounded, size: 16),
                            ),
                          ],
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: Key('open_seated_res_${r.id}'),
                                onPressed: () {
                                  store.openOrSelectTable(r.tableId);
                                  widget.onTableSelected();
                                },
                                icon: Icon(Icons.restaurant_rounded,
                                    size: 14, color: p.primary),
                                label: const Text('Ouvrir table',
                                    style: TextStyle(fontSize: 11.5)),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 6),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            FilledButton.tonalIcon(
                              key: Key('complete_res_${r.id}'),
                              onPressed: () {
                                store.completeReservation(r.id);
                                setState(() {});
                              },
                              icon: Icon(Icons.check_circle_outline_rounded,
                                  size: 14, color: p.success),
                              label: const Text('Terminer',
                                  style: TextStyle(fontSize: 11.5)),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                              ),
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

  Widget _statusLegendChip(String label, Color color, PosPalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVisualFloorCanvas(
    PosStore store,
    List<DiningTable> visibleTables,
    PosPalette p,
  ) {
    if (visibleTables.isEmpty) {
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: p.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.table_restaurant_outlined, size: 42, color: p.textMuted),
            const SizedBox(height: 8),
            Text(
              'Aucune table dans cette zone',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: p.textMuted,
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => _openTableDialog(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('+ Ajouter une table'),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final canvasW = math.max(constraints.maxWidth, 620.0);

        // In "Toutes zones", group tables by zone into separate visual floor sections
        // so tables from different zones (which share local 0..1 coordinates) never overlap!
        if (_selectedZoneId == 'all') {
          final grouped = <({String id, String label, bool isVip, List<DiningTable> tables})>[];
          final assignedIds = <String>{};
          for (final z in store.zones) {
            final zTables =
                visibleTables.where((t) => t.zoneId == z.id).toList();
            if (zTables.isNotEmpty) {
              grouped.add((
                id: z.id,
                label: store.i18n.isRtl && z.nameAr.trim().isNotEmpty
                    ? z.nameAr
                    : z.nameFr,
                isVip: z.isVip,
                tables: zTables,
              ));
              for (final t in zTables) {
                assignedIds.add(t.id);
              }
            }
          }
          final orphans =
              visibleTables.where((t) => !assignedIds.contains(t.id)).toList();
          if (orphans.isNotEmpty) {
            grouped.add((
              id: '_other',
              label: 'Autres tables',
              isVip: false,
              tables: orphans,
            ));
          }

          if (grouped.length > 1) {
            final innerW = math.max(constraints.maxWidth - 4, 620.0);
            return ListView.separated(
              key: const Key('visual_floor_canvas'),
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: grouped.length,
              separatorBuilder: (_, _) => const SizedBox(height: 14),
              itemBuilder: (context, gIdx) {
                final g = grouped[gIdx];
                final occupiedCount = g.tables
                    .where((t) => t.status != TableStatus.free)
                    .length;
                final rowsNeeded = ((g.tables.length - 1) ~/ 4) + 1;
                final sectionH = math.max(250.0, rowsNeeded * 160.0 + 36.0);
                return Container(
                  key: Key('visual_zone_section_${g.id}'),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _editLayoutMode ? p.primary : p.border,
                      width: _editLayoutMode ? 1.8 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          border: Border(bottom: BorderSide(color: p.border)),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              g.isVip
                                  ? Icons.workspace_premium_rounded
                                  : Icons.layers_rounded,
                              size: 16,
                              color: g.isVip ? p.vipGold : p.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              g.label,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: p.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${g.tables.length} table(s)${occupiedCount > 0 ? ' · $occupiedCount occupée(s)' : ''}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: p.primary,
                                ),
                              ),
                            ),
                            const Spacer(),
                            if (g.id != '_other')
                              InkWell(
                                onTap: () =>
                                    setState(() => _selectedZoneId = g.id),
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Ouvrir la zone',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: p.primary,
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      Icon(Icons.arrow_forward_rounded,
                                          size: 14, color: p.primary),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: _buildSingleZoneCanvas(
                          store: store,
                          tables: g.tables,
                          p: p,
                          canvasW: innerW,
                          canvasH: sectionH,
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          }
        }

        final rowsNeeded = ((visibleTables.length - 1) ~/ 4) + 1;
        final canvasH = math.max(constraints.maxHeight, rowsNeeded * 165.0 + 40);

        return Container(
          key: const Key('visual_floor_canvas'),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _editLayoutMode ? p.primary : p.border,
              width: _editLayoutMode ? 1.8 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: _buildSingleZoneCanvas(
                store: store,
                tables: visibleTables,
                p: p,
                canvasW: canvasW,
                canvasH: canvasH,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSingleZoneCanvas({
    required PosStore store,
    required List<DiningTable> tables,
    required PosPalette p,
    required double canvasW,
    required double canvasH,
  }) {
    return Container(
      width: canvasW,
      height: canvasH,
      decoration: _is3dFloorMode
          ? const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0B1526), Color(0xFF13233B), Color(0xFF0E1B2E)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            )
          : null,
      child: Stack(
        children: [
          // Subtle architectural floor dots grid (2D) or Isometric 3D Floor Tiles (3D)
          Positioned.fill(
            child: CustomPaint(
              painter: _is3dFloorMode
                  ? _Isometric3dFloorPainter(showGridLines: _editLayoutMode)
                  : _FloorGridPainter(
                      dotColor: p.border.withValues(alpha: 0.7),
                      showGridLines: _editLayoutMode,
                    ),
            ),
          ),
          if (_is3dFloorMode)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF10B981).withValues(alpha: 0.25),
                      const Color(0xFFF59E0B).withValues(alpha: 0.14),
                      Colors.transparent,
                    ],
                  ),
                  border: Border(
                    bottom: BorderSide(
                      color: const Color(0xFF34D399).withValues(alpha: 0.35),
                    ),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.view_in_ar_rounded,
                        size: 14, color: Color(0xFF34D399)),
                    SizedBox(width: 6),
                    Text(
                      'MODE SALLE 3D ISOMÉTRIQUE ACTIF · Cliquez sur une table pour commander (ou basculez en Plan 2D à tout moment)',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFA7F3D0),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ...tables.asMap().entries.map((entry) {
            final idx = entry.key;
            final t = entry.value;
            final isKhaima = t.shape == TableShape.khaima;
            final isWideRect =
                !isKhaima && t.shape == TableShape.square && t.capacity >= 6;
            final itemW = isKhaima
                ? 170.0
                : (isWideRect ? 156.0 : 122.0);
            final itemH = isKhaima ? 124.0 : 114.0;

            // Default neat grid coordinates when (x, y) not yet set
            final defaultCol = idx % 4;
            final defaultRow = idx ~/ 4;
            final defaultX = (0.04 + defaultCol * 0.235).clamp(0.02, 0.85);
            final defaultY = (0.05 + defaultRow * 0.28).clamp(0.03, 0.82);

            final override = _dragOverrides[t.id];
            final normX = override?.dx ?? (t.x > 0 ? t.x : defaultX);
            final normY = override?.dy ?? (t.y > 0 ? t.y : defaultY);

            final leftPx =
                (normX * (canvasW - itemW)).clamp(8.0, canvasW - itemW - 8.0);
            final topPx =
                (normY * (canvasH - itemH)).clamp(8.0, canvasH - itemH - 8.0);

            return Positioned(
              left: leftPx,
              top: topPx,
              width: itemW,
              height: itemH,
              child: _buildVisualTableWidget(
                store: store,
                table: t,
                p: p,
                width: itemW,
                height: itemH,
                canvasW: canvasW,
                canvasH: canvasH,
                currentNormX: normX,
                currentNormY: normY,
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildVisualTableWidget({
    required PosStore store,
    required DiningTable table,
    required PosPalette p,
    required double width,
    required double height,
    required double canvasW,
    required double canvasH,
    required double currentNormX,
    required double currentNormY,
  }) {
    final order = store.orderForTable(table.id);
    final hasItems = order != null && order.items.isNotEmpty;
    final statusColor = switch (table.status) {
      TableStatus.free => p.success,
      TableStatus.occupied => p.warning,
      TableStatus.billRequested => p.primary,
      TableStatus.reserved => p.vipGold,
    };
    final isRound = table.shape == TableShape.round;
    final isKhaima = table.shape == TableShape.khaima;
    final canManage = store.canCurrent(PosPermission.voidOrComp) ||
        store.canCurrent(PosPermission.manageMenuStock);

    Widget chairDot({required bool horizontal}) {
      if (_is3dFloorMode) {
        return Container(
          width: horizontal ? 24 : 11,
          height: horizontal ? 11 : 24,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                const Color(0xFF475569),
                statusColor.withValues(alpha: 0.85),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.25),
              width: 0.8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 4,
                offset: const Offset(0, 3),
              ),
            ],
          ),
        );
      }
      return Container(
        width: horizontal ? 20 : 8,
        height: horizontal ? 8 : 20,
        decoration: BoxDecoration(
          color: statusColor.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(4),
        ),
      );
    }

    final topChairsCount = isKhaima ? 3 : (table.capacity >= 6 ? 3 : (table.capacity >= 4 ? 2 : 1));
    final sideChairs = table.capacity >= 4 && !isRound;

    final tableCard = _is3dFloorMode
        ? Builder(builder: (_) {
            final labelColumn = Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.50),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                        color: statusColor.withValues(alpha: 0.78)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                            color: statusColor, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          isKhaima ? '👑 ${table.code}' : table.code,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                if (hasItems) ...[
                  Text(
                    '${order.netTotal.toStringAsFixed(0)} MRU',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: statusColor,
                    ),
                  ),
                  Text(
                    _formatChrono(table.occupiedSince ?? order.createdAt),
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFCBD5E1),
                    ),
                  ),
                ] else
                  Text(
                    '${table.capacity} pl. · ${table.status == TableStatus.reserved ? 'VIP' : 'Libre'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: statusColor,
                    ),
                  ),
              ],
            );

            // 1) TABLE RONDE EN 3D (Vrai cylindre circulaire avec épaisseur 3D dessous)
            if (isRound) {
              return Center(
                child: AspectRatio(
                  aspectRatio: 1.0,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Cylindre 3D / épaisseur inférieure décalée vers le bas
                      Positioned(
                        left: 2,
                        right: 2,
                        top: 7,
                        bottom: -5,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: statusColor.withValues(alpha: 0.85),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.55),
                                blurRadius: 12,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Plateau circulaire bois/ardoise 3D
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              center: const Alignment(-0.3, -0.35),
                              radius: 0.95,
                              colors: hasItems
                                  ? const [Color(0xFF5C3A21), Color(0xFF26170D)]
                                  : const [Color(0xFF334155), Color(0xFF172232)],
                            ),
                            border: Border.all(
                              color: statusColor,
                              width: 2.2,
                            ),
                          ),
                          padding: const EdgeInsets.all(6),
                          child: labelColumn,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            // 2) KHAIMA / TENTE VIP EN 3D (Toit pyramidal doré + halo VIP)
            if (isKhaima) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF92400E), Color(0xFF451A03)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        borderRadius: BorderRadius.circular(18),
                        border: Border(
                          top: BorderSide(color: p.vipGold, width: 2.5),
                          left: BorderSide(
                              color: p.vipGold.withValues(alpha: 0.8),
                              width: 1.8),
                          right: BorderSide(
                              color: p.vipGold.withValues(alpha: 0.8),
                              width: 1.8),
                          bottom: BorderSide(color: statusColor, width: 7.5),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.55),
                            blurRadius: 14,
                            offset: const Offset(0, 8),
                          ),
                          BoxShadow(
                            color: p.vipGold.withValues(alpha: 0.30),
                            blurRadius: 14,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: CustomPaint(
                        painter: _Khaima3dRoofPainter(
                          ridgeColor: p.vipGold.withValues(alpha: 0.55),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: labelColumn,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            // 3) TABLE CARRÉE / RECTANGULAIRE EN 3D
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateX(-0.18),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: hasItems
                        ? const [Color(0xFF4B2E1A), Color(0xFF1F1610)]
                        : const [Color(0xFF27364B), Color(0xFF172232)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border(
                    top: BorderSide(
                        color: statusColor.withValues(alpha: 0.95), width: 2.2),
                    left: BorderSide(
                        color: statusColor.withValues(alpha: 0.75), width: 1.6),
                    right: BorderSide(
                        color: statusColor.withValues(alpha: 0.75), width: 1.6),
                    bottom: BorderSide(color: statusColor, width: 7.0),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.55),
                      blurRadius: 14,
                      offset: const Offset(0, 9),
                    ),
                    BoxShadow(
                      color:
                          statusColor.withValues(alpha: hasItems ? 0.38 : 0.2),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ],
                ),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: labelColumn,
              ),
            );
          })
        : Container(
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: hasItems ? 0.22 : 0.13),
        shape: isRound ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isRound ? null : BorderRadius.circular(isKhaima ? 20 : 14),
        border: Border.all(
          color: _editLayoutMode ? p.primary : statusColor,
          width: _editLayoutMode ? 2.2 : 2.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isKhaima)
                const Text('👑 ', style: TextStyle(fontSize: 11)),
              Flexible(
                child: Text(
                  table.code,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (_editLayoutMode) ...[
                const SizedBox(width: 4),
                Icon(Icons.open_with_rounded, size: 13, color: p.primary),
              ],
            ],
          ),
          if (hasItems) ...[
            Text(
              '${order.netTotal.toStringAsFixed(0)} MRU',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
                color: statusColor,
              ),
            ),
            Text(
              '${order.serverName ?? table.serverName ?? ''} · ${_formatChrono(table.occupiedSince ?? order.createdAt)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: p.textMuted,
              ),
            ),
          ] else ...[
            Text(
              '${table.capacity} pl. · ${table.status == TableStatus.reserved ? 'VIP' : 'Libre'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: statusColor,
              ),
            ),
          ],
        ],
      ),
    );

    final withChairs = Column(
      children: [
        // Top chairs
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: List.generate(topChairsCount, (_) => chairDot(horizontal: true)),
        ),
        const SizedBox(height: 3),
        Expanded(
          child: Row(
            children: [
              if (sideChairs) ...[
                chairDot(horizontal: false),
                const SizedBox(width: 3),
              ],
              Expanded(child: tableCard),
              if (sideChairs) ...[
                const SizedBox(width: 3),
                chairDot(horizontal: false),
              ],
            ],
          ),
        ),
        const SizedBox(height: 3),
        // Bottom chairs
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: List.generate(topChairsCount, (_) => chairDot(horizontal: true)),
        ),
      ],
    );

    return GestureDetector(
      key: Key('visual_table_${table.id}'),
      onTap: _editLayoutMode
          ? null
          : () {
              store.openOrSelectTable(table.id);
              widget.onTableSelected();
            },
      onLongPress: canManage ? () => _openTableDialog(existing: table) : null,
      onPanUpdate: _editLayoutMode
          ? (details) {
              final availW = math.max(1.0, canvasW - width);
              final availH = math.max(1.0, canvasH - height);
              final cur = _dragOverrides[table.id] ??
                  Offset(currentNormX, currentNormY);
              final nextX = (cur.dx + details.delta.dx / availW).clamp(0.01, 0.96);
              final nextY = (cur.dy + details.delta.dy / availH).clamp(0.01, 0.94);
              setState(() {
                _dragOverrides[table.id] = Offset(nextX, nextY);
              });
            }
          : null,
      onPanEnd: _editLayoutMode
          ? (_) {
              final pos = _dragOverrides.remove(table.id);
              if (pos != null) {
                // Soft snap to 2% grid for clean architectural alignment
                final snapX = (pos.dx * 50).round() / 50.0;
                final snapY = (pos.dy * 50).round() / 50.0;
                store.updateTablePosition(table.id, snapX, snapY);
              }
            }
          : null,
      child: MouseRegion(
        cursor: _editLayoutMode
            ? SystemMouseCursors.grab
            : SystemMouseCursors.click,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: withChairs),
            if (canManage)
              Positioned(
                top: -4,
                right: -4,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      key: Key('visual_edit_table_${table.id}'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => _openTableDialog(existing: table),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: p.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: p.primary, width: 1.2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.2),
                              blurRadius: 3,
                            ),
                          ],
                        ),
                        child: Icon(Icons.edit_outlined,
                            size: 13, color: p.primary),
                      ),
                    ),
                    if (_editLayoutMode || !hasItems) ...[
                      const SizedBox(width: 3),
                      InkWell(
                        key: Key('visual_delete_table_${table.id}'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => _confirmDeleteVisualTable(table),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: p.surface,
                            shape: BoxShape.circle,
                            border: Border.all(color: p.danger, width: 1.2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.2),
                                blurRadius: 3,
                              ),
                            ],
                          ),
                          child: Icon(Icons.delete_outline_rounded,
                              size: 13, color: p.danger),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteVisualTable(DiningTable table) async {
    final store = widget.store;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c2) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
            SizedBox(width: 8),
            Expanded(child: Text('Supprimer la table')),
          ],
        ),
        content: Text(
          'Voulez-vous vraiment supprimer la table « ${table.code} » ?\nCette action est irréversible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c2).pop(false),
            child: Text(store.i18n.t('cancel')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(c2).pop(true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final err = await store.deleteDiningTable(table.id);
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
      return;
    }
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Table « ${table.code} » supprimée.')),
    );
  }
}

class _FloorGridPainter extends CustomPainter {
  final Color dotColor;
  final bool showGridLines;

  const _FloorGridPainter({
    required this.dotColor,
    required this.showGridLines,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = dotColor
      ..strokeWidth = 1.0;
    const step = 28.0;
    if (showGridLines) {
      paint.color = dotColor.withValues(alpha: 0.35);
      for (double x = step; x < size.width; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      }
      for (double y = step; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      }
    } else {
      for (double x = step; x < size.width; x += step) {
        for (double y = step; y < size.height; y += step) {
          canvas.drawCircle(Offset(x, y), 1.3, paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FloorGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor ||
      oldDelegate.showGridLines != showGridLines;
}

class _Isometric3dFloorPainter extends CustomPainter {
  final bool showGridLines;
  const _Isometric3dFloorPainter({required this.showGridLines});

  @override
  void paint(Canvas canvas, Size size) {
    final tileLine = Paint()
      ..color = const Color(0xFF334155).withValues(alpha: showGridLines ? 0.55 : 0.28)
      ..strokeWidth = 1.0;

    // Perspective isometric diamond floor tiles
    const step = 44.0;
    for (double x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height * 0.85, size.height),
        tileLine,
      );
      canvas.drawLine(
        Offset(x, 0),
        Offset(x - size.height * 0.85, size.height),
        tileLine,
      );
    }

    // Subtle warm floor ambient spotlight in center
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF10B981).withValues(alpha: 0.08),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(
        center: Offset(size.width * 0.5, size.height * 0.45),
        radius: size.width * 0.45,
      ));
    canvas.drawRect(Offset.zero & size, glow);
  }

  @override
  bool shouldRepaint(covariant _Isometric3dFloorPainter oldDelegate) =>
      oldDelegate.showGridLines != showGridLines;
}

class _Khaima3dRoofPainter extends CustomPainter {
  final Color ridgeColor;
  const _Khaima3dRoofPainter({required this.ridgeColor});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = ridgeColor
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final peak = Offset(size.width * 0.5, size.height * 0.16);
    // 4 arêtes pyramidales de la tente Khaima VIP 3D
    canvas.drawLine(peak, const Offset(8, 8), p);
    canvas.drawLine(peak, Offset(size.width - 8, 8), p);
    canvas.drawLine(peak, Offset(8, size.height - 8), p);
    canvas.drawLine(peak, Offset(size.width - 8, size.height - 8), p);
    // Sommet doré
    canvas.drawCircle(peak, 3.2, Paint()..color = ridgeColor);
  }

  @override
  bool shouldRepaint(covariant _Khaima3dRoofPainter oldDelegate) =>
      oldDelegate.ridgeColor != ridgeColor;
}
