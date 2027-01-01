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

/// Empêche Excel de transformer les longs codes-barres EAN-13 ou téléphones en "2,001E+12"
String _csvBarcode(String s) {
  final clean = s.trim().replaceAll('"', '""');
  if (clean.isEmpty) return '""';
  return '="$clean"';
}

String _xmlEsc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;')
    .replaceAll('\r', ' ')
    .replaceAll('\n', ' ');

String _xlCellStr(String v, {String style = 'sCell'}) =>
    '<Cell ss:StyleID="$style"><Data ss:Type="String">${_xmlEsc(v)}</Data></Cell>';

String _xlCellNum(num v, {String style = 'sNum'}) =>
    '<Cell ss:StyleID="$style"><Data ss:Type="Number">${v.toStringAsFixed(v % 1 == 0 ? 0 : 2)}</Data></Cell>';

String _xlMergedTitle(String title, String subtitle, int colCount) {
  final across = colCount > 1 ? colCount - 1 : 0;
  return '<Row ss:Height="26"><Cell ss:MergeAcross="$across" ss:StyleID="sTitle"><Data ss:Type="String">${_xmlEsc(title)}</Data></Cell></Row>'
      '<Row ss:Height="18"><Cell ss:MergeAcross="$across" ss:StyleID="sSubtitle"><Data ss:Type="String">${_xmlEsc(subtitle)}</Data></Cell></Row>'
      '<Row ss:Height="8"/>';
}

