import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../models/pos_models.dart';
import '../services/depot_pos_link_service.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/touch_numpad.dart';
import 'checkout_dialog.dart';

/// Opens the "Transfert Service (Passation Caissier / Serveur)" dialog:
/// Allows outgoing morning staff to transfer all open/waiting tables & orders
/// to incoming evening staff in 1 tap before printing their X-Report.
Future<void> showShiftHandoverDialog(
  BuildContext context,
  PosStore store,
) async {
  final p = FullTekThemes.paletteOf(context);
  final activeStaff = store.staff.where((s) => s.isActive).toList();
  if (activeStaff.length < 2) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Il faut au moins 2 membres d\'équipe actifs pour effectuer un transfert de service.',
        ),
      ),
    );
    return;
  }

  int mode = 0; // 0 = Caissier -> Caissier, 1 = Serveur -> Serveur
  String fromName = store.currentStaff?.name ?? activeStaff.first.name;
  if (!activeStaff.any((s) => s.name == fromName)) {
    fromName = activeStaff.first.name;
  }
  String toName = activeStaff
      .firstWhere((s) => s.name != fromName, orElse: () => activeStaff.last)
      .name;
  final pinCtrl = TextEditingController();
  String? pinError;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        final waitingForFrom = mode == 0
            ? store.waitingOrders
                .where((o) =>
                    (o.cashierName ?? o.staffName).trim().toLowerCase() ==
                    fromName.trim().toLowerCase())
                .length
            : store.waitingOrders
                .where((o) =>
                    (o.serverName ?? o.staffName).trim().toLowerCase() ==
                    fromName.trim().toLowerCase())
                .length;

        return AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.swap_horizontal_circle_rounded,
                  color: p.primary, size: 24),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Transfert de Service (Passation)',
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Transférez les tables et commandes en cours vers l\'équipe entrante avant de sortir le Rapport X.',
                  style: TextStyle(fontSize: 12.5, color: p.textMuted),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        key: const Key('shift_mode_cashier'),
                        label: const Text('💼 Caissier → Caissier'),
                        selected: mode == 0,
                        onSelected: (_) => setD(() => mode = 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        key: const Key('shift_mode_server'),
                        label: const Text('🍽 Serveur → Serveur'),
                        selected: mode == 1,
                        onSelected: (_) => setD(() => mode = 1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: const Key('shift_from_dropdown'),
                  initialValue: fromName,
                  decoration: InputDecoration(
                    labelText: mode == 0
                        ? 'Caissier sortant (équipe matin)'
                        : 'Serveur sortant (équipe matin)',
                    prefixIcon: const Icon(Icons.logout_rounded),
                  ),
                  items: activeStaff
                      .map((s) => DropdownMenuItem(
                            value: s.name,
                            child: Text('${s.name} (${s.role.label(store.lang)})'),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setD(() {
                        fromName = v;
                        if (toName == fromName) {
                          toName = activeStaff
                              .firstWhere((s) => s.name != fromName,
                                  orElse: () => activeStaff.first)
                              .name;
                        }
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('shift_to_dropdown'),
                  initialValue: toName,
                  decoration: InputDecoration(
                    labelText: mode == 0
                        ? 'Caissier entrant (équipe soir)'
                        : 'Serveur entrant (équipe soir)',
                    prefixIcon: const Icon(Icons.login_rounded),
                  ),
                  items: activeStaff
                      .where((s) => s.name != fromName)
                      .map((s) => DropdownMenuItem(
                            value: s.name,
                            child: Text('${s.name} (${s.role.label(store.lang)})'),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setD(() => toName = v);
                  },
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    waitingForFrom > 0
                        ? '📋 $waitingForFrom table(s) / commande(s) en cours de $fromName seront transférées à $toName.'
                        : 'Aucune table en cours actuellement attribuée à $fromName.',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: waitingForFrom > 0 ? p.primary : p.textMuted,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('shift_receiver_pin_input'),
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  onTap: () => showTouchNumpad(
                    context: ctx,
                    controller: pinCtrl,
                    title: 'Code PIN de $toName (validation)',
                    suffix: '',
                    obscure: true,
                    onChanged: () => setD(() => pinError = null),
                  ),
                  decoration: InputDecoration(
                    labelText: 'Code PIN de $toName (ou Gérant) *',
                    hintText: 'Validation obligatoire du destinataire',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: const Icon(Icons.dialpad_rounded, size: 20),
                    errorText: pinError,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton.icon(
              key: const Key('confirm_shift_transfer_btn'),
              onPressed: waitingForFrom == 0
                  ? null
                  : () {
                      final enteredPin = pinCtrl.text.trim();
                      final receiver = activeStaff
                          .where((s) => s.name == toName)
                          .firstOrNull;
                      final validReceiverPin = receiver != null &&
                          enteredPin.isNotEmpty &&
                          receiver.pinCode == enteredPin;
                      final validManagerPin = enteredPin.isNotEmpty &&
                          store.verifyManagerPin(enteredPin) != null;
                      if (!validReceiverPin && !validManagerPin) {
                        setD(() => pinError =
                            'Code PIN invalide : saisissez le PIN de $toName ou d\'un gérant.');
                        return;
                      }
                      final moved = mode == 0
                          ? store.transferShiftCashier(fromName, toName)
                          : store.transferShiftServer(fromName, toName);
                      Navigator.of(ctx).pop();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '✅ $moved table(s)/commande(s) transférée(s) de $fromName vers $toName (validé par PIN).',
                            ),
                          ),
                        );
                      }
                    },
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: Text('Valider & Transférer ($waitingForFrom)'),
            ),
          ],
        );
      },
    ),
  );
  pinCtrl.dispose();
}

