import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/web_file_picker.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class TeamProfilesView extends StatefulWidget {
  final PosStore store;
  final bool backOfficeMode;
  const TeamProfilesView({
    super.key,
    required this.store,
    this.backOfficeMode = false,
  });

  @override
  State<TeamProfilesView> createState() => _TeamProfilesViewState();
}

class _TeamProfilesViewState extends State<TeamProfilesView> {
  int _subTab = 0; // 0 = Profils & Droits, 1 = Utilisateurs & Badges, 2 = Infos Restaurant
  String? _selectedProfileId;
  String _userScopeFilter = 'all'; // all | backoffice | pos_only

  late final TextEditingController _restNameCtrl;
  late final TextEditingController _restNameArCtrl;
  late final TextEditingController _restAddrCtrl;
  late final TextEditingController _restPhoneCtrl;
  late final TextEditingController _restNifCtrl;
  late final TextEditingController _restRcCtrl;
  late final TextEditingController _restFooterCtrl;
  bool _savingRest = false;

  @override
  void initState() {
    super.initState();
    final s = widget.store;
    _restNameCtrl = TextEditingController(text: s.tenantName);
    _restNameArCtrl = TextEditingController(text: s.storeNameAr);
    _restAddrCtrl = TextEditingController(text: s.storeAddress);
    _restPhoneCtrl = TextEditingController(text: s.storePhone);
    _restNifCtrl = TextEditingController(text: s.storeNif);
    _restRcCtrl = TextEditingController(text: s.storeRc);
    _restFooterCtrl = TextEditingController(text: s.receiptFooter);
  }

  @override
  void dispose() {
    _restNameCtrl.dispose();
    _restNameArCtrl.dispose();
    _restAddrCtrl.dispose();
    _restPhoneCtrl.dispose();
    _restNifCtrl.dispose();
    _restRcCtrl.dispose();
    _restFooterCtrl.dispose();
    super.dispose();
  }

  ({IconData icon, Color color}) _permGroupStyle(String id, PosPalette p) {
    return switch (id) {
      'pos' => (icon: Icons.point_of_sale_rounded, color: p.primary),
      'xz_backup' => (
          icon: Icons.receipt_long_rounded,
          color: const Color(0xFF0EA5E9),
        ),
      'stock_purchases' => (
          icon: Icons.inventory_2_rounded,
          color: const Color(0xFFF59E0B),
        ),
      'sales_b2b' => (
          icon: Icons.description_rounded,
          color: const Color(0xFF10B981),
        ),
      'finance_audit' => (
          icon: Icons.analytics_rounded,
          color: const Color(0xFFEC4899),
        ),
      _ => (
          icon: Icons.admin_panel_settings_rounded,
          color: const Color(0xFF7C3AED),
        ),
    };
  }

  Future<void> _openNewProfileDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final isMarket = store.tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    final visiblePerms =
        PosPermissionMeta.visiblePermissions(isMarket: isMarket).toSet();
    final visibleBoMods =
        PosPermissionMeta.visibleBackOfficeModules(isMarket: isMarket);
    final grouped =
        PosPermissionMeta.groupedVisiblePermissions(isMarket: isMarket);
    final roles = PosPermissionMeta.visibleRoles(isMarket: isMarket);

