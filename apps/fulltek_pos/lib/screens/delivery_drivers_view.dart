import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// Full·Tek Resto — Gestion Liste des Livreurs & État Quotidien / Règlement Fin de Journée
/// Permet de distinguer les livreurs payés directement par le client vs ceux payés par le restaurant,
/// d'imprimer l'état quotidien 80mm par livreur (ou global) et de décaisser le montant global
/// depuis un portefeuille (Bankily, Sedad, Masrivi, BIM-Bank) ou Espèces en Comptabilité.
class DeliveryDriversView extends StatefulWidget {
  final PosStore store;
  const DeliveryDriversView({super.key, required this.store});

  @override
  State<DeliveryDriversView> createState() => _DeliveryDriversViewState();
}

class _DeliveryDriversViewState extends State<DeliveryDriversView> {
  int _tabIndex = 0; // 0 = État Quotidien, 1 = Liste des Livreurs
  String _periodFilter = 'TODAY'; // TODAY | YESTERDAY | WEEK | MONTH | ALL | CUSTOM
  DateTime _selectedDate = DateTime.now();

  String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool _matchesPeriod(DateTime dt) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    return switch (_periodFilter) {
      'TODAY' => _sameDay(dt, now),
      'YESTERDAY' =>
        _sameDay(dt, now.subtract(const Duration(days: 1))),
      'WEEK' => !dt.isBefore(todayStart.subtract(const Duration(days: 6))),
      'MONTH' => !dt.isBefore(todayStart.subtract(const Duration(days: 29))),
      'CUSTOM' => _sameDay(dt, _selectedDate),
      _ => true,
    };
  }

  bool _matchesPeriodIso(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return _periodFilter == 'ALL';
    return _matchesPeriod(dt);
  }

  String _periodLabel() => switch (_periodFilter) {
        'TODAY' => 'Aujourd’hui (${_isoDate(DateTime.now())})',
        'YESTERDAY' =>
          'Hier (${_isoDate(DateTime.now().subtract(const Duration(days: 1)))})',
        'WEEK' => '7 derniers jours',
        'MONTH' => '30 derniers jours',
        'CUSTOM' => _isoDate(_selectedDate),
        _ => 'Toute la période',
      };

  String _periodFileTag() => switch (_periodFilter) {
        'TODAY' => _isoDate(DateTime.now()),
        'YESTERDAY' => _isoDate(DateTime.now().subtract(const Duration(days: 1))),
        'WEEK' => 'semaine_7j',
        'MONTH' => 'mois_30j',
        'CUSTOM' => _isoDate(_selectedDate),
        _ => 'tout',
      };

  String _line([String ch = '-']) => ch * 36;
  String _padRow(String left, String right) {
    final space = 36 - left.length - right.length;
    if (space >= 1) return '$left${' ' * space}$right';
    final maxL = 36 - right.length - 1;
    if (maxL > 3 && left.length > maxL) {
      return '${left.substring(0, maxL - 1)}… $right';
    }
    return '$left $right';
  }

  String _center(String s) {
    if (s.length >= 36) return s;
    return '${' ' * ((36 - s.length) ~/ 2)}$s';
  }

  bool get _isMarket =>
      widget.store.tenantModule == 'market' ||
      Uri.base.host.toLowerCase().contains('market.');

  String get _entityLabel => _isMarket ? 'Magasin' : 'Restaurant';

  String _modeLabel(String mode) => switch (mode) {
        'CUSTOMER_PAYS' => 'Payé par Client',
        'BOTH' => 'Mixte ($_entityLabel & Client)',
        _ => 'Payé par $_entityLabel',
      };

  Color _modeColor(String mode) => switch (mode) {
        'CUSTOMER_PAYS' => const Color(0xFF0284C7),
        'BOTH' => const Color(0xFFD97706),
        _ => const Color(0xFF7C3AED),
      };

  void _exportCsv({
    required String dateIso,
    required List<
            ({
              String name,
              String phone,
              String mode,
              List<PosOrder> orders,
              double totalSales,
              double totalFees,
              double paidOut,
            })>
        rows,
  }) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(
        'Date;Livreur;Telephone;Mode Reglement;Nb Livraisons;CA Livre (MRU);Frais Livraison (MRU);Deja Regle (MRU);Net a Regler (MRU)');
    int sumOrders = 0;
    double sumSales = 0, sumFees = 0, sumPaid = 0, sumDue = 0;
    for (final r in rows) {
      final due = (r.totalFees - r.paidOut).clamp(0.0, 1e12);
      sumOrders += r.orders.length;
      sumSales += r.totalSales;
      sumFees += r.totalFees;
      sumPaid += r.paidOut;
      sumDue += due;
      buf.writeln(
          '$dateIso;"${r.name.replaceAll('"', "'")}";"${r.phone}";"${_modeLabel(r.mode)}";${r.orders.length};${r.totalSales.toStringAsFixed(0)};${r.totalFees.toStringAsFixed(0)};${r.paidOut.toStringAsFixed(0)};${due.toStringAsFixed(0)}');
    }
    buf.writeln(
        '$dateIso;TOTAL GLOBAL;;; $sumOrders;${sumSales.toStringAsFixed(0)};${sumFees.toStringAsFixed(0)};${sumPaid.toStringAsFixed(0)};${sumDue.toStringAsFixed(0)}');
    downloadTextFile('etat_livreurs_$dateIso.csv', buf.toString());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF059669),
          content: Text('📊 Export Excel / CSV téléchargé : etat_livreurs_$dateIso.csv'),
        ),
      );
    }
  }

  void _exportPdfA4({
    required String dateIso,
    required List<
            ({
              String name,
              String phone,
              String mode,
              List<PosOrder> orders,
              double totalSales,
              double totalFees,
              double paidOut,
            })>
        rows,
  }) {
    int sumOrders = 0;
    double sumSales = 0, sumFees = 0, sumPaid = 0, sumDue = 0;
    final trs = StringBuffer();
    for (final r in rows) {
      final due = (r.totalFees - r.paidOut).clamp(0.0, 1e12);
      sumOrders += r.orders.length;
      sumSales += r.totalSales;
      sumFees += r.totalFees;
      sumPaid += r.paidOut;
      sumDue += due;
      trs.writeln('''
        <tr>
          <td><strong>${r.name}</strong>${r.phone.isNotEmpty ? '<br/><small style="color:#64748B">${r.phone}</small>' : ''}</td>
          <td>${_modeLabel(r.mode)}</td>
          <td style="text-align:center;font-weight:700;">${r.orders.length}</td>
          <td style="text-align:right;">${r.totalSales.toStringAsFixed(0)} MRU</td>
          <td style="text-align:right;font-weight:700;">${r.totalFees.toStringAsFixed(0)} MRU</td>
          <td style="text-align:right;color:#059669;">${r.paidOut.toStringAsFixed(0)} MRU</td>
          <td style="text-align:right;font-weight:800;color:${due > 0 ? '#D97706' : '#059669'};">${due.toStringAsFixed(0)} MRU</td>
        </tr>
      ''');
    }
    final html = '''
      <div style="font-family:Arial,sans-serif;padding:8px;">
        <h2 style="margin:0 0 4px 0;color:#0F172A;">${widget.store.tenantName} — État Quotidien des Livreurs</h2>
        <p style="margin:0 0 14px 0;color:#475569;font-size:13px;">Date : <strong>$dateIso</strong> · Total livraisons : <strong>$sumOrders</strong></p>
        <table style="width:100%;border-collapse:collapse;font-size:12.5px;">
          <thead>
            <tr style="background:#0F172A;color:#fff;">
              <th style="padding:8px;text-align:left;">Livreur</th>
              <th style="padding:8px;text-align:left;">Mode</th>
              <th style="padding:8px;text-align:center;">Livr.</th>
              <th style="padding:8px;text-align:right;">CA Livré</th>
              <th style="padding:8px;text-align:right;">Frais Totaux</th>
              <th style="padding:8px;text-align:right;">Déjà Réglé</th>
              <th style="padding:8px;text-align:right;">Net à Régler</th>
            </tr>
          </thead>
          <tbody>
            ${trs.toString()}
            <tr style="background:#F1F5F9;font-weight:800;border-top:2px solid #0F172A;">
              <td style="padding:9px;" colspan="2">TOTAL GLOBAL</td>
              <td style="padding:9px;text-align:center;">$sumOrders</td>
              <td style="padding:9px;text-align:right;">${sumSales.toStringAsFixed(0)} MRU</td>
              <td style="padding:9px;text-align:right;">${sumFees.toStringAsFixed(0)} MRU</td>
              <td style="padding:9px;text-align:right;color:#059669;">${sumPaid.toStringAsFixed(0)} MRU</td>
              <td style="padding:9px;text-align:right;color:#D97706;">${sumDue.toStringAsFixed(0)} MRU</td>
            </tr>
          </tbody>
        </table>
      </div>
    ''';
    printReportA4Html('État Quotidien Livreurs ($dateIso)', html);
  }

  void _shareWhatsAppGlobal({
    required String dateIso,
    required List<
            ({
              String name,
              String phone,
              String mode,
              List<PosOrder> orders,
              double totalSales,
              double totalFees,
              double paidOut,
            })>
        rows,
  }) {
    final buf = StringBuffer()
      ..writeln('🛵 *${widget.store.tenantName} — État Quotidien Livreurs*')
      ..writeln('📅 Date : $dateIso')
      ..writeln('────────────────────');
    double sumFees = 0, sumPaid = 0, sumDue = 0;
    for (final r in rows) {
      final due = (r.totalFees - r.paidOut).clamp(0.0, 1e12);
      sumFees += r.totalFees;
      sumPaid += r.paidOut;
      sumDue += due;
      buf.writeln(
          '• *${r.name}* (${_modeLabel(r.mode)}) : ${r.orders.length} livr. | Frais ${r.totalFees.toStringAsFixed(0)} MRU | Réglé ${r.paidOut.toStringAsFixed(0)} | *Net ${due.toStringAsFixed(0)} MRU*');
    }
    buf
      ..writeln('────────────────────')
      ..writeln(
          '💰 *Total Frais :* ${sumFees.toStringAsFixed(0)} MRU\n✅ *Déjà Réglé :* ${sumPaid.toStringAsFixed(0)} MRU\n⏳ *Reste à Régler :* ${sumDue.toStringAsFixed(0)} MRU');
    openExternalUrl(
        'https://wa.me/?text=${Uri.encodeComponent(buf.toString())}');
  }

  void _shareWhatsAppDriver({
    required String dateIso,
    required String driverName,
    required String phone,
    required String mode,
    required int ordersCount,
    required double totalSales,
    required double totalFees,
    required double paidOut,
  }) {
    final due = (totalFees - paidOut).clamp(0.0, 1e12);
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    final msg = [
      '🛵 *${widget.store.tenantName} — État Livreur*',
      '👤 Livreur : *$driverName*',
      '📅 Date : $dateIso',
      '📋 Mode : ${_modeLabel(mode)}',
      '📦 Livraisons : $ordersCount',
      '🧾 CA Livré : ${totalSales.toStringAsFixed(0)} MRU',
      '💵 Total Frais : ${totalFees.toStringAsFixed(0)} MRU',
      '✅ Déjà Réglé : ${paidOut.toStringAsFixed(0)} MRU',
      '💰 *Net à Régler : ${due.toStringAsFixed(0)} MRU*',
    ].join('\n');
    final prefix = digits.isNotEmpty ? 'https://wa.me/$digits' : 'https://wa.me/';
    openExternalUrl('$prefix?text=${Uri.encodeComponent(msg)}');
  }

  Future<void> _printDriverSlip({
    required String driverName,
    required String dateIso,
    required List<PosOrder> orders,
    required double totalOrdersMru,
    required double totalFeesMru,
    required double alreadyPaidMru,
    required String modeLabel,
  }) async {
    final store = widget.store;
    final buf = StringBuffer()
      ..writeln(_line('='))
      ..writeln(_center(store.tenantName.toUpperCase()))
      ..writeln(_center('ETAT QUOTIDIEN LIVREUR'))
      ..writeln(_line('-'))
      ..writeln(_padRow('Livreur:', driverName))
      ..writeln(_padRow('Date:', dateIso))
      ..writeln(_padRow('Reglement:', modeLabel))
      ..writeln(_line('-'))
      ..writeln(_padRow('TICKET / CLIENT', 'FRAIS'));
    for (final o in orders) {
      final cli = (o.customerName ?? '').trim().isNotEmpty
          ? o.customerName!.trim()
          : '#${o.ticketNumber}';
      buf.writeln(_padRow(
        '${o.ticketNumber} $cli',
        '${o.deliveryFeeMru.toStringAsFixed(0)} MRU',
      ));
    }
    buf
      ..writeln(_line('-'))
      ..writeln(_padRow('Nb Livraisons', '${orders.length}'))
      ..writeln(_padRow('CA Total Livre', '${totalOrdersMru.toStringAsFixed(0)} MRU'))
      ..writeln(_padRow('Total Frais', '${totalFeesMru.toStringAsFixed(0)} MRU'))
      ..writeln(_padRow('Deja Regle', '${alreadyPaidMru.toStringAsFixed(0)} MRU'))
      ..writeln(_line('='))
      ..writeln(_padRow(
        'NET A PAYER',
        '${(totalFeesMru - alreadyPaidMru).clamp(0.0, 1e12).toStringAsFixed(0)} MRU',
      ))
      ..writeln(_line('='))
      ..writeln('')
      ..writeln('Signature Livreur: ______________')
      ..writeln('Signature Gerant : ______________')
      ..writeln(_line('='));

    final text = buf.toString();
    await store.sendDirectPrintJob(stationKey: 'CAISSE', text: text);
    if (!mounted) return;
    final p = FullTekThemes.paletteOf(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text('🖨️ État Quotidien · $driverName ($dateIso)'),
        content: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: SelectableText(
              text,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fermer'),
          ),
          FilledButton.icon(
            onPressed: () {
              store.sendDirectPrintJob(stationKey: 'CAISSE', text: text);
              Navigator.of(ctx).pop();
            },
            icon: const Icon(Icons.print_rounded, size: 17),
            label: const Text('Réimprimer'),
          ),
        ],
      ),
    );
  }

  Future<void> _openSettleDialog({
    required String driverName,
    required String dateIso,
    required int ordersCount,
    required double suggestedMru,
  }) async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final amountCtrl = TextEditingController(
      text: suggestedMru > 0 ? suggestedMru.toStringAsFixed(0) : '',
    );
    final notesCtrl = TextEditingController();
    final payMethods = <String>[
      'Espèces',
      'Bankily',
      'Sedad',
      'Masrivi',
      'Bimbank',
      for (final w in store.activeWallets)
        if (!['bankily', 'sedad', 'masrivi', 'bimbank', 'bim-bank']
            .contains(w.trim().toLowerCase()))
          w,
    ];
    String selectedPay = 'Espèces';
    String? err;
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.payments_rounded,
                  color: Color(0xFF10B981), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Décaissement Livreur · $driverName',
                  style: const TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.w900),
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
                  'Date : $dateIso · $ordersCount livraison(s). Ce règlement global sera automatiquement enregistré en sortie dans la Comptabilité & Trésorerie.',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w900),
                  decoration: InputDecoration(
                    labelText: 'Montant global à régler (MRU)',
                    filled: true,
                    fillColor: p.surfaceAlt,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 10),
                Text('Compte / Portefeuille de sortie :',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: p.textMuted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: payMethods.map((m) {
                    final active = selectedPay == m;
                    return ChoiceChip(
                      showCheckmark: false,
                      selected: active,
                      selectedColor: p.primary,
                      backgroundColor: p.surfaceAlt,
                      label: Text(
                        m,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: active ? Colors.white : p.textPrimary,
                        ),
                      ),
                      onSelected: (_) => setD(() => selectedPay = m),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: InputDecoration(
                    labelText: 'Note / Référence transfert (optionnel)',
                    filled: true,
                    fillColor: p.surfaceAlt,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!,
                      style: TextStyle(
                          color: p.danger,
                          fontSize: 12,
                          fontWeight: FontWeight.w800)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
              ),
              onPressed: busy
                  ? null
                  : () async {
                      final amt = double.tryParse(
                              amountCtrl.text.trim().replaceAll(',', '.')) ??
                          0.0;
                      if (amt <= 0) {
                        setD(() => err = 'Saisissez un montant > 0 MRU.');
                        return;
                      }
                      setD(() {
                        busy = true;
                        err = null;
                      });
                      final resErr = await store.settleDriverDailyAccount(
                        driverName: driverName,
                        amountMru: amt,
                        payMethod: selectedPay,
                        ordersCount: ordersCount,
                        dateIso: dateIso,
                        notes: notesCtrl.text,
                      );
                      if (!ctx.mounted) return;
                      if (resErr != null) {
                        setD(() {
                          busy = false;
                          err = resErr;
                        });
                        return;
                      }
                      Navigator.of(ctx).pop();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: const Color(0xFF059669),
                            content: Text(
                              '✅ Règlement $driverName (${amt.toStringAsFixed(0)} MRU · $selectedPay) enregistré en Comptabilité !',
                            ),
                          ),
                        );
                      }
                    },
              icon: const Icon(Icons.check_circle_rounded, size: 17),
              label: const Text('Valider le Décaissement'),
            ),
          ],
        ),
      ),
    );
    amountCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _openAddDriverDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final vehicleCtrl = TextEditingController(text: 'Moto');
    String mode = 'RESTAURANT_PAYS';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.delivery_dining_rounded,
                  color: Color(0xFF10B981), size: 22),
              SizedBox(width: 8),
              Text('Nouveau Livreur',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Nom complet du livreur *',
                    filled: true,
                    fillColor: p.surfaceAlt,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  decoration: InputDecoration(
                    labelText: 'Téléphone / WhatsApp',
                    filled: true,
                    fillColor: p.surfaceAlt,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: vehicleCtrl,
                  decoration: InputDecoration(
                    labelText: 'Véhicule (Moto, Voiture...)',
                    filled: true,
                    fillColor: p.surfaceAlt,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Mode de paiement du livreur :',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: p.textMuted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      showCheckmark: false,
                      selected: mode == 'RESTAURANT_PAYS',
                      selectedColor: const Color(0xFF10B981),
                      label: Text(
                        '$_entityLabel paie le livreur (Fin de journée)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: mode == 'RESTAURANT_PAYS'
                              ? Colors.white
                              : p.textPrimary,
                        ),
                      ),
                      onSelected: (_) => setD(() => mode = 'RESTAURANT_PAYS'),
                    ),
                    ChoiceChip(
                      showCheckmark: false,
                      selected: mode == 'CUSTOMER_PAYS',
                      selectedColor: const Color(0xFF0EA5E9),
                      label: Text(
                        'Client paie le livreur directement',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: mode == 'CUSTOMER_PAYS'
                              ? Colors.white
                              : p.textPrimary,
                        ),
                      ),
                      onSelected: (_) => setD(() => mode = 'CUSTOMER_PAYS'),
                    ),
                    ChoiceChip(
                      showCheckmark: false,
                      selected: mode == 'BOTH',
                      selectedColor: const Color(0xFFD97706),
                      label: Text(
                        'Mixte ($_entityLabel & Client selon commande)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: mode == 'BOTH' ? Colors.white : p.textPrimary,
                        ),
                      ),
                      onSelected: (_) => setD(() => mode = 'BOTH'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                final drv = widget.store.upsertDeliveryDriver(
                  name: nameCtrl.text,
                  phone: phoneCtrl.text,
                  vehicle: vehicleCtrl.text,
                );
                widget.store.setDriverPaymentMode(drv.name, mode);
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    vehicleCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final periodTag = _periodFileTag();
    final periodTitle = _periodLabel();
    final settleDateIso = _periodFilter == 'YESTERDAY'
        ? _isoDate(DateTime.now().subtract(const Duration(days: 1)))
        : (_periodFilter == 'CUSTOM'
            ? _isoDate(_selectedDate)
            : _isoDate(DateTime.now()));

    final dayDeliveryOrders = store.completedOrders
        .where((o) =>
            !o.isTraining &&
            o.serviceMode == ServiceMode.delivery &&
            _matchesPeriod(o.paidAt ?? o.createdAt))
        .toList();

    // Aggregate per driver (registered DeliveryDriver list + ad-hoc driver names from orders)
    final driverNames = <String>{
      for (final d in store.deliveryDrivers) d.name.trim(),
      for (final o in dayDeliveryOrders)
        ((o.deliveryDriverName ?? '').trim().isNotEmpty
            ? o.deliveryDriverName!.trim()
            : 'Livreur non assigné'),
    }..removeWhere((n) => n.isEmpty);

    final rows = driverNames.map((name) {
      final reg = store.deliveryDrivers
          .where((d) => d.name.trim().toLowerCase() == name.toLowerCase())
          .firstOrNull;
      final orders = dayDeliveryOrders.where((o) {
        final dn = (o.deliveryDriverName ?? '').trim().isNotEmpty
            ? o.deliveryDriverName!.trim()
            : 'Livreur non assigné';
        return dn.toLowerCase() == name.toLowerCase();
      }).toList();
      final totalSales = orders.fold<double>(0.0, (s, o) => s + o.netTotal);
      final totalFees =
          orders.fold<double>(0.0, (s, o) => s + o.deliveryFeeMru);
      final paidOut = store.driverSettlements
          .where((s) =>
              _matchesPeriodIso('${s['date']}') &&
              '${s['driverName']}'.trim().toLowerCase() == name.toLowerCase())
          .fold<double>(
              0.0, (s, x) => s + ((x['amountMru'] ?? 0) as num).toDouble());
      final mode = store.driverPaymentModeFor(name);
      final phone = reg?.phone ?? '';
      return (
        name: name,
        phone: phone,
        mode: mode,
        orders: orders,
        totalSales: totalSales,
        totalFees: totalFees,
        paidOut: paidOut,
      );
    }).toList()
      ..sort((a, b) => b.orders.length.compareTo(a.orders.length));

    final grandOrders = dayDeliveryOrders.length;
    final grandFees = rows.fold<double>(0.0, (s, r) => s + r.totalFees);
    final grandPaid = rows.fold<double>(0.0, (s, r) => s + r.paidOut);
    final grandRemaining = (grandFees - grandPaid).clamp(0.0, 1e12);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.delivery_dining_rounded,
                  color: Color(0xFF10B981), size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Livreurs & État Quotidien (Fin de Journée)',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      'Suivi par livreur, impression ticket 80 mm et décaissement comptable (Espèces ou Portefeuille)',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                      value: 0,
                      icon: Icon(Icons.summarize_rounded, size: 16),
                      label: Text('État Quotidien')),
                  ButtonSegment(
                      value: 1,
                      icon: Icon(Icons.group_rounded, size: 16),
                      label: Text('Liste Livreurs')),
                ],
                selected: {_tabIndex},
                onSelectionChanged: (s) => setState(() => _tabIndex = s.first),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: _openAddDriverDialog,
                icon: const Icon(Icons.person_add_rounded, size: 17),
                label: const Text('Nouveau Livreur'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_tabIndex == 0) ...[
            // Period filter (Aujourd'hui / Hier / Semaine / Mois / Tout / Jour précis) + Exports
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  showCheckmark: false,
                  selected: _periodFilter == 'TODAY',
                  label: const Text('Aujourd’hui'),
                  onSelected: (_) => setState(() {
                    _periodFilter = 'TODAY';
                    _selectedDate = DateTime.now();
                  }),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  selected: _periodFilter == 'YESTERDAY',
                  label: const Text('Hier'),
                  onSelected: (_) => setState(() {
                    _periodFilter = 'YESTERDAY';
                    _selectedDate =
                        DateTime.now().subtract(const Duration(days: 1));
                  }),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  selected: _periodFilter == 'WEEK',
                  label: const Text('Semaine (7j)'),
                  onSelected: (_) => setState(() => _periodFilter = 'WEEK'),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  selected: _periodFilter == 'MONTH',
                  label: const Text('Mois (30j)'),
                  onSelected: (_) => setState(() => _periodFilter = 'MONTH'),
                ),
                ChoiceChip(
                  showCheckmark: false,
                  selected: _periodFilter == 'ALL',
                  label: const Text('Tout'),
                  onSelected: (_) => setState(() => _periodFilter = 'ALL'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _selectedDate,
                      firstDate: DateTime(2024),
                      lastDate: DateTime(2030),
                    );
                    if (picked != null) {
                      setState(() {
                        _selectedDate = picked;
                        _periodFilter = 'CUSTOM';
                      });
                    }
                  },
                  icon: const Icon(Icons.calendar_today_rounded, size: 15),
                  label: Text(_periodFilter == 'CUSTOM'
                      ? _isoDate(_selectedDate)
                      : 'Jour précis'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: rows.isEmpty
                      ? null
                      : () => _exportCsv(dateIso: periodTag, rows: rows),
                  icon: const Icon(Icons.table_chart_rounded,
                      size: 15, color: Color(0xFF059669)),
                  label: const Text('Excel / CSV'),
                ),
                OutlinedButton.icon(
                  onPressed: rows.isEmpty
                      ? null
                      : () => _exportPdfA4(dateIso: periodTitle, rows: rows),
                  icon: const Icon(Icons.picture_as_pdf_rounded,
                      size: 15, color: Color(0xFFDC2626)),
                  label: const Text('PDF'),
                ),
                OutlinedButton.icon(
                  onPressed: rows.isEmpty
                      ? null
                      : () => _shareWhatsAppGlobal(
                            dateIso: periodTitle,
                            rows: rows,
                          ),
                  icon: const Icon(Icons.chat_rounded,
                      size: 15, color: Color(0xFF16A34A)),
                  label: const Text('WhatsApp'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                    child: _kpiPill('Livraisons', '$grandOrders', p.primary, p)),
                const SizedBox(width: 8),
                Expanded(
                    child: _kpiPill('Frais Totaux',
                        '${grandFees.toStringAsFixed(0)} MRU',
                        const Color(0xFF0EA5E9), p)),
                const SizedBox(width: 8),
                Expanded(
                    child: _kpiPill('Déjà Réglé',
                        '${grandPaid.toStringAsFixed(0)} MRU',
                        const Color(0xFF10B981), p)),
                const SizedBox(width: 8),
                Expanded(
                    child: _kpiPill(
                        'Reste à Régler',
                        '${grandRemaining.toStringAsFixed(0)} MRU',
                        const Color(0xFFF59E0B),
                        p)),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        'Aucun livreur ni livraison enregistrée pour : $periodTitle.',
                        style: TextStyle(color: p.textMuted),
                      ),
                    )
                  : ListView.separated(
                      itemCount: rows.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final r = rows[idx];
                        final due =
                            (r.totalFees - r.paidOut).clamp(0.0, 1e12);
                        final modeCol = _modeColor(r.mode);
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: const Color(0xFF10B981)
                                    .withValues(alpha: 0.14),
                                child: const Icon(
                                    Icons.delivery_dining_rounded,
                                    color: Color(0xFF059669)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          r.name,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 14.5,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: modeCol.withValues(
                                                alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            _modeLabel(r.mode),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: modeCol,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${r.orders.length} livraison(s) · CA livré : ${r.totalSales.toStringAsFixed(0)} MRU · Frais : ${r.totalFees.toStringAsFixed(0)} MRU · Déjà réglé : ${r.paidOut.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                          fontSize: 12, color: p.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    due <= 0.01 && r.paidOut > 0
                                        ? 'Réglé ✅'
                                        : '${due.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w900,
                                      color: due <= 0.01 && r.paidOut > 0
                                          ? const Color(0xFF059669)
                                          : const Color(0xFFD97706),
                                    ),
                                  ),
                                  Text('Net à régler',
                                      style: TextStyle(
                                          fontSize: 10.5, color: p.textMuted)),
                                ],
                              ),
                              const SizedBox(width: 10),
                              IconButton(
                                tooltip: 'Envoyer état par WhatsApp',
                                onPressed: () => _shareWhatsAppDriver(
                                  dateIso: periodTitle,
                                  driverName: r.name,
                                  phone: r.phone,
                                  mode: r.mode,
                                  ordersCount: r.orders.length,
                                  totalSales: r.totalSales,
                                  totalFees: r.totalFees,
                                  paidOut: r.paidOut,
                                ),
                                icon: const Icon(Icons.chat_rounded,
                                    color: Color(0xFF16A34A), size: 20),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _printDriverSlip(
                                  driverName: r.name,
                                  dateIso: periodTitle,
                                  orders: r.orders,
                                  totalOrdersMru: r.totalSales,
                                  totalFeesMru: r.totalFees,
                                  alreadyPaidMru: r.paidOut,
                                  modeLabel: _modeLabel(r.mode),
                                ),
                                icon: const Icon(Icons.print_rounded, size: 16),
                                label: const Text('Imprimer'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () => _openSettleDialog(
                                  driverName: r.name,
                                  dateIso: settleDateIso,
                                  ordersCount: r.orders.length,
                                  suggestedMru:
                                      due > 0 ? due : r.totalFees,
                                ),
                                icon: const Icon(Icons.payments_rounded,
                                    size: 16),
                                label: const Text('Régler / Décaisser'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ] else ...[
            Expanded(
              child: store.deliveryDrivers.isEmpty
                  ? Center(
                      child: Text(
                        'Aucun livreur enregistré. Cliquez sur « Nouveau Livreur ».',
                        style: TextStyle(color: p.textMuted),
                      ),
                    )
                  : ListView.separated(
                      itemCount: store.deliveryDrivers.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final d = store.deliveryDrivers[idx];
                        final drvMode = store.driverPaymentModeFor(d.name);
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.two_wheeler_rounded,
                                  color: Color(0xFF10B981), size: 22),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      d.name,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14,
                                          color: p.textPrimary),
                                    ),
                                    Text(
                                      '${d.phone} · ${d.vehicle} · ${_modeLabel(drvMode)}',
                                      style: TextStyle(
                                          fontSize: 12, color: p.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              PopupMenuButton<String>(
                                tooltip: 'Changer mode de paiement',
                                onSelected: (m) =>
                                    store.setDriverPaymentMode(d.name, m),
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'RESTAURANT_PAYS',
                                    child: Text('Payé par $_entityLabel'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'CUSTOMER_PAYS',
                                    child: Text('Payé par Client'),
                                  ),
                                  PopupMenuItem(
                                    value: 'BOTH',
                                    child: Text('Mixte ($_entityLabel & Client)'),
                                  ),
                                ],
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: _modeColor(drvMode)
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _modeLabel(drvMode),
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: _modeColor(drvMode),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(Icons.arrow_drop_down_rounded,
                                          size: 16,
                                          color: _modeColor(drvMode)),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Supprimer',
                                onPressed: () =>
                                    store.deleteDeliveryDriver(d.id),
                                icon: Icon(Icons.delete_outline_rounded,
                                    color: p.danger),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpiPill(String label, String val, Color color, PosPalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 9.5, fontWeight: FontWeight.w800, color: color)),
          Text(val,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary)),
        ],
      ),
    );
  }
}
