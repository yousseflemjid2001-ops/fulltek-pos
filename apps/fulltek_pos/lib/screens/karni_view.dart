import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/web_printer.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/client_statement_dialog.dart';
import '../widgets/touch_numpad.dart';

class KarniView extends StatelessWidget {
  final PosStore store;
  const KarniView({super.key, required this.store});

  Future<void> _settleDialog(BuildContext context, KarniCustomer c) async {
    final ctrl = TextEditingController(text: c.balanceDueMru.toStringAsFixed(0));
    final methods = <String>{
      'Cash',
      'Bankily',
      'Masrivi',
      'Sedad',
      'Bimbank',
      'Click',
      'Virement Bancaire',
      ...store.activeWallets,
    }.toList();
    String selectedMethod = methods.first;
    ThirdPartySettlement? createdRec;
    double settledAmt = 0;
    final oldDue = c.balanceDueMru;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${store.i18n.t('karni_settle')} · ${c.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('karni_settle_amount_input'),
                controller: ctrl,
                keyboardType: TextInputType.number,
                onTap: () => showTouchNumpad(
                  context: ctx,
                  controller: ctrl,
                  title: 'Montant encaissé (MRU)',
                  showQuickBills: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Montant encaissé (MRU)',
                  suffixText: 'MRU',
                  suffixIcon: Icon(Icons.dialpad_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedMethod,
                decoration: const InputDecoration(
                  labelText: 'Compte / Mode d\'encaissement',
                  border: OutlineInputBorder(),
                ),
                items: methods
                    .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setD(() => selectedMethod = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('karni_settle_confirm_btn'),
              onPressed: () {
                final amt = double.tryParse(ctrl.text.trim()) ?? 0;
                if (amt > 0) {
                  settledAmt = amt;
                  createdRec = store.recordClientSettlement(
                    customerId: c.id,
                    amountMru: amt,
                    paymentMethod: selectedMethod,
                    source: 'KARNI',
                    note: 'Règlement Carnet Karni',
                  );
                  Navigator.of(ctx).pop(true);
                }
              },
              child: Text(store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (ok == true && context.mounted && createdRec != null) {
      final rec = createdRec!;
      final updated = store.karniCustomers
          .where((x) => x.id == c.id)
          .firstOrNull;
      final newDue = updated?.balanceDueMru ??
          (oldDue - settledAmt).clamp(0.0, 999999999.0);
      final dt = rec.createdAt.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      final dtStr =
          '${two(dt.day)}/${two(dt.month)}/${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
      void printReceipt({required bool isA5}) {
        final html = '''
<style>@page { size: ${isA5 ? 'A5 landscape' : 'A4 portrait'}; margin: 12mm; }</style>
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:10px;max-width:720px;margin:0 auto;">
  <div style="display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2px solid #0f172a;padding-bottom:10px;margin-bottom:14px;">
    <div>
      <div style="font-size:18px;font-weight:900;">${store.tenantName}</div>
      ${store.storePhone.isNotEmpty ? '<div style="font-size:11px;color:#475569;">Tél : ${store.storePhone}</div>' : ''}
    </div>
    <div style="text-align:right;">
      <div style="font-size:15px;font-weight:900;color:#059669;">REÇU DE RÈGLEMENT CLIENT (411)</div>
      <div style="font-size:12px;font-weight:800;">N° ${rec.id}</div>
      <div style="font-size:11px;color:#475569;">$dtStr</div>
    </div>
  </div>
  <table border="1" cellspacing="0" cellpadding="8" style="width:100%;border-collapse:collapse;font-size:12.5px;margin-bottom:16px;">
    <tr><td style="background:#f8fafc;width:40%;"><b>Client (411)</b></td><td><b>${c.name}</b>${c.phone.isNotEmpty ? ' · ${c.phone}' : ''}</td></tr>
    <tr><td style="background:#f8fafc;"><b>Mode de règlement</b></td><td>$selectedMethod</td></tr>
    <tr><td style="background:#f8fafc;"><b>Ancien Solde dû</b></td><td>${oldDue.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="background:#ecfdf5;"><b>Montant Encaissé</b></td><td style="font-size:15px;font-weight:900;color:#059669;">+${settledAmt.toStringAsFixed(0)} MRU</td></tr>
    <tr><td style="background:#f8fafc;"><b>Nouveau Solde dû</b></td><td><b>${newDue.toStringAsFixed(0)} MRU</b></td></tr>
    <tr><td style="background:#f8fafc;"><b>Opérateur</b></td><td>${rec.staffName}</td></tr>
  </table>
  <div style="display:flex;justify-content:space-between;gap:18px;font-size:11px;">
    <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:70px;border-radius:6px;"><b>Signature Caissier / Gérant :</b></div>
    <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:70px;border-radius:6px;"><b>Signature Client :</b></div>
  </div>
</div>''';
        printReportA4Html('Reçu ${rec.id} - ${c.name}', html);
      }

      final waMsg = '✅ *Reçu de Règlement Client (${store.tenantName})*\n'
          '• Réf : ${rec.id}\n'
          '• Date : $dtStr\n'
          '• Client : ${c.name}\n'
          '• Montant réglé : *${settledAmt.toStringAsFixed(0)} MRU* ($selectedMethod)\n'
          '• Ancien solde : ${oldDue.toStringAsFixed(0)} MRU\n'
          '• Nouveau solde dû : *${newDue.toStringAsFixed(0)} MRU*';
      await showDialog<void>(
        context: context,
        builder: (rCtx) => AlertDialog(
          title: Text('✅ Règlement enregistré · ${rec.id}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Client : ${c.name}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(
                  'Montant encaissé : +${settledAmt.toStringAsFixed(0)} MRU ($selectedMethod)',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF059669),
                      fontSize: 15)),
              Text('Nouveau solde dû : ${newDue.toStringAsFixed(0)} MRU'),
            ],
          ),
          actions: [
            OutlinedButton.icon(
              onPressed: () => printReceipt(isA5: false),
              icon: const Icon(Icons.print_rounded, size: 16),
              label: const Text('Reçu A4 / PDF'),
            ),
            OutlinedButton.icon(
              onPressed: () => printReceipt(isA5: true),
              icon: const Icon(Icons.description_outlined, size: 16),
              label: const Text('Reçu A5'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A),
                foregroundColor: Colors.white,
              ),
              onPressed: () => openExternalUrl(
                  'https://wa.me/?text=${Uri.encodeComponent(waMsg)}'),
              icon: const Icon(Icons.share_rounded, size: 16),
              label: const Text('WhatsApp'),
            ),
            TextButton(
              onPressed: () => Navigator.of(rCtx).pop(),
              child: const Text('Fermer'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final i18n = store.i18n;
    final p = FullTekThemes.paletteOf(context);
    final totalDue =
        store.karniCustomers.fold(0.0, (s, c) => s + c.balanceDueMru);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: p.border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      i18n.t('karni_title'),
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: p.textPrimary),
                    ),
                    Text(
                      '${store.karniCustomers.length} comptes actifs',
                      style: TextStyle(fontSize: 12.5, color: p.textMuted),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(i18n.t('karni_total_due'),
                        style: TextStyle(fontSize: 12, color: p.textMuted)),
                    Text(
                      '${totalDue.toStringAsFixed(0)} ${i18n.t('mru')}',
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: p.warning),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView.separated(
              itemCount: store.karniCustomers.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final c = store.karniCustomers[idx];
                final ratio = c.creditLimitMru > 0
                    ? (c.balanceDueMru / c.creditLimitMru).clamp(0.0, 1.0)
                    : 0.0;
                return Container(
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
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.name,
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: p.textPrimary)),
                                Text(c.phone,
                                    style: TextStyle(
                                        fontSize: 12, color: p.textMuted)),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${c.balanceDueMru.toStringAsFixed(0)} ${i18n.t('mru')}',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: c.balanceDueMru > 0
                                      ? p.warning
                                      : p.success,
                                ),
                              ),
                              Text(
                                '${i18n.t('karni_limit')}: ${c.creditLimitMru.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                    fontSize: 11, color: p.textMuted),
                              ),
                            ],
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Relevé Client',
                            icon: Icon(Icons.receipt_long_rounded,
                                color: p.primary, size: 21),
                            onPressed: () => showClientStatementDialog(
                              context,
                              store,
                              clientName: c.name,
                              clientPhone: c.phone,
                              karni: c,
                            ),
                          ),
                          const SizedBox(width: 4),
                          ElevatedButton(
                            key: Key('karni_settle_btn_${c.id}'),
                            onPressed: c.balanceDueMru > 0
                                ? () => _settleDialog(context, c)
                                : null,
                            child: Text(i18n.t('karni_settle')),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 7,
                          backgroundColor: p.surfaceAlt,
                          color: ratio > 0.8 ? p.danger : p.primary,
                        ),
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
