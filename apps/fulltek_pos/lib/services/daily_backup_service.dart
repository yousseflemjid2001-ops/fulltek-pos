import 'dart:convert';
import '../state/pos_store.dart';
import 'http_bridge.dart';

class DailyBackupResult {
  final bool ok;
  final String folder;
  final int savedCount;
  final String message;

  const DailyBackupResult({
    required this.ok,
    required this.folder,
    required this.savedCount,
    required this.message,
  });
}

String _csvSafe(String s) =>
    '"${s.replaceAll('"', '""').replaceAll('\r', ' ').replaceAll('\n', ' ')}"';

/// Construit le paquet complet de sauvegarde quotidienne datée (JSON + CSV propres +
/// Bilan A4 imprimable/PDF) et l'enregistre silencieusement via Print Bridge v2.7.9+
/// dans `C:\FullTek\Backups\<TENANT>\<AAAA-MM-JJ>\`.
Future<DailyBackupResult> saveDailyBackupToBridge(
  PosStore store, {
  String? closingZText,
  String? closingZId,
  String bridgeBaseUrl = 'http://127.0.0.1:19100',
}) async {
  final now = DateTime.now();
  final dateStr =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  final timeStr =
      '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  final tenant =
      store.tenantCode.trim().isEmpty ? 'FT' : store.tenantCode.trim();
  final mkt = store.market;
  final isLast = mkt.marginCostBasis == 'LAST_PURCHASE';
  const esc = HtmlEscape();

  // 1. Clients 411
  final clientsCsv = StringBuffer()
    ..writeln('Compte;Client;Telephone;Solde_Du_MRU;Plafond_MRU');
  double totClients411 = 0;
  for (final c in store.karniCustomers) {
    totClients411 += c.balanceDueMru;
    clientsCsv.writeln(
      '${_csvSafe(c.id)};${_csvSafe(c.name)};${_csvSafe(c.phone)};${c.balanceDueMru.round()};${c.creditLimitMru.round()}',
    );
  }
  clientsCsv.writeln('TOTAL;;${store.karniCustomers.length} client(s);${totClients411.round()};');

  // 2. Fournisseurs 401
  final supCsv = StringBuffer()
    ..writeln('ID;Fournisseur;Telephone;NIF;Dette_Du_MRU');
  double totSup401 = 0;
  for (final s in store.restoSuppliers) {
    totSup401 += s.balanceDueMru;
    supCsv.writeln(
      '${s.id};${_csvSafe(s.name)};${_csvSafe(s.phone)};${_csvSafe(s.nif)};${s.balanceDueMru.round()}',
    );
  }
  supCsv.writeln('TOTAL;${store.restoSuppliers.length} fournisseur(s);;;${totSup401.round()}');

  // 3. Achats / Réceptions 401
  final purCsv = StringBuffer()
    ..writeln('Doc;Date;Fournisseur;Statut;Total_TTC;Paye;Reste_Du;Mode');
  double totPurTtc = 0, totPurPaid = 0, totPurRem = 0;
  for (final p in store.restoPurchases) {
    totPurTtc += p.totalTtcMru;
    totPurPaid += p.paidMru;
    totPurRem += p.remainingMru;
    purCsv.writeln(
      '${_csvSafe(p.docNumber)};${_csvSafe(p.docDate)};${_csvSafe(p.supplierName)};${_csvSafe(p.status)};${p.totalTtcMru.round()};${p.paidMru.round()};${p.remainingMru.round()};${_csvSafe(p.payMethod)}',
    );
  }
  purCsv.writeln('TOTAL;${store.restoPurchases.length} doc(s);;;${totPurTtc.round()};${totPurPaid.round()};${totPurRem.round()};');

  // 4. Factures / Devis / BL B2B
  final invCsv = StringBuffer()
    ..writeln('Doc;Type;Date;Client;Statut;Total_TTC;Paye;Reste_Du;Mode');
  double totInvTtc = 0, totInvPaid = 0, totInvRem = 0;
  for (final inv in store.restoInvoices) {
    totInvTtc += inv.totalTtcMru;
    totInvPaid += inv.paidMru;
    totInvRem += inv.remainingMru;
    invCsv.writeln(
      '${_csvSafe(inv.docNumber)};${_csvSafe(inv.docType)};${_csvSafe(inv.docDate)};${_csvSafe(inv.clientName)};${_csvSafe(inv.status)};${inv.totalTtcMru.round()};${inv.paidMru.round()};${inv.remainingMru.round()};${_csvSafe(inv.payMethod)}',
    );
  }
  invCsv.writeln('TOTAL;${store.restoInvoices.length} doc(s);;;;${totInvTtc.round()};${totInvPaid.round()};${totInvRem.round()};');

  // 5. Marges & Bénéfice Net Théorique (avec Code-barres + SKU)
  final artById = {for (final a in mkt.articles) a.id: a};
  final artByName = {
    for (final a in mkt.articles) a.nameFr.trim().toLowerCase(): a,
  };
  final agg = <String, ({String cb, String sku, double qty, double ca, double cost})>{};
  for (final r in mkt.saleRecords) {
    final q = r.baseUnitsDeducted > 0 ? r.baseUnitsDeducted : r.qtySold;
    final art = (r.articleId.isNotEmpty ? artById[r.articleId] : null) ??
        artByName[r.articleName.trim().toLowerCase()];
    final cost = art != null ? mkt.costBasisForArticle(art) * q : r.lineCostMru;
    final prev = agg[r.articleName] ??
        (
          cb: art?.primaryBarcode ?? '',
          sku: art?.sku ?? '',
          qty: 0.0,
          ca: 0.0,
          cost: 0.0,
        );
    agg[r.articleName] = (
      cb: prev.cb,
      sku: prev.sku,
      qty: prev.qty + q,
      ca: prev.ca + r.lineTotalTtcMru,
      cost: prev.cost + cost,
    );
  }
  final marginRows = agg.entries.toList()
    ..sort((a, b) =>
        (b.value.ca - b.value.cost).compareTo(a.value.ca - a.value.cost));
  final totCa = marginRows.fold<double>(0, (s, e) => s + e.value.ca);
  final totCost = marginRows.fold<double>(0, (s, e) => s + e.value.cost);
  final totMargin = totCa - totCost;
  final totMarginPct = totCa > 0 ? (totMargin * 100 / totCa) : 0.0;
  final totExp = store.restoExpenses.fold<double>(0, (s, e) => s + e.amountMru);
  final totSal = store.payrollTransactions
      .where((t) => t.amountMru > 0)
      .fold<double>(0, (s, t) => s + t.amountMru);
  final netProfit = totMargin - (totExp + totSal);
  final netPct = totCa > 0 ? (netProfit * 100 / totCa) : 0.0;

  final costHeader = isLast ? 'Dernier_Achat' : 'Cout_PMP';
  final marginCsv = StringBuffer()
    ..writeln(
        'Code_Barres;SKU;Article;Qte;CA_MRU;$costHeader;Marge_Brute;Marge_%');
  for (final e in marginRows) {
    final m = e.value.ca - e.value.cost;
    final pct = e.value.ca > 0 ? (m * 100 / e.value.ca) : 0.0;
    marginCsv.writeln(
      '${_csvSafe(e.value.cb)};${_csvSafe(e.value.sku)};${_csvSafe(e.key)};${e.value.qty.toStringAsFixed(e.value.qty % 1 == 0 ? 0 : 2)};${e.value.ca.round()};${e.value.cost.round()};${m.round()};${pct.toStringAsFixed(1)}%',
    );
  }
  marginCsv
    ..writeln(
        ';;TOTAL (${marginRows.length} art.);;${totCa.round()};${totCost.round()};${totMargin.round()};${totMarginPct.toStringAsFixed(1)}%')
    ..writeln('')
    ..writeln(';;RESUMES FINANCIERS;;;;;')
    ..writeln(';;Marge Brute (${isLast ? 'Dernier Achat' : 'PMP'});;;;${totMargin.round()};${totMarginPct.toStringAsFixed(1)}%')
    ..writeln(';;Depenses & Charges;;;;-${totExp.round()};')
    ..writeln(';;Salaires & Avances;;;;-${totSal.round()};')
    ..writeln(';;BENEFICE NET THEORIQUE;;;;${netProfit.round()};${netPct.toStringAsFixed(1)}%');

  // 6. Bilan complet A4 HTML (imprimable / Enregistrer en PDF en 1 clic)
  final marginHtmlRows = marginRows.take(80).map((e) {
    final m = e.value.ca - e.value.cost;
    final pct = e.value.ca > 0 ? (m * 100 / e.value.ca) : 0.0;
    return '<tr>'
        '<td class="mono">${esc.convert(e.value.cb.isNotEmpty ? e.value.cb : e.value.sku)}</td>'
        '<td><b>${esc.convert(e.key)}</b></td>'
        '<td class="r">${e.value.qty.toStringAsFixed(e.value.qty % 1 == 0 ? 0 : 2)}</td>'
        '<td class="r">${e.value.ca.round()}</td>'
        '<td class="r">${e.value.cost.round()}</td>'
        '<td class="r"><b>${m.round()}</b></td>'
        '<td class="r">${pct.toStringAsFixed(1)} %</td>'
        '</tr>';
  }).join();
  final clientsHtmlRows = store.karniCustomers
      .where((c) => c.balanceDueMru.abs() > 0.01)
      .take(60)
      .map((c) =>
          '<tr><td class="mono">${esc.convert(c.id)}</td><td><b>${esc.convert(c.name)}</b></td><td>${esc.convert(c.phone)}</td><td class="r"><b>${c.balanceDueMru.round()} MRU</b></td></tr>')
      .join();
  final supHtmlRows = store.restoSuppliers
      .take(60)
      .map((s) =>
          '<tr><td><b>${esc.convert(s.name)}</b></td><td>${esc.convert(s.phone)}</td><td class="r"><b>${s.balanceDueMru.round()} MRU</b></td></tr>')
      .join();
  final netBg = netProfit >= 0 ? '#065f46' : '#991b1b';

  final reportHtml = '''<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8" />
<title>Bilan Quotidien Full·Tek — ${esc.convert(store.tenantName)} ($dateStr)</title>
<style>
  @page { size: A4 portrait; margin: 12mm; }
  body { font-family: "Segoe UI", Arial, sans-serif; color:#0f172a; margin:0; padding:18px; background:#f8fafc; }
  .sheet { max-width: 900px; margin:0 auto; background:#fff; padding:24px; border-radius:12px; box-shadow:0 4px 18px rgba(15,23,42,.08); }
  .hdr { display:flex; justify-content:space-between; align-items:center; border-bottom:3px solid #1e3a8a; padding-bottom:12px; margin-bottom:16px; }
  .btn-print { background:#1e3a8a; color:#fff; border:none; padding:8px 14px; border-radius:8px; font-weight:700; cursor:pointer; }
  @media print { body { background:#fff; padding:0; } .sheet { box-shadow:none; padding:0; } .btn-print { display:none; } }
  .kpis { display:grid; grid-template-columns:repeat(4,1fr); gap:10px; margin-bottom:16px; }
  .kpi { background:#f1f5f9; border:1px solid #cbd5e1; border-radius:10px; padding:10px 12px; }
  .kpi small { color:#475569; font-weight:700; display:block; font-size:11px; }
  .kpi b { font-size:16px; color:#0f172a; }
  h3 { margin:16px 0 6px; color:#1e3a8a; font-size:13.5px; border-left:4px solid #1e3a8a; padding-left:8px; }
  table { width:100%; border-collapse:collapse; font-size:11.5px; margin-bottom:12px; }
  th { background:#0f172a; color:#fff; padding:6px 8px; text-align:left; }
  th.r, td.r { text-align:right; }
  td { padding:5px 8px; border-bottom:1px solid #e2e8f0; }
  .mono { font-family:Consolas,monospace; font-size:10.5px; color:#334155; }
  .tot td { background:#ecfdf5; font-weight:900; color:#065f46; border-top:2px solid #0d9488; }
  .net-bar { background:$netBg; color:#fff; padding:12px 16px; border-radius:10px; display:flex; justify-content:space-between; font-weight:900; font-size:15px; margin:12px 0; }
</style>
</head>
<body>
<div class="sheet">
  <div class="hdr">
    <div>
      <h2 style="margin:0;color:#1e3a8a;">${esc.convert(store.tenantName)} — Archive &amp; Bilan Quotidien</h2>
      <div style="color:#475569;font-size:12px;">Code : ${esc.convert(tenant)} · Généré le $dateStr à $timeStr · Base coût : ${isLast ? 'Dernier Prix d\'Achat' : 'PMP'}</div>
    </div>
    <button class="btn-print" onclick="window.print()">🖨️ Imprimer / Enregistrer PDF</button>
  </div>
  <div class="kpis">
    <div class="kpi"><small>CA Ventes Cumulé</small><b>${totCa.round()} MRU</b></div>
    <div class="kpi"><small>Marge Brute (${totMarginPct.toStringAsFixed(1)} %)</small><b>${totMargin.round()} MRU</b></div>
    <div class="kpi"><small>Créances Clients (411)</small><b>${totClients411.round()} MRU</b></div>
    <div class="kpi"><small>Dettes Fournisseurs (401)</small><b>${totSup401.round()} MRU</b></div>
  </div>
  <div class="net-bar">
    <span>BÉNÉFICE NET THÉORIQUE (Marge ${totMargin.round()} − Dépenses ${totExp.round()} − Salaires ${totSal.round()})</span>
    <span>${netProfit >= 0 ? '+' : ''}${netProfit.round()} MRU (${netPct.toStringAsFixed(1)} %)</span>
  </div>
  <h3>1. Marges Bénéficiaires Brutes (${marginRows.length} articles)</h3>
  <table>
    <thead><tr><th>Code-barres / Réf</th><th>Article</th><th class="r">Qté</th><th class="r">CA</th><th class="r">${isLast ? 'Dernier Achat' : 'Coût PMP'}</th><th class="r">Marge</th><th class="r">%</th></tr></thead>
    <tbody>
      ${marginHtmlRows.isEmpty ? '<tr><td colspan="7">Aucune vente.</td></tr>' : marginHtmlRows}
      <tr class="tot"><td colspan="3">TOTAL</td><td class="r">${totCa.round()}</td><td class="r">${totCost.round()}</td><td class="r">${totMargin.round()} MRU</td><td class="r">${totMarginPct.toStringAsFixed(1)} %</td></tr>
    </tbody>
  </table>
  <h3>2. Clients à Crédit (411)</h3>
  <table>
    <thead><tr><th>Code</th><th>Client</th><th>Téléphone</th><th class="r">Solde Dû</th></tr></thead>
    <tbody>${clientsHtmlRows.isEmpty ? '<tr><td colspan="4">Aucun solde client.</td></tr>' : clientsHtmlRows}</tbody>
  </table>
  <h3>3. Fournisseurs (401)</h3>
  <table>
    <thead><tr><th>Fournisseur</th><th>Téléphone</th><th class="r">Dette Dû</th></tr></thead>
    <tbody>${supHtmlRows.isEmpty ? '<tr><td colspan="3">Aucun fournisseur.</td></tr>' : supHtmlRows}</tbody>
  </table>
</div>
</body>
</html>''';

  final files = <Map<String, String>>[
    {
      'name': '00_sauvegarde_complete_$tenant.json',
      'content': store.exportFullLocalBackupJson(),
    },
    if (closingZText != null && closingZText.trim().isNotEmpty)
      {
        'name': '01_cloture_${closingZId ?? 'Z'}.txt',
        'content': closingZText,
      },
    {'name': '02_clients_credits_411.csv', 'content': clientsCsv.toString()},
    {'name': '03_fournisseurs_dettes_401.csv', 'content': supCsv.toString()},
    {'name': '04_achats_receptions_401.csv', 'content': purCsv.toString()},
    {'name': '05_ventes_factures_b2b.csv', 'content': invCsv.toString()},
    {'name': '06_marges_et_benefice_net.csv', 'content': marginCsv.toString()},
    {'name': '07_bilan_complet_A4_PDF.html', 'content': reportHtml},
  ];

  try {
    final res = await httpBridgeRequest(
      'POST',
      '$bridgeBaseUrl/backup/save-daily',
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'tenantCode': tenant,
        'date': dateStr,
        'files': files,
      }),
      timeoutMs: 15000,
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final data = jsonDecode(res.body);
      if (data is Map && data['ok'] == true) {
        return DailyBackupResult(
          ok: true,
          folder:
              '${data['folder'] ?? 'C:\\FullTek\\Backups\\$tenant\\$dateStr'}',
          savedCount: ((data['savedCount'] ?? files.length) as num).toInt(),
          message:
              '${data['message'] ?? 'Sauvegarde locale datée enregistrée.'}',
        );
      }
      return const DailyBackupResult(
        ok: false,
        folder: '',
        savedCount: 0,
        message: 'Mettez à jour Print Bridge vers v2.7.9 pour activer le dossier daté.',
      );
    }
    return DailyBackupResult(
      ok: false,
      folder: '',
      savedCount: 0,
      message: 'Print Bridge HTTP ${res.statusCode} (v2.7.9 requise).',
    );
  } catch (_) {
    return const DailyBackupResult(
      ok: false,
      folder: '',
      savedCount: 0,
      message: 'Print Bridge injoignable (v2.7.9 requise sur ce PC).',
    );
  }
}