/// Opens the "Rapport X (X Caissier / X Général)" with LIVE 80mm screen preview
/// before optional printing (zero paper waste).
Future<void> showReportXDialog(
  BuildContext context,
  PosStore store,
) async {
  final p = FullTekThemes.paletteOf(context);
  final activeStaff = store.staff.where((s) => s.isActive).toList();
  String selectedScope = store.currentStaff?.name ?? '__ALL__';
  if (selectedScope != '__ALL__' &&
      !activeStaff.any((s) => s.name == selectedScope)) {
    selectedScope = '__ALL__';
  }

  String computeText(String scope) {
    final isTerm = scope.startsWith('__TERM__:');
    final termCode = isTerm ? scope.substring('__TERM__:'.length) : null;
    return store.generateReportX80mm(
      staffName: (scope == '__ALL__' || isTerm) ? null : scope,
      terminalCode: termCode,
    );
  }

  String computeTitle(String scope) {
    final isTerm = scope.startsWith('__TERM__:');
    final termCode = isTerm ? scope.substring('__TERM__:'.length) : null;
    return scope == '__ALL__'
        ? 'Rapport X Général (Consolidé)'
        : (isTerm
            ? 'Rapport X Terminal · $termCode'
            : 'Rapport X Caissier · $scope (Multi-Terminaux)');
  }

  final wantPrint = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        final previewText = computeText(selectedScope);
        return AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.assessment_outlined, color: p.accent, size: 24),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Aperçu Rapport X (Sans clôture · Éco-Papier)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  key: const Key('report_x_scope_dropdown'),
                  initialValue: selectedScope,
                  decoration: const InputDecoration(
                    labelText: 'Périmètre du Rapport X',
                    prefixIcon: Icon(Icons.person_search_rounded),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '__ALL__',
                      child: Text('📊 X Général (Tous terminaux · Consolidé)'),
                    ),
                    ...store.market.activeTerminals.map(
                      (t) => DropdownMenuItem(
                        value: '__TERM__:${t.code}',
                        child: Text('🖥️ X Terminal · ${t.code} (${t.name})'),
                      ),
                    ),
                    ...activeStaff.map(
                      (s) => DropdownMenuItem(
                        value: s.name,
                        child: Text('👤 X Caissier · ${s.name} (Tous terminaux)'),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setD(() => selectedScope = v);
                  },
                ),
                const SizedBox(height: 10),
                Container(
                  constraints: const BoxConstraints(maxHeight: 420),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFDF7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      previewText,
                      style: const TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: 11.5,
                        height: 1.32,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer (Sans imprimer)'),
            ),
            ElevatedButton.icon(
              key: const Key('print_report_x_btn'),
              onPressed: () => Navigator.of(ctx).pop(selectedScope),
              icon: const Icon(Icons.print_rounded, size: 18),
              label: const Text('Imprimer X (80mm)'),
            ),
          ],
        );
      },
    ),
  );

  if (wantPrint != null && context.mounted) {
    final text = computeText(wantPrint);
    final title = computeTitle(wantPrint);
    final caisseCfg = store.stationPrinters['CAISSE'];
    final canDirect = store.silentDirectPrintEnabled &&
        caisseCfg != null &&
        caisseCfg['enabled'] == true &&
        '${caisseCfg['target'] ?? ''}'.trim().isNotEmpty;
    if (canDirect) {
      final err = await store.sendDirectPrintJob(
        stationKey: 'CAISSE',
        text: text,
        openDrawerOverride: false,
      );
      if (!context.mounted) return;
      if (err == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('🖨️ $title imprimé directement !')),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red.shade700,
          content: Text('⚠️ Imprimante Caisse : $err'),
        ),
      );
      return;
    }
    showReceiptPreviewDialog(
      context,
      title: '📄 $title',
      subtitle: 'Lecture intermédiaire — Compteurs non remis à zéro',
      receiptText: text,
    );
  }
}