/// Construit le paquet complet de sauvegarde quotidienne datée :
/// - JSON complet (restauration intégrale)
/// - Classeur Excel multi-onglets stylisé (`00_Bilan_Complet_Excel_<TENANT>.xls`,
///   mise en page pro identique au PDF, codes-barres en Texte strict jamais en E+12)
/// - CSV individuels propres (codes-barres protégés)
/// - Bilan complet A4 HTML + PDF natif automatique (via Print Bridge v2.8.0+)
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
  final basisLabel = isLast ? 'Dernier Prix d\'Achat' : 'Coût PMP';

  // 1. Clients 411
  final clientsCsv = StringBuffer()
    ..writeln('Compte;Client;Telephone;Solde_Du_MRU;Plafond_MRU');
  double totClients411 = 0;
  for (final c in store.karniCustomers) {
    totClients411 += c.balanceDueMru;
    clientsCsv.writeln(
      '${_csvSafe(c.id)};${_csvSafe(c.name)};${_csvBarcode(c.phone)};${c.balanceDueMru.round()};${c.creditLimitMru.round()}',
    );
  }
  clientsCsv.writeln(
      'TOTAL;;${store.karniCustomers.length} client(s);${totClients411.round()};');

  // 2. Fournisseurs 401
  final supCsv = StringBuffer()
    ..writeln('ID;Fournisseur;Telephone;NIF;Dette_Du_MRU');
  double totSup401 = 0;
  for (final s in store.restoSuppliers) {
    totSup401 += s.balanceDueMru;
    supCsv.writeln(
      '${s.id};${_csvSafe(s.name)};${_csvBarcode(s.phone)};${_csvBarcode(s.nif)};${s.balanceDueMru.round()}',
    );
  }
  supCsv.writeln(
      'TOTAL;${store.restoSuppliers.length} fournisseur(s);;;${totSup401.round()}');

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
  purCsv.writeln(
      'TOTAL;${store.restoPurchases.length} doc(s);;;${totPurTtc.round()};${totPurPaid.round()};${totPurRem.round()};');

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
  invCsv.writeln(
      'TOTAL;${store.restoInvoices.length} doc(s);;;;${totInvTtc.round()};${totInvPaid.round()};${totInvRem.round()};');

  // 5. Marges & Bénéfice Net Théorique (avec Code-barres protégé + SKU)
  final artById = {for (final a in mkt.articles) a.id: a};
  final artByName = {
    for (final a in mkt.articles) a.nameFr.trim().toLowerCase(): a,
  };
  final agg = <String,
      ({String cb, String sku, double qty, double ca, double cost})>{};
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
      '${_csvBarcode(e.value.cb)};${_csvSafe(e.value.sku)};${_csvSafe(e.key)};${e.value.qty.toStringAsFixed(e.value.qty % 1 == 0 ? 0 : 2)};${e.value.ca.round()};${e.value.cost.round()};${m.round()};${pct.toStringAsFixed(1)}%',
    );
  }
  marginCsv
    ..writeln(
        ';;TOTAL (${marginRows.length} art.);;${totCa.round()};${totCost.round()};${totMargin.round()};${totMarginPct.toStringAsFixed(1)}%')
    ..writeln('')
    ..writeln(';;RESUMES FINANCIERS;;;;;')
    ..writeln(
        ';;Marge Brute (${isLast ? 'Dernier Achat' : 'PMP'});;;;${totMargin.round()};${totMarginPct.toStringAsFixed(1)}%')
    ..writeln(';;Depenses & Charges;;;;-${totExp.round()};')
    ..writeln(';;Salaires & Avances;;;;-${totSal.round()};')
    ..writeln(
        ';;BENEFICE NET THEORIQUE;;;;${netProfit.round()};${netPct.toStringAsFixed(1)}%');

  // 6. Classeur Excel multi-onglets stylisé (SpreadsheetML 2003 XML .xls)
  final xl = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<?mso-application progid="Excel.Sheet"?>')
    ..writeln(
        '<Workbook xmlns="urn:schemas-microsoft-com:office:spreadsheet" xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:x="urn:schemas-microsoft-com:office:excel" xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">')
    ..writeln('''<Styles>
  <Style ss:ID="Default" ss:Name="Normal"><Font ss:FontName="Calibri" ss:Size="10" ss:Color="#0F172A"/></Style>
  <Style ss:ID="sTitle"><Font ss:FontName="Calibri" ss:Size="14" ss:Bold="1" ss:Color="#FFFFFF"/><Interior ss:Color="#1E3A8A" ss:Pattern="Solid"/><Alignment ss:Vertical="Center" ss:Indent="1"/></Style>
  <Style ss:ID="sSubtitle"><Font ss:FontName="Calibri" ss:Size="10" ss:Italic="1" ss:Color="#334155"/><Interior ss:Color="#E2E8F0" ss:Pattern="Solid"/><Alignment ss:Vertical="Center" ss:Indent="1"/></Style>
  <Style ss:ID="sHdr"><Font ss:FontName="Calibri" ss:Size="10" ss:Bold="1" ss:Color="#FFFFFF"/><Interior ss:Color="#0F172A" ss:Pattern="Solid"/><Alignment ss:Horizontal="Left" ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#334155"/></Borders></Style>
  <Style ss:ID="sHdrR"><Font ss:FontName="Calibri" ss:Size="10" ss:Bold="1" ss:Color="#FFFFFF"/><Interior ss:Color="#0F172A" ss:Pattern="Solid"/><Alignment ss:Horizontal="Right" ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#334155"/></Borders></Style>
  <Style ss:ID="sCell"><Alignment ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/></Borders></Style>
  <Style ss:ID="sCellAlt"><Interior ss:Color="#F8FAFC" ss:Pattern="Solid"/><Alignment ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/></Borders></Style>
  <Style ss:ID="sCode"><Font ss:FontName="Consolas" ss:Size="9.5" ss:Color="#334155"/><NumberFormat ss:Format="@"/><Alignment ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/></Borders></Style>
  <Style ss:ID="sCodeAlt"><Font ss:FontName="Consolas" ss:Size="9.5" ss:Color="#334155"/><NumberFormat ss:Format="@"/><Interior ss:Color="#F8FAFC" ss:Pattern="Solid"/><Alignment ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/></Borders></Style>
  <Style ss:ID="sNum"><NumberFormat ss:Format="#,##0"/><Alignment ss:Horizontal="Right" ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/></Borders></Style>
  <Style ss:ID="sNumAlt"><NumberFormat ss:Format="#,##0"/><Interior ss:Color="#F8FAFC" ss:Pattern="Solid"/><Alignment ss:Horizontal="Right" ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/></Borders></Style>
  <Style ss:ID="sPct"><Alignment ss:Horizontal="Right" ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/></Borders></Style>
  <Style ss:ID="sPctAlt"><Interior ss:Color="#F8FAFC" ss:Pattern="Solid"/><Alignment ss:Horizontal="Right" ss:Vertical="Center"/><Borders><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="1" ss:Color="#E2E8F0"/></Borders></Style>
  <Style ss:ID="sTot"><Font ss:FontName="Calibri" ss:Size="10.5" ss:Bold="1" ss:Color="#065F46"/><Interior ss:Color="#ECFDF5" ss:Pattern="Solid"/><Alignment ss:Vertical="Center"/><Borders><Border ss:Position="Top" ss:LineStyle="Continuous" ss:Weight="2" ss:Color="#0D9488"/><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="2" ss:Color="#0D9488"/></Borders></Style>
  <Style ss:ID="sTotNum"><Font ss:FontName="Calibri" ss:Size="10.5" ss:Bold="1" ss:Color="#065F46"/><Interior ss:Color="#ECFDF5" ss:Pattern="Solid"/><NumberFormat ss:Format="#,##0"/><Alignment ss:Horizontal="Right" ss:Vertical="Center"/><Borders><Border ss:Position="Top" ss:LineStyle="Continuous" ss:Weight="2" ss:Color="#0D9488"/><Border ss:Position="Bottom" ss:LineStyle="Continuous" ss:Weight="2" ss:Color="#0D9488"/></Borders></Style>
  <Style ss:ID="sNetPos"><Font ss:FontName="Calibri" ss:Size="11.5" ss:Bold="1" ss:Color="#FFFFFF"/><Interior ss:Color="#065F46" ss:Pattern="Solid"/><NumberFormat ss:Format="#,##0"/><Alignment ss:Horizontal="Right" ss:Vertical="Center"/></Style>
  <Style ss:ID="sNetPosLbl"><Font ss:FontName="Calibri" ss:Size="11.5" ss:Bold="1" ss:Color="#FFFFFF"/><Interior ss:Color="#065F46" ss:Pattern="Solid"/><Alignment ss:Vertical="Center"/></Style>
  <Style ss:ID="sNetNeg"><Font ss:FontName="Calibri" ss:Size="11.5" ss:Bold="1" ss:Color="#FFFFFF"/><Interior ss:Color="#991B1B" ss:Pattern="Solid"/><NumberFormat ss:Format="#,##0"/><Alignment ss:Horizontal="Right" ss:Vertical="Center"/></Style>
  <Style ss:ID="sNetNegLbl"><Font ss:FontName="Calibri" ss:Size="11.5" ss:Bold="1" ss:Color="#FFFFFF"/><Interior ss:Color="#991B1B" ss:Pattern="Solid"/><Alignment ss:Vertical="Center"/></Style>
</Styles>''');

  final docSub =
      'Code : $tenant · Généré le $dateStr à $timeStr · Base coût : $basisLabel';

  // Onglet 1 : Synthèse & Bénéfice Net
  xl
    ..writeln('<Worksheet ss:Name="Synthese_Benefice"><Table>')
    ..writeln('<Column ss:Width="260"/><Column ss:Width="130"/><Column ss:Width="100"/>')
    ..writeln(_xlMergedTitle('${store.tenantName} — Synthèse Financière & Bénéfice Net', docSub, 3))
    ..writeln('<Row ss:Height="22">${_xlCellStr('Indicateur', style: 'sHdr')}${_xlCellStr('Montant (MRU)', style: 'sHdrR')}${_xlCellStr('Taux / Détail', style: 'sHdrR')}</Row>')
    ..writeln('<Row ss:Height="20">${_xlCellStr('Chiffre d\'Affaires Ventes (CA)')}${_xlCellNum(totCa.round())}${_xlCellStr('${marginRows.length} art.', style: 'sPct')}</Row>')
    ..writeln('<Row ss:Height="20">${_xlCellStr('Coût Marchandises ($basisLabel)', style: 'sCellAlt')}${_xlCellNum(totCost.round(), style: 'sNumAlt')}${_xlCellStr('', style: 'sPctAlt')}</Row>')
    ..writeln('<Row ss:Height="22">${_xlCellStr('MARGE BÉNÉFICIAIRE BRUTE', style: 'sTot')}${_xlCellNum(totMargin.round(), style: 'sTotNum')}${_xlCellStr('${totMarginPct.toStringAsFixed(1)} %', style: 'sTotNum')}</Row>')
    ..writeln('<Row ss:Height="20">${_xlCellStr('Dépenses & Charges (Exploitation)')}${_xlCellNum(-totExp.round())}${_xlCellStr('${store.restoExpenses.length} op.', style: 'sPct')}</Row>')
    ..writeln('<Row ss:Height="20">${_xlCellStr('Salaires & Avances Personnel', style: 'sCellAlt')}${_xlCellNum(-totSal.round(), style: 'sNumAlt')}${_xlCellStr('', style: 'sPctAlt')}</Row>')
    ..writeln('<Row ss:Height="26">${_xlCellStr('BÉNÉFICE NET THÉORIQUE', style: netProfit >= 0 ? 'sNetPosLbl' : 'sNetNegLbl')}${_xlCellNum(netProfit.round(), style: netProfit >= 0 ? 'sNetPos' : 'sNetNeg')}${_xlCellStr('${netPct.toStringAsFixed(1)} %', style: netProfit >= 0 ? 'sNetPos' : 'sNetNeg')}</Row>')
    ..writeln('<Row ss:Height="10"/>')
    ..writeln('<Row ss:Height="22">${_xlCellStr('Soldes Tiers & Opérations', style: 'sHdr')}${_xlCellStr('Montant (MRU)', style: 'sHdrR')}${_xlCellStr('Volume', style: 'sHdrR')}</Row>')
    ..writeln('<Row ss:Height="20">${_xlCellStr('Créances Clients à Crédit (411)')}${_xlCellNum(totClients411.round())}${_xlCellStr('${store.karniCustomers.length} clients', style: 'sPct')}</Row>')
    ..writeln('<Row ss:Height="20">${_xlCellStr('Dettes Fournisseurs (401)', style: 'sCellAlt')}${_xlCellNum(totSup401.round(), style: 'sNumAlt')}${_xlCellStr('${store.restoSuppliers.length} fourn.', style: 'sPctAlt')}</Row>')
    ..writeln('<Row ss:Height="20">${_xlCellStr('Achats / Réceptions 401 (TTC)')}${_xlCellNum(totPurTtc.round())}${_xlCellStr('${store.restoPurchases.length} docs', style: 'sPct')}</Row>')
    ..writeln('<Row ss:Height="20">${_xlCellStr('Ventes / Factures B2B (TTC)', style: 'sCellAlt')}${_xlCellNum(totInvTtc.round(), style: 'sNumAlt')}${_xlCellStr('${store.restoInvoices.length} docs', style: 'sPctAlt')}</Row>')
    ..writeln('</Table></Worksheet>');

  // Onglet 2 : Marges par Article
  xl
    ..writeln('<Worksheet ss:Name="Marges_Articles"><Table>')
    ..writeln('<Column ss:Width="125"/><Column ss:Width="90"/><Column ss:Width="230"/><Column ss:Width="65"/><Column ss:Width="95"/><Column ss:Width="95"/><Column ss:Width="95"/><Column ss:Width="70"/>')
    ..writeln(_xlMergedTitle('${store.tenantName} — Marges Bénéficiaires Brutes', docSub, 8))
    ..writeln('<Row ss:Height="22">${_xlCellStr('Code-barres', style: 'sHdr')}${_xlCellStr('SKU', style: 'sHdr')}${_xlCellStr('Article', style: 'sHdr')}${_xlCellStr('Qté', style: 'sHdrR')}${_xlCellStr('CA (MRU)', style: 'sHdrR')}${_xlCellStr(basisLabel, style: 'sHdrR')}${_xlCellStr('Marge Brute', style: 'sHdrR')}${_xlCellStr('Marge %', style: 'sHdrR')}</Row>');
  for (int i = 0; i < marginRows.length; i++) {
    final e = marginRows[i];
    final alt = i.isOdd;
    final m = e.value.ca - e.value.cost;
    final pct = e.value.ca > 0 ? (m * 100 / e.value.ca) : 0.0;
    xl.writeln(
      '<Row ss:Height="19">'
      '${_xlCellStr(e.value.cb, style: alt ? 'sCodeAlt' : 'sCode')}'
      '${_xlCellStr(e.value.sku, style: alt ? 'sCodeAlt' : 'sCode')}'
      '${_xlCellStr(e.key, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellNum(e.value.qty, style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellNum(e.value.ca.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellNum(e.value.cost.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellNum(m.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellStr('${pct.toStringAsFixed(1)} %', style: alt ? 'sPctAlt' : 'sPct')}'
      '</Row>',
    );
  }
  xl
    ..writeln(
      '<Row ss:Height="22">'
      '${_xlCellStr('TOTAL', style: 'sTot')}'
      '${_xlCellStr('', style: 'sTot')}'
      '${_xlCellStr('${marginRows.length} article(s)', style: 'sTot')}'
      '${_xlCellStr('', style: 'sTot')}'
      '${_xlCellNum(totCa.round(), style: 'sTotNum')}'
      '${_xlCellNum(totCost.round(), style: 'sTotNum')}'
      '${_xlCellNum(totMargin.round(), style: 'sTotNum')}'
      '${_xlCellStr('${totMarginPct.toStringAsFixed(1)} %', style: 'sTotNum')}'
      '</Row>',
    )
    ..writeln('</Table></Worksheet>');

  // Onglet 3 : Clients 411
  xl
    ..writeln('<Worksheet ss:Name="Clients_411"><Table>')
    ..writeln('<Column ss:Width="110"/><Column ss:Width="220"/><Column ss:Width="115"/><Column ss:Width="105"/><Column ss:Width="105"/>')
    ..writeln(_xlMergedTitle('${store.tenantName} — Clients à Crédit (411)', docSub, 5))
    ..writeln('<Row ss:Height="22">${_xlCellStr('Compte', style: 'sHdr')}${_xlCellStr('Client', style: 'sHdr')}${_xlCellStr('Téléphone', style: 'sHdr')}${_xlCellStr('Solde Dû (MRU)', style: 'sHdrR')}${_xlCellStr('Plafond (MRU)', style: 'sHdrR')}</Row>');
  for (int i = 0; i < store.karniCustomers.length; i++) {
    final c = store.karniCustomers[i];
    final alt = i.isOdd;
    xl.writeln(
      '<Row ss:Height="19">'
      '${_xlCellStr(c.id, style: alt ? 'sCodeAlt' : 'sCode')}'
      '${_xlCellStr(c.name, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellStr(c.phone, style: alt ? 'sCodeAlt' : 'sCode')}'
      '${_xlCellNum(c.balanceDueMru.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellNum(c.creditLimitMru.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '</Row>',
    );
  }
  xl
    ..writeln('<Row ss:Height="22">${_xlCellStr('TOTAL', style: 'sTot')}${_xlCellStr('${store.karniCustomers.length} client(s)', style: 'sTot')}${_xlCellStr('', style: 'sTot')}${_xlCellNum(totClients411.round(), style: 'sTotNum')}${_xlCellStr('', style: 'sTot')}</Row>')
    ..writeln('</Table></Worksheet>');

  // Onglet 4 : Fournisseurs 401
  xl
    ..writeln('<Worksheet ss:Name="Fournisseurs_401"><Table>')
    ..writeln('<Column ss:Width="70"/><Column ss:Width="220"/><Column ss:Width="115"/><Column ss:Width="110"/><Column ss:Width="110"/>')
    ..writeln(_xlMergedTitle('${store.tenantName} — Fournisseurs (401)', docSub, 5))
    ..writeln('<Row ss:Height="22">${_xlCellStr('ID', style: 'sHdr')}${_xlCellStr('Fournisseur', style: 'sHdr')}${_xlCellStr('Téléphone', style: 'sHdr')}${_xlCellStr('NIF', style: 'sHdr')}${_xlCellStr('Dette Dû (MRU)', style: 'sHdrR')}</Row>');
  for (int i = 0; i < store.restoSuppliers.length; i++) {
    final s = store.restoSuppliers[i];
    final alt = i.isOdd;
    xl.writeln(
      '<Row ss:Height="19">'
      '${_xlCellStr('${s.id}', style: alt ? 'sCodeAlt' : 'sCode')}'
      '${_xlCellStr(s.name, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellStr(s.phone, style: alt ? 'sCodeAlt' : 'sCode')}'
      '${_xlCellStr(s.nif, style: alt ? 'sCodeAlt' : 'sCode')}'
      '${_xlCellNum(s.balanceDueMru.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '</Row>',
    );
  }
  xl
    ..writeln('<Row ss:Height="22">${_xlCellStr('TOTAL', style: 'sTot')}${_xlCellStr('${store.restoSuppliers.length} fournisseur(s)', style: 'sTot')}${_xlCellStr('', style: 'sTot')}${_xlCellStr('', style: 'sTot')}${_xlCellNum(totSup401.round(), style: 'sTotNum')}</Row>')
    ..writeln('</Table></Worksheet>');

  // Onglet 5 : Achats 401
  xl
    ..writeln('<Worksheet ss:Name="Achats_401"><Table>')
    ..writeln('<Column ss:Width="110"/><Column ss:Width="85"/><Column ss:Width="190"/><Column ss:Width="85"/><Column ss:Width="90"/><Column ss:Width="90"/><Column ss:Width="90"/><Column ss:Width="85"/>')
    ..writeln(_xlMergedTitle('${store.tenantName} — Achats & Réceptions (401)', docSub, 8))
    ..writeln('<Row ss:Height="22">${_xlCellStr('Doc', style: 'sHdr')}${_xlCellStr('Date', style: 'sHdr')}${_xlCellStr('Fournisseur', style: 'sHdr')}${_xlCellStr('Statut', style: 'sHdr')}${_xlCellStr('Total TTC', style: 'sHdrR')}${_xlCellStr('Payé', style: 'sHdrR')}${_xlCellStr('Reste Dû', style: 'sHdrR')}${_xlCellStr('Mode', style: 'sHdr')}</Row>');
  for (int i = 0; i < store.restoPurchases.length; i++) {
    final p = store.restoPurchases[i];
    final alt = i.isOdd;
    xl.writeln(
      '<Row ss:Height="19">'
      '${_xlCellStr(p.docNumber, style: alt ? 'sCodeAlt' : 'sCode')}'
      '${_xlCellStr(p.docDate, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellStr(p.supplierName, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellStr(p.status, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellNum(p.totalTtcMru.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellNum(p.paidMru.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellNum(p.remainingMru.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellStr(p.payMethod, style: alt ? 'sCellAlt' : 'sCell')}'
      '</Row>',
    );
  }
  xl
    ..writeln('<Row ss:Height="22">${_xlCellStr('TOTAL', style: 'sTot')}${_xlCellStr('${store.restoPurchases.length} doc(s)', style: 'sTot')}${_xlCellStr('', style: 'sTot')}${_xlCellStr('', style: 'sTot')}${_xlCellNum(totPurTtc.round(), style: 'sTotNum')}${_xlCellNum(totPurPaid.round(), style: 'sTotNum')}${_xlCellNum(totPurRem.round(), style: 'sTotNum')}${_xlCellStr('', style: 'sTot')}</Row>')
    ..writeln('</Table></Worksheet>');

  // Onglet 6 : Ventes B2B
  xl
    ..writeln('<Worksheet ss:Name="Ventes_B2B"><Table>')
    ..writeln('<Column ss:Width="110"/><Column ss:Width="80"/><Column ss:Width="85"/><Column ss:Width="180"/><Column ss:Width="85"/><Column ss:Width="90"/><Column ss:Width="90"/><Column ss:Width="90"/><Column ss:Width="85"/>')
    ..writeln(_xlMergedTitle('${store.tenantName} — Factures, Devis & BL B2B', docSub, 9))
    ..writeln('<Row ss:Height="22">${_xlCellStr('Doc', style: 'sHdr')}${_xlCellStr('Type', style: 'sHdr')}${_xlCellStr('Date', style: 'sHdr')}${_xlCellStr('Client', style: 'sHdr')}${_xlCellStr('Statut', style: 'sHdr')}${_xlCellStr('Total TTC', style: 'sHdrR')}${_xlCellStr('Payé', style: 'sHdrR')}${_xlCellStr('Reste Dû', style: 'sHdrR')}${_xlCellStr('Mode', style: 'sHdr')}</Row>');
  for (int i = 0; i < store.restoInvoices.length; i++) {
    final inv = store.restoInvoices[i];
    final alt = i.isOdd;
    xl.writeln(
      '<Row ss:Height="19">'
      '${_xlCellStr(inv.docNumber, style: alt ? 'sCodeAlt' : 'sCode')}'
      '${_xlCellStr(inv.docType, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellStr(inv.docDate, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellStr(inv.clientName, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellStr(inv.status, style: alt ? 'sCellAlt' : 'sCell')}'
      '${_xlCellNum(inv.totalTtcMru.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellNum(inv.paidMru.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellNum(inv.remainingMru.round(), style: alt ? 'sNumAlt' : 'sNum')}'
      '${_xlCellStr(inv.payMethod, style: alt ? 'sCellAlt' : 'sCell')}'
      '</Row>',
    );
  }
  xl
    ..writeln('<Row ss:Height="22">${_xlCellStr('TOTAL', style: 'sTot')}${_xlCellStr('${store.restoInvoices.length} doc(s)', style: 'sTot')}${_xlCellStr('', style: 'sTot')}${_xlCellStr('', style: 'sTot')}${_xlCellStr('', style: 'sTot')}${_xlCellNum(totInvTtc.round(), style: 'sTotNum')}${_xlCellNum(totInvPaid.round(), style: 'sTotNum')}${_xlCellNum(totInvRem.round(), style: 'sTotNum')}${_xlCellStr('', style: 'sTot')}</Row>')
    ..writeln('</Table></Worksheet>')
    ..writeln('</Workbook>');

  // 7. Bilan complet A4 HTML (converti automatiquement en vrai .pdf par Print Bridge v2.8.0+)
  final marginHtmlRows = marginRows.take(100).map((e) {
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
  final purHtmlRows = store.restoPurchases
      .take(50)
      .map((p) =>
          '<tr><td class="mono">${esc.convert(p.docNumber)}</td><td>${esc.convert(p.docDate)}</td><td><b>${esc.convert(p.supplierName)}</b></td><td class="r">${p.totalTtcMru.round()}</td><td class="r">${p.paidMru.round()}</td><td class="r"><b>${p.remainingMru.round()}</b></td></tr>')
      .join();
  final invHtmlRows = store.restoInvoices
      .take(50)
      .map((inv) =>
          '<tr><td class="mono">${esc.convert(inv.docNumber)}</td><td>${esc.convert(inv.docType)}</td><td>${esc.convert(inv.docDate)}</td><td><b>${esc.convert(inv.clientName)}</b></td><td class="r">${inv.totalTtcMru.round()}</td><td class="r"><b>${inv.remainingMru.round()}</b></td></tr>')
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
  tbody tr:nth-child(even) { background:#f8fafc; }
  .mono { font-family:Consolas,monospace; font-size:10.5px; color:#334155; }
  .tot td { background:#ecfdf5 !important; font-weight:900; color:#065f46; border-top:2px solid #0d9488; }
  .net-bar { background:$netBg; color:#fff; padding:12px 16px; border-radius:10px; display:flex; justify-content:space-between; font-weight:900; font-size:15px; margin:12px 0; }
</style>
</head>
<body>
<div class="sheet">
  <div class="hdr">
    <div>
      <h2 style="margin:0;color:#1e3a8a;">${esc.convert(store.tenantName)} — Archive &amp; Bilan Quotidien</h2>
      <div style="color:#475569;font-size:12px;">Code : ${esc.convert(tenant)} · Généré le $dateStr à $timeStr · Base coût : ${esc.convert(basisLabel)}</div>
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
  <h3>4. Achats &amp; Réceptions 401 (${store.restoPurchases.length} docs)</h3>
  <table>
    <thead><tr><th>Doc</th><th>Date</th><th>Fournisseur</th><th class="r">TTC</th><th class="r">Payé</th><th class="r">Reste Dû</th></tr></thead>
    <tbody>${purHtmlRows.isEmpty ? '<tr><td colspan="6">Aucun achat.</td></tr>' : purHtmlRows}</tbody>
  </table>
  <h3>5. Factures / Devis / BL B2B (${store.restoInvoices.length} docs)</h3>
  <table>
    <thead><tr><th>Doc</th><th>Type</th><th>Date</th><th>Client</th><th class="r">TTC</th><th class="r">Reste Dû</th></tr></thead>
    <tbody>${invHtmlRows.isEmpty ? '<tr><td colspan="6">Aucune facture B2B.</td></tr>' : invHtmlRows}</tbody>
  </table>
</div>
</body>
</html>''';

  final files = <Map<String, String>>[
    {
      'name': '00_Bilan_Complet_Excel_$tenant.xls',
      'content': xl.toString(),
    },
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
      timeoutMs: 25000,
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
        message:
            'Mettez à jour Print Bridge vers v2.8.0 pour activer Excel + PDF natif.',
      );
    }
    return DailyBackupResult(
      ok: false,
      folder: '',
      savedCount: 0,
      message: 'Print Bridge HTTP ${res.statusCode} (v2.8.0 requise).',
    );
  } catch (_) {
    return const DailyBackupResult(
      ok: false,
      folder: '',
      savedCount: 0,
      message: 'Print Bridge injoignable (v2.8.0 requise sur ce PC).',
    );
  }
}
