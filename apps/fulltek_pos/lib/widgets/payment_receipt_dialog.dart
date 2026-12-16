import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/backoffice_models.dart';
import '../state/pos_store.dart';
import '../services/document_barcode_helper.dart';
import '../services/export_helper.dart';
import 'whatsapp_share_chooser.dart';

/// Displays an official printable Payment Receipt right after collecting
/// a B2B client invoice payment or paying a supplier invoice.
/// Supports PDF A5, PDF A4, and WhatsApp sharing.
void showPaymentReceiptDialog(
  BuildContext context,
  PosStore store, {
  required bool isSupplier,
  required String tierName,
  String tierPhone = '',
  required String docNumber,
  required double amountPaidMru,
  required double totalDocMru,
  required double previousPaidMru,
  required String payMethod,
  String reference = '',
}) {
  final now = DateTime.now();
  final dateStr =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
      '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  final receiptNo =
      '${isSupplier ? 'REC-F' : 'REC-C'}-${now.millisecondsSinceEpoch.toString().substring(7)}';
  final newTotalPaid = (previousPaidMru + amountPaidMru).clamp(0.0, totalDocMru);
  final remainingAfter = (totalDocMru - newTotalPaid).clamp(0.0, totalDocMru);
  final words = restoAmountToFrenchWords(amountPaidMru);
  final titleFr = isSupplier
      ? 'REÇU DE RÈGLEMENT FOURNISSEUR'
      : 'REÇU D\'ENCAISSEMENT CLIENT';
  final accentHex = isSupplier ? '#1d4ed8' : '#15803d';
  final accentColor =
      isSupplier ? const Color(0xFF1D4ED8) : const Color(0xFF15803D);

  String buildHtml({required bool isA5}) {
    const esc = HtmlEscape();
    final pageSize = isA5 ? 'A5 portrait' : 'A4 portrait';
    final pad = isA5 ? '14px' : '24px';
    return '''
<style>
  @page { size: $pageSize; margin: 10mm; }
  body { font-family: "Segoe UI", Arial, sans-serif; color: #0f172a; margin: 0; }
  .box { border: 2px solid $accentHex; border-radius: 10px; padding: $pad; }
  .hdr { display:flex; justify-content:space-between; align-items:flex-start; border-bottom:2px solid #e2e8f0; padding-bottom:10px; margin-bottom:12px; }
  .co { font-size:18px; font-weight:900; color:#0f172a; }
  .meta { font-size:11px; color:#475569; margin-top:2px; }
  .badge { display:inline-block; background:$accentHex; color:#fff; font-weight:900; font-size:12px; padding:5px 10px; border-radius:6px; letter-spacing:0.4px; }
  .grid { width:100%; border-collapse:collapse; margin:12px 0; font-size:12.5px; }
  .grid td { padding:7px 8px; border-bottom:1px solid #e2e8f0; }
  .grid td.lbl { color:#475569; font-weight:700; width:42%; background:#f8fafc; }
  .grid td.val { font-weight:800; color:#0f172a; }
  .amt-box { background:#f0fdf4; border:1.5px solid $accentHex; border-radius:8px; padding:10px 14px; margin:12px 0; display:flex; justify-content:space-between; align-items:center; }
  .words { font-size:11.5px; color:#334155; font-style:italic; margin:8px 0 16px; }
  .sigs { display:flex; justify-content:space-between; margin-top:26px; font-size:11px; color:#475569; }
  .sig-col { width:44%; text-align:center; border-top:1px dashed #94a3b8; padding-top:6px; }
</style>
<div class="box">
  <div class="hdr">
    <div>
      <div class="co">${esc.convert(store.tenantName)}</div>
      ${store.storeAddress.isNotEmpty ? '<div class="meta">${esc.convert(store.storeAddress)}</div>' : ''}
      ${store.storePhone.isNotEmpty ? '<div class="meta">Tél: ${esc.convert(store.storePhone)}</div>' : ''}
      ${store.storeNif.isNotEmpty || store.storeRc.isNotEmpty ? '<div class="meta">${store.storeNif.isNotEmpty ? 'NIF: ${esc.convert(store.storeNif)}  ' : ''}${store.storeRc.isNotEmpty ? 'RC: ${esc.convert(store.storeRc)}' : ''}</div>' : ''}
    </div>
    <div style="text-align:right;">
      <div class="badge">${esc.convert(titleFr)}</div>
      <div class="meta" style="margin-top:6px;"><b>N° ${esc.convert(receiptNo)}</b></div>
      <div class="meta">Date : ${esc.convert(dateStr)}</div>
    </div>
  </div>

  <div class="amt-box">
    <div style="font-size:12px;font-weight:800;color:$accentHex;">MONTANT ${isSupplier ? 'VERSÉ' : 'ENCAISSÉ'}</div>
    <div style="font-size:20px;font-weight:900;color:$accentHex;">${amountPaidMru.toStringAsFixed(0)} MRU</div>
  </div>
  <div class="words">Arrêté le présent reçu à la somme de : <b>${esc.convert(words)}</b>.</div>

  <table class="grid">
    <tr><td class="lbl">${isSupplier ? 'Fournisseur (401)' : 'Client (411)'}</td><td class="val">${esc.convert(tierName)}${tierPhone.isNotEmpty ? ' · ${esc.convert(tierPhone)}' : ''}</td></tr>
    <tr><td class="lbl">Facture / Pièce réglée</td><td class="val">${esc.convert(docNumber)}</td></tr>
    <tr><td class="lbl">Mode de règlement</td><td class="val">${esc.convert(payMethod)}${reference.isNotEmpty ? ' · Réf: ${esc.convert(reference)}' : ''}</td></tr>
    <tr><td class="lbl">Total Facture TTC</td><td class="val">${totalDocMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td class="lbl">Cumul réglé (incl. ce reçu)</td><td class="val">${newTotalPaid.toStringAsFixed(0)} MRU</td></tr>
    <tr><td class="lbl">Reste à payer après règlement</td><td class="val" style="color:${remainingAfter > 0.01 ? '#dc2626' : '#15803d'};">${remainingAfter > 0.01 ? '${remainingAfter.toStringAsFixed(0)} MRU' : '0 MRU (SOLDÉ ✓)'}</td></tr>
  </table>

  <div class="sigs">
    <div class="sig-col">Cachet & Signature ${esc.convert(store.tenantName)}</div>
    <div class="sig-col">Signature ${isSupplier ? 'Fournisseur' : 'Client'}</div>
  </div>
  ${DocumentBarcodeHelper.buildA4DocumentBarcodeStrip(docNumber: receiptNo, docType: titleFr, storeName: store.tenantName, totalMru: amountPaidMru)}
</div>''';
  }

  String buildWhatsappMsg() {
    final sb = StringBuffer()
      ..writeln('*$titleFr*')
      ..writeln(store.tenantName)
      ..writeln('• N° Reçu : *$receiptNo* ($dateStr)')
      ..writeln('• ${isSupplier ? 'Fournisseur' : 'Client'} : *$tierName*')
      ..writeln('• Facture : $docNumber')
      ..writeln('• *Montant ${isSupplier ? 'versé' : 'encaissé'} : ${amountPaidMru.toStringAsFixed(0)} MRU*')
      ..writeln('• Mode : $payMethod${reference.isNotEmpty ? ' (Réf: $reference)' : ''}')
      ..writeln('• Reste à payer : ${remainingAfter > 0.01 ? '${remainingAfter.toStringAsFixed(0)} MRU' : '0 MRU (SOLDÉ)'}');
    return sb.toString();
  }

  final digits = tierPhone.replaceAll(RegExp(r'[^0-9]'), '');
  final fullPhone = digits.length == 8 ? '222$digits' : digits;

  void shareWhatsapp() {
    final msg = buildWhatsappMsg();
    final url = fullPhone.isNotEmpty
        ? 'https://wa.me/$fullPhone?text=${Uri.encodeComponent(msg)}'
        : 'https://wa.me/?text=${Uri.encodeComponent(msg)}';
    openExternalUrl(url);
  }

  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(Icons.verified_rounded, color: accentColor, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '🧾 $titleFr · $receiptNo',
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accentColor.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isSupplier ? 'Montant versé' : 'Montant encaissé',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: accentColor,
                      ),
                    ),
                    Text(
                      '${amountPaidMru.toStringAsFixed(0)} MRU',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: accentColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Arrêté à : $words.',
                style: const TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: Colors.blueGrey,
                ),
              ),
              const Divider(height: 20),
              _receiptRow(isSupplier ? 'Fournisseur' : 'Client',
                  '$tierName${tierPhone.isNotEmpty ? ' · $tierPhone' : ''}'),
              _receiptRow('Pièce / Facture', docNumber),
              _receiptRow('Date', dateStr),
              _receiptRow('Mode de règlement',
                  '$payMethod${reference.isNotEmpty ? ' · Réf: $reference' : ''}'),
              _receiptRow('Total Facture TTC', '${totalDocMru.toStringAsFixed(0)} MRU'),
              _receiptRow('Cumul réglé', '${newTotalPaid.toStringAsFixed(0)} MRU'),
              _receiptRow(
                'Reste à payer',
                remainingAfter > 0.01
                    ? '${remainingAfter.toStringAsFixed(0)} MRU'
                    : '0 MRU (SOLDÉ ✓)',
                valueColor:
                    remainingAfter > 0.01 ? Colors.redAccent : const Color(0xFF15803D),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Fermer'),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.print_rounded, size: 16),
          label: const Text('PDF A5'),
          onPressed: () => printReportA4Html(
              '$titleFr $receiptNo', buildHtml(isA5: true)),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
          label: const Text('PDF A4'),
          onPressed: () => printReportA4Html(
              '$titleFr $receiptNo', buildHtml(isA5: false)),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF16A34A),
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.share_rounded, size: 16),
          label: const Text('WhatsApp'),
          onPressed: () => showWhatsAppShareChooser(
            context: ctx,
            title: '$titleFr $receiptNo',
            onOpenWhatsApp: shareWhatsapp,
            onExportPdf: () =>
                printReportA4Html('$titleFr $receiptNo', buildHtml(isA5: false)),
            messageText: buildWhatsappMsg(),
            phone: fullPhone,
            tenantCode: store.tenantCode,
            buildPdfHtml: () => buildHtml(isA5: false),
          ),
        ),
      ],
    ),
  );
}

Widget _receiptRow(String label, String value, {Color? valueColor}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(
                fontSize: 12.5,
                color: Colors.blueGrey,
                fontWeight: FontWeight.w600)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
        ),
      ],
    ),
  );
}
