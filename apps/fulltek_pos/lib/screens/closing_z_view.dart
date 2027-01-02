import 'dart:async';
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/daily_backup_service.dart';
import '../services/export_helper.dart';
import '../services/receipt_formatter.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/finance_diagnostic_audit_dialog.dart';
import '../widgets/permission_pin_guard.dart';
import '../widgets/touch_numpad.dart';
import 'checkout_dialog.dart';
import 'shift_handover_dialog.dart';

class ClosingZView extends StatefulWidget {
  final PosStore store;
  const ClosingZView({super.key, required this.store});

  @override
  State<ClosingZView> createState() => _ClosingZViewState();
}

class _ClosingZViewState extends State<ClosingZView> {
  final _cashCtrl = TextEditingController(text: '0');
  final _bankilyCtrl = TextEditingController(text: '0');
  final _masriviCtrl = TextEditingController(text: '0');
  final _sedadCtrl = TextEditingController(text: '0');
  final _bimbankCtrl = TextEditingController(text: '0');
  final _clickCtrl = TextEditingController(text: '0');
  final Map<String, TextEditingController> _otherWalletCtrls = {};
  bool _syncingBeforeZ = false;
  String? _lastPreZSyncMsg;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      if (!mounted) return;
      setState(() => _syncingBeforeZ = true);
      final msg = await widget.store.syncAllDevicesBeforeZ();
      if (mounted) {
        setState(() {
          _syncingBeforeZ = false;
          _lastPreZSyncMsg = msg;
        });
      }
    });
  }

  // Period filter for Rapport Z / X consultation (today | yesterday | week | month | year | all | custom)
  String _zPeriod = 'today';
  DateTime _zFromDate = DateTime(
      DateTime.now().year, DateTime.now().month, DateTime.now().day);
  DateTime _zToDate = DateTime.now();

  void _selectZPeriod(String preset) {
    final todayBiz = widget.store.currentBusinessDate;
    setState(() {
      _zPeriod = preset;
      switch (preset) {
        case 'today':
          _zFromDate = todayBiz;
          _zToDate = todayBiz;
          break;
        case 'yesterday':
          final y = todayBiz.subtract(const Duration(days: 1));
          _zFromDate = y;
          _zToDate = y;
          break;
        case 'week':
          _zFromDate = todayBiz.subtract(const Duration(days: 6));
          _zToDate = todayBiz;
          break;
        case 'month':
          _zFromDate = todayBiz.subtract(const Duration(days: 29));
          _zToDate = todayBiz;
          break;
        case 'year':
          _zFromDate = DateTime(todayBiz.year, 1, 1);
          _zToDate = todayBiz;
          break;
        case 'all':
          _zFromDate = DateTime(2020, 1, 1);
          _zToDate = todayBiz;
          break;
      }
    });
  }

  bool _inZPeriod(DateTime dt) {
    if (_zPeriod == 'all') return true;
    return widget.store.isInBusinessPeriod(dt, _zFromDate, _zToDate);
  }

  String _fmtDate(DateTime d) {
    final local = d.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  void _printPeriodZReport(PosStore store) {
    final orders = store.completedOrders
        .where((o) => !o.isTraining && _inZPeriod(o.paidAt ?? o.createdAt))
        .toList();
    final remakes = store.remakeRecords
        .where((r) => _inZPeriod(r.createdAt))
        .toList();
    double cash = 0,
        bankily = 0,
        masrivi = 0,
        sedad = 0,
        bimbank = 0,
        click = 0,
        karni = 0;
    final otherWallets = <String, double>{};
    for (final o in orders) {
      for (final p in o.payments) {
        final lbl = (p.walletLabel ?? '').trim();
        if (lbl.isNotEmpty) {
          otherWallets[lbl] = (otherWallets[lbl] ?? 0) + p.amountMru;
          continue;
        }
        switch (p.method) {
          case PaymentMethod.cash:
            cash += p.amountMru;
          case PaymentMethod.bankily:
            bankily += p.amountMru;
          case PaymentMethod.masrivi:
            masrivi += p.amountMru;
          case PaymentMethod.sedad:
            sedad += p.amountMru;
          case PaymentMethod.bimbank:
            bimbank += p.amountMru;
          case PaymentMethod.click:
            click += p.amountMru;
          case PaymentMethod.karni:
            karni += p.amountMru;
          case PaymentMethod.otherWallet:
            final wName = lbl.isNotEmpty ? lbl : 'Autre Wallet';
            otherWallets[wName] = (otherWallets[wName] ?? 0) + p.amountMru;
        }
      }
      if (o.changeDue > 0) {
        cash -= o.changeDue;
      }
    }

    final byFamily = <String, ({int qty, double totalMru})>{};
    final byArticle = <String, ({int qty, double totalMru})>{};
    final byCustomer = <String, ({int tickets, double totalMru})>{};
    final catNames = {
      for (final c in store.categories) c.id: c.nameFr,
    };
    for (final o in orders) {
      final cust = (o.customerName != null && o.customerName!.trim().isNotEmpty)
          ? o.customerName!.trim()
          : (o.tableCode != null ? 'Table ${o.tableCode}' : 'Clients Comptoir');
      final prevCust = byCustomer[cust];
      byCustomer[cust] = (
        tickets: (prevCust?.tickets ?? 0) + 1,
        totalMru: (prevCust?.totalMru ?? 0) + o.netTotal,
      );
      for (final line in o.items) {
        if (line.isComp) continue;
        final fam = catNames[line.item.categoryId] ?? 'Autres';
        final prevFam = byFamily[fam];
        byFamily[fam] = (
          qty: (prevFam?.qty ?? 0) + line.quantity,
          totalMru: (prevFam?.totalMru ?? 0) + line.lineTotal,
        );
        final art = line.item.nameFr;
        final prevArt = byArticle[art];
        byArticle[art] = (
          qty: (prevArt?.qty ?? 0) + line.quantity,
          totalMru: (prevArt?.totalMru ?? 0) + line.lineTotal,
        );
      }
    }

    final periodTitle = _zPeriod == 'today'
        ? "AUJOURD'HUI (${_fmtDate(_zFromDate)})"
        : (_zPeriod == 'yesterday'
            ? 'HIER (${_fmtDate(_zFromDate)})'
            : (_zFromDate.year == _zToDate.year &&
                    _zFromDate.month == _zToDate.month &&
                    _zFromDate.day == _zToDate.day
                ? 'JOUR PRECIS : ${_fmtDate(_zFromDate)}'
                : 'DU ${_fmtDate(_zFromDate)} AU ${_fmtDate(_zToDate)}'));

    final reportText = ReceiptFormatter.formatReportX80mm(
      scopeLabel:
          '$periodTitle · ${store.currentStaff?.name ?? 'Gérant'}',
      restaurantName: store.tenantName,
      ordersCount: orders.length,
      openTablesCount: store.waitingOrders.length,
      remakesCount: remakes.length,
      cashMru: cash,
      bankilyMru: bankily,
      masriviMru: masrivi,
      sedadMru: sedad,
      bimbankMru: bimbank,
      clickMru: click,
      karniMru: karni,
      otherWallets: otherWallets,
      compCount: remakes
          .where((r) => r.type == 'comp')
          .fold<int>(0, (s, r) => s + r.quantity),
      compTotalMru: remakes
          .where((r) => r.type == 'comp')
          .fold<double>(0.0, (s, r) => s + r.amountMru),
      returnCount: remakes
          .where((r) => r.type == 'return' || r.type == 'void_kitchen')
          .fold<int>(0, (s, r) => s + r.quantity),
      returnTotalMru: remakes
          .where((r) => r.type == 'return' || r.type == 'void_kitchen')
          .fold<double>(0.0, (s, r) => s + r.amountMru),
      showByFamily: store.xzShowByFamily,
      showByArticle: store.xzShowByArticle,
      showByCustomer: store.xzShowByCustomer,
      byFamily: [
        for (final e in byFamily.entries)
          (name: e.key, qty: e.value.qty, totalMru: e.value.totalMru),
      ],
      byArticle: [
        for (final e in byArticle.entries)
          (name: e.key, qty: e.value.qty, totalMru: e.value.totalMru),
      ],
      byCustomer: [
        for (final e in byCustomer.entries)
          (
            name: e.key,
            ordersCount: e.value.tickets,
            totalMru: e.value.totalMru
          ),
      ],
    );

    _printOrPreviewXzReport(
      'Rapport Z / X · $periodTitle',
      reportText,
    );
  }

  Future<void> _printOrPreviewXzReport(String title, String reportText) async {
    final store = widget.store;
    final caisseCfg = store.stationPrinters['CAISSE'];
    final canDirect = store.silentDirectPrintEnabled &&
        caisseCfg != null &&
        caisseCfg['enabled'] == true &&
        '${caisseCfg['target'] ?? ''}'.trim().isNotEmpty;
    if (canDirect) {
      final err = await store.sendDirectPrintJob(
        stationKey: 'CAISSE',
        text: reportText,
        openDrawerOverride: false,
      );
      if (!mounted) return;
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
    if (!mounted) return;
    showReceiptPreviewDialog(
      context,
      title: title,
      receiptText: reportText,
    );
  }

  TextEditingController _ctrlForOtherWallet(String wallet) {
    return _otherWalletCtrls.putIfAbsent(
      wallet,
      () => TextEditingController(text: '0'),
    );
  }

  Widget _zNumericField({
    Key? fieldKey,
    required TextEditingController ctrl,
    required String label,
    IconData? prefixIcon,
  }) {
    return TextField(
      key: fieldKey,
      controller: ctrl,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: prefixIcon != null ? Icon(prefixIcon) : null,
        suffixIcon: IconButton(
          tooltip: 'Pavé numérique tactile',
          icon: const Icon(Icons.dialpad_rounded, size: 20),
          onPressed: () => showTouchNumpad(
            context: context,
            controller: ctrl,
            title: label,
            showQuickBills: true,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _cashCtrl.dispose();
    _bankilyCtrl.dispose();
    _masriviCtrl.dispose();
    _sedadCtrl.dispose();
    _bimbankCtrl.dispose();
    _clickCtrl.dispose();
    for (final c in _otherWalletCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submitZWithManagerPin() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final pinCtrl = TextEditingController();
    String? err;
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.lock_open_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Autorisation Clôture Z (PIN Gérant)',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Saisissez le code PIN du Manager ou Propriétaire pour valider la Clôture Z.',
                style: TextStyle(fontSize: 12.5, color: p.textMuted),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pinCtrl,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                onSubmitted: (_) {
                  final mgr = store.verifyManagerPin(pinCtrl.text.trim());
                  if (mgr == null) {
                    setD(() => err = 'Code PIN Manager / Propriétaire invalide.');
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
                decoration: InputDecoration(
                  labelText: 'Code PIN Manager / Propriétaire',
                  prefixIcon: const Icon(Icons.vpn_key_outlined),
                  filled: true,
                  fillColor: p.surfaceAlt,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
              if (err != null) ...[
                const SizedBox(height: 6),
                Text(
                  err!,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: p.danger),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              onPressed: () {
                final mgr = store.verifyManagerPin(pinCtrl.text.trim());
                if (mgr == null) {
                  setD(() => err = 'Code PIN Manager / Propriétaire invalide.');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              icon: const Icon(Icons.check_circle_rounded, size: 17),
              label: const Text('Autoriser & Clôturer Z'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();
    if (approved == true && mounted) {
      await _submitZ();
    }
  }

  Future<void> _submitZ() async {
    final store = widget.store;
    if (store.blockZWhenOpenTables && store.waitingOrders.isNotEmpty) {
      final proceed = await _showOpenTablesBlockingZDialog();
      if (proceed != true || !mounted) return;
    }
    _executeClosingZ();
  }

  void _executeClosingZ() {
    final otherCounted = <String, double>{};
    for (final w in widget.store.activeAdditionalWalletsForZ) {
      final v = double.tryParse(_ctrlForOtherWallet(w).text.trim()) ?? 0;
      if (v > 0) otherCounted[w] = v;
    }
    final z = widget.store.submitBlindClosingZ(
      countedCashMru: double.tryParse(_cashCtrl.text.trim()) ?? 0,
      countedBankilyMru: double.tryParse(_bankilyCtrl.text.trim()) ?? 0,
      countedMasriviMru: double.tryParse(_masriviCtrl.text.trim()) ?? 0,
      countedSedadMru: double.tryParse(_sedadCtrl.text.trim()) ?? 0,
      countedBimbankMru: double.tryParse(_bimbankCtrl.text.trim()) ?? 0,
      countedClickMru: double.tryParse(_clickCtrl.text.trim()) ?? 0,
      countedOtherWallets: otherCounted,
    );
    _cashCtrl.text = '0';
    _bankilyCtrl.text = '0';
    _masriviCtrl.text = '0';
    _sedadCtrl.text = '0';
    _bimbankCtrl.text = '0';
    _clickCtrl.text = '0';
    for (final c in _otherWalletCtrls.values) {
      c.text = '0';
    }
    final zText = widget.store.formatClosingZ80mm(z);
    if (widget.store.autoLocalBackupOnZ) {
      unawaited(
        saveDailyBackupToBridge(
          widget.store,
          closingZText: zText,
          closingZId: z.id,
        ).then((res) {
          if (!res.ok) {
            downloadTextFile(
              'sauvegarde_auto_Z_${widget.store.tenantCode}_${z.id}.fulltek.json',
              widget.store.exportFullLocalBackupJson(),
            );
          }
        }),
      );
    }
    _printOrPreviewXzReport(
      widget.store.i18n.t('closing_z_report'),
      zText,
    );
  }

  Future<bool?> _showOpenTablesBlockingZDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final reasonCtrl =
        TextEditingController(text: 'Purge fin de journée (Clôture Z)');
    final pinCtrl = TextEditingController();
    final needsPin = !store.canCurrent(PosPermission.voidOrComp) &&
        store.currentStaff?.role != PosRole.owner;
    String? err;

    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final waiting = store.waitingOrders;
          if (waiting.isEmpty) {
            return AlertDialog(
              backgroundColor: p.surface,
              title: const Text('✅ Toutes les tables sont clôturées'),
              content: const Text(
                  'Il n\'y a plus aucune table ou commande ouverte. Vous pouvez valider la Clôture Z.'),
              actions: [
                ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Valider la Clôture Z'),
                ),
              ],
            );
          }
          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: p.danger, size: 24),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Clôture Z bloquée : ${waiting.length} table(s) / commande(s) en cours',
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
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
                    Text(
                      'Impossible de clôturer la journée (Z) tant que des tables ou commandes sont encore ouvertes.\n'
                      'Encaissez-les ci-dessous, ou purgez-les avec l\'autorisation de l\'Administrateur :',
                      style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 190),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: waiting.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: p.border),
                        itemBuilder: (_, idx) {
                          final o = waiting[idx];
                          final label = o.tableCode != null
                              ? 'Table ${o.tableCode}'
                              : '${o.serviceMode.emoji} ${o.serviceMode.label(store.lang)}';
                          return ListTile(
                            dense: true,
                            title: Text(
                              '${o.ticketNumber} · $label · ${o.netTotal.toStringAsFixed(0)} MRU',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text(
                              'Serveur : ${o.serverName ?? o.staffName} · ${o.items.length} article(s)',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            trailing: FilledButton.tonal(
                              onPressed: () async {
                                store.resumeWaitingOrder(o.id);
                                await showDialog<PosOrder>(
                                  context: ctx,
                                  builder: (_) => CheckoutDialog(store: store),
                                );
                                setD(() {});
                              },
                              child: const Text('Encaisser',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800)),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.danger.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: p.danger.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '🔐 Purge par l\'Administrateur / Gérant',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                              color: p.danger,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            key: const Key('z_purge_open_tables_reason_input'),
                            controller: reasonCtrl,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Motif de suppression / purge *',
                            ),
                          ),
                          if (needsPin) ...[
                            const SizedBox(height: 8),
                            TextField(
                              key: const Key('z_purge_open_tables_pin_input'),
                              controller: pinCtrl,
                              obscureText: true,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText:
                                    'Code PIN Administrateur / Gérant *',
                                prefixIcon: Icon(Icons.vpn_key_outlined),
                              ),
                            ),
                          ],
                          if (err != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              err!,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: p.danger,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          ElevatedButton.icon(
                            key: const Key('confirm_z_purge_open_tables_btn'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: p.danger,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () {
                              final msg = store.purgeOpenTablesForClosingZ(
                                reason: reasonCtrl.text,
                                managerPin: pinCtrl.text,
                              );
                              if (msg != null) {
                                setD(() => err = msg);
                                return;
                              }
                              Navigator.of(ctx).pop(true);
                            },
                            icon: const Icon(Icons.delete_forever_rounded,
                                size: 17),
                            label: const Text(
                              'Purger les tables en cours & Clôturer le Z',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w900),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(store.i18n.t('cancel')),
              ),
            ],
          );
        },
      ),
    );
    reasonCtrl.dispose();
    pinCtrl.dispose();
    return res;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final i18n = store.i18n;
    final p = FullTekThemes.paletteOf(context);
    final canCloseZ = store.canCurrent(PosPermission.closeCashZ);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 820;
          final zCard = _buildBlindZCard(store, i18n, p, canCloseZ);
          final syncCard = _buildSyncQueueCard(store, i18n, p);
          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 52, child: zCard),
                const SizedBox(width: 16),
                Expanded(flex: 48, child: syncCard),
              ],
            );
          }
          return SingleChildScrollView(
            child: Column(
              children: [
                zCard,
                const SizedBox(height: 16),
                SizedBox(height: 360, child: syncCard),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBlindZCard(
      PosStore store, dynamic i18n, PosPalette p, bool canCloseZ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.visibility_off_rounded, color: p.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    i18n.t('closing_z_title'),
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: p.textPrimary),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('closing_z_settings_btn'),
                  onPressed: () => showXzReportSettingsDialog(context, store),
                  icon: Icon(Icons.tune_rounded, size: 16, color: p.primary),
                  label: const Text('Détails X / Z',
                      style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              i18n.t('closing_z_hint'),
              style: TextStyle(fontSize: 12.5, color: p.textMuted),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.receipt_long_rounded,
                      size: 17, color: p.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tickets encaissés sur cette période : ${store.unclosedOrdersCount}',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary),
                    ),
                  ),
                  if (store.waitingOrders.isNotEmpty)
                    Text(
                      '⚠️ ${store.waitingOrders.length} en attente',
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: p.warning),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Builder(builder: (_) {
                final periodOrders = store.completedOrders
                    .where((o) =>
                        !o.isTraining && _inZPeriod(o.paidAt ?? o.createdAt))
                    .toList();
                final byTerm = <String, ({int count, double total})>{};
                for (final t in store.market.activeTerminals) {
                  byTerm[t.code] = (count: 0, total: 0.0);
                }
                for (final o in periodOrders) {
                  final raw = o.ticketNumber.trim().toUpperCase();
                  final dash = raw.indexOf('-');
                  final rawPref = dash > 0 ? raw.substring(0, dash) : 'C1';
                  final code =
                      (rawPref == 'FT' || rawPref == 'MKT') ? 'C1' : rawPref;
                  final orderSum =
                      o.payments.fold<double>(0.0, (s, pay) => s + pay.amountMru);
                  final prev = byTerm[code] ?? (count: 0, total: 0.0);
                  byTerm[code] = (
                    count: prev.count + 1,
                    total: prev.total + orderSum,
                  );
                }
                final grandTotal = byTerm.values
                    .fold<double>(0.0, (s, v) => s + v.total);
                return Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0EA5E9).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF0EA5E9).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.desktop_windows_rounded,
                              size: 16, color: Color(0xFF0EA5E9)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Multi-Terminaux (Poste actif : ${store.market.activeTerminal.code})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            'Z Consolidé (RAZ) : ${grandTotal.toStringAsFixed(0)} MRU',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: byTerm.entries.map((e) {
                          final isAct =
                              e.key == store.market.activeTerminal.code;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(
                              color: isAct
                                  ? const Color(0xFF0EA5E9)
                                      .withValues(alpha: 0.18)
                                  : p.surface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isAct
                                    ? const Color(0xFF0EA5E9)
                                    : p.border,
                              ),
                            ),
                            child: Text(
                              '${e.key} : ${e.value.count} tkt · ${e.value.total.toStringAsFixed(0)} MRU',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: isAct
                                    ? const Color(0xFF0EA5E9)
                                    : p.textPrimary,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                );
              }),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Builder(builder: (_) {
                    final canPrintX =
                        store.canCurrent(PosPermission.printReportX) ||
                            canCloseZ ||
                            store.currentStaff == null;
                    return Tooltip(
                      message: canPrintX
                          ? 'Aperçu & impression du Rapport X intermédiaire (sans clôture Z)'
                          : 'Nécessite le PIN d\'un responsable autorisé (Rapport X)',
                      child: OutlinedButton.icon(
                        key: const Key('open_report_x_btn'),
                        onPressed: () async {
                          if (canPrintX) {
                            await showReportXDialog(context, store);
                            return;
                          }
                          final pinCtrl = TextEditingController();
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('PIN requis — Rapport X'),
                              content: TextField(
                                controller: pinCtrl,
                                obscureText: true,
                                autofocus: true,
                                decoration: const InputDecoration(
                                  labelText: 'Code PIN Manager / Propriétaire',
                                  prefixIcon: Icon(Icons.lock_outline_rounded),
                                ),
                                onSubmitted: (_) {
                                  final pin = pinCtrl.text.trim();
                                  final authorized = store.staff.any(
                                    (s) =>
                                        s.isActive &&
                                        s.pinCode == pin &&
                                        (store.staffCan(
                                                s, PosPermission.printReportX) ||
                                            store.staffCan(
                                                s, PosPermission.closeCashZ)),
                                  );
                                  Navigator.of(ctx).pop(authorized);
                                },
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(false),
                                  child: Text(i18n.t('cancel')),
                                ),
                                ElevatedButton(
                                  onPressed: () {
                                    final pin = pinCtrl.text.trim();
                                    final authorized = store.staff.any(
                                      (s) =>
                                          s.isActive &&
                                          s.pinCode == pin &&
                                          (store.staffCan(s,
                                                  PosPermission.printReportX) ||
                                              store.staffCan(
                                                  s, PosPermission.closeCashZ)),
                                    );
                                    Navigator.of(ctx).pop(authorized);
                                  },
                                  child: const Text('Valider'),
                                ),
                              ],
                            ),
                          );
                          pinCtrl.dispose();
                          if (ok == true && context.mounted) {
                            await showReportXDialog(context, store);
                          } else if (ok == false && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                    'PIN invalide ou non autorisé pour le Rapport X.'),
                              ),
                            );
                          }
                        },
                        icon: Icon(Icons.assessment_outlined,
                            size: 18, color: p.accent),
                        label: Text(
                          canPrintX
                              ? 'Aperçu / Rapport X'
                              : 'Rapport X (PIN)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('open_shift_transfer_z_btn'),
                    onPressed: () => showShiftHandoverDialog(context, store),
                    icon: Icon(Icons.swap_horizontal_circle_outlined,
                        size: 18, color: p.primary),
                    label: const Text(
                      'Transfert Service',
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('save_daily_backup_bridge_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF059669),
                      side: const BorderSide(color: Color(0xFF059669)),
                    ),
                    onPressed: () async {
                      final ok = await ensurePermissionOrPin(
                        context,
                        store,
                        permission: PosPermission.exportLocalBackup,
                        actionTitle: 'Sauvegarde Locale Datée',
                      );
                      if (!ok || !context.mounted) return;
                      final res = await saveDailyBackupToBridge(store);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: res.ok
                              ? const Color(0xFF059669)
                              : const Color(0xFFD97706),
                          content: Text(
                            res.ok
                                ? '✅ ${res.savedCount} fichiers enregistrés dans ${res.folder}'
                                : '⚠️ ${res.message}',
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.folder_copy_rounded, size: 17),
                    label: Text(
                      store.canCurrent(PosPermission.exportLocalBackup)
                          ? 'Sauvegarde Datée'
                          : '🔒 Sauvegarde Datée (PIN)',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('open_finance_audit_z_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0EA5E9),
                      side: const BorderSide(color: Color(0xFF0EA5E9)),
                    ),
                    onPressed: () async {
                      final ok = await ensurePermissionOrPin(
                        context,
                        store,
                        permission: PosPermission.runDiagnosticRepair,
                        actionTitle: 'Diagnostic X/Z & 411/401',
                      );
                      if (!ok || !context.mounted) return;
                      await showFinanceDiagnosticAuditDialog(context, store);
                    },
                    icon: const Icon(Icons.fact_check_rounded, size: 17),
                    label: Text(
                      store.canCurrent(PosPermission.runDiagnosticRepair)
                          ? 'Diagnostic X/Z & 411/401'
                          : '🔒 Diagnostic X/Z (PIN)',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Builder(builder: (_) {
              final byStaff = store.unclosedSalesByStaff;
              final pendingCnt = store.pendingSyncCount;
              return Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: pendingCnt > 0
                      ? p.warning.withValues(alpha: 0.1)
                      : p.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: pendingCnt > 0
                        ? p.warning.withValues(alpha: 0.55)
                        : p.border,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          pendingCnt > 0
                              ? Icons.sync_problem_rounded
                              : Icons.devices_rounded,
                          size: 16,
                          color: pendingCnt > 0 ? p.warning : p.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            pendingCnt > 0
                                ? '⚠️ $pendingCnt opération(s) locale(s) non synchronisée(s)'
                                : '📡 Contrôle Multi-Caisses & Tablettes (inclus dans X / Z)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: pendingCnt > 0 ? p.warning : p.textPrimary,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: _syncingBeforeZ
                              ? null
                              : () async {
                                  setState(() => _syncingBeforeZ = true);
                                  final msg =
                                      await store.syncAllDevicesBeforeZ();
                                  if (mounted) {
                                    setState(() {
                                      _syncingBeforeZ = false;
                                      _lastPreZSyncMsg = msg;
                                    });
                                  }
                                },
                          icon: _syncingBeforeZ
                              ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.sync_rounded, size: 15),
                          label: Text(
                            _syncingBeforeZ ? 'Synchro...' : 'Synchro avant Z',
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    if (byStaff.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: byStaff.entries.map((e) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.border),
                            ),
                            child: Text(
                              '👤 ${e.key} : ${e.value.count} tick. · ${e.value.totalMru.toStringAsFixed(0)} MRU',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    if (_lastPreZSyncMsg != null) ...[
                      const SizedBox(height: 5),
                      Text(
                        _lastPreZSyncMsg!,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
            const SizedBox(height: 12),
            _zNumericField(
              fieldKey: const Key('z_counted_cash_input'),
              ctrl: _cashCtrl,
              label: i18n.t('counted_cash'),
              prefixIcon: Icons.money_rounded,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _zNumericField(
                    fieldKey: const Key('z_counted_bankily_input'),
                    ctrl: _bankilyCtrl,
                    label: i18n.t('counted_bankily'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _zNumericField(
                    ctrl: _masriviCtrl,
                    label: i18n.t('counted_masrivi'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _zNumericField(
              ctrl: _sedadCtrl,
              label: i18n.t('counted_sedad'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _zNumericField(
                    fieldKey: const Key('z_counted_bimbank_input'),
                    ctrl: _bimbankCtrl,
                    label: i18n.t('counted_bimbank'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _zNumericField(
                    fieldKey: const Key('z_counted_click_input'),
                    ctrl: _clickCtrl,
                    label: i18n.t('counted_click'),
                  ),
                ),
              ],
            ),
            if (store.activeAdditionalWalletsForZ.isNotEmpty) ...[
              const SizedBox(height: 8),
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: const Key('z_more_wallets_tile'),
                  tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                  childrenPadding: const EdgeInsets.only(top: 6, bottom: 4),
                  leading: Icon(Icons.account_balance_wallet_outlined,
                      size: 18, color: p.accent),
                  title: Text(
                    'Autres portefeuilles (${store.activeAdditionalWalletsForZ.length} actifs : BCI-Pay, Amanty, GazaPay...)',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: p.textPrimary,
                    ),
                  ),
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: store.activeAdditionalWalletsForZ.map((w) {
                        return SizedBox(
                          width: 210,
                          child: _zNumericField(
                            fieldKey: Key('z_counted_wallet_$w'),
                            ctrl: _ctrlForOtherWallet(w),
                            label: '$w compté (MRU)',
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            ElevatedButton.icon(
              key: const Key('submit_closing_z_btn'),
              onPressed: canCloseZ ? _submitZ : _submitZWithManagerPin,
              icon: Icon(
                  canCloseZ ? Icons.lock_clock_rounded : Icons.vpn_key_rounded),
              label: Text(canCloseZ
                  ? i18n.t('submit_closing_z')
                  : 'Clôturer Z (PIN Manager / Propriétaire)'),
            ),
            const SizedBox(height: 14),
            // Barre de sélection de période pour Rapport Z / X (Aujourd'hui, Hier, Semaine, Mois, Année, Jour précis)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.primary.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.date_range_rounded,
                          size: 16, color: p.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Rapport Z / X par période (Aujourd\'hui, Semaine, Mois, Jour précis)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final preset in const [
                        ('today', "Aujourd'hui"),
                        ('yesterday', 'Hier'),
                        ('week', 'Semaine (7j)'),
                        ('month', 'Mois (30j)'),
                        ('year', 'Année'),
                        ('all', 'Tout'),
                      ])
                        ChoiceChip(
                          key: Key('z_period_chip_${preset.$1}'),
                          visualDensity: VisualDensity.compact,
                          selected: _zPeriod == preset.$1,
                          onSelected: (_) => _selectZPeriod(preset.$1),
                          label: Text(
                            preset.$2,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w800),
                          ),
                        ),
                      OutlinedButton.icon(
                        key: const Key('z_exact_day_btn'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _zFromDate,
                            firstDate: DateTime(2020),
                            lastDate:
                                DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setState(() {
                              _zPeriod = 'custom';
                              _zFromDate = picked;
                              _zToDate = picked;
                            });
                          }
                        },
                        icon: const Icon(Icons.event_available_rounded,
                            size: 14),
                        label: Text(
                          _zPeriod == 'custom' &&
                                  _zFromDate.year == _zToDate.year &&
                                  _zFromDate.month == _zToDate.month &&
                                  _zFromDate.day == _zToDate.day
                              ? 'Jour : ${_fmtDate(_zFromDate)}'
                              : 'Jour précis',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        key: const Key('print_period_xz_report_btn'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                        ),
                        onPressed: () => _printPeriodZReport(store),
                        icon: const Icon(Icons.print_rounded, size: 15),
                        label: Text(
                          '🖨️ Rapport Z/X (${store.completedOrders.where((o) => !o.isTraining && _inZPeriod(o.paidAt ?? o.createdAt)).length} tickets · ${store.completedOrders.where((o) => !o.isTraining && _inZPeriod(o.paidAt ?? o.createdAt)).fold<double>(0.0, (s, o) => s + o.netTotal).toStringAsFixed(0)} MRU)',
                          style: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (store.closingsZ.isNotEmpty) ...[
              const SizedBox(height: 16),
              Divider(color: p.border),
              const SizedBox(height: 8),
              Builder(builder: (_) {
                final periodClosings = store.closingsZ
                        .where((z) => _inZPeriod(z.closedAt))
                        .isNotEmpty
                    ? store.closingsZ
                        .where((z) => _inZPeriod(z.closedAt))
                        .toList()
                    : store.closingsZ.take(10).toList();
                final canAdminZ =
                    store.canCurrent(PosPermission.closeCashZ) ||
                        store.canCurrent(PosPermission.boTreasuryZ);

                void exportClosingsExcel() {
                  final sb = StringBuffer()
                    ..writeln(
                        'ID_Z;Date_Heure;Caissier;Tickets;CA_Total_MRU;Especes_Theoriques;Especes_Comptees;Ecart_Caisse;Bankily;Masrivi;Sedad;Bimbank;Click;Karni_Credit');
                  int totTkt = 0;
                  double totCa = 0,
                      totExpCash = 0,
                      totCntCash = 0,
                      totVar = 0,
                      totB = 0,
                      totM = 0,
                      totS = 0,
                      totBm = 0,
                      totCl = 0,
                      totK = 0;
                  for (final z in periodClosings) {
                    totTkt += z.ordersCount;
                    totCa += z.totalExpectedMru;
                    totExpCash += z.expectedCashMru;
                    totCntCash += z.countedCashMru;
                    totVar += z.cashVarianceMru;
                    totB += z.expectedBankilyMru;
                    totM += z.expectedMasriviMru;
                    totS += z.expectedSedadMru;
                    totBm += z.expectedBimbankMru;
                    totCl += z.expectedClickMru;
                    totK += z.karniIssuedMru;
                    sb.writeln(
                      '${z.id};${_fmtDate(z.closedAt)};${z.cashierName.replaceAll(';', ' ')};${z.ordersCount};${z.totalExpectedMru.round()};${z.expectedCashMru.round()};${z.countedCashMru.round()};${z.cashVarianceMru.round()};${z.expectedBankilyMru.round()};${z.expectedMasriviMru.round()};${z.expectedSedadMru.round()};${z.expectedBimbankMru.round()};${z.expectedClickMru.round()};${z.karniIssuedMru.round()}',
                    );
                  }
                  sb.writeln(
                    'TOTAL (${periodClosings.length} Z);;;$totTkt;${totCa.round()};${totExpCash.round()};${totCntCash.round()};${totVar.round()};${totB.round()};${totM.round()};${totS.round()};${totBm.round()};${totCl.round()};${totK.round()}',
                  );
                  downloadTextFile(
                    'rapport_z_archives_${DateTime.now().toIso8601String().substring(0, 10)}.csv',
                    '\uFEFF${sb.toString()}',
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          '📊 Rapport Z Excel exporté (${periodClosings.length} clôtures).'),
                    ),
                  );
                }

                void exportClosingsPdf() {
                  int totTkt = 0;
                  double totCa = 0, totExp = 0, totCnt = 0, totVar = 0, totK = 0;
                  final rowsHtml = StringBuffer();
                  for (final z in periodClosings) {
                    totTkt += z.ordersCount;
                    totCa += z.totalExpectedMru;
                    totExp += z.expectedCashMru;
                    totCnt += z.countedCashMru;
                    totVar += z.cashVarianceMru;
                    totK += z.karniIssuedMru;
                    final varColor =
                        z.cashVarianceMru < 0 ? '#b91c1c' : '#065f46';
                    rowsHtml.writeln(
                      '<tr>'
                      '<td><b>${z.id}</b></td>'
                      '<td>${_fmtDate(z.closedAt)}</td>'
                      '<td>${z.cashierName}</td>'
                      '<td style="text-align:right;">${z.ordersCount}</td>'
                      '<td style="text-align:right;"><b>${z.totalExpectedMru.round()} MRU</b></td>'
                      '<td style="text-align:right;">${z.expectedCashMru.round()}</td>'
                      '<td style="text-align:right;">${z.countedCashMru.round()}</td>'
                      '<td style="text-align:right;color:$varColor;font-weight:800;">${z.cashVarianceMru >= 0 ? '+' : ''}${z.cashVarianceMru.round()}</td>'
                      '<td style="text-align:right;">${z.karniIssuedMru.round()}</td>'
                      '</tr>',
                    );
                  }
                  final body = '''
<h2 style="margin:0;color:#1e3a8a;">${store.tenantName} — Rapport Z (Archives Immuables)</h2>
<p style="color:#475569;font-size:12px;">Archives certifiées non modifiables · ${periodClosings.length} clôture(s) Z · Généré le ${_fmtDate(DateTime.now())}</p>
<table style="width:100%;border-collapse:collapse;font-size:11.5px;">
  <thead>
    <tr style="background:#0f172a;color:#fff;">
      <th style="padding:6px;text-align:left;">ID Z</th>
      <th style="padding:6px;text-align:left;">Date</th>
      <th style="padding:6px;text-align:left;">Caissier</th>
      <th style="padding:6px;text-align:right;">Tkt</th>
      <th style="padding:6px;text-align:right;">CA Jour</th>
      <th style="padding:6px;text-align:right;">Esp. Théor.</th>
      <th style="padding:6px;text-align:right;">Compté</th>
      <th style="padding:6px;text-align:right;">Écart</th>
      <th style="padding:6px;text-align:right;">Karni</th>
    </tr>
  </thead>
  <tbody>
    $rowsHtml
    <tr style="background:#ecfdf5;font-weight:900;color:#065f46;border-top:2px solid #0d9488;">
      <td colspan="3" style="padding:7px;">TOTAL (${periodClosings.length} Z)</td>
      <td style="padding:7px;text-align:right;">$totTkt</td>
      <td style="padding:7px;text-align:right;">${totCa.round()} MRU</td>
      <td style="padding:7px;text-align:right;">${totExp.round()}</td>
      <td style="padding:7px;text-align:right;">${totCnt.round()}</td>
      <td style="padding:7px;text-align:right;">${totVar >= 0 ? '+' : ''}${totVar.round()}</td>
      <td style="padding:7px;text-align:right;">${totK.round()}</td>
    </tr>
  </tbody>
</table>
''';
                  printReportA4Html('Rapport Z — ${store.tenantName}', body);
                }

                void printSingleZPdf(CashClosingZ z) {
                  final exact = store.formatClosingZ80mm(z)
                      .replaceAll('&', '&amp;')
                      .replaceAll('<', '&lt;')
                      .replaceAll('>', '&gt;');
                  final body = '''
<h2 style="margin:0;color:#1e3a8a;">${store.tenantName} — Copie Conforme Archive ${z.id}</h2>
<p style="color:#475569;font-size:12px;">Archive immuable non modifiable · Clôturée le ${_fmtDate(z.closedAt)} par ${z.cashierName}</p>
<pre style="font-family:Consolas,monospace;font-size:12px;line-height:1.35;background:#f8fafc;border:1px solid #cbd5e1;border-radius:10px;padding:16px;white-space:pre-wrap;">$exact</pre>
''';
                  printReportA4Html('Archive ${z.id} — ${store.tenantName}', body);
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.verified_user_outlined,
                                size: 16, color: p.primary),
                            const SizedBox(width: 6),
                            Text(
                              'Rapport Z — Archives Immuables (${periodClosings.length})${canAdminZ ? '' : ' · 🔒 Admin'}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.picture_as_pdf_outlined,
                                  size: 15, color: Color(0xFFDC2626)),
                              label: const Text('PDF A4',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800)),
                              onPressed: () async {
                                final ok = await ensurePermissionOrPin(
                                  context,
                                  store,
                                  permission: PosPermission.closeCashZ,
                                  actionTitle: 'Export PDF Rapport Z',
                                );
                                if (!ok || !context.mounted) return;
                                exportClosingsPdf();
                              },
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.table_chart_outlined,
                                  size: 15, color: Color(0xFF059669)),
                              label: const Text('Excel',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800)),
                              onPressed: () async {
                                final ok = await ensurePermissionOrPin(
                                  context,
                                  store,
                                  permission: PosPermission.closeCashZ,
                                  actionTitle: 'Export Excel Rapport Z',
                                );
                                if (!ok || !context.mounted) return;
                                exportClosingsExcel();
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ...periodClosings.map((z) {
                      final varianceColor = z.cashVarianceMru == 0
                          ? p.success
                          : (z.cashVarianceMru > 0 ? p.primary : p.danger);
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${z.id} · ${_fmtDate(z.closedAt)} · ${z.cashierName} (${z.ordersCount} tickets · CA ${z.totalExpectedMru.toStringAsFixed(0)} MRU)',
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary),
                        ),
                        subtitle: Text(
                          '${i18n.t('expected_cash')}: ${z.expectedCashMru.toStringAsFixed(0)} MRU · '
                          '${i18n.t('variance')}: ${z.cashVarianceMru >= 0 ? '+' : ''}${z.cashVarianceMru.toStringAsFixed(0)} MRU',
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: varianceColor),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip:
                                  'Copie conforme 80mm (Archive immuable · Admin)',
                              icon: Icon(
                                canAdminZ
                                    ? Icons.receipt_outlined
                                    : Icons.lock_outline_rounded,
                                size: 18,
                              ),
                              onPressed: () async {
                                final ok = await ensurePermissionOrPin(
                                  context,
                                  store,
                                  permission: PosPermission.closeCashZ,
                                  actionTitle: 'Réimpression Archive ${z.id}',
                                );
                                if (!ok || !context.mounted) return;
                                await _printOrPreviewXzReport(
                                  'Copie Conforme ${z.id} (Immuable)',
                                  store.formatClosingZ80mm(z),
                                );
                              },
                            ),
                            IconButton(
                              tooltip: 'Exporter cette clôture en PDF A4 (Admin)',
                              icon: const Icon(Icons.picture_as_pdf_outlined,
                                  size: 18, color: Color(0xFFDC2626)),
                              onPressed: () async {
                                final ok = await ensurePermissionOrPin(
                                  context,
                                  store,
                                  permission: PosPermission.closeCashZ,
                                  actionTitle: 'PDF Archive ${z.id}',
                                );
                                if (!ok || !context.mounted) return;
                                printSingleZPdf(z);
                              },
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                );
              }),
            ],
            if (store.remakeRecords.isNotEmpty) ...[
              const SizedBox(height: 16),
              Divider(color: p.border),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.history_rounded, size: 17, color: p.danger),
                      const SizedBox(width: 6),
                      Text(
                        'Offerts, Retours & Annulations (${store.remakeRecords.length})',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: p.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  if (store.unclosedCompCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: p.success.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border:
                            Border.all(color: p.success.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        '🎁 Offerts : ${store.unclosedCompCount} art. · ${store.unclosedCompTotalMru.toStringAsFixed(0)} MRU',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: p.success,
                        ),
                      ),
                    ),
                  if (store.unclosedReturnCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: p.danger.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border:
                            Border.all(color: p.danger.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        '↩️ Retours/Annul. : ${store.unclosedReturnCount} art. · ${store.unclosedReturnTotalMru.toStringAsFixed(0)} MRU',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: p.danger,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              ...store.remakeRecords.take(8).map((r) {
                final typeLabel = switch (r.type) {
                  'void_kitchen' => 'ANNULATION CUISINE',
                  'return' => 'RETOUR',
                  'comp' => 'OFFERT',
                  _ => 'REMAKE',
                };
                final badgeColor = r.type == 'comp' ? p.success : p.danger;
                final hm =
                    '${r.createdAt.hour.toString().padLeft(2, '0')}:${r.createdAt.minute.toString().padLeft(2, '0')}';
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: r.type == 'void_kitchen'
                          ? p.danger.withValues(alpha: 0.4)
                          : (r.type == 'comp'
                              ? p.success.withValues(alpha: 0.4)
                              : p.border),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              typeLabel,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: badgeColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${r.quantity}x ${r.itemName} · ${r.orderTicket}',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            '-${r.amountMru.toStringAsFixed(0)} MRU',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: p.danger,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Motif : ${r.reason} · 🕒 $hm · Demandé : ${r.staffName} · Validé : ${r.approvedBy}',
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openRenewCloudSessionDialog(PosStore store) async {
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String? err;
    bool loading = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('🔑 Renouveler la Session Cloud (90 jours)'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Votre session Cloud a expiré (HTTP 401). Reconnectez-vous ici sans perdre vos tickets locaux : la file d\'attente sera synchronisée immédiatement.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!,
                        style: const TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w700)),
                  ),
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Identifiant compte restaurant',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Mot de passe',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: loading ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.cloud_done_rounded, size: 17),
              label: Text(loading ? 'Connexion...' : 'Renouveler & Synchroniser'),
              onPressed: loading
                  ? null
                  : () async {
                      setD(() {
                        loading = true;
                        err = null;
                      });
                      final e = await store.refreshCloudSession(
                        userCtrl.text,
                        passCtrl.text,
                      );
                      if (e != null) {
                        if (ctx.mounted) {
                          setD(() {
                            loading = false;
                            err = e;
                          });
                        }
                        return;
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
            ),
          ],
        ),
      ),
    );
    userCtrl.dispose();
    passCtrl.dispose();
  }

  Widget _buildSyncQueueCard(PosStore store, dynamic i18n, PosPalette p) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.sync_rounded, color: p.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${i18n.t('sync_queue')} (${store.pendingSyncCount})',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: p.textPrimary),
                ),
              ),
              ElevatedButton.icon(
                key: const Key('sync_now_btn'),
                onPressed: store.isSyncing ? null : store.syncPendingToCloud,
                icon: const Icon(Icons.cloud_upload_rounded, size: 16),
                label: Text(i18n.t('sync_now')),
              ),
            ],
          ),
          if (store.lastSyncMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              store.lastSyncMessage!,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: store.lastSyncMessage!.contains('401')
                      ? p.danger
                      : p.accent),
            ),
            if (store.lastSyncMessage!.contains('401')) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: p.warning),
                icon: const Icon(Icons.vpn_key_rounded, size: 16),
                label: const Text(
                  '🔑 Renouveler Session Cloud (90 jours) & Synchroniser',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                ),
                onPressed: () => _openRenewCloudSessionDialog(store),
              ),
            ],
          ],
          const SizedBox(height: 12),
          Expanded(
            child: store.syncQueue.isEmpty
                ? Center(
                    child: Text(
                      'Aucune opération en file — passez une vente ou une Clôture Z.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: store.syncQueue.length,
                    separatorBuilder: (_, _) => Divider(color: p.border),
                    itemBuilder: (context, idx) {
                      final q = store.syncQueue[idx];
                      final isSynced = q.status == 'synced';
                      final isRejected = q.status == 'rejected';
                      final badgeColor = isSynced
                          ? p.success
                          : (isRejected ? p.danger : p.warning);
                      final badgeLabel = isSynced
                          ? i18n.t('synced')
                          : (isRejected ? 'Ignoré' : i18n.t('pending'));
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          isSynced
                              ? Icons.cloud_done_rounded
                              : (isRejected
                                  ? Icons.error_outline_rounded
                                  : Icons.schedule_rounded),
                          color: badgeColor,
                        ),
                        title: Text(q.summary,
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary)),
                        subtitle: Text(
                          '${q.id} · ${q.entityType.toUpperCase()}',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badgeLabel,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: badgeColor,
                            ),
                          ),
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

Future<void> showXzReportSettingsDialog(
    BuildContext context, PosStore store) async {
  final p = FullTekThemes.paletteOf(context);
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        backgroundColor: p.surface,
        title: Row(
          children: [
            Icon(Icons.receipt_long_rounded, color: p.primary, size: 22),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Paramétrage Rapports X & Clôture Z',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(ctx).pop(),
              icon: const Icon(Icons.close_rounded),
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
                'Choisissez les sections détaillées à imprimer sur vos tickets X et Z 80 mm :',
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Détail des règlements',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text(
                    'Espèces, Bankily, Masrvi, Sedad, Karni... (toujours inclus)',
                    style: TextStyle(fontSize: 11.5)),
                value: true,
                onChanged: null,
              ),
              const Divider(height: 1),
              SwitchListTile(
                key: const Key('xz_by_family_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Ventes par Famille / Catégorie',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text(
                    'Quantité & total MRU par famille (Plats, Boissons, Sandwich...)',
                    style: TextStyle(fontSize: 11.5)),
                value: store.xzShowByFamily,
                onChanged: (v) {
                  setD(() => store.setXzReportSettings(byFamily: v));
                },
              ),
              SwitchListTile(
                key: const Key('xz_by_article_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Ventes par Article / Produit',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text(
                    'Quantité & total MRU de chaque plat/boisson vendu',
                    style: TextStyle(fontSize: 11.5)),
                value: store.xzShowByArticle,
                onChanged: (v) {
                  setD(() => store.setXzReportSettings(byArticle: v));
                },
              ),
              SwitchListTile(
                key: const Key('xz_by_customer_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Ventes par Client',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text(
                    'Nombre de tickets & total MRU par client / table / passage',
                    style: TextStyle(fontSize: 11.5)),
                value: store.xzShowByCustomer,
                onChanged: (v) {
                  setD(() => store.setXzReportSettings(byCustomer: v));
                },
              ),
              const Divider(height: 16),
              SwitchListTile(
                key: const Key('xz_block_open_tables_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Interdire Clôture Z si tables ouvertes',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: const Text(
                  'Exige d\'encaisser les tables ou de les purger par l\'Administrateur avant de clôturer le Z',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: store.blockZWhenOpenTables,
                onChanged: (v) {
                  setD(() =>
                      store.setXzReportSettings(blockWhenOpenTables: v));
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                key: const Key('xz_cutoff_hour_dropdown'),
                initialValue: store.businessDayCutoffHour.clamp(0, 8),
                decoration: const InputDecoration(
                  labelText: '🌙 Heure de fin de journée commerciale',
                  helperText:
                      'Ex: 05h00 = les ventes entre 00h et 05h comptent dans la journée de la veille',
                  prefixIcon: Icon(Icons.nightlight_round),
                ),
                items: const [
                  DropdownMenuItem(
                      value: 0, child: Text('00h00 (Minuit exact)')),
                  DropdownMenuItem(value: 2, child: Text('02h00 du matin')),
                  DropdownMenuItem(value: 3, child: Text('03h00 du matin')),
                  DropdownMenuItem(value: 4, child: Text('04h00 du matin')),
                  DropdownMenuItem(
                      value: 5,
                      child: Text('05h00 du matin (Recommandé Resto)')),
                  DropdownMenuItem(value: 6, child: Text('06h00 du matin')),
                  DropdownMenuItem(value: 7, child: Text('07h00 du matin')),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setD(() => store.setXzReportSettings(cutoffHour: v));
                  }
                },
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
}
