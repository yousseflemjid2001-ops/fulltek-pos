import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../state/pos_store.dart';
import '../services/export_helper.dart';
import 'whatsapp_share_chooser.dart';

/// Opens a unified "Relevé Client (411)" modal identical in UX to
/// "Relevé Fournisseur (401)", complete with Excel/CSV, PDF A4, and WhatsApp
/// sharing buttons directly in the dialog header.
void showClientStatementDialog(
  BuildContext context,
  PosStore store, {
  required String clientName,
  String clientPhone = '',
  KarniCustomer? karni,
}) {
  final effectiveName =
      karni != null && karni.name.trim().isNotEmpty ? karni.name : clientName;
  final effectivePhone = karni != null && karni.phone.trim().isNotEmpty
      ? karni.phone
      : clientPhone;
  final accountRef =
      (karni != null && karni.accountRef.trim().isNotEmpty) ? karni.accountRef : '411';

  final nameLower = effectiveName.trim().toLowerCase();
  final phoneDigits = effectivePhone.replaceAll(RegExp(r'[^0-9]'), '');
  final refLower = karni?.accountRef.trim().toLowerCase() ?? '';

  final rawMoves = <({
    DateTime sortDate,
    String date,
    String ref,
    String label,
    double debit,
    double credit,
  })>[];

  String fmtDate(DateTime d) {
    final l = d.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
  }

  // 1. Tickets Caisse / Commandes POS (hors achats Employé 421 & Fournisseur 401)
  for (final o in store.completedOrders) {
    if (o.isTraining || store.isOrderSettledViaNonClientAccount(o)) continue;
    final byKarni =
        karni != null && o.payments.any((pay) => pay.karniCustomerId == karni.id);
    final oName = (o.customerName ?? '').trim().toLowerCase();
    final oPhone = (o.customerPhone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final matches = byKarni ||
        (nameLower.isNotEmpty && oName == nameLower) ||
        (phoneDigits.length >= 6 && oPhone == phoneDigits);
    if (!matches) continue;

    final dt = (o.paidAt ?? o.createdAt).toLocal();
    final karniAmt = o.payments
        .where((p) =>
            (karni != null && p.karniCustomerId == karni.id) ||
            p.method == PaymentMethod.karni)
        .fold<double>(0.0, (s, p) => s + p.amountMru);
    final directPaidAmt = (o.netTotal - karniAmt).clamp(0.0, o.netTotal);
    final itemsPreview = o.items
        .take(2)
        .map((e) => '${e.quantity}x ${e.item.nameFr}')
        .join(', ');
    rawMoves.add((
      sortDate: dt,
      date: fmtDate(dt),
      ref: o.ticketNumber,
      label:
          'Ticket Caisse (${o.items.length} art.)${itemsPreview.isNotEmpty ? ' · $itemsPreview' : ''}',
      debit: o.netTotal,
      credit: directPaidAmt,
    ));
  }

  // 2. Factures, BL actifs & Avoirs B2B (hors Devis & documents déjà Convertis)
  for (final inv in store.restoInvoices) {
    if (inv.isDevis || inv.isConverted) continue;
    final invPhone = inv.clientPhone.replaceAll(RegExp(r'[^0-9]'), '');
    final matches =
        (nameLower.isNotEmpty &&
            inv.clientName.trim().toLowerCase() == nameLower) ||
        (phoneDigits.length >= 6 && invPhone == phoneDigits);
    if (!matches) continue;

    final dt = DateTime.tryParse(inv.docDate) ?? DateTime.now();
    final isAvoir = inv.isAvoir || inv.totalTtcMru < 0;
    rawMoves.add((
      sortDate: dt,
      date: inv.docDate.isNotEmpty ? inv.docDate : fmtDate(dt),
      ref: inv.docNumber.isNotEmpty ? inv.docNumber : 'FAC-${inv.id}',
      label: isAvoir
          ? '↩️ Avoir Client (${inv.items.length} lignes)${inv.paidMru < -0.01 ? ' · Remboursé ${inv.payMethod}' : ' · Crédit 411'}'
          : '${inv.docType} B2B (${inv.items.length} lignes) · ${inv.status}',
      debit: isAvoir ? inv.paidMru.abs() : inv.totalTtcMru,
      credit: isAvoir ? inv.totalTtcMru.abs() : inv.paidMru,
    ));
  }

  // 3. Règlements, Recharges & Réajustements Client (411)
  for (final t in store.thirdPartySettlements) {
    if (t.tierType != 'CLIENT_411') continue;
    final matches =
        (refLower.isNotEmpty && t.tierRef.trim().toLowerCase() == refLower) ||
        (nameLower.isNotEmpty && t.tierName.trim().toLowerCase() == nameLower);
    if (!matches) continue;

    final dt = t.createdAt.toLocal();
    if (t.source.toUpperCase() == 'ADJUSTMENT') {
      rawMoves.add((
        sortDate: dt,
        date: fmtDate(dt),
        ref: t.id,
        label: 'Réajustement : ${t.note} (par ${t.staffName})',
        debit: t.amountMru > 0 ? t.amountMru : 0.0,
        credit: t.amountMru < 0 ? -t.amountMru : 0.0,
      ));
    } else {
      rawMoves.add((
        sortDate: dt,
        date: fmtDate(dt),
        ref: t.id,
        label:
            'Règlement ${t.paymentMethod}${t.note.isNotEmpty ? ' · ${t.note}' : ''}',
        debit: 0.0,
        credit: t.amountMru,
      ));
    }
  }

  rawMoves.sort((a, b) => a.sortDate.compareTo(b.sortDate));

  double totalDebit = 0;
  double totalCredit = 0;
  double running = 0; // > 0 = Client nous doit (Reste Dû), < 0 = Avance Client
  final ledger = <({
    String date,
    String ref,
    String label,
    double debit,
    double credit,
    double solde,
  })>[];

  for (final mv in rawMoves) {
    totalDebit += mv.debit;
    totalCredit += mv.credit;
    running += (mv.debit - mv.credit);
    ledger.add((
      date: mv.date,
      ref: mv.ref,
      label: mv.label,
      debit: mv.debit,
      credit: mv.credit,
      solde: running,
    ));
  }

  final soldeLabel = running > 0.01
      ? 'Solde Dû : ${running.toStringAsFixed(0)} MRU'
      : (running < -0.01
          ? 'Avance Client : ${(-running).toStringAsFixed(0)} MRU'
          : 'Solde : 0 MRU (Soldé)');

  ({String filename, String content}) buildCsvData() {
    final sb = StringBuffer()
      ..writeln(
          '\uFEFFDate;Piece;Libelle;Debit (Facture MRU);Credit (Regle MRU);Solde (MRU)');
    for (final r in ledger) {
      sb.writeln(
          '"${r.date}";"${r.ref}";"${r.label.replaceAll('"', '""')}";${r.debit.toStringAsFixed(0)};${r.credit.toStringAsFixed(0)};${r.solde.toStringAsFixed(0)}');
    }
    sb.writeln(
        '"";"";"TOTAUX";${totalDebit.toStringAsFixed(0)};${totalCredit.toStringAsFixed(0)};${running.toStringAsFixed(0)}');
    final safeName = effectiveName.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return (filename: 'releve_client_$safeName.csv', content: sb.toString());
  }

  void exportCsv() {
    final d = buildCsvData();
    downloadTextFile(d.filename, d.content);
  }

  String buildPdfHtml() {
    final rowsHtml = ledger
        .map((r) => '<tr>'
            '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">${r.date}</td>'
            '<td style="padding:6px;border-bottom:1px solid #e2e8f0;font-weight:700;">${r.ref}</td>'
            '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">${r.label}</td>'
            '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;color:#dc2626;">${r.debit > 0 ? r.debit.toStringAsFixed(0) : '—'}</td>'
            '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;color:#059669;">${r.credit > 0 ? r.credit.toStringAsFixed(0) : '—'}</td>'
            '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:800;">${r.solde.toStringAsFixed(0)} MRU</td>'
            '</tr>')
        .join('');
    return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:8px;">
  <div style="display:flex;justify-content:space-between;align-items:flex-end;border-bottom:2px solid #0f172a;padding-bottom:8px;margin-bottom:12px;">
    <div>
      <h2 style="margin:0;">Relevé Compte Client ($accountRef) — $effectiveName</h2>
      <div style="font-size:11px;color:#475569;margin-top:3px;">${store.tenantName}${effectivePhone.isNotEmpty ? ' · Tél: $effectivePhone' : ''}</div>
    </div>
    <div style="text-align:right;font-size:12px;">
      <div>Total Débit (Facturé / Achats) : <b>${totalDebit.toStringAsFixed(0)} MRU</b></div>
      <div>Total Crédit (Réglé / Encaissé) : <b>${totalCredit.toStringAsFixed(0)} MRU</b></div>
      <div><b style="color:${running > 0.01 ? '#dc2626' : '#059669'};">$soldeLabel</b></div>
    </div>
  </div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
      <tr>
        <th style="text-align:left;">Date</th>
        <th style="text-align:left;">Pièce</th>
        <th style="text-align:left;">Libellé</th>
        <th style="text-align:right;">Débit (Facturé)</th>
        <th style="text-align:right;">Crédit (Réglé)</th>
        <th style="text-align:right;">Solde</th>
      </tr>
    </thead>
    <tbody>${rowsHtml.isEmpty ? '<tr><td colspan="6" style="text-align:center;padding:10px;color:#64748b;">Aucun mouvement enregistré</td></tr>' : rowsHtml}</tbody>
    <tfoot style="background:#f1f5f9;font-weight:900;">
      <tr>
        <td colspan="3">TOTAUX GÉNÉRAUX</td>
        <td style="text-align:right;color:#dc2626;">${totalDebit.toStringAsFixed(0)} MRU</td>
        <td style="text-align:right;color:#059669;">${totalCredit.toStringAsFixed(0)} MRU</td>
        <td style="text-align:right;">${running.toStringAsFixed(0)} MRU</td>
      </tr>
    </tfoot>
  </table>
</div>''';
  }

  void exportPdf() {
    printReportA4Html('Relevé Client — $effectiveName', buildPdfHtml());
  }

  String buildWhatsappMessage() {
    final sb = StringBuffer()
      ..writeln('*Relevé Client ($accountRef) — $effectiveName*')
      ..writeln(store.tenantName)
      ..writeln('')
      ..writeln('• Total Débit (Facturé / Achats) : ${totalDebit.toStringAsFixed(0)} MRU')
      ..writeln('• Total Crédit (Réglé / Encaissé) : ${totalCredit.toStringAsFixed(0)} MRU')
      ..writeln('• *$soldeLabel*');
    if (ledger.isNotEmpty) {
      sb.writeln('');
      sb.writeln('Derniers mouvements (${ledger.length} au total) :');
      for (final r in ledger.reversed.take(6)) {
        final mvTxt = r.debit > 0 && r.credit == 0
            ? '+${r.debit.toStringAsFixed(0)} MRU (Facturé)'
            : (r.credit > 0 && r.debit == 0
                ? '-${r.credit.toStringAsFixed(0)} MRU (Réglé)'
                : '${r.debit.toStringAsFixed(0)} / Réglé ${r.credit.toStringAsFixed(0)} MRU');
        sb.writeln('  · ${r.date} · ${r.ref} : $mvTxt');
      }
    }
    return sb.toString();
  }

  final digits = effectivePhone.replaceAll(RegExp(r'[^0-9]'), '');
  final fullPhone = digits.length == 8 ? '222$digits' : digits;

  void shareWhatsapp() {
    final msg = buildWhatsappMessage();
    final url = fullPhone.isNotEmpty
        ? 'https://wa.me/$fullPhone?text=${Uri.encodeComponent(msg)}'
        : 'https://wa.me/?text=${Uri.encodeComponent(msg)}';
    openExternalUrl(url);
  }

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Text(
            '📑 Relevé Client ($accountRef) · $effectiveName',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.table_chart_rounded, size: 15),
                label: const Text('Excel/CSV',
                    style:
                        TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                onPressed: exportCsv,
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                label: const Text('PDF',
                    style:
                        TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                onPressed: exportPdf,
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.share_rounded, size: 15),
                label: const Text('WhatsApp',
                    style:
                        TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                onPressed: () => showWhatsAppShareChooser(
                  context: ctx,
                  title: 'Relevé Client $effectiveName',
                  onOpenWhatsApp: shareWhatsapp,
                  onExportPdf: exportPdf,
                  onExportCsv: exportCsv,
                  messageText: buildWhatsappMessage(),
                  phone: fullPhone,
                  tenantCode: store.tenantCode,
                  buildPdfHtml: buildPdfHtml,
                  buildCsvData: buildCsvData,
                ),
              ),
            ],
          ),
        ],
      ),
      content: SizedBox(
        width: 720,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                Text(
                  'Total Débit (Facturé) : ${totalDebit.toStringAsFixed(0)} MRU',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: Colors.redAccent),
                ),
                Text(
                  'Total Crédit (Réglé) : ${totalCredit.toStringAsFixed(0)} MRU',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: Colors.green),
                ),
                Text(
                  soldeLabel,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: running > 0.01 ? Colors.redAccent : Colors.teal,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 380),
              child: ledger.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          'Aucun mouvement enregistré pour ce client.',
                          style: TextStyle(color: Colors.grey),
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingRowHeight: 38,
                          dataRowMinHeight: 36,
                          dataRowMaxHeight: 44,
                          columnSpacing: 16,
                          columns: const [
                            DataColumn(
                                label: Text('Date',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800))),
                            DataColumn(
                                label: Text('Pièce / Libellé',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800))),
                            DataColumn(
                                label: Text('Débit (Facturé)',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800)),
                                numeric: true),
                            DataColumn(
                                label: Text('Crédit (Réglé)',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800)),
                                numeric: true),
                            DataColumn(
                                label: Text('Solde',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800)),
                                numeric: true),
                          ],
                          rows: [
                            ...ledger.map(
                              (r) => DataRow(
                                cells: [
                                  DataCell(Text(r.date,
                                      style: const TextStyle(fontSize: 12))),
                                  DataCell(ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 260),
                                    child: Text(
                                      '${r.ref} · ${r.label}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  )),
                                  DataCell(Text(
                                    r.debit > 0
                                        ? '${r.debit.toStringAsFixed(0)} MRU'
                                        : '—',
                                    style: const TextStyle(
                                      color: Colors.redAccent,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  )),
                                  DataCell(Text(
                                    r.credit > 0
                                        ? '${r.credit.toStringAsFixed(0)} MRU'
                                        : '—',
                                    style: const TextStyle(
                                      color: Colors.green,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  )),
                                  DataCell(Text(
                                    '${r.solde.toStringAsFixed(0)} MRU',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                    ),
                                  )),
                                ],
                              ),
                            ),
                            DataRow(
                              cells: [
                                const DataCell(Text('TOTAUX',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900))),
                                const DataCell(Text('')),
                                DataCell(Text(
                                  '${totalDebit.toStringAsFixed(0)} MRU',
                                  style: const TextStyle(
                                    color: Colors.redAccent,
                                    fontWeight: FontWeight.w900,
                                  ),
                                )),
                                DataCell(Text(
                                  '${totalCredit.toStringAsFixed(0)} MRU',
                                  style: const TextStyle(
                                    color: Colors.green,
                                    fontWeight: FontWeight.w900,
                                  ),
                                )),
                                DataCell(Text(
                                  '${running.toStringAsFixed(0)} MRU',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                  ),
                                )),
                              ],
                            ),
                          ],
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
          child: const Text('Fermer'),
        ),
      ],
    ),
  );
}
