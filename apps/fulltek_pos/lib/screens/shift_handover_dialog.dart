import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../models/pos_models.dart';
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

/// Opens the "Rapport X (X Caissier / X Général)" selector & 80mm preview.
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

  final chosen = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        backgroundColor: p.surface,
        title: Row(
          children: [
            Icon(Icons.assessment_outlined, color: p.accent, size: 24),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Rapport X (Lecture sans clôture)',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Affiche et imprime le bilan intermédiaire sans remettre les compteurs à zéro.',
                style: TextStyle(fontSize: 12.5, color: p.textMuted),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('report_x_scope_dropdown'),
                initialValue: selectedScope,
                decoration: const InputDecoration(
                  labelText: 'Périmètre du Rapport X',
                  prefixIcon: Icon(Icons.person_search_rounded),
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
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(store.i18n.t('cancel')),
          ),
          ElevatedButton.icon(
            key: const Key('print_report_x_btn'),
            onPressed: () => Navigator.of(ctx).pop(selectedScope),
            icon: const Icon(Icons.print_rounded, size: 18),
            label: const Text('Afficher / Imprimer X'),
          ),
        ],
      ),
    ),
  );

  if (chosen != null && context.mounted) {
    final isTerm = chosen.startsWith('__TERM__:');
    final termCode = isTerm ? chosen.substring('__TERM__:'.length) : null;
    final text = store.generateReportX80mm(
      staffName: (chosen == '__ALL__' || isTerm) ? null : chosen,
      terminalCode: termCode,
    );
    final title = chosen == '__ALL__'
        ? 'Rapport X Général (Consolidé)'
        : (isTerm
            ? 'Rapport X Terminal · $termCode'
            : 'Rapport X Caissier · $chosen (Multi-Terminaux)');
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

/// Sélecteur & Gestionnaire Multi-Terminaux (C1, C2, C3…) partagé entre Market & Resto.
Future<void> showPosTerminalSelectorDialog(
  BuildContext context,
  PosStore store, {
  bool isInitialPrompt = false,
}) async {
  final p = FullTekThemes.paletteOf(context);
  final mkt = store.market;
  final codeCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  final locCtrl = TextEditingController();
  bool showAddForm = false;
  String? lockErr;
  final currentStaffName = store.currentStaff?.name ?? 'Caisse';
  final isAdminOrManager = store.currentStaff?.role == PosRole.owner ||
      store.currentStaff?.role == PosRole.adminSite ||
      store.currentStaff?.role == PosRole.manager;

  await showDialog<void>(
    context: context,
    barrierDismissible: !isInitialPrompt,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final terms = mkt.activeTerminals;
        final currentId = mkt.activeTerminal.id;
        return AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              const Icon(Icons.desktop_windows_rounded,
                  color: Color(0xFF0EA5E9)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sélection du Terminal de Caisse',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      'Choisissez le poste sur lequel vous travaillez (C1, C2, C3…)',
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () => setDlg(() => showAddForm = !showAddForm),
                icon: Icon(
                  showAddForm ? Icons.close_rounded : Icons.add_rounded,
                  size: 16,
                ),
                label: Text(showAddForm ? 'Fermer' : '+ Poste'),
              ),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showAddForm) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: const Color(0xFF0EA5E9)
                                .withValues(alpha: 0.45)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Nouveau Terminal de Caisse',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12.5),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              SizedBox(
                                width: 90,
                                child: TextField(
                                  controller: codeCtrl,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'Code',
                                    hintText: 'C${terms.length + 1}',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: nameCtrl,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'Nom du poste',
                                    hintText: 'Ex: Caisse ${terms.length + 1}',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: locCtrl,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: 'Emplacement',
                                    hintText: 'Ex: Salle, Comptoir, Terrasse',
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.icon(
                              onPressed: () {
                                final nextNum = mkt.terminals.length + 1;
                                final code = codeCtrl.text.trim().isEmpty
                                    ? 'C$nextNum'
                                    : codeCtrl.text.trim().toUpperCase();
                                final name = nameCtrl.text.trim().isEmpty
                                    ? 'Caisse $nextNum'
                                    : nameCtrl.text.trim();
                                final loc = locCtrl.text.trim().isEmpty
                                    ? 'Comptoir'
                                    : locCtrl.text.trim();
                                final newId =
                                    'term-${code.toLowerCase()}-${DateTime.now().millisecondsSinceEpoch}';
                                mkt.upsertTerminal(MarketTerminal(
                                  id: newId,
                                  code: code,
                                  name: name,
                                  location: loc,
                                ));
                                codeCtrl.clear();
                                nameCtrl.clear();
                                locCtrl.clear();
                                setDlg(() => showAddForm = false);
                              },
                              icon: const Icon(Icons.save_rounded, size: 16),
                              label: const Text('Ajouter ce terminal'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  ...terms.map((t) {
                    final isSelected = t.id == currentId;
                    final occupiedByOther =
                        t.isOccupiedByOther(currentStaffName);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: occupiedByOther
                            ? const Color(0xFFDC2626).withValues(alpha: 0.08)
                            : (isSelected
                                ? const Color(0xFF0EA5E9)
                                    .withValues(alpha: 0.14)
                                : p.surfaceAlt.withValues(alpha: 0.65)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: occupiedByOther
                              ? const Color(0xFFDC2626).withValues(alpha: 0.6)
                              : (isSelected
                                  ? const Color(0xFF0EA5E9)
                                  : p.border),
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: ListTile(
                        onTap: () {
                          final err = mkt.selectActiveTerminal(
                            t.id,
                            markConfirmed: true,
                            staffName: currentStaffName,
                          );
                          if (err != null) {
                            setDlg(() => lockErr = err);
                            return;
                          }
                          store.logAuditEvent(
                            action: 'CONNEXION TERMINAL',
                            comment:
                                'Poste actif : ${t.code} · ${t.name} ($currentStaffName)',
                          );
                          Navigator.of(ctx).pop();
                        },
                        leading: Container(
                          width: 48,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: occupiedByOther
                                ? const Color(0xFFDC2626)
                                : (isSelected
                                    ? const Color(0xFF0EA5E9)
                                    : p.primary.withValues(alpha: 0.16)),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            t.code,
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                              color: (isSelected || occupiedByOther)
                                  ? Colors.white
                                  : p.primary,
                            ),
                          ),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                t.name,
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            if (occupiedByOther)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDC2626)
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '🔒 Occupé par ${t.activeStaffName}',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          '${t.location} · Préfixe tickets : ${t.code}-'
                          '${t.activeStaffName.isNotEmpty && !occupiedByOther ? ' · Session : ${t.activeStaffName}' : ''}',
                          style:
                              TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (occupiedByOther && isAdminOrManager)
                              TextButton(
                                onPressed: () {
                                  mkt.releaseTerminal(t.id);
                                  setDlg(() => lockErr = null);
                                },
                                child: const Text('Libérer',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFFDC2626),
                                        fontWeight: FontWeight.w800)),
                              ),
                            if (isSelected && !occupiedByOther)
                              const Icon(Icons.check_circle_rounded,
                                  color: Color(0xFF10B981), size: 22),
                            if (terms.length > 1 &&
                                !isSelected &&
                                !occupiedByOther)
                              IconButton(
                                tooltip: 'Supprimer ce poste',
                                icon: Icon(Icons.delete_outline_rounded,
                                    size: 18, color: p.textMuted),
                                onPressed: () {
                                  mkt.deleteTerminal(t.id);
                                  setDlg(() {});
                                },
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
                  if (lockErr != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      lockErr!,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ],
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
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.check_rounded, size: 17),
              label: Text(
                  'Continuer sur ${mkt.activeTerminal.code} (${mkt.activeTerminal.name})'),
            ),
          ],
        );
      },
    ),
  );
  codeCtrl.dispose();
  nameCtrl.dispose();
  locCtrl.dispose();
}