    final nameCtrl = TextEditingController();
    PosRole baseRole = roles.contains(PosRole.cashier)
        ? PosRole.cashier
        : (roles.isNotEmpty ? roles.first : PosRole.cashier);
    final selectedPerms = (RbacMatrix.grants[baseRole] ?? const <PosPermission>{})
        .where(visiblePerms.contains)
        .toSet();
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Row(
            children: [
              const Expanded(child: Text('Nouveau profil d\'accès')),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (isMarket
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B))
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: (isMarket
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B))
                        .withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  isMarket ? 'Mode Market' : 'Mode Restaurant',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: isMarket
                        ? const Color(0xFF059669)
                        : const Color(0xFFD97706),
                  ),
                ),
              ),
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
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(err!,
                          style: const TextStyle(color: Colors.redAccent)),
                    ),
                  TextField(
                    key: const Key('new_profile_name_input'),
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Nom du profil *',
                      hintText: isMarket
                          ? 'Ex: Caissier, Responsable Stock, Facturation Ventes...'
                          : 'Ex: Caissier Superviseur, Serveur Soir...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<PosRole>(
                    initialValue: baseRole,
                    decoration: const InputDecoration(
                        labelText: 'Modèle de base (rôle)'),
                    items: roles
                        .map((r) => DropdownMenuItem(
                              value: r,
                              child: Text(r.fr),
                            ))
                        .toList(),
                    onChanged: (r) {
                      if (r == null) return;
                      setD(() {
                        baseRole = r;
                        selectedPerms
                          ..clear()
                          ..addAll((RbacMatrix.grants[r] ?? const {})
                              .where(visiblePerms.contains));
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Droits détaillés par catégorie :',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Text(
                        '${selectedPerms.length}/${visiblePerms.length} actifs',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...grouped.map((g) {
                    final style = _permGroupStyle(g.id, p);
                    final enabledCount =
                        g.permissions.where(selectedPerms.contains).length;
                    final allChecked = enabledCount == g.permissions.length;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 8, bottom: 2),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: style.color.withValues(alpha: 0.11),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: style.color.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(style.icon, size: 16, color: style.color),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  '${g.title} ($enabledCount/${g.permissions.length})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: style.color,
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () => setD(() {
                                  if (allChecked) {
                                    selectedPerms.removeAll(g.permissions);
                                    if (g.permissions
                                        .contains(PosPermission.accessBackOffice)) {
                                      selectedPerms.removeAll(visibleBoMods);
                                    }
                                  } else {
                                    selectedPerms.addAll(g.permissions);
                                    if (g.permissions
                                        .any(visibleBoMods.contains)) {
                                      selectedPerms
                                          .add(PosPermission.accessBackOffice);
                                    }
                                  }
                                }),
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  child: Text(
                                    allChecked ? 'Aucun' : 'Tout',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: style.color,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        ...g.permissions.map(
                          (perm) => CheckboxListTile(
                            dense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 4),
                            title: Text(
                              perm.labelFor(isMarket: isMarket),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight:
                                    perm == PosPermission.accessBackOffice
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                              ),
                            ),
                            value: selectedPerms.contains(perm),
                            onChanged: (v) => setD(() {
                              if (v == true) {
                                selectedPerms.add(perm);
                                if (visibleBoMods.contains(perm)) {
                                  selectedPerms
                                      .add(PosPermission.accessBackOffice);
                                }
                                if (perm == PosPermission.accessBackOffice &&
                                    !visibleBoMods
                                        .any(selectedPerms.contains)) {
                                  selectedPerms.add(PosPermission.boDashboard);
                                }
                              } else {
                                selectedPerms.remove(perm);
                                if (perm == PosPermission.accessBackOffice) {
                                  selectedPerms.removeAll(visibleBoMods);
                                }
                              }
                            }),
                          ),
                        ),
                      ],
                    );
                  }),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('save_profile_btn'),
              onPressed: () {
                final res = store.saveProfile(
                  name: nameCtrl.text,
                  baseRole: baseRole,
                  permissions: selectedPerms,
                );
                if (res != null) {
                  setD(() => err = res);
                  return;
                }
                setState(() => _selectedProfileId = store.profiles.last.id);
                Navigator.of(ctx).pop();
              },
              child: Text(store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
  }

  Future<void> _openUserDialog({StaffMember? existing}) async {
    final store = widget.store;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final pinCtrl = TextEditingController(text: existing?.pinCode ?? '');
    final badgeCtrl = TextEditingController(text: existing?.badgeUid ?? '');
    String profileId = existing?.profileId ??
        (store.profiles.isNotEmpty ? store.profiles.first.id : 'prof-cashier');
    if (!store.profiles.any((p) => p.id == profileId) &&
        store.profiles.isNotEmpty) {
      profileId = store.profiles.first.id;
    }
    bool isActive = existing?.isActive ?? true;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null
              ? 'Nouvel utilisateur'
              : 'Modifier ${existing.name}'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 420,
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
                    key: const Key('user_name_input'),
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nom complet *',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('user_pin_input'),
                    controller: pinCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Mot de passe / Code PIN (min. 4 car.) *',
                      prefixIcon: Icon(Icons.pin_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('user_badge_input'),
                    controller: badgeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Badge magnétique / RFID (optionnel)',
                      hintText: 'Passez le badge ou saisissez l\'UID',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: const Key('user_profile_dropdown'),
                    initialValue: profileId,
                    decoration: const InputDecoration(
                      labelText: 'Profil d\'accès attribué *',
                      prefixIcon: Icon(Icons.admin_panel_settings_outlined),
                    ),
                    items: store.profiles
                        .map((prof) => DropdownMenuItem(
                              value: prof.id,
                              child: Text(prof.name),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => profileId = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Compte utilisateur actif'),
                    value: isActive,
                    onChanged: (v) => setD(() => isActive = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('save_user_btn'),
              onPressed: () {
                final res = store.saveStaffMember(
                  existingId: existing?.id,
                  name: nameCtrl.text,
                  pinCode: pinCtrl.text,
                  profileId: profileId,
                  badgeUid: badgeCtrl.text,
                  isActive: isActive,
                );
                if (res != null) {
                  setD(() => err = res);
                  return;
                }
                Navigator.of(ctx).pop();
              },
              child: Text(store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    pinCtrl.dispose();
    badgeCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final profiles = store.profiles;
    if (profiles.isEmpty) {
      return const Center(
        child: Text('Aucun profil RBAC configuré.'),
      );
    }
    final activeProfile = profiles.firstWhere(
      (prof) => prof.id == _selectedProfileId,
      orElse: () => profiles.first,
    );

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    key: const Key('subtab_profiles'),
                    selected: _subTab == 0,
                    onSelected: (_) => setState(() => _subTab = 0),
                    label: Text('Profils & Droits (${profiles.length})'),
                  ),
                  ChoiceChip(
                    key: const Key('subtab_users'),
                    selected: _subTab == 1,
                    onSelected: (_) => setState(() => _subTab = 1),
                    label: Text('Utilisateurs & Badges (${store.staff.length})'),
                  ),
                  ChoiceChip(
                    key: const Key('subtab_restaurant_info'),
                    selected: _subTab == 2,
                    onSelected: (_) => setState(() => _subTab = 2),
                    label: Text(
                      (store.tenantModule == 'market' ||
                              Uri.base.host.toLowerCase().contains('market.'))
                          ? 'Infos Magasin & Ticket'
                          : ((store.tenantModule == 'hotel' ||
                                  Uri.base.host.toLowerCase().contains('hotel.'))
                              ? 'Infos Hôtel & Ticket'
                              : 'Infos Restaurant & Ticket'),
                    ),
                  ),
                  ChoiceChip(
                    key: const Key('subtab_device_security'),
                    selected: _subTab == 3,
                    onSelected: (_) {
                      setState(() => _subTab = 3);
                      store.checkPrintBridgeStatus();
                      store.fetchAuthorizedDevices();
                    },
                    label: Text(
                      store.deviceLockEnabled
                          ? '🔒 Parc Verrouillé (${store.authorizedDevices.where((d) => d['status'] == 'APPROVED').length})'
                          : '🛡️ Sécurité & Appareils',
                    ),
                  ),
                ],
              ),
              if (_subTab == 0 || _subTab == 1)
                ElevatedButton.icon(
                  key: Key(_subTab == 0 ? 'add_profile_btn' : 'add_user_btn'),
                  onPressed: _subTab == 0
                      ? _openNewProfileDialog
                      : () => _openUserDialog(),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                      _subTab == 0 ? 'Nouveau profil' : 'Nouvel utilisateur'),
                ),
              if (_subTab == 3)
                ElevatedButton.icon(
                  onPressed: () => _openAddManualDeviceDialog(store),
                  icon: const Icon(Icons.add_moderator_rounded, size: 18),
                  label: const Text('Ajouter un Appareil / MAC'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _subTab == 0
                ? _buildProfilesMatrix(profiles, activeProfile, store, p)
                : (_subTab == 1
                    ? _buildUsersList(store, p)
                    : (_subTab == 2
                        ? _buildRestaurantInfoForm(store, p)
                        : _buildDeviceSecurityPanel(store, p))),
          ),
        ],
      ),
    );
  }

  Widget _buildProfilesMatrix(
    List<PosProfile> allProfiles,
    PosProfile initialActiveProfile,
    PosStore store,
    PosPalette p,
  ) {
    final isMarket = store.tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    final profiles = isMarket
        ? allProfiles
            .where((prof) =>
                prof.baseRole != PosRole.waiter &&
                prof.baseRole != PosRole.kitchen)
            .toList()
        : allProfiles;
    final activeProfile = profiles.any((e) => e.id == initialActiveProfile.id)
        ? initialActiveProfile
        : (profiles.isNotEmpty ? profiles.first : initialActiveProfile);
    final visibleAllPerms =
        PosPermissionMeta.visiblePermissions(isMarket: isMarket);
    final visibleBoMods =
        PosPermissionMeta.visibleBackOfficeModules(isMarket: isMarket);
    final wide = MediaQuery.of(context).size.width >= 820;

    final profileSelector = ListView.separated(
      itemCount: profiles.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, idx) {
        final prof = profiles[idx];
        final selected = prof.id == activeProfile.id;
        final usersCount =
            store.staff.where((s) => s.profileId == prof.id).length;
        return InkWell(
          key: Key('profile_card_${prof.id}'),
          onTap: () => setState(() => _selectedProfileId = prof.id),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: selected ? p.primary.withValues(alpha: 0.14) : p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? p.primary : p.border),
            ),
            child: Row(
              children: [
                Icon(
                  prof.isMaster
                      ? Icons.verified_user_rounded
                      : Icons.tune_rounded,
                  color: selected ? p.primary : p.textMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              prof.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          if (prof.can(PosPermission.accessBackOffice))
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF7C3AED)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFF7C3AED)
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                'BO ${visibleBoMods.where(prof.can).length}/${visibleBoMods.length}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF7C3AED),
                                ),
                              ),
                            ),
                        ],
                      ),
                      Text(
                        '${visibleAllPerms.where(prof.can).length}/${visibleAllPerms.length} options · $usersCount utilisateur(s)',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                if (!prof.isMaster && usersCount == 0)
                  IconButton(
                    tooltip: 'Supprimer ce profil',
                    icon: Icon(Icons.delete_outline_rounded,
                        size: 18, color: p.danger),
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Row(
                            children: [
                              Icon(Icons.warning_amber_rounded,
                                  color: Colors.redAccent),
                              SizedBox(width: 8),
                              Expanded(child: Text('Supprimer le profil')),
                            ],
                          ),
                          content: Text(
                            'Voulez-vous vraiment supprimer le profil « ${prof.name} » ?\nCette action est irréversible.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: Text(store.i18n.t('cancel')),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.redAccent,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: const Text('Supprimer'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed != true) return;
                      final err = store.deleteProfile(prof.id);
                      if (err != null && mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(err)));
                      }
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );

    final optionsEditor = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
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
                  'Droits du profil : ${activeProfile.name}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (activeProfile.isMaster)
                Chip(
                  label: const Text('Compte Master (accès total)'),
                  backgroundColor: p.vipGold.withValues(alpha: 0.2),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Builder(builder: (_) {
              final grouped = PosPermissionMeta.groupedVisiblePermissions(
                  isMarket: isMarket);

              Widget buildPermSwitch(PosPermission perm) {
                final enabled = activeProfile.can(perm);
                return SwitchListTile(
                  key: Key('perm_toggle_${activeProfile.id}_${perm.name}'),
                  dense: true,
                  title: Text(
                    perm.labelFor(isMarket: isMarket),
                    style: TextStyle(
                      fontWeight: perm == PosPermission.accessBackOffice
                          ? FontWeight.w900
                          : FontWeight.w700,
                      color: perm == PosPermission.accessBackOffice
                          ? const Color(0xFF7C3AED)
                          : p.textPrimary,
                    ),
                  ),
                  value: enabled,
                  onChanged: activeProfile.isMaster
                      ? null
                      : (v) {
                          final next = Set<PosPermission>.from(
                              activeProfile.permissions);
                          if (v) {
                            next.add(perm);
                            if (visibleBoMods.contains(perm)) {
                              next.add(PosPermission.accessBackOffice);
                            }
                            if (perm == PosPermission.accessBackOffice &&
                                !visibleBoMods.any(next.contains)) {
                              next.add(PosPermission.boDashboard);
                            }
                          } else {
                            next.remove(perm);
                            if (perm == PosPermission.accessBackOffice) {
                              next.removeAll(visibleBoMods);
                            }
                          }
                          store.saveProfile(
                            existingId: activeProfile.id,
                            name: activeProfile.name,
                            baseRole: activeProfile.baseRole,
                            permissions: next,
                          );
                        },
                );
              }

              Widget sectionBanner(
                String title,
                IconData icon,
                Color color, {
                Widget? trailing,
              }) {
                return Container(
                  margin: const EdgeInsets.only(top: 8, bottom: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: color.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      Icon(icon, size: 17, color: color),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: color,
                          ),
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                );
              }

              return ListView(
                children: [
                  for (final g in grouped) ...[
                    Builder(builder: (_) {
                      final style = _permGroupStyle(g.id, p);
                      final enabledCount =
                          g.permissions.where(activeProfile.can).length;
                      final allEnabled = enabledCount == g.permissions.length;
                      return sectionBanner(
                        '${g.title} ($enabledCount/${g.permissions.length})',
                        style.icon,
                        style.color,
                        trailing: activeProfile.isMaster
                            ? null
                            : TextButton(
                                onPressed: () {
                                  final next = Set<PosPermission>.from(
                                      activeProfile.permissions);
                                  if (allEnabled) {
                                    next.removeAll(g.permissions);
                                    if (g.permissions.contains(
                                        PosPermission.accessBackOffice)) {
                                      next.removeAll(visibleBoMods);
                                    }
                                  } else {
                                    next.addAll(g.permissions);
                                    if (g.permissions
                                        .any(visibleBoMods.contains)) {
                                      next.add(PosPermission.accessBackOffice);
                                    }
                                  }
                                  store.saveProfile(
                                    existingId: activeProfile.id,
                                    name: activeProfile.name,
                                    baseRole: activeProfile.baseRole,
                                    permissions: next,
                                  );
                                },
                                child: Text(
                                  allEnabled ? 'Tout retirer' : 'Tout cocher',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: style.color,
                                  ),
                                ),
                              ),
                      );
                    }),
                    ...g.permissions.map(buildPermSwitch),
                  ],
                ],
              );
            }),
          ),
        ],
      ),
    );

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 310, child: profileSelector),
          const SizedBox(width: 14),
          Expanded(child: optionsEditor),
        ],
      );
    }

    return Column(
      children: [
        SizedBox(height: 180, child: profileSelector),
        const SizedBox(height: 12),
        Expanded(child: optionsEditor),
      ],
    );
  }

  Widget _buildUsersList(PosStore store, PosPalette p) {
    final allUsers = store.staff;
    bool hasBo(StaffMember u) {
      final prof = store.profileForStaff(u);
      return prof?.can(PosPermission.accessBackOffice) ??
          RbacMatrix.can(u.role, PosPermission.accessBackOffice);
    }

    final boCount = allUsers.where(hasBo).length;
    final posOnlyCount = allUsers.length - boCount;
    final filtered = allUsers.where((u) {
      if (_userScopeFilter == 'backoffice') return hasBo(u);
      if (_userScopeFilter == 'pos_only') return !hasBo(u);
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ChoiceChip(
              key: const Key('users_filter_all'),
              selected: _userScopeFilter == 'all',
              onSelected: (_) => setState(() => _userScopeFilter = 'all'),
              label: Text('Tous (${allUsers.length})'),
            ),
            ChoiceChip(
              key: const Key('users_filter_bo'),
              selected: _userScopeFilter == 'backoffice',
              onSelected: (_) =>
                  setState(() => _userScopeFilter = 'backoffice'),
              label: Text('Accès Back-Office ($boCount)'),
            ),
            ChoiceChip(
              key: const Key('users_filter_pos'),
              selected: _userScopeFilter == 'pos_only',
              onSelected: (_) => setState(() => _userScopeFilter = 'pos_only'),
              label: Text('Caisse uniquement ($posOnlyCount)'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
            itemCount: filtered.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, idx) {
              final u = filtered[idx];
              final prof = store.profileForStaff(u);
              final boAllowed = hasBo(u);
              final boModulesCount = prof == null
                  ? 0
                  : PosPermissionMeta.backOfficeModulePermissions
                      .where(prof.can)
                      .length;
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: u.isActive ? p.border : p.danger),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: boAllowed
                          ? const Color(0xFF7C3AED).withValues(alpha: 0.16)
                          : p.primary.withValues(alpha: 0.15),
                      child: Icon(
                        boAllowed
                            ? Icons.admin_panel_settings_rounded
                            : Icons.person_rounded,
                        color: boAllowed ? const Color(0xFF7C3AED) : p.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                u.name,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                  color: p.textPrimary,
                                ),
                              ),
                              if (boAllowed)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF7C3AED)
                                        .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFF7C3AED)
                                          .withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    'BACK-OFFICE · $boModulesCount modules',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF7C3AED),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Profil: ${prof?.name ?? u.role.fr}  ·  Badge: ${u.badgeUid.isNotEmpty ? u.badgeUid : 'Non assigné'}',
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: u.isActive,
                      onChanged: u.role == PosRole.owner
                          ? null
                          : (v) => store.toggleStaffActive(u.id, v),
                    ),
                    IconButton(
                      key: Key('edit_user_${u.id}'),
                      tooltip: 'Modifier utilisateur / badge / profil',
                      onPressed: () => _openUserDialog(existing: u),
                      icon: const Icon(Icons.edit_outlined),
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

  Widget _buildRestaurantInfoForm(PosStore store, PosPalette p) {
    final wide = MediaQuery.of(context).size.width >= 860;
    final form = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Informations de base & En-tête du ticket 80mm',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            // Logo du Ticket 80mm (Parcourir + Position + Format recommandé)
            Builder(builder: (_) {
              Uint8List? logoBytes;
              if (store.receiptLogoDataUrl.contains(',')) {
                try {
                  logoBytes = base64Decode(
                      store.receiptLogoDataUrl.split(',').last.trim());
                } catch (_) {}
              }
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
                      children: [
                        Container(
                          width: 84,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.border),
                          ),
                          child: logoBytes != null
                              ? Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Image.memory(
                                    logoBytes,
                                    fit: BoxFit.contain,
                                  ),
                                )
                              : const Icon(
                                  Icons.image_outlined,
                                  size: 24,
                                  color: Colors.black38,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (store.tenantModule == 'market' ||
                                        Uri.base.host
                                            .toLowerCase()
                                            .contains('market.'))
                                    ? 'Logo du magasin (En-tête Ticket 80mm)'
                                    : ((store.tenantModule == 'hotel' ||
                                            Uri.base.host
                                                .toLowerCase()
                                                .contains('hotel.'))
                                        ? 'Logo de l’hôtel (En-tête Ticket 80mm)'
                                        : 'Logo du restaurant (En-tête Ticket 80mm)'),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  ElevatedButton.icon(
                                    key: const Key('upload_receipt_logo_btn'),
                                    onPressed: () async {
                                      final dataUrl =
                                          await pickLogoImageDataUrl(
                                              maxBytes: 600000);
                                      if (!mounted || dataUrl == null) return;
                                      if (dataUrl == '__TOO_LARGE__') {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                                'Image trop lourde (max 500 Ko). Utilisez un PNG/JPG léger (384 × 160 px).'),
                                          ),
                                        );
                                        return;
                                      }
                                      store.setReceiptLogo(dataUrl);
                                      setState(() {});
                                    },
                                    icon: const Icon(Icons.folder_open_rounded,
                                        size: 16),
                                    label: Text(logoBytes == null
                                        ? 'Parcourir un logo'
                                        : 'Changer le logo'),
                                  ),
                                  if (logoBytes != null)
                                    OutlinedButton.icon(
                                      key: const Key('clear_receipt_logo_btn'),
                                      onPressed: () {
                                        store.clearReceiptLogo();
                                        setState(() {});
                                      },
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: p.danger,
                                        side: BorderSide(color: p.danger),
                                      ),
                                      icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 16),
                                      label: const Text('Supprimer'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          'Position :',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.textMuted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        for (final opt in const [
                          ('left', 'Gauche'),
                          ('center', 'Centré'),
                          ('right', 'Droite'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(opt.$2,
                                  style: const TextStyle(fontSize: 11.5)),
                              selected: store.receiptLogoPosition == opt.$1,
                              onSelected: (_) {
                                store.setReceiptLogo(null, position: opt.$1);
                                setState(() {});
                              },
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Format recommandé : PNG ou JPG (fond blanc ou transparent) · 384 × 160 px (ratio 2:1) · Noir & blanc ou fort contraste · max 500 Ko — idéal pour imprimante thermique 80 mm.',
                      style: TextStyle(
                        fontSize: 11,
                        color: p.textMuted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 14),
            TextField(
              key: const Key('rest_name_input'),
              controller: _restNameCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: (store.tenantModule == 'market' ||
                        Uri.base.host.toLowerCase().contains('market.'))
                    ? 'Nom du magasin *'
                    : ((store.tenantModule == 'hotel' ||
                            Uri.base.host.toLowerCase().contains('hotel.'))
                        ? 'Nom de l’hôtel *'
                        : 'Nom du restaurant *'),
                prefixIcon: const Icon(Icons.storefront_rounded),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _restNameArCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: (store.tenantModule == 'market' ||
                        Uri.base.host.toLowerCase().contains('market.'))
                    ? 'Nom du magasin (Arabe / عربي)'
                    : ((store.tenantModule == 'hotel' ||
                            Uri.base.host.toLowerCase().contains('hotel.'))
                        ? 'Nom de l’hôtel (Arabe / عربي)'
                        : 'Nom du restaurant (Arabe / عربي)'),
                prefixIcon: const Icon(Icons.translate_rounded),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('rest_address_input'),
                    controller: _restAddrCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Adresse / Quartier',
                      prefixIcon: Icon(Icons.location_on_outlined),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('rest_phone_input'),
                    controller: _restPhoneCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Téléphone',
                      prefixIcon: Icon(Icons.phone_outlined),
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
                    controller: _restNifCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'NIF'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _restRcCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'RC'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _restFooterCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Message bas de ticket',
                prefixIcon: Icon(Icons.receipt_long_outlined),
              ),
            ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                key: const Key('save_rest_info_btn'),
                onPressed: _savingRest
                    ? null
                    : () async {
                        setState(() => _savingRest = true);
                        final err = await store.updateRestaurantInfo(
                          name: _restNameCtrl.text,
                          nameAr: _restNameArCtrl.text,
                          address: _restAddrCtrl.text,
                          phone: _restPhoneCtrl.text,
                          nif: _restNifCtrl.text,
                          rc: _restRcCtrl.text,
                          footer: _restFooterCtrl.text,
                        );
                        if (!mounted) return;
                        setState(() => _savingRest = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              err ?? 'Informations du restaurant enregistrées !',
                            ),
                          ),
                        );
                      },
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('Enregistrer'),
              ),
            ),
          ],
        ),
      ),
    );

    final preview = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'APERÇU EN-TÊTE TICKET 80MM',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: Colors.black54),
          ),
          const Divider(),
          Builder(builder: (_) {
            if (!store.receiptLogoDataUrl.contains(',')) {
              return const SizedBox.shrink();
            }
            try {
              final bytes = base64Decode(
                  store.receiptLogoDataUrl.split(',').last.trim());
              final align = store.receiptLogoPosition == 'left'
                  ? Alignment.centerLeft
                  : (store.receiptLogoPosition == 'right'
                      ? Alignment.centerRight
                      : Alignment.center);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Align(
                  alignment: align,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 150,
                      maxHeight: 62,
                    ),
                    child: Image.memory(bytes, fit: BoxFit.contain),
                  ),
                ),
              );
            } catch (_) {
              return const SizedBox.shrink();
            }
          }),
          Text(
            _restNameCtrl.text.trim().isEmpty
                ? store.tenantName
                : _restNameCtrl.text.trim(),
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w900,
                fontSize: 13,
                color: Colors.black),
          ),
          if (_restNameArCtrl.text.trim().isNotEmpty)
            Text(
              _restNameArCtrl.text.trim(),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.black87),
            ),
          if (_restAddrCtrl.text.trim().isNotEmpty)
            Text(
              _restAddrCtrl.text.trim(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: 'monospace', fontSize: 11, color: Colors.black87),
            ),
          if (_restPhoneCtrl.text.trim().isNotEmpty)
            Text(
              'Tel: ${_restPhoneCtrl.text.trim()}',
              style: const TextStyle(
                  fontFamily: 'monospace', fontSize: 11, color: Colors.black87),
            ),
          if (_restNifCtrl.text.trim().isNotEmpty ||
              _restRcCtrl.text.trim().isNotEmpty)
            Text(
              [
                if (_restNifCtrl.text.trim().isNotEmpty)
                  'NIF: ${_restNifCtrl.text.trim()}',
                if (_restRcCtrl.text.trim().isNotEmpty)
                  'RC: ${_restRcCtrl.text.trim()}',
              ].join(' · '),
              style: const TextStyle(
                  fontFamily: 'monospace', fontSize: 10.5, color: Colors.black54),
            ),
          const Divider(),
          Text(
            _restFooterCtrl.text.trim().isEmpty
                ? store.receiptFooter
                : _restFooterCtrl.text.trim(),
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontFamily: 'monospace', fontSize: 10.5, color: Colors.black87),
          ),
        ],
      ),
    );

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 6, child: form),
          const SizedBox(width: 14),
          SizedBox(width: 300, child: preview),
        ],
      );
    }

    return SingleChildScrollView(
      child: Column(
        children: [
          form,
          const SizedBox(height: 12),
          preview,
        ],
      ),
    );
  }

  Future<void> _openAddManualDeviceDialog(PosStore store) async {
    final labelCtrl = TextEditingController();
    final macCtrl = TextEditingController();
    final hwidCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pré-autoriser un Appareil / Adresse MAC'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: labelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nom de l\'appareil *',
                  hintText: 'Ex: PC Caisse 2, PC Bureau, iPhone Patron',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: macCtrl,
                decoration: const InputDecoration(
                  labelText: 'Adresse MAC (optionnel · PC Windows)',
                  hintText: 'Ex: A4:B1:C2:D3:E4:F5',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: hwidCtrl,
                decoration: const InputDecoration(
                  labelText: 'Code Matériel HWID (optionnel)',
                  hintText: 'Ex: HWID-9F2A1B3C4D5E',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.verified_user_rounded, size: 17),
            label: const Text('Autoriser'),
          ),
        ],
      ),
    );
    if (ok == true && labelCtrl.text.trim().isNotEmpty) {
      final err = await store.addManualAuthorizedDevice(
        label: labelCtrl.text,
        macAddress: macCtrl.text,
        hwid: hwidCtrl.text,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              err ?? '✅ Appareil "${labelCtrl.text.trim()}" ajouté à la liste blanche !',
            ),
          ),
        );
      }
    }
    labelCtrl.dispose();
    macCtrl.dispose();
    hwidCtrl.dispose();
  }

  Widget _buildDeviceSecurityPanel(PosStore store, PosPalette p) {
    final devices = store.authorizedDevices;
    final pending =
        devices.where((d) => '${d['status']}' == 'PENDING').toList();
    final approved =
        devices.where((d) => '${d['status']}' == 'APPROVED').toList();
    final revoked =
        devices.where((d) => '${d['status']}' == 'REVOKED').toList();

    Widget deviceTile(Map<String, dynamic> d) {
      final id = (d['id'] as num?)?.toInt() ?? 0;
      final devId = '${d['deviceId'] ?? ''}';
      final hwid = '${d['hwid'] ?? ''}';
      final mac = '${d['macAddress'] ?? ''}';
      final label = '${d['label'] ?? 'Poste POS'}';
      final status = '${d['status'] ?? 'APPROVED'}';
      final lastIp = '${d['lastIp'] ?? ''}';
      final lastSeen = '${d['lastSeenAt'] ?? ''}'.replaceAll('T', ' ');
      final shortSeen =
          lastSeen.length >= 16 ? lastSeen.substring(0, 16) : lastSeen;
      final isCurrent = devId == store.sessionDeviceId ||
          (hwid.isNotEmpty && hwid == store.localBridgeHwid);

      final Color badgeColor = status == 'APPROVED'
          ? p.success
          : (status == 'PENDING' ? p.warning : p.danger);
      final String badgeText = status == 'APPROVED'
          ? 'Autorisé'
          : (status == 'PENDING' ? 'Tentative bloquée' : 'Révoqué');

      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: status == 'PENDING'
                ? p.warning
                : (isCurrent ? p.primary : p.border),
            width: (status == 'PENDING' || isCurrent) ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                mac.isNotEmpty || hwid.isNotEmpty
                    ? Icons.desktop_windows_rounded
                    : Icons.smartphone_rounded,
                color: badgeColor,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(
                            color: badgeColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (isCurrent)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: p.primary.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Cet appareil',
                            style: TextStyle(
                              color: p.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (mac.isNotEmpty) 'MAC: $mac',
                      if (hwid.isNotEmpty) 'HWID: $hwid',
                      if (mac.isEmpty && hwid.isEmpty) 'ID: $devId',
                      if (lastIp.isNotEmpty) 'IP: $lastIp',
                      if (shortSeen.isNotEmpty) 'Vu: $shortSeen',
                    ].join(' · '),
                    style: TextStyle(
                      color: p.textMuted,
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Wrap(
              spacing: 6,
              children: [
                if (status != 'APPROVED')
                  ElevatedButton.icon(
                    onPressed: () async {
                      final err = await store.approveAuthorizedDevice(id);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                err ?? '✅ Appareil "$label" autorisé !'),
                          ),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: p.success,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    icon: const Icon(Icons.check_rounded, size: 16),
                    label: const Text('Autoriser'),
                  ),
                if (status == 'APPROVED' && !isCurrent)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final err = await store.revokeAuthorizedDevice(id);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              err ??
                                  '⛔ Appareil "$label" révoqué et bloqué immédiatement !',
                            ),
                          ),
                        );
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.danger,
                      side: BorderSide(color: p.danger),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    icon: const Icon(Icons.block_rounded, size: 16),
                    label: const Text('Révoquer'),
                  ),
                if (!isCurrent)
                  IconButton(
                    tooltip: 'Supprimer',
                    onPressed: () async {
                      final err = await store.deleteAuthorizedDevice(id);
                      if (mounted && err != null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(err)),
                        );
                      }
                    },
                    icon: Icon(Icons.delete_outline_rounded,
                        color: p.textMuted, size: 19),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Master Switch Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: store.deviceLockEnabled
                  ? p.success.withValues(alpha: 0.08)
                  : p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: store.deviceLockEnabled ? p.success : p.border,
                width: store.deviceLockEnabled ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: (store.deviceLockEnabled ? p.success : p.primary)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    store.deviceLockEnabled
                        ? Icons.verified_user_rounded
                        : Icons.shield_outlined,
                    color: store.deviceLockEnabled ? p.success : p.primary,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mode Parc Verrouillé (Appareils Autorisés Uniquement)',
                        style: TextStyle(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        store.deviceLockEnabled
                            ? '🔒 ACTIF : Seuls les PC (MAC/HWID) et téléphones approuvés ci-dessous peuvent se connecter à votre base. Toute autre tentative est bloquée même avec le mot de passe.'
                            : 'Activez cette protection une fois vos PC caisses et téléphones connectés : aucun ex-employé ni appareil inconnu ne pourra accéder à votre compte Cloud.',
                        style: TextStyle(color: p.textMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Switch(
                  value: store.deviceLockEnabled,
                  onChanged: (v) async {
                    final err = await store.setDeviceLockEnabled(v);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            err ??
                                (v
                                    ? '🔒 Parc Verrouillé activé ! Votre poste actuel est automatiquement autorisé.'
                                    : '🔓 Verrouillage du parc désactivé.'),
                          ),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Current Device Identity Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Icon(Icons.fingerprint_rounded, color: p.primary, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Identité de ce poste (${store.localBridgeMachineName.isNotEmpty ? store.localBridgeMachineName : store.posTerminalName})',
                        style: TextStyle(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Device ID: ${store.sessionDeviceId}  ·  '
                        'MAC: ${store.localBridgeMac.isNotEmpty ? store.localBridgeMac : "Non détectée (Web/Mobile)"}  ·  '
                        'HWID: ${store.localBridgeHwid.isNotEmpty ? store.localBridgeHwid : "Bridge v2.7.3+ requis"}',
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: store.isLoadingAuthorizedDevices
                      ? null
                      : () async {
                          await store.checkPrintBridgeStatus();
                          await store.fetchAuthorizedDevices();
                        },
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Actualiser'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (pending.isNotEmpty) ...[
            Text(
              '⚠️ Demandes / Tentatives bloquées (${pending.length})',
              style: TextStyle(
                color: p.warning,
                fontWeight: FontWeight.w900,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 8),
            ...pending.map(deviceTile),
            const SizedBox(height: 12),
          ],
          Text(
            '✅ Appareils Autorisés (${approved.length})',
            style: TextStyle(
              color: p.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 8),
          if (approved.isEmpty && !store.isLoadingAuthorizedDevices)
            Text(
              'Aucun appareil enregistré pour le moment. Cliquez sur Actualiser ou activez le Parc Verrouillé.',
              style: TextStyle(color: p.textMuted, fontSize: 12.5),
            )
          else
            ...approved.map(deviceTile),
          if (revoked.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '⛔ Appareils Révoqués (${revoked.length})',
              style: TextStyle(
                color: p.danger,
                fontWeight: FontWeight.w900,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 8),
            ...revoked.map(deviceTile),
          ],
        ],
      ),
    );
  }
}