/// Sélecteur & Centre de Contrôle Multi-Postes, Bornes, Tablettes, Afficheurs, Back-Office & Réseau.
/// Retourne le [MarketTerminal] sélectionné pour permettre le Démarrage Auto sur son écran dédié.
Future<MarketTerminal?> showPosTerminalSelectorDialog(
  BuildContext context,
  PosStore store, {
  bool isInitialPrompt = false,
}) async {
  final p = FullTekThemes.paletteOf(context);
  final mkt = store.market;
  final codeCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  final locCtrl = TextEditingController();
  final ipCtrl = TextEditingController();

  bool showForm = false;
  String? editingId;
  String formRole = 'POS';
  String formAutoStartView = 'pos';
  bool formAutoStartEnabled = true;
  bool formAllowCheckout = true;
  String formNetworkMode = 'HYBRID';
  bool formActive = true;
  final isMarketTenant = store.tenantModule == 'market' ||
      Uri.base.host.toLowerCase().contains('market.');
  final depotLedger = DepotPosLinkService.load(
    store.tenantCode,
    isMarket: isMarketTenant,
  );
  String formDepotId = DepotPosLinkService.linkedDepotForTerminal(
    store.tenantCode,
    mkt.activeTerminal.code,
    isMarket: isMarketTenant,
  ).id;
  String roleFilter = 'ALL';
  String? lockErr;
  MarketTerminal? chosenTerminal;

  final currentStaffName = store.currentStaff?.name ?? 'Caisse';
  final isAdminOrManager = store.currentStaff == null ||
      store.canCurrent(PosPermission.manageNetworkTerminals) ||
      store.currentStaff?.role == PosRole.owner ||
      store.currentStaff?.role == PosRole.adminSite;

  Color roleColor(String role) => switch (role) {
        'TABLET_POS' => const Color(0xFF10B981),
        'SELF_CHECKOUT' => const Color(0xFF06B6D4),
        'PRICE_CHECKER' => const Color(0xFF14B8A6),
        'BACKOFFICE' => const Color(0xFFD97706),
        'ACCOUNTING' => const Color(0xFF7C3AED),
        _ => const Color(0xFF0EA5E9),
      };

  void startNewForm() {
    editingId = null;
    formRole = 'POS';
    formAutoStartView = 'pos';
    formAutoStartEnabled = true;
    formAllowCheckout = true;
    formNetworkMode = 'HYBRID';
    formActive = true;
    formDepotId = depotLedger.depots.first.id;
    codeCtrl.clear();
    nameCtrl.clear();
    locCtrl.clear();
    ipCtrl.text = 'Auto (Cloud / Wi-Fi)';
    showForm = true;
  }

  void startEditForm(MarketTerminal t) {
    editingId = t.id;
    formRole = t.role;
    formAutoStartView = t.autoStartView;
    formAutoStartEnabled = t.autoStartEnabled;
    formAllowCheckout = t.allowSimultaneousCheckout;
    formNetworkMode = t.networkMode;
    formActive = t.active;
    formDepotId = DepotPosLinkService.linkedDepotForTerminal(
      store.tenantCode,
      t.code,
      isMarket: isMarketTenant,
    ).id;
    codeCtrl.text = t.code;
    nameCtrl.text = t.name;
    locCtrl.text = t.location;
    ipCtrl.text = t.ipOrHost;
    showForm = true;
  }

  await showDialog<void>(
    context: context,
    barrierDismissible: !isInitialPrompt,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final allTerms = mkt.terminals;
        final filteredTerms = allTerms.where((t) {
          if (roleFilter != 'ALL' && t.role != roleFilter) return false;
          if (!isAdminOrManager && !t.active) return false;
          return true;
        }).toList();
        final currentId = mkt.activeTerminal.id;
        final onlineCount = allTerms.where((t) => t.isOnlineNow).length;
        final activeCount = allTerms.where((t) => t.active).length;
        final cloudConnected =
            store.cloudJwtToken != null && store.cloudJwtToken!.isNotEmpty;
        final hasAllRecommendedRoles = const [
          'POS',
          'TABLET_POS',
          'SELF_CHECKOUT',
          'PRICE_CHECKER',
          'BACKOFFICE',
          'ACCOUNTING',
        ].every((r) => allTerms.any((t) => t.role == r));

        Widget filterChip(String value, String label) {
          final sel = roleFilter == value;
          return Padding(
            padding: const EdgeInsets.only(right: 6, bottom: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: () => setDlg(() => roleFilter = value),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: sel ? p.primary : p.surfaceAlt,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: sel ? p.primary : p.border),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: sel ? p.onPrimary : p.textPrimary,
                  ),
                ),
              ),
            ),
          );
        }

        final isNarrow = MediaQuery.of(ctx).size.width < 600;
        return AlertDialog(
          backgroundColor: p.surface,
          insetPadding: EdgeInsets.symmetric(
            horizontal: isNarrow ? 10 : 32,
            vertical: isNarrow ? 12 : 24,
          ),
          titlePadding: EdgeInsets.fromLTRB(
            isNarrow ? 12 : 18,
            isNarrow ? 12 : 16,
            isNarrow ? 12 : 18,
            8,
          ),
          contentPadding: EdgeInsets.fromLTRB(
            isNarrow ? 12 : 18,
            6,
            isNarrow ? 12 : 18,
            8,
          ),
          title: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0EA5E9).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.hub_rounded,
                        color: Color(0xFF0EA5E9), size: 20),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isNarrow ? 235 : 420,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Parc Postes, Bornes & Tablettes',
                          style: TextStyle(
                            fontSize: isNarrow ? 14.5 : 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'Caisses, Tablettes, Bornes & Réseau',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isAdminOrManager && !hasAllRecommendedRoles)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: OutlinedButton.icon(
                        onPressed: () {
                          mkt.ensureRecommendedPostTypes();
                          setDlg(() {});
                        },
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                        label: const Text('+ Postes Types',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ),
                  if (isAdminOrManager)
                    FilledButton.tonalIcon(
                      onPressed: () => setDlg(() {
                        if (showForm) {
                          showForm = false;
                          editingId = null;
                        } else {
                          startNewForm();
                        }
                      }),
                      icon: Icon(
                        showForm ? Icons.close_rounded : Icons.add_rounded,
                        size: 16,
                      ),
                      label: Text(showForm ? 'Fermer' : '+ Poste'),
                    ),
                ],
              ),
            ],
          ),
          content: SizedBox(
            width: isNarrow ? MediaQuery.of(ctx).size.width - 36 : 720,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Bandeau Statut Réseau & Synchronisation Temps Réel
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: p.surfaceAlt.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.circle,
                                size: 9, color: Color(0xFF10B981)),
                            const SizedBox(width: 5),
                            Text(
                              '$onlineCount en ligne / $activeCount postes actifs',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              cloudConnected
                                  ? Icons.cloud_done_rounded
                                  : Icons.wifi_tethering_rounded,
                              size: 15,
                              color: cloudConnected
                                  ? const Color(0xFF0EA5E9)
                                  : const Color(0xFFF59E0B),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              cloudConnected
                                  ? 'Réseau Cloud Temps Réel + Cache Hors-Ligne'
                                  : 'Mode Local / Hors-Ligne (Sync auto au retour)',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        if (mkt.isAutoStartLockedOnThisDevice)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF7C3AED)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Text(
                              '⚡ Démarrage Auto verrouillé sur cet appareil',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF7C3AED),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Filtres par type de poste
                  Wrap(
                    children: [
                      filterChip('ALL', 'Tous (${allTerms.length})'),
                      filterChip('POS', '🖥️ Caisses'),
                      filterChip('TABLET_POS', '📱 Tablettes'),
                      filterChip('SELF_CHECKOUT', '🛒 Bornes'),
                      filterChip('PRICE_CHECKER', '🏷️ Afficheurs'),
                      filterChip('BACKOFFICE', '📦 Back-Office'),
                      filterChip('ACCOUNTING', '📊 Compta'),
                    ],
                  ),

                  // Formulaire Création / Modification de poste
                  if (showForm && isAdminOrManager) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(top: 4, bottom: 10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: roleColor(formRole).withValues(alpha: 0.55)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            editingId == null
                                ? 'Nouveau Poste / Borne / Tablette Réseau'
                                : 'Modifier le poste ${codeCtrl.text.trim().toUpperCase()}',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                              color: roleColor(formRole),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              SizedBox(
                                width: 95,
                                child: TextField(
                                  controller: codeCtrl,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'Code',
                                    hintText: 'C${allTerms.length + 1}',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: DropdownButtonFormField<String>(
                                  value: formRole,
                                  isDense: true,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'Type / Rôle du poste',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'POS',
                                        child: Text('🖥️ Caisse Fixe (POS)')),
                                    DropdownMenuItem(
                                        value: 'TABLET_POS',
                                        child: Text(
                                            '📱 Tablette Mobile (Encaissement)')),
                                    DropdownMenuItem(
                                        value: 'SELF_CHECKOUT',
                                        child: Text('🛒 Borne Self-Checkout')),
                                    DropdownMenuItem(
                                        value: 'PRICE_CHECKER',
                                        child: Text('🏷️ Afficheur de Prix')),
                                    DropdownMenuItem(
                                        value: 'BACKOFFICE',
                                        child: Text(
                                            '📦 Poste Back-Office / Réception')),
                                    DropdownMenuItem(
                                        value: 'ACCOUNTING',
                                        child: Text(
                                            '📊 Poste Comptabilité / Finance')),
                                  ],
                                  onChanged: (v) {
                                    if (v == null) return;
                                    setDlg(() {
                                      formRole = v;
                                      formAutoStartView = MarketTerminal
                                          .defaultAutoStartForRole(v);
                                      formAllowCheckout = v == 'POS' ||
                                          v == 'TABLET_POS' ||
                                          v == 'SELF_CHECKOUT';
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: nameCtrl,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'Nom du poste',
                                    hintText:
                                        'Ex: Tablette 2, Compta, Réception...',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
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
                                  controller: locCtrl,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'Emplacement',
                                    hintText: 'Comptoir, Rayon, Bureau...',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  value: formNetworkMode,
                                  isDense: true,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'Mode Réseau',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'HYBRID',
                                        child: Text('Hybride Cloud + Local')),
                                    DropdownMenuItem(
                                        value: 'CLOUD_SYNC',
                                        child: Text('Cloud Temps Réel')),
                                    DropdownMenuItem(
                                        value: 'LAN_LOCAL',
                                        child: Text('LAN / Wi-Fi Magasin')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setDlg(() => formNetworkMode = v);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: ipCtrl,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'IP / Hôte réseau',
                                    hintText: '192.168.1.20',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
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
                                  value: formAutoStartView,
                                  isDense: true,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'Écran de Démarrage Auto',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'pos',
                                        child: Text('Caisse / Tablette POS')),
                                    DropdownMenuItem(
                                        value: 'kiosk',
                                        child: Text('Borne Self-Checkout')),
                                    DropdownMenuItem(
                                        value: 'pricechecker',
                                        child:
                                            Text('Afficheur / Vérif. Prix')),
                                    DropdownMenuItem(
                                        value: 'backoffice_stock',
                                        child: Text('Réception & Stock (BR)')),
                                    DropdownMenuItem(
                                        value: 'backoffice_accounting',
                                        child: Text('Comptabilité & Finance')),
                                    DropdownMenuItem(
                                        value: 'backoffice',
                                        child: Text('Back-Office ERP Général')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setDlg(() => formAutoStartView = v);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              FilterChip(
                                selected: formAutoStartEnabled,
                                label: const Text('⚡ Auto-Start',
                                    style: TextStyle(fontSize: 11.5)),
                                onSelected: (v) =>
                                    setDlg(() => formAutoStartEnabled = v),
                              ),
                              const SizedBox(width: 6),
                              FilterChip(
                                selected: formAllowCheckout,
                                label: const Text('💳 Encaissement',
                                    style: TextStyle(fontSize: 11.5)),
                                onSelected: (v) =>
                                    setDlg(() => formAllowCheckout = v),
                              ),
                            ],
                          ),
                          if (depotLedger.depots.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              value: depotLedger.depots
                                      .any((d) => d.id == formDepotId)
                                  ? formDepotId
                                  : depotLedger.depots.first.id,
                              isDense: true,
                              isExpanded: true,
                              decoration: InputDecoration(
                                isDense: true,
                                labelText:
                                    '🏬 Dépôt lié à cette Caisse (Déduction Stock auto)',
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                              items: depotLedger.depots
                                  .map((d) => DropdownMenuItem(
                                        value: d.id,
                                        child: Text(
                                          '${d.iconEmoji} ${d.name}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setDlg(() => formDepotId = v);
                                }
                              },
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: () => setDlg(() {
                                  showForm = false;
                                  editingId = null;
                                }),
                                child: const Text('Annuler'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                onPressed: () {
                                  final nextNum = allTerms.length + 1;
                                  final defaultPrefix = switch (formRole) {
                                    'TABLET_POS' => 'TAB$nextNum',
                                    'SELF_CHECKOUT' => 'BRN$nextNum',
                                    'PRICE_CHECKER' => 'PRX$nextNum',
                                    _ => 'C$nextNum',
                                  };
                                  final code = codeCtrl.text.trim().isEmpty
                                      ? defaultPrefix
                                      : codeCtrl.text.trim().toUpperCase();
                                  final name = nameCtrl.text.trim().isEmpty
                                      ? '$code · ${MarketTerminal(id: '', code: code, name: '', role: formRole).roleShortLabel}'
                                      : nameCtrl.text.trim();
                                  final loc = locCtrl.text.trim().isEmpty
                                      ? 'Magasin'
                                      : locCtrl.text.trim();
                                  final ip = ipCtrl.text.trim().isEmpty
                                      ? 'Auto (Cloud / Wi-Fi)'
                                      : ipCtrl.text.trim();

                                  if (editingId != null) {
                                    final existing = allTerms.firstWhere(
                                        (e) => e.id == editingId);
                                    mkt.upsertTerminal(existing.copyWith(
                                      code: code,
                                      name: name,
                                      location: loc,
                                      role: formRole,
                                      autoStartView: formAutoStartView,
                                      autoStartEnabled: formAutoStartEnabled,
                                      allowSimultaneousCheckout:
                                          formAllowCheckout,
                                      networkMode: formNetworkMode,
                                      ipOrHost: ip,
                                      active: formActive,
                                    ));
                                  } else {
                                    final newId =
                                        'term-${code.toLowerCase()}-${DateTime.now().millisecondsSinceEpoch}';
                                    mkt.upsertTerminal(MarketTerminal(
                                      id: newId,
                                      code: code,
                                      name: name,
                                      location: loc,
                                      role: formRole,
                                      autoStartView: formAutoStartView,
                                      autoStartEnabled: formAutoStartEnabled,
                                      allowSimultaneousCheckout:
                                          formAllowCheckout,
                                      networkMode: formNetworkMode,
                                      ipOrHost: ip,
                                      active: true,
                                    ));
                                  }
                                  // Enregistrer la liaison Dépôt <-> Poste Caisse
                                  final stDep = DepotPosLinkService.load(
                                    store.tenantCode,
                                    isMarket: isMarketTenant,
                                  );
                                  stDep.posDepotLinks[code] = formDepotId;
                                  DepotPosLinkService.save(
                                    store.tenantCode,
                                    stDep,
                                  );
                                  setDlg(() {
                                    showForm = false;
                                    editingId = null;
                                  });
                                },
                                icon: const Icon(Icons.save_rounded, size: 16),
                                label: Text(editingId == null
                                    ? 'Enregistrer le poste'
                                    : 'Mettre à jour'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Liste des postes
                  const SizedBox(height: 4),
                  ...filteredTerms.map((t) {
                    final isSelected = t.id == currentId;
                    final occupiedByOther = t.isOccupiedByOther(
                      currentStaffName,
                      currentDeviceId: mkt.localTerminalDeviceId,
                      isCurrentLocalTerminal: isSelected,
                    );
                    final rColor = roleColor(t.role);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: !t.active
                            ? p.surfaceAlt.withValues(alpha: 0.35)
                            : (occupiedByOther
                                ? const Color(0xFFDC2626)
                                    .withValues(alpha: 0.08)
                                : (isSelected
                                    ? rColor.withValues(alpha: 0.13)
                                    : p.surfaceAlt.withValues(alpha: 0.65))),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: !t.active
                              ? p.border
                              : (occupiedByOther
                                  ? const Color(0xFFDC2626)
                                      .withValues(alpha: 0.6)
                                  : (isSelected ? rColor : p.border)),
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: !t.active
                            ? null
                            : () {
                                final err = mkt.selectActiveTerminal(
                                  t.id,
                                  markConfirmed: true,
                                  staffName: currentStaffName,
                                );
                                if (err != null) {
                                  // Sélectionner visuellement ce poste pour permettre "Reprendre ce poste" en 1 clic
                                  setDlg(() => lockErr = err);
                                  showDialog<bool>(
                                    context: ctx,
                                    builder: (dCtx) => AlertDialog(
                                      title: Text('Reprendre ${t.code} ?'),
                                      content: Text(
                                        '$err\n\nVoulez-vous forcer l\'ouverture de ${t.code} sur cet ordinateur ?',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(dCtx, false),
                                          child: const Text('Annuler'),
                                        ),
                                        FilledButton.icon(
                                          onPressed: () =>
                                              Navigator.pop(dCtx, true),
                                          icon: const Icon(
                                              Icons.lock_open_rounded,
                                              size: 16),
                                          label: Text('Ouvrir ${t.code} ici'),
                                        ),
                                      ],
                                    ),
                                  ).then((take) {
                                    if (take == true) {
                                      mkt.selectActiveTerminal(
                                        t.id,
                                        markConfirmed: true,
                                        staffName: currentStaffName,
                                        forceTakeover: true,
                                      );
                                      chosenTerminal = mkt.activeTerminal;
                                      if (ctx.mounted) Navigator.of(ctx).pop();
                                    }
                                  });
                                  return;
                                }
                                store.logAuditEvent(
                                  action: 'CONNEXION POSTE',
                                  comment:
                                      'Poste actif : ${t.code} · ${t.name} [${t.roleLabel}] ($currentStaffName)',
                                );
                                chosenTerminal = mkt.activeTerminal;
                                Navigator.of(ctx).pop();
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 54,
                                    height: 44,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: !t.active
                                          ? p.textMuted.withValues(alpha: 0.25)
                                          : (occupiedByOther
                                              ? const Color(0xFFDC2626)
                                              : (isSelected
                                                  ? rColor
                                                  : rColor.withValues(
                                                      alpha: 0.16))),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          t.roleEmoji,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                        Text(
                                          t.code,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12.5,
                                            color: (isSelected ||
                                                    occupiedByOther)
                                                ? Colors.white
                                                : rColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          t.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13.5,
                                            color: !t.active
                                                ? p.textMuted
                                                : p.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 7,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: rColor.withValues(
                                                    alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                t.roleShortLabel,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                  color: rColor,
                                                ),
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 7,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: p.surface
                                                    .withValues(alpha: 0.8),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                                border:
                                                    Border.all(color: p.border),
                                              ),
                                              child: Text(
                                                t.liveStatusLabel,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                            ),
                                            Builder(builder: (_) {
                                              final dep = DepotPosLinkService
                                                  .linkedDepotForTerminal(
                                                store.tenantCode,
                                                t.code,
                                                isMarket: isMarketTenant,
                                              );
                                              return Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF059669)
                                                      .withValues(alpha: 0.14),
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                  border: Border.all(
                                                    color:
                                                        const Color(0xFF059669)
                                                            .withValues(
                                                                alpha: 0.45),
                                                  ),
                                                ),
                                                child: Text(
                                                  '${dep.iconEmoji} ${dep.name}',
                                                  style: const TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w800,
                                                    color: Color(0xFF10B981),
                                                  ),
                                                ),
                                              );
                                            }),
                                            if (occupiedByOther)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFDC2626)
                                                      .withValues(alpha: 0.16),
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                ),
                                                child: Text(
                                                  '🔒 ${t.activeStaffName}',
                                                  style: const TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w800,
                                                    color: Color(0xFFDC2626),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isSelected && !occupiedByOther)
                                    const Padding(
                                      padding: EdgeInsets.only(left: 6),
                                      child: Icon(Icons.check_circle_rounded,
                                          color: Color(0xFF10B981), size: 22),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${t.location} · ${t.networkModeLabel} (${t.ipOrHost})'
                                      '${t.autoStartEnabled ? ' · ⚡ Auto: ${t.autoStartLabel}' : ''}'
                                      '${t.role == 'TABLET_POS' && t.allowSimultaneousCheckout ? ' · 💳 Encaissement simultané' : ''}'
                                      '${t.activeStaffName.isNotEmpty && !occupiedByOther ? ' · Opérateur: ${t.activeStaffName}' : ''}',
                                      style: TextStyle(
                                          fontSize: 11, color: p.textMuted),
                                    ),
                                  ),
                                  if (occupiedByOther && isAdminOrManager)
                                    TextButton(
                                      onPressed: () {
                                        mkt.releaseTerminal(t.id);
                                        setDlg(() => lockErr = null);
                                      },
                                      child: const Text('Libérer',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFFDC2626),
                                              fontWeight: FontWeight.w800)),
                                    ),
                                  if (isAdminOrManager)
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Configurer ce poste',
                                      icon: Icon(Icons.edit_outlined,
                                          size: 17, color: p.textMuted),
                                      onPressed: () =>
                                          setDlg(() => startEditForm(t)),
                                    ),
                                  if (isAdminOrManager && !isSelected)
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: t.active
                                          ? 'Désactiver ce poste'
                                          : 'Réactiver ce poste',
                                      icon: Icon(
                                        t.active
                                            ? Icons.power_settings_new_rounded
                                            : Icons.play_circle_outline_rounded,
                                        size: 18,
                                        color: t.active
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFF10B981),
                                      ),
                                      onPressed: () {
                                        mkt.toggleTerminalActive(
                                            t.id, !t.active);
                                        setDlg(() {});
                                      },
                                    ),
                                  if (isAdminOrManager &&
                                      allTerms.length > 1 &&
                                      !isSelected &&
                                      !occupiedByOther)
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Supprimer ce poste',
                                      icon: Icon(Icons.delete_outline_rounded,
                                          size: 17, color: p.textMuted),
                                      onPressed: () {
                                        mkt.deleteTerminal(t.id);
                                        setDlg(() {});
                                      },
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),

                  if (lockErr != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626).withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: const Color(0xFFDC2626)
                                .withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              lockErr!,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            onPressed: () {
                              mkt.selectActiveTerminal(
                                mkt.activeTerminal.id,
                                markConfirmed: true,
                                staffName: currentStaffName,
                                forceTakeover: true,
                              );
                              chosenTerminal = mkt.activeTerminal;
                              Navigator.of(ctx).pop();
                            },
                            icon: const Icon(Icons.lock_open_rounded, size: 15),
                            label: const Text('Reprendre ce poste',
                                style: TextStyle(fontSize: 11.5)),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Option Démarrage Auto sur cet appareil
                  const SizedBox(height: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF7C3AED).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color:
                              const Color(0xFF7C3AED).withValues(alpha: 0.35)),
                    ),
                    child: SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: mkt.isAutoStartLockedOnThisDevice,
                      onChanged: (val) {
                        mkt.setAutoStartLockForThisDevice(val);
                        setDlg(() {});
                      },
                      title: const Text(
                        '🔒 Démarrage Auto verrouillé sur cet appareil',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        'Idéal pour Borne Self-Checkout, Afficheur de Prix mural, Tablette, Poste Compta ou Réception : ouvre directement l’écran du poste au lancement.',
                        style: TextStyle(fontSize: 10.5, color: p.textMuted),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton.icon(
              onPressed: () {
                final err = mkt.selectActiveTerminal(
                  mkt.activeTerminal.id,
                  markConfirmed: true,
                  staffName: currentStaffName,
                );
                if (err != null) {
                  setDlg(() => lockErr = err);
                  return;
                }
                chosenTerminal = mkt.activeTerminal;
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.rocket_launch_rounded, size: 17),
              label: Text(
                'Lancer ${mkt.activeTerminal.code} · ${mkt.activeTerminal.autoStartLabel}',
              ),
            ),
          ],
        );
      },
    ),
  );
  codeCtrl.dispose();
  nameCtrl.dispose();
  locCtrl.dispose();
  ipCtrl.dispose();
  return chosenTerminal;
}
