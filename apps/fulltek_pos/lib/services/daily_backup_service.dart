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

String _csvSafe(String s) => '"${s.replaceAll('"', '""').replaceAll('\r', ' ').replaceAll('\n', ' ')}"';

/// Construit le paquet complet de sauvegarde quotidienne datée et l'enregistre
/// silencieusement via le Print Bridge v2.7.7+ dans `C:\FullTek\Backups\<TENANT>\<AAAA-MM-JJ>\`.
Future<DailyBackupResult> saveDailyBackupToBridge(
  PosStore store, {
  String? closingZText,
  String? closingZId,
  String bridgeBaseUrl = 'http://127.0.0.1:19100',
}) async {
  final now = DateTime.now();
  final dateStr =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  final tenant = store.tenantCode.trim().isEmpty ? 'FT' : store.tenantCode.trim();
  final mkt = store.market;
  final isLast = mkt.marginCostBasis == 'LAST_PURCHASE';

  // 1. Clients 411
  final clientsCsv = StringBuffer()
    ..writeln('Code;Nom;Telephone;Solde_Du_MRU;Plafond_MRU');
  for (final c in store.karniCustomers) {
    clientsCsv.writeln(
      '${_csvSafe(c.id)};${_csvSafe(c.name)};${_csvSafe(c.phone)};${c.balanceDueMru.round()};${c.creditLimitMru.round()}',
    );
  }

  // 2. Fournisseurs 401
  final supCsv = StringBuffer()
    ..writeln('ID;Nom;Telephone;NIF;Dette_Du_MRU');
  for (final s in store.restoSuppliers) {
    supCsv.writeln(
      '${s.id};${_csvSafe(s.name)};${_csvSafe(s.phone)};${_csvSafe(s.nif)};${s.balanceDueMru.round()}',
    );
  }

  // 3. Achats / Réceptions 401
  final purCsv = StringBuffer()
    ..writeln('Doc;Date;Fournisseur;Statut;Total_TTC;Paye;Reste_Du;Mode');
  for (final p in store.restoPurchases) {
    purCsv.writeln(
      '${_csvSafe(p.docNumber)};${_csvSafe(p.docDate)};${_csvSafe(p.supplierName)};${_csvSafe(p.status)};${p.totalTtcMru.round()};${p.paidMru.round()};${p.remainingMru.round()};${_csvSafe(p.payMethod)}',
    );
  }

  // 4. Factures / Devis / BL B2B
  final invCsv = StringBuffer()
    ..writeln('Doc;Type;Date;Client;Statut;Total_TTC;Paye;Reste_Du;Mode');
  for (final inv in store.restoInvoices) {
    invCsv.writeln(
      '${_csvSafe(inv.docNumber)};${_csvSafe(inv.docType)};${_csvSafe(inv.docDate)};${_csvSafe(inv.clientName)};${_csvSafe(inv.status)};${inv.totalTtcMru.round()};${inv.paidMru.round()};${inv.remainingMru.round()};${_csvSafe(inv.payMethod)}',
    );
  }

  // 5. Marges & Bénéfice Net Théorique
  final artById = {for (final a in mkt.articles) a.id: a};
  final artByName = {
    for (final a in mkt.articles) a.nameFr.trim().toLowerCase(): a,
  };
  final agg = <String, ({double qty, double ca, double cost})>{};
  for (final r in mkt.saleRecords) {
    final q = r.baseUnitsDeducted > 0 ? r.baseUnitsDeducted : r.qtySold;
    final art = (r.articleId.isNotEmpty ? artById[r.articleId] : null) ??
        artByName[r.articleName.trim().toLowerCase()];
    final cost = art != null ? mkt.costBasisForArticle(art) * q : r.lineCostMru;
    final prev = agg[r.articleName] ?? (qty: 0.0, ca: 0.0, cost: 0.0);
    agg[r.articleName] = (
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
  final totExp = store.restoExpenses.fold<double>(0, (s, e) => s + e.amountMru);
  final totSal = store.payrollTransactions
      .where((t) => t.amountMru > 0)
      .fold<double>(0, (s, t) => s + t.amountMru);
  final netProfit = totMargin - (totExp + totSal);

  final marginCsv = StringBuffer()
    ..writeln(
      'Article;Qte;CA_MRU;${isLast ? 'Dernier_Achat' : 'Cout_PMP'};Marge_Brute;Marge_%',
    );
  for (final e in marginRows) {
    final m = e.value.ca - e.value.cost;
    final pct = e.value.ca > 0 ? (m * 100 / e.value.ca) : 0.0;
    marginCsv.writeln(
      '${_csvSafe(e.key)};${e.value.qty.toStringAsFixed(e.value.qty % 1 == 0 ? 0 : 2)};${e.value.ca.round()};${e.value.cost.round()};${m.round()};${pct.toStringAsFixed(1)}%',
    );
  }
  marginCsv
    ..writeln('')
    ..writeln('TOTAL MARGE BRUTE;${totMargin.round()}')
    ..writeln('DEPENSES CUMULEES;-${totExp.round()}')
    ..writeln('SALAIRES & AVANCES CUMULES;-${totSal.round()}')
    ..writeln('BENEFICE NET THEORIQUE;${netProfit.round()}');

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
      timeoutMs: 12000,
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final data = jsonDecode(res.body);
      if (data is Map && data['ok'] == true) {
        return DailyBackupResult(
          ok: true,
          folder: '${data['folder'] ?? 'C:\\FullTek\\Backups\\$tenant\\$dateStr'}',
          savedCount: ((data['savedCount'] ?? files.length) as num).toInt(),
          message:
              '${data['message'] ?? 'Sauvegarde locale datée enregistrée.'}',
        );
      }
      return DailyBackupResult(
        ok: false,
        folder: '',
        savedCount: 0,
        message: 'Mettez à jour Print Bridge vers v2.7.7 pour activer le dossier daté.',
      );
    }
    return DailyBackupResult(
      ok: false,
      folder: '',
      savedCount: 0,
      message: 'Print Bridge HTTP ${res.statusCode} (v2.7.7 requise).',
    );
  } catch (e) {
    return DailyBackupResult(
      ok: false,
      folder: '',
      savedCount: 0,
      message: 'Print Bridge injoignable (v2.7.7 requise sur ce PC).',
    );
  }
}
