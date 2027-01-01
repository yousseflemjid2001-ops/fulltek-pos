import 'package:flutter/material.dart';
import '../models/backoffice_models.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/client_statement_dialog.dart';

class _LedgerLine {
  final DateTime date;
  final String docRef;
  final String type; // VENTE | FACTURE_B2B | RECEPTION | REGLEMENT | REAJUSTEMENT
  final String label;
  final String method;
  final double debit;
  final double credit;
  final ThirdPartySettlement? settlement;

  const _LedgerLine({
    required this.date,
    required this.docRef,
    required this.type,
    required this.label,
    required this.method,
    required this.debit,
    required this.credit,
    this.settlement,
  });
}

/// Centre Bureautique / ERP : Comptes Tiers (411 Clients & 401 Fournisseurs)
/// - Consultation globale de tous les Clients (411) & Fournisseurs (401)
/// - Consultation détaillée d'UN Client (Factures ventes, B2B, Règlements, Réajustements)
/// - Consultation détaillée d'UN Fournisseur (Réceptions achats, Paiements, Réajustements)
/// - Réajustement de compte traçable (Solde d'ouverture, Avoir, Correction)
/// - Export Excel (CSV UTF-8) & Relevé / État PDF A4 imprimable
class TiersAccountsView extends StatefulWidget {
  final PosStore store;
  final VoidCallback? onOpenCompensation;

  const TiersAccountsView({
    super.key,
    required this.store,
    this.onOpenCompensation,
  });

  @override
  State<TiersAccountsView> createState() => _TiersAccountsViewState();
}

class _TiersAccountsViewState extends State<TiersAccountsView> {
  int _tabIndex = 0; // 0 = Clients 411, 1 = Fournisseurs 401
  String _search = '';
  String _balanceFilter = 'ALL'; // ALL | DUE | SETTLED

  // Drill-down state (if non-null, shows single account detail view)
  String? _selectedClientId;
  int? _selectedSupplierId;
  int _detailSubTab = 0; // 0 = Grand Livre, 1 = Factures / Réceptions
  String _ledgerTypeFilter = 'ALL'; // ALL | FACTURE | REGLEMENT | REAJUSTEMENT | COMPENSATION | AVOIR
  String _ledgerPeriodFilter = 'ALL'; // ALL | TODAY | WEEK | MONTH | YEAR

  @override
  void initState() {
    super.initState();
    Future.microtask(() => widget.store.fetchBackOfficeData());
  }

  String _fmtDate(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    final hh = d.hour.toString().padLeft(2, '0');
    final mn = d.minute.toString().padLeft(2, '0');
    return '$dd/$mm/${d.year} $hh:$mn';
  }

  String _fmtMoney(double v) => '${v.toStringAsFixed(0)} MRU';

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ── Matching helpers ────────────────────────────────────────────────────────

  List<PosOrder> _ordersForClient(PosStore store, KarniCustomer c) {
    final nameLower = c.name.trim().toLowerCase();
    final phoneDigits = c.phone.replaceAll(RegExp(r'[^0-9]'), '');
    return store.completedOrders.where((o) {
      if (o.isTraining || store.isOrderSettledViaNonClientAccount(o)) {
        return false;
      }
      final byPayment = o.payments.any((pay) => pay.karniCustomerId == c.id);
      if (byPayment) return true;
      final oName = (o.customerName ?? '').trim().toLowerCase();
      if (nameLower.isNotEmpty && oName == nameLower) return true;
      final oPhone = (o.customerPhone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      if (phoneDigits.length >= 6 && oPhone == phoneDigits) return true;
      return false;
    }).toList()
      ..sort((a, b) => (b.paidAt ?? b.createdAt).compareTo(a.paidAt ?? a.createdAt));
  }

  List<RestoB2bInvoice> _invoicesForClient(PosStore store, KarniCustomer c) {
    final nameLower = c.name.trim().toLowerCase();
    final phoneDigits = c.phone.replaceAll(RegExp(r'[^0-9]'), '');
    return store.restoInvoices.where((inv) {
      if (inv.isDevis || inv.isConverted) return false;
      if (nameLower.isNotEmpty &&
          inv.clientName.trim().toLowerCase() == nameLower) {
        return true;
      }
      final iPhone = inv.clientPhone.replaceAll(RegExp(r'[^0-9]'), '');
      if (phoneDigits.length >= 6 && iPhone == phoneDigits) return true;
      return false;
    }).toList();
  }

  List<ThirdPartySettlement> _settlementsForClient(
      PosStore store, KarniCustomer c) {
    final nameLower = c.name.trim().toLowerCase();
    final refLower = c.accountRef.trim().toLowerCase();
    return store.thirdPartySettlements.where((t) {
      if (t.tierType != 'CLIENT_411') return false;
      if (refLower.isNotEmpty && t.tierRef.trim().toLowerCase() == refLower) {
        return true;
      }
      return t.tierName.trim().toLowerCase() == nameLower;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  List<RestoPurchase> _purchasesForSupplier(PosStore store, RestoSupplier s) {
    final nameLower = s.name.trim().toLowerCase();
    return store.restoPurchases.where((p) {
      if (p.supplierId != null && p.supplierId == s.id) return true;
      return p.supplierName.trim().toLowerCase() == nameLower;
    }).toList();
  }

  List<ThirdPartySettlement> _settlementsForSupplier(
      PosStore store, RestoSupplier s) {
    final refLower = store.supplierAccountRef(s).toLowerCase();
    final nameLower = s.name.trim().toLowerCase();
    return store.thirdPartySettlements.where((t) {
      if (t.tierType != 'SUPPLIER_401') return false;
      if (t.tierRef.trim().toLowerCase() == refLower) return true;
      return t.tierName.trim().toLowerCase() == nameLower;
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  List<_LedgerLine> _buildClientLedger(PosStore store, KarniCustomer c) {
    final lines = <_LedgerLine>[];
    for (final o in _ordersForClient(store, c)) {
      final dt = (o.paidAt ?? o.createdAt).toLocal();
      final karniAmt = o.payments
          .where((p) =>
              p.karniCustomerId == c.id || p.method == PaymentMethod.karni)
          .fold<double>(0.0, (s, p) => s + p.amountMru);
      final amt = karniAmt > 0 ? karniAmt : o.netTotal;
      lines.add(_LedgerLine(
        date: dt,
        docRef: o.ticketNumber,
        type: 'VENTE',
        label:
            'Ticket Caisse (${o.items.length} art.) · ${o.items.take(2).map((e) => '${e.quantity}x ${e.item.nameFr}').join(', ')}',
        method: karniAmt > 0
            ? (c.isPrepaid ? 'Carte Prépayée' : 'Compte كَرْنَ')
            : 'Caisse',
        debit: amt,
        credit: 0,
      ));
    }
    for (final inv in _invoicesForClient(store, c)) {
      final dt = DateTime.tryParse(inv.docDate) ?? DateTime.now();
      final isAvoir = inv.isAvoir || inv.totalTtcMru < 0;
      lines.add(_LedgerLine(
        date: dt,
        docRef: inv.docNumber,
        type: isAvoir ? 'AVOIR' : 'FACTURE_B2B',
        label: isAvoir
            ? '↩️ Avoir Client (${inv.items.length} lignes)${inv.paidMru < -0.01 ? ' · Remboursé' : ' · Crédit 411'}'
            : '${inv.docType} B2B (${inv.items.length} lignes) · ${inv.status}',
        method: inv.payMethod,
        debit: isAvoir ? inv.paidMru.abs() : inv.totalTtcMru,
        credit: isAvoir ? inv.totalTtcMru.abs() : inv.paidMru,
      ));
    }
    for (final t in _settlementsForClient(store, c)) {
      if (t.source.toUpperCase() == 'ADJUSTMENT') {
        lines.add(_LedgerLine(
          date: t.createdAt.toLocal(),
          docRef: t.id,
          type: 'REAJUSTEMENT',
          label: 'Réajustement : ${t.note} (par ${t.staffName})',
          method: 'Ajustement',
          debit: t.amountMru > 0 ? t.amountMru : 0,
          credit: t.amountMru < 0 ? -t.amountMru : 0,
        ));
      } else {
        lines.add(_LedgerLine(
          date: t.createdAt.toLocal(),
          docRef: t.id,
          type: 'REGLEMENT',
          label:
              'Règlement Client (${t.source})${t.note.isNotEmpty ? ' · ${t.note}' : ''}',
          method: t.paymentMethod,
          debit: 0,
          credit: t.amountMru,
          settlement: t,
        ));
      }
    }
    lines.sort((a, b) => a.date.compareTo(b.date));
    return lines;
  }

  DateTime _parseDocDateTime(String createdAt, String docDate) {
    final raw = createdAt.trim();
    if (raw.isNotEmpty) {
      final norm = raw.contains('T') ? raw : raw.replaceFirst(' ', 'T');
      final parsed = DateTime.tryParse(norm);
      if (parsed != null) return parsed.toLocal();
    }
    return DateTime.tryParse(docDate) ?? DateTime.now();
  }

  List<_LedgerLine> _buildSupplierLedger(PosStore store, RestoSupplier s) {
    final lines = <_LedgerLine>[];
    for (final p in _purchasesForSupplier(store, s)) {
      final dt = _parseDocDateTime(p.createdAt, p.docDate);
      final isReturn = p.totalTtcMru < 0 ||
          p.status.toUpperCase() == 'RETURNED' ||
          p.docNumber.toUpperCase().startsWith('RET-');
      if (isReturn) {
        lines.add(_LedgerLine(
          date: dt,
          docRef: p.docNumber.isNotEmpty ? p.docNumber : 'RET-${p.id}',
          type: 'RETOUR',
          label:
              '↩️ Retour Fournisseur (${p.items.length} article(s))${p.notes.isNotEmpty ? ' · ${p.notes}' : ''}',
          method: p.payMethod.isNotEmpty ? p.payMethod : 'Avoir Fournisseur',
          debit: p.totalTtcMru.abs(),
          credit: 0,
        ));
      } else {
        lines.add(_LedgerLine(
          date: dt,
          docRef: p.docNumber.isNotEmpty ? p.docNumber : 'ACH-${p.id}',
          type: 'RECEPTION',
          label:
              'Réception Achat (${p.items.length} lignes)${p.notes.isNotEmpty ? ' · ${p.notes}' : ''}',
          method: p.status,
          debit: 0,
          credit: p.totalTtcMru,
        ));
      }
      if (!isReturn && p.paidMru > 0) {
        lines.add(_LedgerLine(
          date: dt.add(const Duration(seconds: 1)),
          docRef: '${p.docNumber}-PAY',
          type: 'REGLEMENT',
          label: 'Règlement sur réception ${p.docNumber}',
          method: p.payMethod,
          debit: p.paidMru,
          credit: 0,
        ));
      }
    }
    for (final t in _settlementsForSupplier(store, s)) {
      if (t.source.toUpperCase() == 'ADJUSTMENT') {
        lines.add(_LedgerLine(
          date: t.createdAt.toLocal(),
          docRef: t.id,
          type: 'REAJUSTEMENT',
          label: 'Réajustement : ${t.note} (par ${t.staffName})',
          method: 'Ajustement',
          debit: t.amountMru < 0 ? -t.amountMru : 0,
          credit: t.amountMru > 0 ? t.amountMru : 0,
        ));
      } else {
        lines.add(_LedgerLine(
          date: t.createdAt.toLocal(),
          docRef: t.id,
          type: 'REGLEMENT',
          label:
              'Paiement Fournisseur (${t.source})${t.note.isNotEmpty ? ' · ${t.note}' : ''}',
          method: t.paymentMethod,
          debit: t.amountMru,
          credit: 0,
          settlement: t,
        ));
      }
    }
    lines.sort((a, b) => a.date.compareTo(b.date));
    return lines;
  }

  // ── Exports Excel (CSV) & PDF A4 ────────────────────────────────────────────

  String _csvEsc(String v) => '"${v.replaceAll('"', '""')}"';

  void _exportAllClientsCsv(PosStore store, List<KarniCustomer> list) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(
        'Compte 411;Client;Telephone;Mode;Plafond/Prepaye;Solde Du (MRU);Solde Prepaye (MRU);Derniere Activite');
    for (final c in list) {
      final signedBal = c.netSignedBalanceMru;
      buf.writeln([
        _csvEsc(c.accountRef.isNotEmpty ? c.accountRef : '411'),
        _csvEsc(c.name),
        _csvEsc(c.phone),
        _csvEsc(c.isPrepaid ? 'PREPAYE' : 'COMPTE (KARNI / AVANCE)'),
        c.creditLimitMru.toStringAsFixed(0),
        signedBal.toStringAsFixed(0),
        c.prepaidBalanceMru.toStringAsFixed(0),
        _csvEsc(_fmtDate(c.lastActivity)),
      ].join(';'));
    }
    final ok = downloadTextFile('FullTek_Comptes_Clients_411.csv', buf.toString());
    _toast(ok
        ? '📊 Export Excel (CSV) Clients 411 téléchargé.'
        : 'Export disponible sur la version Web/Desktop.');
  }

  void _exportAllSuppliersCsv(PosStore store, List<RestoSupplier> list) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(
        'Compte 401;Fournisseur;Categorie;Telephone;NIF;Nb Receptions;Total Achats (MRU);Reste a Payer (MRU)');
    for (final s in list) {
      final purchases = _purchasesForSupplier(store, s);
      final totalAch =
          purchases.fold<double>(0.0, (sum, p) => sum + p.totalTtcMru);
      final due = store.effectiveSupplierBalanceDueMru(s);
      buf.writeln([
        _csvEsc(store.supplierAccountRef(s)),
        _csvEsc(s.name),
        _csvEsc(s.category),
        _csvEsc(s.phone),
        _csvEsc(s.nif),
        purchases.length.toString(),
        totalAch.toStringAsFixed(0),
        due.toStringAsFixed(0),
      ].join(';'));
    }
    final ok =
        downloadTextFile('FullTek_Comptes_Fournisseurs_401.csv', buf.toString());
    _toast(ok
        ? '📊 Export Excel (CSV) Fournisseurs 401 téléchargé.'
        : 'Export disponible sur la version Web/Desktop.');
  }

  void _exportAllClientsPdf(PosStore store, List<KarniCustomer> list) {
    final totalDue = list.fold<double>(0, (s, c) => s + c.balanceDueMru);
    final totalPre = list.fold<double>(0, (s, c) => s + c.prepaidBalanceMru);
    final rows = list.map((c) {
      final net = c.netSignedBalanceMru;
      final soldeHtml = net > 0.01
          ? '<span style="color:#0f766e">+${net.toStringAsFixed(0)} MRU (Avance)</span>'
          : (net < -0.01
              ? '<span style="color:#dc2626">${net.toStringAsFixed(0)} MRU</span>'
              : '<span style="color:#16a34a">0 MRU</span>');
      return '''
      <tr>
        <td><b>${c.accountRef.isNotEmpty ? c.accountRef : '411'}</b></td>
        <td>${c.name}<br/><small>${c.phone}</small></td>
        <td>${c.isPrepaid ? 'PRÉPAYÉ' : 'COMPTE (كَرْنَ / Avance)'}</td>
        <td style="text-align:right">${c.creditLimitMru.toStringAsFixed(0)} MRU</td>
        <td style="text-align:right;font-weight:700">$soldeHtml</td>
      </tr>''';
    }).join();

    final html = '''
      <div style="font-family:Arial,sans-serif;color:#111;padding:12px;">
        <h2 style="margin:0;">${store.tenantName} — État des Comptes Clients (411)</h2>
        <p style="margin:4px 0 12px;color:#555;">Édité le ${_fmtDate(DateTime.now())} · ${list.length} comptes</p>
        <p><b>Total Créances Clients (Dû) :</b> <span style="color:#dc2626">${totalDue > 0 ? '-${totalDue.toStringAsFixed(0)}' : '0'} MRU</span> &nbsp;|&nbsp; <b>Total Dépôts Prépayés :</b> <span style="color:#0f766e">+${totalPre.toStringAsFixed(0)} MRU</span></p>
        <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:12px;">
          <thead style="background:#f1f5f9;">
            <tr><th>Compte</th><th>Client</th><th>Mode</th><th style="text-align:right">Plafond</th><th style="text-align:right">Solde Actuel</th></tr>
          </thead>
          <tbody>$rows</tbody>
        </table>
      </div>
    ''';
    printReportA4Html('État Comptes Clients 411', html);
  }

  void _exportAllSuppliersPdf(PosStore store, List<RestoSupplier> list) {
    final totalDue = list.fold<double>(
        0, (sum, s) => sum + store.effectiveSupplierBalanceDueMru(s));
    final rows = list.map((s) {
      final purchases = _purchasesForSupplier(store, s);
      final totalAch =
          purchases.fold<double>(0.0, (sum, p) => sum + p.totalTtcMru);
      final due = store.effectiveSupplierBalanceDueMru(s);
      return '''
      <tr>
        <td><b>${store.supplierAccountRef(s)}</b></td>
        <td>${s.name}<br/><small>${s.category} · ${s.phone}</small></td>
        <td style="text-align:center">${purchases.length}</td>
        <td style="text-align:right">${totalAch.toStringAsFixed(0)} MRU</td>
        <td style="text-align:right;font-weight:700">${due.toStringAsFixed(0)} MRU</td>
      </tr>''';
    }).join();

    final html = '''
      <div style="font-family:Arial,sans-serif;color:#111;padding:12px;">
        <h2 style="margin:0;">${store.tenantName} — État des Comptes Fournisseurs (401)</h2>
        <p style="margin:4px 0 12px;color:#555;">Édité le ${_fmtDate(DateTime.now())} · ${list.length} fournisseurs</p>
        <p><b>Total Reste à Payer Fournisseurs (401) :</b> ${totalDue.toStringAsFixed(0)} MRU</p>
        <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:12px;">
          <thead style="background:#f1f5f9;">
            <tr><th>Compte</th><th>Fournisseur</th><th style="text-align:center">Réceptions</th><th style="text-align:right">Total Achats</th><th style="text-align:right">Reste à Payer</th></tr>
          </thead>
          <tbody>$rows</tbody>
        </table>
      </div>
    ''';
    printReportA4Html('État Comptes Fournisseurs 401', html);
  }

  void _exportSingleLedgerCsv({
    required String filename,
    required String tierRef,
    required String tierName,
    required List<_LedgerLine> lines,
    required bool isSupplier,
  }) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln('Date;N Piece;Type;Libelle;Mode;Debit (MRU);Credit (MRU);Solde Progressif (MRU)');
    double running = 0;
    for (final l in lines) {
      running += l.credit - l.debit;
      buf.writeln([
        _csvEsc(_fmtDate(l.date)),
        _csvEsc(l.docRef),
        _csvEsc(l.type),
        _csvEsc(l.label),
        _csvEsc(l.method),
        l.debit.toStringAsFixed(0),
        l.credit.toStringAsFixed(0),
        running.toStringAsFixed(0),
      ].join(';'));
    }
    final ok = downloadTextFile(filename, buf.toString());
    _toast(ok
        ? '📊 Relevé Excel (CSV) $tierRef · $tierName téléchargé.'
        : 'Export disponible sur la version Web/Desktop.');
  }

  void _exportSingleLedgerPdf({
    required PosStore store,
    required String tierRef,
    required String tierName,
    required String tierSubtitle,
    required double currentBalanceMru,
    required List<_LedgerLine> lines,
    required bool isSupplier,
  }) {
    double running = 0;
    final rows = lines.map((l) {
      running += l.credit - l.debit;
      final runColor = running < 0 ? '#dc2626' : (running > 0 && !isSupplier ? '#0f766e' : '#111');
      return '''
      <tr>
        <td>${_fmtDate(l.date)}</td>
        <td><b>${l.docRef}</b></td>
        <td>${l.type}</td>
        <td>${l.label}</td>
        <td>${l.method}</td>
        <td style="text-align:right">${l.debit > 0 ? l.debit.toStringAsFixed(0) : '-'}</td>
        <td style="text-align:right">${l.credit > 0 ? l.credit.toStringAsFixed(0) : '-'}</td>
        <td style="text-align:right;font-weight:700;color:$runColor">${running > 0 && !isSupplier ? '+' : ''}${running.toStringAsFixed(0)}</td>
      </tr>''';
    }).join();

    final balColor = currentBalanceMru < 0 ? '#dc2626' : (currentBalanceMru > 0 && !isSupplier ? '#0f766e' : '#111');
    final html = '''
      <div style="font-family:Arial,sans-serif;color:#111;padding:12px;">
        <h2 style="margin:0;">${store.tenantName} — Relevé de Compte Tiers</h2>
        <p style="margin:4px 0;"><b>Compte :</b> $tierRef — $tierName</p>
        <p style="margin:2px 0 12px;color:#555;">$tierSubtitle · Édité le ${_fmtDate(DateTime.now())}</p>
        <div style="background:#f8fafc;border:1px solid #cbd5e1;padding:10px;margin-bottom:12px;border-radius:6px;">
          <b>Solde Actuel du Compte :</b> <span style="font-weight:900;color:$balColor">${currentBalanceMru > 0 && !isSupplier ? '+' : ''}${currentBalanceMru.toStringAsFixed(0)} MRU</span>
          &nbsp;|&nbsp; <b>Nombre d'écritures :</b> ${lines.length}
        </div>
        <table border="1" cellspacing="0" cellpadding="5" style="width:100%;border-collapse:collapse;font-size:11px;">
          <thead style="background:#f1f5f9;">
            <tr>
              <th>Date</th><th>Pièce</th><th>Type</th><th>Libellé</th><th>Mode</th>
              <th style="text-align:right">Débit</th><th style="text-align:right">Crédit</th><th style="text-align:right">Solde</th>
            </tr>
          </thead>
          <tbody>$rows</tbody>
        </table>
      </div>
    ''';
    printReportA4Html('Relevé $tierRef - $tierName', html);
  }

  // ── Impressions Officielles A4 / A5 (Imprimante Laser Bureau) ──────────────

  String _companyHeaderHtml(PosStore store) {
    final addr = store.storeAddress.trim();
    final tel = store.storePhone.trim();
    final nif = store.storeNif.trim();
    final rc = store.storeRc.trim();
    final meta = [
      if (addr.isNotEmpty) addr,
      if (tel.isNotEmpty) 'Tél: $tel',
      if (nif.isNotEmpty) 'NIF: $nif',
      if (rc.isNotEmpty) 'RC: $rc',
    ].join(' · ');
    return '''
      <div style="border-bottom:2px solid #0f766e;padding-bottom:8px;margin-bottom:12px;display:flex;justify-content:space-between;align-items:flex-end;">
        <div>
          <h2 style="margin:0;color:#0f172a;">${store.tenantName}</h2>
          ${meta.isNotEmpty ? '<div style="font-size:11px;color:#475569;margin-top:2px;">$meta</div>' : ''}
        </div>
        <div style="text-align:right;font-size:11px;color:#64748b;">Édité le ${_fmtDate(DateTime.now())}</div>
      </div>
    ''';
  }

  /// Convertit un montant entier en toutes lettres en français (ex: 1 740 000 -> "Un million sept cent quarante mille Ouguiyas").
  String _amountToFrenchWords(double amount) {
    final n = amount.round().abs();
    if (n == 0) return 'Zéro Ouguiya';
    const units = [
      '', 'un', 'deux', 'trois', 'quatre', 'cinq', 'six', 'sept', 'huit', 'neuf',
      'dix', 'onze', 'douze', 'treize', 'quatorze', 'quinze', 'seize',
      'dix-sept', 'dix-huit', 'dix-neuf'
    ];
    const tens = [
      '', '', 'vingt', 'trente', 'quarante', 'cinquante', 'soixante',
      'soixante', 'quatre-vingt', 'quatre-vingt'
    ];
    String under100(int v) {
      if (v < 20) return units[v];
      final t = v ~/ 10;
      final u = v % 10;
      if (t == 7 || t == 9) {
        final rem = 10 + u;
        if (t == 7 && u == 1) return 'soixante et onze';
        return '${tens[t]}-${units[rem]}';
      }
      if (u == 0) return t == 8 ? 'quatre-vingts' : tens[t];
      if (u == 1 && t != 8) return '${tens[t]} et un';
      return '${tens[t]}-${units[u]}';
    }

    String under1000(int v) {
      final h = v ~/ 100;
      final r = v % 100;
      if (h == 0) return under100(r);
      final hStr = h == 1 ? 'cent' : '${units[h]} cent${r == 0 ? 's' : ''}';
      return r == 0 ? hStr : '$hStr ${under100(r)}';
    }

    final parts = <String>[];
    final billions = n ~/ 1000000000;
    final millions = (n % 1000000000) ~/ 1000000;
    final thousands = (n % 1000000) ~/ 1000;
    final rest = n % 1000;
    if (billions > 0) {
      parts.add('${under1000(billions)} milliard${billions > 1 ? 's' : ''}');
    }
    if (millions > 0) {
      parts.add('${under1000(millions)} million${millions > 1 ? 's' : ''}');
    }
    if (thousands > 0) {
      parts.add(thousands == 1 ? 'mille' : '${under1000(thousands)} mille');
    }
    if (rest > 0) parts.add(under1000(rest));
    final raw = parts.join(' ').trim();
    if (raw.isEmpty) return 'Zéro Ouguiya';
    final cap = raw[0].toUpperCase() + raw.substring(1);
    return '$cap Ouguiya${n > 1 ? 's' : ''} (MRU)';
  }

  void _printSettlementReceiptA4OrA5(
    PosStore store,
    ThirdPartySettlement rec, {
    double? oldBalanceMru,
    double? newBalanceMru,
    bool isA5 = false,
  }) {
    final isSup = rec.tierType == 'SUPPLIER_401';
    final title = isSup
        ? 'BON DE DÉCAISSEMENT — RÈGLEMENT FOURNISSEUR (401)'
        : 'REÇU DE RÈGLEMENT CLIENT (411)';
    final formatLabel = isA5 ? 'Format A5' : 'Format A4';
    String fmtSigned(double v) {
      if (isSup) {
        return v < 0
            ? 'Avance ${(-v).toStringAsFixed(0)} MRU'
            : '${v.toStringAsFixed(0)} MRU';
      }
      if (v > 0.01) return '+${v.toStringAsFixed(0)} MRU (Avance)';
      if (v < -0.01) return '${v.toStringAsFixed(0)} MRU (Dû)';
      return '0 MRU (Soldé)';
    }

    final supObj = isSup
        ? store.restoSuppliers
            .where((x) =>
                x.name.trim().toLowerCase() ==
                rec.tierName.trim().toLowerCase())
            .firstOrNull
        : null;
    final words = _amountToFrenchWords(rec.amountMru);
    final headerBg = isSup ? '#fff7ed' : '#f0fdfa';
    final headerBorder = isSup ? '#fb923c' : '#99f6e4';
    final headerTitleCol = isSup ? '#9a3412' : '#065f46';
    final headerSubCol = isSup ? '#c2410c' : '#047857';

    final pageCss = isA5
        ? '<style>@page { size: A5 portrait; margin: 10mm; }</style>'
        : '<style>@page { size: A4 portrait; margin: 14mm; }</style>';
    final html = '''
      $pageCss
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:${isA5 ? '6px' : '12px'};max-width:${isA5 ? '520px' : '740px'};">
        ${_companyHeaderHtml(store)}
        <div style="display:flex;justify-content:space-between;align-items:center;background:$headerBg;border:1.5px solid $headerBorder;padding:10px 14px;border-radius:8px;margin-bottom:12px;">
          <div>
            <div style="font-size:${isA5 ? '13px' : '16px'};font-weight:900;color:$headerTitleCol;">$title</div>
            <div style="font-size:11px;color:$headerSubCol;">N° Pièce : <b>${rec.id}</b> · $formatLabel · ${isSup ? 'Pièce comptable à classer' : 'Source : ${rec.source}'}</div>
          </div>
          <div style="text-align:right;font-size:${isA5 ? '17px' : '21px'};font-weight:900;color:${isSup ? '#dc2626' : '#059669'};">
            ${isSup ? '-' : '+'}${rec.amountMru.toStringAsFixed(0)} MRU
          </div>
        </div>
        <div style="background:#f8fafc;border-left:4px solid ${isSup ? '#ea580c' : '#059669'};padding:8px 12px;margin-bottom:12px;font-size:12px;">
          <b>Arrêté la présente pièce à la somme de :</b> <i>$words</i>
        </div>
        <table border="1" cellspacing="0" cellpadding="7" style="width:100%;border-collapse:collapse;font-size:12px;margin-bottom:14px;">
          <tr><td style="width:36%;background:#f8fafc;"><b>${isSup ? 'Fournisseur Bénéficiaire (401)' : 'Client (411)'}</b></td><td><b>${rec.tierRef}</b> — ${rec.tierName}${supObj != null && supObj.phone.isNotEmpty ? ' · Tél : ${supObj.phone}' : ''}${supObj != null && supObj.nif.isNotEmpty ? ' · NIF : ${supObj.nif}' : ''}</td></tr>
          <tr><td style="background:#f8fafc;"><b>Date &amp; Heure</b></td><td>${_fmtDate(rec.createdAt.toLocal())}</td></tr>
          <tr><td style="background:#f8fafc;"><b>Mode / Compte Trésorerie</b></td><td><b>${rec.paymentMethod}</b></td></tr>
          <tr><td style="background:#f8fafc;"><b>Payeur / Caissier</b></td><td>${rec.staffName}</td></tr>
          ${rec.note.isNotEmpty ? '<tr><td style="background:#f8fafc;"><b>Référence Facture / BL / Motif</b></td><td>${rec.note}</td></tr>' : ''}
          ${oldBalanceMru != null ? '<tr><td style="background:#f8fafc;"><b>Ancien Solde dû avant règlement</b></td><td>${fmtSigned(oldBalanceMru)}</td></tr>' : ''}
          <tr><td style="background:#f8fafc;"><b>Montant réglé ce jour</b></td><td><b>${rec.amountMru.toStringAsFixed(0)} MRU</b></td></tr>
          ${newBalanceMru != null ? '<tr><td style="background:#f8fafc;"><b>Nouveau Reste à Payer</b></td><td><b>${fmtSigned(newBalanceMru)}</b></td></tr>' : ''}
        </table>
        <div style="display:flex;justify-content:space-between;gap:18px;margin-top:20px;font-size:11px;">
          <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:88px;border-radius:6px;">
            <b>Le Payeur (Cachet &amp; Signature Direction / Caisse) :</b><br/>
            <span style="color:#64748b;">Établi par : ${rec.staffName}</span>
          </div>
          <div style="flex:1;border:1.5px solid ${isSup ? '#ea580c' : '#94a3b8'};padding:10px;height:88px;border-radius:6px;background:${isSup ? '#fffbf7' : '#ffffff'};">
            <b>${isSup ? 'Bon pour acquit — Le Fournisseur / Bénéficiaire :' : 'Signature Client :'}</b><br/>
            <span style="color:#64748b;">${isSup ? 'Je certifie avoir reçu la somme ci-dessus.<br/>Nom &amp; Prénom, CNI / Tél, Date &amp; Signature :' : 'Nom &amp; Signature :'}</span>
          </div>
        </div>
      </div>
    ''';
    printReportA4Html('${rec.id} - $title ($formatLabel)', html);
  }

  void _printClientOrderA4OrA5(
    PosStore store,
    KarniCustomer c,
    PosOrder o, {
    bool isA5 = false,
  }) {
    final pageCss = isA5
        ? '<style>@page { size: A5 portrait; margin: 10mm; }</style>'
        : '<style>@page { size: A4 portrait; margin: 14mm; }</style>';
    final rows = o.items.map((it) {
      return '''
        <tr>
          <td>${it.item.nameFr}</td>
          <td style="text-align:center">${it.quantity}</td>
          <td style="text-align:right">${it.unitPriceWithModifiers.toStringAsFixed(0)} MRU</td>
          <td style="text-align:right"><b>${it.lineTotal.toStringAsFixed(0)} MRU</b></td>
        </tr>''';
    }).join();
    final ref = c.accountRef.isNotEmpty ? c.accountRef : '411';
    final html = '''
      $pageCss
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:10px;max-width:${isA5 ? '520px' : '740px'};">
        ${_companyHeaderHtml(store)}
        <div style="display:flex;justify-content:space-between;margin-bottom:12px;">
          <div>
            <h3 style="margin:0;">FACTURE / TICKET N° ${o.ticketNumber}</h3>
            <div style="font-size:11px;color:#475569;">Date : ${_fmtDate((o.paidAt ?? o.createdAt).toLocal())} · Caissier : ${o.cashierName ?? o.staffName}</div>
          </div>
          <div style="text-align:right;font-size:11.5px;">
            <b>Client :</b> $ref — ${c.name}<br/>
            ${c.phone.isNotEmpty ? 'Tél : ${c.phone}' : ''}
          </div>
        </div>
        <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
          <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
            <tr><th>Désignation</th><th style="text-align:center">Qté</th><th style="text-align:right">PU</th><th style="text-align:right">Total TTC</th></tr>
          </thead>
          <tbody>$rows</tbody>
        </table>
        <div style="margin-top:12px;text-align:right;font-size:14px;">
          ${o.discountAmount > 0 ? '<div>Remise : -${o.discountAmount.toStringAsFixed(0)} MRU</div>' : ''}
          <div><b>NET À PAYER TTC : ${o.netTotal.toStringAsFixed(0)} MRU</b></div>
        </div>
      </div>
    ''';
    printReportA4Html('Facture ${o.ticketNumber} (${isA5 ? 'A5' : 'A4'})', html);
  }

  void _printB2bInvoiceA4OrA5(
    PosStore store,
    RestoB2bInvoice inv, {
    bool isA5 = false,
  }) {
    final pageCss = isA5
        ? '<style>@page { size: A5 portrait; margin: 10mm; }</style>'
        : '<style>@page { size: A4 portrait; margin: 14mm; }</style>';
    final rows = inv.items.map((it) {
      return '''
        <tr>
          <td>${it.label}</td>
          <td style="text-align:center">${it.qty.toStringAsFixed(1)}</td>
          <td style="text-align:right">${it.unitPriceMru.toStringAsFixed(0)} MRU</td>
          <td style="text-align:right"><b>${it.lineTotalMru.toStringAsFixed(0)} MRU</b></td>
        </tr>''';
    }).join();
    final html = '''
      $pageCss
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:10px;max-width:${isA5 ? '520px' : '740px'};">
        ${_companyHeaderHtml(store)}
        <div style="display:flex;justify-content:space-between;margin-bottom:12px;">
          <div>
            <h3 style="margin:0;">${inv.docType} N° ${inv.docNumber}</h3>
            <div style="font-size:11px;color:#475569;">Date : ${inv.docDate} · Statut : ${inv.status}</div>
          </div>
          <div style="text-align:right;font-size:11.5px;">
            <b>Client :</b> ${inv.clientName}<br/>
            ${inv.clientPhone.isNotEmpty ? 'Tél : ${inv.clientPhone}<br/>' : ''}
            ${inv.clientNif.isNotEmpty ? 'NIF : ${inv.clientNif}' : ''}
          </div>
        </div>
        <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
          <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
            <tr><th>Désignation</th><th style="text-align:center">Qté</th><th style="text-align:right">PU</th><th style="text-align:right">Total</th></tr>
          </thead>
          <tbody>$rows</tbody>
        </table>
        <div style="margin-top:12px;text-align:right;font-size:13px;">
          <div>Total TTC : <b>${inv.totalTtcMru.toStringAsFixed(0)} MRU</b></div>
          <div>Payé : ${inv.paidMru.toStringAsFixed(0)} MRU · <b>Reste : ${inv.remainingMru.toStringAsFixed(0)} MRU</b></div>
        </div>
      </div>
    ''';
    printReportA4Html('${inv.docNumber} (${isA5 ? 'A5' : 'A4'})', html);
  }

  void _printSupplierPurchaseA4(
    PosStore store,
    RestoSupplier s,
    RestoPurchase ach,
  ) {
    final rows = ach.items.map((it) {
      return '''
        <tr>
          <td>${it.name}</td>
          <td style="text-align:center">${it.qty.toStringAsFixed(2)} ${it.unit}</td>
          <td style="text-align:right">${it.unitCostMru.toStringAsFixed(0)} MRU</td>
          <td style="text-align:right"><b>${it.lineTotalMru.toStringAsFixed(0)} MRU</b></td>
        </tr>''';
    }).join();
    final html = '''
      <style>@page { size: A4 portrait; margin: 14mm; }</style>
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:12px;max-width:740px;">
        ${_companyHeaderHtml(store)}
        <div style="display:flex;justify-content:space-between;margin-bottom:12px;">
          <div>
            <h3 style="margin:0;">BON D'ENTRÉE STOCK / RÉCEPTION N° ${ach.docNumber.isNotEmpty ? ach.docNumber : 'ACH-${ach.id}'}</h3>
            <div style="font-size:11px;color:#475569;">Date : ${ach.docDate} · Statut : ${ach.status}</div>
          </div>
          <div style="text-align:right;font-size:11.5px;">
            <b>Fournisseur :</b> ${store.supplierAccountRef(s)} — ${s.name}<br/>
            ${s.phone.isNotEmpty ? 'Tél : ${s.phone}' : ''}
          </div>
        </div>
        <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
          <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
            <tr><th>Article entré en stock</th><th style="text-align:center">Quantité</th><th style="text-align:right">PU Achat</th><th style="text-align:right">Total</th></tr>
          </thead>
          <tbody>$rows</tbody>
        </table>
        <div style="margin-top:12px;text-align:right;font-size:13px;">
          <div>Total TTC : <b>${ach.totalTtcMru.toStringAsFixed(0)} MRU</b></div>
          <div>Payé : ${ach.paidMru.toStringAsFixed(0)} MRU · <b>Reste à payer : ${ach.remainingMru.toStringAsFixed(0)} MRU</b></div>
        </div>
      </div>
    ''';
    printReportA4Html('Réception ${ach.docNumber} - ${s.name}', html);
  }

  void _exportSupplierStockEntriesCsv(
      PosStore store, RestoSupplier s, List<RestoPurchase> purchases) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln('Date;N BL/Achat;Statut;Article Stock;Quantite;Unite;PU (MRU);Total Ligne (MRU)');
    for (final ach in purchases) {
      final doc = ach.docNumber.isNotEmpty ? ach.docNumber : 'ACH-${ach.id}';
      for (final it in ach.items) {
        buf.writeln([
          _csvEsc(ach.docDate),
          _csvEsc(doc),
          _csvEsc(ach.status),
          _csvEsc(it.name),
          it.qty.toStringAsFixed(2),
          _csvEsc(it.unit),
          it.unitCostMru.toStringAsFixed(0),
          it.lineTotalMru.toStringAsFixed(0),
        ].join(';'));
      }
    }
    final ok = downloadTextFile(
        'Entrees_Stock_${store.supplierAccountRef(s)}_${s.name.replaceAll(' ', '_')}.csv',
        buf.toString());
    _toast(ok
        ? '📊 Export Excel (CSV) des entrées stock téléchargé.'
        : 'Export disponible sur la version Web/Desktop.');
  }

  void _exportSupplierStockEntriesPdf(
      PosStore store, RestoSupplier s, List<RestoPurchase> purchases) {
    final rows = StringBuffer();
    double total = 0;
    for (final ach in purchases) {
      final doc = ach.docNumber.isNotEmpty ? ach.docNumber : 'ACH-${ach.id}';
      for (final it in ach.items) {
        total += it.lineTotalMru;
        rows.write('''
          <tr>
            <td>${ach.docDate}</td>
            <td><b>$doc</b></td>
            <td>${it.name}</td>
            <td style="text-align:center">${it.qty.toStringAsFixed(2)} ${it.unit}</td>
            <td style="text-align:right">${it.unitCostMru.toStringAsFixed(0)}</td>
            <td style="text-align:right"><b>${it.lineTotalMru.toStringAsFixed(0)} MRU</b></td>
          </tr>''');
      }
    }
    final html = '''
      <style>@page { size: A4 portrait; margin: 14mm; }</style>
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:12px;">
        ${_companyHeaderHtml(store)}
        <h3 style="margin:0 0 6px;">Entrées en Stock — ${store.supplierAccountRef(s)} · ${s.name}</h3>
        <p style="margin:0 0 10px;font-size:11.5px;color:#475569;">Total cumulé des marchandises reçues : <b>${total.toStringAsFixed(0)} MRU</b></p>
        <table border="1" cellspacing="0" cellpadding="5" style="width:100%;border-collapse:collapse;font-size:11px;">
          <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
            <tr><th>Date</th><th>N° BL</th><th>Article entré</th><th style="text-align:center">Quantité</th><th style="text-align:right">PU</th><th style="text-align:right">Total</th></tr>
          </thead>
          <tbody>${rows.toString()}</tbody>
        </table>
      </div>
    ''';
    printReportA4Html('Entrees Stock ${s.name}', html);
  }

  // ── Dialogs : Règlement & Réajustement ──────────────────────────────────────

  Future<void> _showClientSettlementDialog(
      PosStore store, KarniCustomer c) async {
    final p = FullTekThemes.paletteOf(context);
    final balances = store.computeTreasuryBalances();
    final effDue = store.effectiveClientBalanceDueMru(c);
    final amtCtrl = TextEditingController(
      text: effDue > 0 ? effDue.toStringAsFixed(0) : '',
    );
    final noteCtrl = TextEditingController();
    String method = 'Caisse Centrale';
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> submit({bool printA4 = false, bool printA5 = false}) async {
            if (saving) return;
            final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
            if (amt <= 0) return;
            setD(() => saving = true);
            final oldBal = store.effectiveClientSignedBalanceMru(c);
            final res = await store.settleClientAccountSmart(
              client: c,
              amountMru: amt,
              paymentMethod: method,
              note: noteCtrl.text.trim(),
            );
            if (res.error != null) {
              if (ctx.mounted) setD(() => saving = false);
              _toast('❌ ${res.error}');
              return;
            }
            final updated =
                store.karniCustomers.firstWhere((x) => x.id == c.id, orElse: () => c);
            final newBal = store.effectiveClientSignedBalanceMru(updated);
            if (ctx.mounted) Navigator.of(ctx).pop();
            final detail = res.invoicesPaidCount > 0
                ? ' (${res.invoicesPaidCount} facture(s)/BL lettrée(s))'
                : '';
            _toast(
                '✅ Règlement ${c.name} (+${amt.toStringAsFixed(0)} MRU · $method)$detail enregistré.');
            if ((printA4 || printA5) && res.surplusRecord != null) {
              _printSettlementReceiptA4OrA5(
                store,
                res.surplusRecord!,
                oldBalanceMru: oldBal,
                newBalanceMru: newBal,
                isA5: printA5,
              );
            }
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Text(
                '💸 Encaisser / Recharger ${c.name} (${c.accountRef.isNotEmpty ? c.accountRef : '411'})'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Solde actuel : ${store.effectiveClientFormattedBalance(c)}',
                      style: TextStyle(
                          color: p.textMuted, fontWeight: FontWeight.w700),
                    ),
                    if (effDue <= 0.01) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.teal.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: Colors.teal.withValues(alpha: 0.35)),
                        ),
                        child: const Text(
                          '💡 Aucune dette en cours : le montant saisi sera crédité en Acompte / Avance Client (411) disponible sur ses prochains achats.',
                          style: TextStyle(
                            color: Colors.teal,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: amtCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Montant encaissé (MRU) *',
                        suffixText: 'MRU',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Compte Trésorerie crédité (Destination) :',
                      style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: store.dynamicTreasuryAccounts.map((acc) {
                        final bal = balances[acc] ?? 0;
                        return ChoiceChip(
                          label: Text(
                            '$acc (${bal.toStringAsFixed(0)})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: method == acc,
                          onSelected: (_) => setD(() => method = acc),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Référence / N° Virement / Note',
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              OutlinedButton.icon(
                onPressed: () => submit(printA5: true),
                icon: const Icon(Icons.print_outlined, size: 15),
                label: const Text('Reçu A5'),
              ),
              OutlinedButton.icon(
                onPressed: () => submit(printA4: true),
                icon: const Icon(Icons.print_rounded, size: 15),
                label: const Text('Reçu A4'),
              ),
              FilledButton(
                onPressed: () => submit(),
                child: const Text('Enregistrer'),
              ),
            ],
          );
        },
      ),
    );
    amtCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _showSupplierPaymentDialog(
      PosStore store, RestoSupplier s) async {
    final p = FullTekThemes.paletteOf(context);
    final balances = store.computeTreasuryBalances();
    final due = store.effectiveSupplierBalanceDueMru(s);
    final amtCtrl = TextEditingController(
      text: due > 0 ? due.toStringAsFixed(0) : '',
    );
    final noteCtrl = TextEditingController();
    String method = 'Caisse Centrale';
    bool autoPrintVoucher = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          void submit({bool printA4 = false, bool printA5 = false}) {
            final amt = double.tryParse(
                    amtCtrl.text.trim().replaceAll(',', '.')) ??
                0;
            if (amt <= 0) return;
            final oldDue = store.effectiveSupplierBalanceDueMru(s);
            final res = store.recordSupplierPayment(
              supplierName: s.name,
              supplierRef: store.supplierAccountRef(s),
              amountMru: amt,
              paymentMethod: method,
              source: 'BACKOFFICE',
              note: noteCtrl.text.trim(),
            );
            if (res.error != null) {
              _toast(res.error!);
              return;
            }
            final newDue = store.effectiveSupplierBalanceDueMru(s);
            Navigator.of(ctx).pop();
            _toast(
                '✅ Paiement ${s.name} (-${amt.toStringAsFixed(0)} MRU · $method) enregistré.');
            if (printA4 || printA5 || autoPrintVoucher) {
              _printSettlementReceiptA4OrA5(
                store,
                res.record!,
                oldBalanceMru: oldDue,
                newBalanceMru: newDue,
                isA5: printA5,
              );
            }
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Text(
                '${due > 0.01 ? '💸 Payer Fournisseur' : '💳 Avance Fournisseur'} ${s.name} (${store.supplierAccountRef(s)})'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      due < -0.01
                          ? 'Solde actuel : Avance ${_fmtMoney(-due)}'
                          : 'Reste à payer actuel : ${_fmtMoney(due)}',
                      style: TextStyle(
                          color: p.textMuted, fontWeight: FontWeight.w700),
                    ),
                    if (due <= 0.01) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.teal.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: Colors.teal.withValues(alpha: 0.35)),
                        ),
                        child: const Text(
                          '💡 Aucune dette fournisseur en cours : le montant versé sera enregistré en Avance Fournisseur (401) et déduit automatiquement de ses prochaines livraisons.',
                          style: TextStyle(
                            color: Colors.teal,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: amtCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Montant payé (MRU) *',
                        suffixText: 'MRU',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Compte Trésorerie débité (Source) :',
                      style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: store.dynamicTreasuryAccounts.map((acc) {
                        final bal = balances[acc] ?? 0;
                        return ChoiceChip(
                          label: Text(
                            '$acc (${bal.toStringAsFixed(0)})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: method == acc,
                          onSelected: (_) => setD(() => method = acc),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'N° Facture / BL / Réf Virement',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      value: autoPrintVoucher,
                      onChanged: (v) =>
                          setD(() => autoPrintVoucher = v ?? true),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'Imprimer le Bon de Décaissement (pour signature fournisseur)',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              OutlinedButton.icon(
                onPressed: () => submit(printA5: true),
                icon: const Icon(Icons.print_outlined, size: 15),
                label: const Text('Bon A5'),
              ),
              OutlinedButton.icon(
                onPressed: () => submit(printA4: true),
                icon: const Icon(Icons.print_rounded, size: 15),
                label: const Text('Bon A4'),
              ),
              FilledButton(
                onPressed: () => submit(),
                child: const Text('Enregistrer'),
              ),
            ],
          );
        },
      ),
    );
    amtCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _showAdjustDialog({
    required PosStore store,
    required bool isSupplier,
    KarniCustomer? client,
    RestoSupplier? supplier,
  }) async {
    final p = FullTekThemes.paletteOf(context);
    final amtCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    bool isIncrease = true; // true = + (augmente solde), false = - (diminue / avoir)
    String? err;

    final title = isSupplier
        ? '⚖️ Réajuster Compte Fournisseur (${store.supplierAccountRef(supplier!)})'
        : '⚖️ Réajuster Compte Client (${client!.accountRef.isNotEmpty ? client.accountRef : '411'})';
    final name = isSupplier ? supplier!.name : client!.name;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Text(title),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Tiers : $name',
                  style: TextStyle(
                      color: p.textPrimary, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        selected: isIncrease,
                        onSelected: (_) => setD(() => isIncrease = true),
                        label: Center(
                          child: Text(
                            isSupplier
                                ? '+ Augmenter Dû (Solde / Facture)'
                                : (client!.isPrepaid
                                    ? '+ Créditer Carte Prépayée'
                                    : '+ Augmenter Dette (Solde Ouv.)'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        selected: !isIncrease,
                        onSelected: (_) => setD(() => isIncrease = false),
                        label: Center(
                          child: Text(
                            isSupplier
                                ? '- Diminuer Dû (Avoir / Remise)'
                                : (client!.isPrepaid
                                    ? '- Débiter Carte Prépayée'
                                    : '- Diminuer Dette (Avoir / Remise)'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amtCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Montant du réajustement (MRU) *',
                    suffixText: 'MRU',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Motif obligatoire (Audit) *',
                    hintText: 'Ex: Reprise solde ouverture, Avoir facture, Erreur caisse…',
                    isDense: true,
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!,
                      style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                if (amt <= 0) {
                  setD(() => err = 'Saisissez un montant supérieur à 0.');
                  return;
                }
                if (reasonCtrl.text.trim().isEmpty) {
                  setD(() => err = 'Le motif est obligatoire pour le journal d\'audit.');
                  return;
                }
                final delta = isIncrease ? amt : -amt;
                if (isSupplier) {
                  store.adjustSupplierAccountBalance(
                    supplierId: supplier!.id,
                    deltaMru: delta,
                    reason: reasonCtrl.text.trim(),
                  );
                } else {
                  store.adjustClientAccountBalance(
                    customerId: client!.id,
                    deltaMru: delta,
                    reason: reasonCtrl.text.trim(),
                  );
                }
                Navigator.of(ctx).pop();
                _toast(
                    '⚖️ Réajustement enregistré (${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(0)} MRU) pour $name.');
              },
              child: const Text('Valider Réajustement'),
            ),
          ],
        ),
      ),
    );
    amtCtrl.dispose();
    reasonCtrl.dispose();
  }

  // ── UI Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final p = FullTekThemes.paletteOf(context);

        if (_selectedClientId != null) {
          final client = store.karniCustomers
              .cast<KarniCustomer?>()
              .firstWhere((c) => c?.id == _selectedClientId, orElse: () => null);
          if (client != null) {
            return _buildClientDetailView(store, p, client);
          }
          _selectedClientId = null;
        }
        if (_selectedSupplierId != null) {
          final sup = store.restoSuppliers
              .cast<RestoSupplier?>()
              .firstWhere((s) => s?.id == _selectedSupplierId,
                  orElse: () => null);
          if (sup != null) {
            return _buildSupplierDetailView(store, p, sup);
          }
          _selectedSupplierId = null;
        }

        return _buildGlobalAccountsView(store, p);
      },
    );
  }

  Widget _kpiCard(PosPalette p, String label, String value, Color accent,
      IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: accent, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: p.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlobalAccountsView(PosStore store, PosPalette p) {
    final totalClientDue = store.karniCustomers
        .fold<double>(0.0, (s, c) => s + c.balanceDueMru);
    final totalClientPrepaid = store.karniCustomers
        .fold<double>(0.0, (s, c) => s + c.prepaidBalanceMru);
    final totalSupplierDue = store.restoSuppliers.fold<double>(
        0.0, (s, sup) => s + store.effectiveSupplierBalanceDueMru(sup));

    final q = _search.trim().toLowerCase();

    final filteredClients = store.karniCustomers.where((c) {
      if (c.id.startsWith('karni-emp-') &&
          c.balanceDueMru.abs() < 0.01 &&
          c.prepaidBalanceMru.abs() < 0.01) {
        return false;
      }
      final net = c.netSignedBalanceMru;
      if (_balanceFilter == 'DUE' && net >= -0.01) return false;
      if (_balanceFilter == 'ADVANCE' && net <= 0.01) return false;
      if (_balanceFilter == 'SETTLED' && net.abs() > 0.01) return false;
      if (q.isEmpty) return true;
      return c.name.toLowerCase().contains(q) ||
          c.phone.toLowerCase().contains(q) ||
          c.accountRef.toLowerCase().contains(q) ||
          c.cardCode.toLowerCase().contains(q);
    }).toList();

    final filteredSuppliers = store.restoSuppliers.where((s) {
      final due = store.effectiveSupplierBalanceDueMru(s);
      if (_balanceFilter == 'DUE' && due <= 0.01) return false;
      if (_balanceFilter == 'ADVANCE' && due >= -0.01) return false;
      if (_balanceFilter == 'SETTLED' && due.abs() > 0.01) return false;
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          s.phone.toLowerCase().contains(q) ||
          s.category.toLowerCase().contains(q) ||
          store.supplierAccountRef(s).toLowerCase().contains(q);
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Icon(Icons.account_box_rounded, color: p.primary, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Comptes Tiers — Clients (411) & Fournisseurs (401)',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      'Vue bureautique : consultation globale, grand livre individuel, réceptions, réajustements & exports Excel/PDF',
                      style: TextStyle(color: p.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => store.fetchBackOfficeData(),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Actualiser'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // KPI Strip
          Row(
            children: [
              _kpiCard(p, 'Créances Clients (411 Dû)',
                  _fmtMoney(totalClientDue), Colors.amber.shade700, Icons.person_outline_rounded),
              const SizedBox(width: 10),
              _kpiCard(p, 'Dépôts Prépayés (411)',
                  _fmtMoney(totalClientPrepaid), Colors.teal, Icons.credit_card_rounded),
              const SizedBox(width: 10),
              _kpiCard(p, 'Dettes Fournisseurs (401)',
                  _fmtMoney(totalSupplierDue), Colors.redAccent, Icons.local_shipping_outlined),
              const SizedBox(width: 10),
              _kpiCard(p, 'Écritures Règlements',
                  '${store.thirdPartySettlements.length}', p.primary, Icons.receipt_long_rounded),
            ],
          ),
          const SizedBox(height: 12),

          // Tabs + Search + Filter + Export toolbar
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  selected: _tabIndex == 0,
                  onSelected: (_) => setState(() => _tabIndex = 0),
                  label: Text(
                    '👤 Clients 411 (${store.karniCustomers.length})',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                ChoiceChip(
                  selected: _tabIndex == 1,
                  onSelected: (_) => setState(() => _tabIndex = 1),
                  label: Text(
                    '🏭 Fournisseurs 401 (${store.restoSuppliers.length})',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    onChanged: (v) => setState(() => _search = v),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      hintText: 'Rechercher nom, réf, tél…',
                      isDense: true,
                    ),
                  ),
                ),
                if (widget.onOpenCompensation != null)
                  FilledButton.tonalIcon(
                    onPressed: widget.onOpenCompensation,
                    icon: const Icon(Icons.balance_rounded, size: 17),
                    label: const Text(
                      '⚖️ Compensation 411 ↔ 401',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                DropdownButton<String>(
                  value: _balanceFilter,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'ALL', child: Text('Tous les soldes')),
                    DropdownMenuItem(value: 'DUE', child: Text('Débiteurs (Dû)')),
                    DropdownMenuItem(value: 'ADVANCE', child: Text('Avances / Créditeurs (+)')),
                    DropdownMenuItem(value: 'SETTLED', child: Text('Soldés (0 MRU)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _balanceFilter = v);
                  },
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    if (_tabIndex == 0) {
                      _exportAllClientsCsv(store, filteredClients);
                    } else {
                      _exportAllSuppliersCsv(store, filteredSuppliers);
                    }
                  },
                  icon: const Icon(Icons.table_chart_rounded, size: 16),
                  label: const Text('Excel (CSV)'),
                ),
                FilledButton.icon(
                  onPressed: () {
                    if (_tabIndex == 0) {
                      _exportAllClientsPdf(store, filteredClients);
                    } else {
                      _exportAllSuppliersPdf(store, filteredSuppliers);
                    }
                  },
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text('État PDF A4'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Dense Bureautique Table
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: _tabIndex == 0
                  ? _buildClientsTable(store, p, filteredClients)
                  : _buildSuppliersTable(store, p, filteredSuppliers),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClientsTable(
      PosStore store, PosPalette p, List<KarniCustomer> list) {
    if (list.isEmpty) {
      return Center(
        child: Text(
          'Aucun compte client (411) trouvé.',
          style: TextStyle(color: p.textMuted),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: 46,
          dataRowMaxHeight: 54,
          columnSpacing: 18,
          columns: const [
            DataColumn(label: Text('Compte 411', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Client & Téléphone', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Mode', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Plafond', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
            DataColumn(label: Text('Solde Actuel', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
            DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.w800))),
          ],
          rows: list.map((c) {
            final isPre = c.isPrepaid;
            final net = store.effectiveClientSignedBalanceMru(c);
            final balTxt = store.effectiveClientFormattedBalance(c);
            final balColor = net > 0.01
                ? Colors.teal
                : (net < -0.01 ? Colors.redAccent : Colors.green);
            return DataRow(
              cells: [
                DataCell(Text(
                  c.accountRef.isNotEmpty ? c.accountRef : '411',
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w800,
                      color: p.primary),
                )),
                DataCell(Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      '${c.phone}${c.cardCode.isNotEmpty ? ' · Carte ${c.cardCode}' : ''}',
                      style: TextStyle(color: p.textMuted, fontSize: 11),
                    ),
                  ],
                )),
                DataCell(Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (isPre ? Colors.teal : Colors.blueGrey)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    isPre ? '💳 PRÉPAYÉ' : '📑 POST-PAYÉ (كَرْنَ)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: isPre ? Colors.teal : p.textPrimary,
                    ),
                  ),
                )),
                DataCell(Text(_fmtMoney(c.creditLimitMru))),
                DataCell(Text(
                  balTxt,
                  style: TextStyle(
                      fontWeight: FontWeight.w900, color: balColor),
                )),
                DataCell(Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Relevé Client',
                      icon: Icon(Icons.receipt_long_rounded,
                          size: 19, color: p.primary),
                      onPressed: () => showClientStatementDialog(
                        context,
                        store,
                        clientName: c.name,
                        clientPhone: c.phone,
                        karni: c,
                      ),
                    ),
                    const SizedBox(width: 2),
                    FilledButton.tonalIcon(
                      onPressed: () => setState(() {
                        _selectedClientId = c.id;
                        _detailSubTab = 0;
                      }),
                      icon: const Icon(Icons.menu_book_rounded, size: 15),
                      label: const Text('Grand Livre', style: TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      style: net >= -0.01
                          ? OutlinedButton.styleFrom(
                              foregroundColor: Colors.teal,
                              side: BorderSide(
                                  color: Colors.teal.withValues(alpha: 0.5)),
                            )
                          : null,
                      onPressed: () => _showClientSettlementDialog(store, c),
                      child: Text(
                        net < -0.01 ? '💸 Régler' : '💳 Acompte',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Réajuster le compte',
                      onPressed: () => _showAdjustDialog(
                          store: store, isSupplier: false, client: c),
                      icon: const Icon(Icons.balance_rounded, size: 18),
                    ),
                  ],
                )),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildSuppliersTable(
      PosStore store, PosPalette p, List<RestoSupplier> list) {
    if (list.isEmpty) {
      return Center(
        child: Text(
          'Aucun fournisseur (401) enregistré. Ajoutez-en dans "Fournisseurs & Achats".',
          style: TextStyle(color: p.textMuted),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: 46,
          dataRowMaxHeight: 54,
          columnSpacing: 18,
          columns: const [
            DataColumn(label: Text('Compte 401', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Fournisseur & Catégorie', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Réceptions', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
            DataColumn(label: Text('Total Achats', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
            DataColumn(label: Text('Reste à Payer', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
            DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.w800))),
          ],
          rows: list.map((s) {
            final purchases = _purchasesForSupplier(store, s);
            final totalAch =
                purchases.fold<double>(0.0, (sum, x) => sum + x.totalTtcMru);
            final due = store.effectiveSupplierBalanceDueMru(s);
            final dueColor = due > 0
                ? Colors.redAccent
                : (due < 0 ? Colors.teal : Colors.green);
            return DataRow(
              cells: [
                DataCell(Text(
                  store.supplierAccountRef(s),
                  style: TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w800,
                      color: p.primary),
                )),
                DataCell(Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      '${s.category}${s.phone.isNotEmpty ? ' · ${s.phone}' : ''}',
                      style: TextStyle(color: p.textMuted, fontSize: 11),
                    ),
                  ],
                )),
                DataCell(Text('${purchases.length}')),
                DataCell(Text(_fmtMoney(totalAch))),
                DataCell(Text(
                  due < 0 ? 'Avance ${_fmtMoney(-due)}' : _fmtMoney(due),
                  style: TextStyle(
                      fontWeight: FontWeight.w900, color: dueColor),
                )),
                DataCell(Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Relevé Fournisseur (401)',
                      icon: const Icon(Icons.description_outlined, size: 19),
                      onPressed: () => _showSupplierStatementDialog(store, s),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => setState(() {
                        _selectedSupplierId = s.id;
                        _detailSubTab = 0;
                      }),
                      icon: const Icon(Icons.menu_book_rounded, size: 15),
                      label: const Text('Grand Livre', style: TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      style: due <= 0.01
                          ? OutlinedButton.styleFrom(
                              foregroundColor: Colors.teal,
                              side: BorderSide(
                                  color: Colors.teal.withValues(alpha: 0.5)),
                            )
                          : null,
                      onPressed: () => _showSupplierPaymentDialog(store, s),
                      child: Text(
                        due > 0.01 ? '💸 Payer' : '💳 Avance',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Réajuster le compte',
                      onPressed: () => _showAdjustDialog(
                          store: store, isSupplier: true, supplier: s),
                      icon: const Icon(Icons.balance_rounded, size: 18),
                    ),
                  ],
                )),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Future<void> _showSupplierStatementDialog(
      PosStore store, RestoSupplier s) async {
    final p = FullTekThemes.paletteOf(context);
    final ref = store.supplierAccountRef(s);
    String period = 'ALL'; // ALL | MONTH | 30D | 7D

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final allEntries = _buildSupplierLedger(store, s);
          final now = DateTime.now();
          final entries = allEntries.where((e) {
            if (period == 'MONTH') {
              return e.date.year == now.year && e.date.month == now.month;
            }
            if (period == '30D') {
              return now.difference(e.date).inDays <= 30;
            }
            if (period == '7D') {
              return now.difference(e.date).inDays <= 7;
            }
            return true;
          }).toList();

          final purchases = _purchasesForSupplier(store, s);
          final totalAchats = purchases
              .where((x) => x.totalTtcMru >= 0)
              .fold<double>(0.0, (sum, x) => sum + x.totalTtcMru);
          final totalRetours = purchases
              .where((x) => x.totalTtcMru < 0)
              .fold<double>(0.0, (sum, x) => sum + x.totalTtcMru.abs());
          final totalPaid = entries
              .where((e) => e.debit > 0 && e.type == 'REGLEMENT')
              .fold<double>(0.0, (sum, e) => sum + e.debit);
          final due = store.effectiveSupplierBalanceDueMru(s);
          final runningBalances = <double>[];
          double accBal = 0.0;
          for (final e in entries) {
            accBal += e.credit - e.debit;
            runningBalances.add(accBal);
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.description_rounded, color: p.primary, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Relevé Fournisseur — ${s.name} ($ref)',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            content: SizedBox(
              width: (MediaQuery.of(ctx).size.width * 0.92).clamp(860.0, 1140.0),
              height: 540,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final opt in [
                        ('ALL', 'Tout'),
                        ('MONTH', 'Ce mois'),
                        ('30D', '30 jours'),
                        ('7D', '7 jours'),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2,
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w700)),
                          selected: period == opt.$1,
                          onSelected: (_) => setD(() => period = opt.$1),
                        ),
                      const SizedBox(width: 10),
                      _miniBadge('Achats : ${_fmtMoney(totalAchats)}',
                          Colors.blueGrey),
                      if (totalRetours > 0)
                        _miniBadge('Retours : -${_fmtMoney(totalRetours)}',
                            Colors.deepOrange),
                      _miniBadge(
                          'Payé : ${_fmtMoney(totalPaid)}', Colors.green),
                      _miniBadge(
                        due < 0
                            ? 'Avance : ${_fmtMoney(-due)}'
                            : 'Reste à Payer : ${_fmtMoney(due)}',
                        due > 0 ? Colors.redAccent : Colors.teal,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: entries.isEmpty
                        ? Center(
                            child: Text(
                              'Aucune écriture sur cette période.',
                              style: TextStyle(color: p.textMuted),
                            ),
                          )
                        : Container(
                            decoration: BoxDecoration(
                              border: Border.all(
                                  color: p.border.withValues(alpha: 0.45)),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.vertical,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  headingRowHeight: 38,
                                  dataRowMinHeight: 40,
                                  dataRowMaxHeight: 48,
                                  horizontalMargin: 16,
                                  columnSpacing: 20,
                                  columns: const [
                                    DataColumn(label: Text('Date')),
                                    DataColumn(label: Text('Pièce / Réf')),
                                    DataColumn(label: Text('Libellé')),
                                    DataColumn(
                                        label: Text('Achats (+)'),
                                        numeric: true),
                                    DataColumn(
                                        label: Text('Paiements / Retours (-)'),
                                        numeric: true),
                                    DataColumn(
                                        label: Text('Solde'), numeric: true),
                                    DataColumn(label: Text('Reçu')),
                                  ],
                                  rows: List.generate(entries.length, (idx) {
                                    final e = entries[idx];
                                    final runBal = runningBalances[idx];
                                    return DataRow(cells: [
                                      DataCell(Text(
                                        _fmtDate(e.date),
                                        softWrap: false,
                                        maxLines: 1,
                                        style: const TextStyle(
                                            fontSize: 11.5,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ]),
                                      )),
                                      DataCell(Text(
                                        e.docRef,
                                        softWrap: false,
                                        maxLines: 1,
                                        style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700),
                                      )),
                                      DataCell(ConstrainedBox(
                                        constraints: const BoxConstraints(
                                            minWidth: 220, maxWidth: 340),
                                        child: Text(e.label,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 11.5)),
                                      )),
                                      DataCell(Text(
                                        e.credit > 0
                                            ? _fmtMoney(e.credit)
                                            : '-',
                                        softWrap: false,
                                        maxLines: 1,
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                            fontWeight: e.credit > 0
                                                ? FontWeight.w700
                                                : FontWeight.normal),
                                      )),
                                      DataCell(Text(
                                        e.debit > 0
                                            ? (e.type == 'RETOUR'
                                                ? '-${_fmtMoney(e.debit)}'
                                                : _fmtMoney(e.debit))
                                            : '-',
                                        softWrap: false,
                                        maxLines: 1,
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                            color: e.type == 'RETOUR'
                                                ? Colors.deepOrange
                                                : Colors.green,
                                            fontWeight: e.debit > 0
                                                ? FontWeight.w800
                                                : FontWeight.normal),
                                      )),
                                      DataCell(Text(
                                        _fmtMoney(runBal),
                                        softWrap: false,
                                        maxLines: 1,
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(
                                            fontSize: 11.5,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                            fontWeight: FontWeight.w800),
                                      )),
                                      DataCell(e.settlement != null
                                          ? IconButton(
                                              tooltip:
                                                  'Imprimer Bon de Décaissement A4',
                                              icon: const Icon(
                                                  Icons.print_rounded,
                                                  size: 16),
                                              onPressed: () =>
                                                  _printSettlementReceiptA4OrA5(
                                                store,
                                                e.settlement!,
                                                newBalanceMru: runBal,
                                              ),
                                            )
                                        : const Text('-',
                                            style: TextStyle(fontSize: 11))),
                                  ]);
                                }),
                                ),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton.icon(
                onPressed: () => _exportSingleLedgerCsv(
                  tierRef: ref,
                  tierName: s.name,
                  lines: entries,
                  filename: 'Releve_Fournisseur_${ref}_${s.name.replaceAll(' ', '_')}.csv',
                  isSupplier: true,
                ),
                icon: const Icon(Icons.table_chart_outlined, size: 16),
                label: const Text('Excel (CSV)'),
              ),
              OutlinedButton.icon(
                onPressed: () => _exportSingleLedgerPdf(
                  store: store,
                  tierRef: ref,
                  tierName: s.name,
                  tierSubtitle:
                      '${s.category}${s.phone.isNotEmpty ? ' · Tél: ${s.phone}' : ''}${s.nif.isNotEmpty ? ' · NIF: ${s.nif}' : ''}',
                  currentBalanceMru: due,
                  lines: entries,
                  isSupplier: true,
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                label: const Text('Imprimer Relevé PDF (A4)'),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _showSupplierPaymentDialog(store, s);
                },
                icon: const Icon(Icons.payments_rounded, size: 16),
                label: const Text('💸 Payer + Bon'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _miniBadge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(
          text,
          style: TextStyle(
              fontSize: 11.5, fontWeight: FontWeight.w800, color: color),
        ),
      );

  // ── Detail View : 1 Client (411) ────────────────────────────────────────────

  Widget _buildClientDetailView(
      PosStore store, PosPalette p, KarniCustomer c) {
    final ledger = _buildClientLedger(store, c);
    final orders = _ordersForClient(store, c);
    final invoices = _invoicesForClient(store, c);
    final totalDebit = ledger.fold<double>(0.0, (s, l) => s + l.debit);
    final totalCredit = ledger.fold<double>(0.0, (s, l) => s + l.credit);
    final curBal = c.netSignedBalanceMru;
    final ref = c.accountRef.isNotEmpty ? c.accountRef : '411';

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => setState(() => _selectedClientId = null),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Tous les Comptes'),
              ),
              Text(
                '$ref · ${c.name}',
                style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w900),
              ),
              Text(
                '${c.isPrepaid ? '💳 PRÉPAYÉ' : '📑 POST-PAYÉ (كَرْنَ)'} · ${c.phone}',
                style: TextStyle(color: p.textMuted, fontSize: 12),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: () => _showClientSettlementDialog(store, c),
                icon: const Icon(Icons.payments_rounded, size: 16),
                label: Text(c.isPrepaid ? 'Recharger' : 'Encaisser'),
              ),
              OutlinedButton.icon(
                onPressed: () => _showAdjustDialog(
                    store: store, isSupplier: false, client: c),
                icon: const Icon(Icons.balance_rounded, size: 16),
                label: const Text('Réajuster'),
              ),
              OutlinedButton.icon(
                onPressed: () => _exportSingleLedgerCsv(
                  filename: 'Releve_${ref}_${c.name.replaceAll(' ', '_')}.csv',
                  tierRef: ref,
                  tierName: c.name,
                  lines: ledger,
                  isSupplier: false,
                ),
                icon: const Icon(Icons.table_chart_rounded, size: 16),
                label: const Text('Excel'),
              ),
              OutlinedButton.icon(
                onPressed: () => _exportSingleLedgerPdf(
                  store: store,
                  tierRef: ref,
                  tierName: c.name,
                  tierSubtitle:
                      '${c.isPrepaid ? 'Client Prépayé' : 'Client Post-Payé (كَرْنَ)'} · Tél: ${c.phone}',
                  currentBalanceMru: curBal,
                  lines: ledger,
                  isSupplier: false,
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                label: const Text('Relevé PDF'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  final sb = StringBuffer()
                    ..writeln('📑 *Relevé Client ($ref) — ${c.name}*')
                    ..writeln('🏢 ${store.tenantName}')
                    ..writeln('')
                    ..writeln('• Total Débit (Achats) : ${_fmtMoney(totalDebit)}')
                    ..writeln('• Total Crédit (Règlements) : ${_fmtMoney(totalCredit)}')
                    ..writeln('• *Solde Actuel : ${c.formattedSignedBalance}*');
                  final digits = c.phone.replaceAll(RegExp(r'[^0-9]'), '');
                  final fullPhone = digits.length == 8 ? '222$digits' : digits;
                  final url = fullPhone.isNotEmpty
                      ? 'https://wa.me/$fullPhone?text=${Uri.encodeComponent(sb.toString())}'
                      : 'https://wa.me/?text=${Uri.encodeComponent(sb.toString())}';
                  openExternalUrl(url);
                },
                icon: const Icon(Icons.share_rounded, size: 16),
                label: const Text('WhatsApp'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _kpiCard(p, 'Total Achats / Débit', _fmtMoney(totalDebit),
                  Colors.blue, Icons.shopping_cart_outlined),
              const SizedBox(width: 10),
              _kpiCard(p, 'Total Règlements / Crédit', _fmtMoney(totalCredit),
                  Colors.green, Icons.check_circle_outline),
              const SizedBox(width: 10),
              _kpiCard(
                  p,
                  curBal > 0.01
                      ? 'Solde Actuel (Avance Client +)'
                      : (curBal < -0.01
                          ? 'Solde Actuel (Reste Dû -)'
                          : 'Compte Client Soldé'),
                  c.formattedSignedBalance,
                  curBal > 0.01
                      ? Colors.teal
                      : (curBal < -0.01 ? Colors.redAccent : Colors.green),
                  Icons.account_balance_wallet_outlined),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                selected: _detailSubTab == 0,
                onSelected: (_) => setState(() => _detailSubTab = 0),
                label: Text('📒 Grand Livre (${ledger.length})'),
              ),
              ChoiceChip(
                selected: _detailSubTab == 1,
                onSelected: (_) => setState(() => _detailSubTab = 1),
                label: Text(
                    '🧾 Tickets & Factures (${orders.length + invoices.length})'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: _detailSubTab == 0
                  ? _buildLedgerTable(store, p, ledger, isSupplier: false)
                  : ListView(
                      padding: const EdgeInsets.all(10),
                      children: [
                        if (orders.isEmpty && invoices.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: Center(
                              child: Text('Aucune facture ou ticket lié.',
                                  style: TextStyle(color: p.textMuted)),
                            ),
                          ),
                        ...orders.map((o) => ExpansionTile(
                              title: Text(
                                '${o.ticketNumber} · ${_fmtMoney(o.netTotal)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 13),
                              ),
                              subtitle: Text(
                                '${_fmtDate((o.paidAt ?? o.createdAt).toLocal())} · ${o.items.length} articles · Caissier: ${o.cashierName ?? o.staffName}',
                                style: TextStyle(
                                    color: p.textMuted, fontSize: 11),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    onPressed: () =>
                                        _printClientOrderA4OrA5(store, c, o,
                                            isA5: false),
                                    child: const Text('🖨️ A4',
                                        style: TextStyle(fontSize: 11)),
                                  ),
                                  const SizedBox(width: 4),
                                  OutlinedButton(
                                    onPressed: () =>
                                        _printClientOrderA4OrA5(store, c, o,
                                            isA5: true),
                                    child: const Text('A5',
                                        style: TextStyle(fontSize: 11)),
                                  ),
                                ],
                              ),
                              children: o.items
                                  .map((it) => ListTile(
                                        dense: true,
                                        title: Text(
                                            '${it.quantity}x ${it.item.nameFr}'),
                                        trailing: Text(_fmtMoney(it.lineTotal)),
                                      ))
                                  .toList(),
                            )),
                        ...invoices.map((inv) => ExpansionTile(
                              title: Text(
                                '${inv.docNumber} (B2B) · ${_fmtMoney(inv.totalTtcMru)} · ${inv.status}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 13),
                              ),
                              subtitle: Text(
                                '${inv.docDate} · Payé: ${_fmtMoney(inv.paidMru)} · Reste: ${_fmtMoney(inv.remainingMru)}',
                                style: TextStyle(
                                    color: p.textMuted, fontSize: 11),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    onPressed: () => _printB2bInvoiceA4OrA5(
                                        store, inv,
                                        isA5: false),
                                    child: const Text('🖨️ A4',
                                        style: TextStyle(fontSize: 11)),
                                  ),
                                  const SizedBox(width: 4),
                                  OutlinedButton(
                                    onPressed: () => _printB2bInvoiceA4OrA5(
                                        store, inv,
                                        isA5: true),
                                    child: const Text('A5',
                                        style: TextStyle(fontSize: 11)),
                                  ),
                                ],
                              ),
                              children: inv.items
                                  .map((it) => ListTile(
                                        dense: true,
                                        title: Text(
                                            '${it.qty.toStringAsFixed(1)}x ${it.label}'),
                                        trailing:
                                            Text(_fmtMoney(it.lineTotalMru)),
                                      ))
                                  .toList(),
                            )),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Detail View : 1 Fournisseur (401) ───────────────────────────────────────

  Widget _buildSupplierDetailView(
      PosStore store, PosPalette p, RestoSupplier s) {
    final ledger = _buildSupplierLedger(store, s);
    final purchases = _purchasesForSupplier(store, s);
    final totalAch =
        purchases.fold<double>(0.0, (sum, x) => sum + x.totalTtcMru);
    final totalPaid = ledger.fold<double>(0.0, (sum, l) => sum + l.debit);
    final due = store.effectiveSupplierBalanceDueMru(s);
    final ref = store.supplierAccountRef(s);
    final totalStockLines =
        purchases.fold<int>(0, (sum, ach) => sum + ach.items.length);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => setState(() => _selectedSupplierId = null),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Tous les Comptes'),
              ),
              Text(
                '$ref · ${s.name}',
                style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w900),
              ),
              Text(
                '${s.category}${s.phone.isNotEmpty ? ' · ${s.phone}' : ''}${s.nif.isNotEmpty ? ' · NIF ${s.nif}' : ''}',
                style: TextStyle(color: p.textMuted, fontSize: 12),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: () => _showSupplierPaymentDialog(store, s),
                icon: const Icon(Icons.payments_rounded, size: 16),
                label: const Text('Payer Fournisseur'),
              ),
              OutlinedButton.icon(
                onPressed: () => _showAdjustDialog(
                    store: store, isSupplier: true, supplier: s),
                icon: const Icon(Icons.balance_rounded, size: 16),
                label: const Text('Réajuster'),
              ),
              OutlinedButton.icon(
                onPressed: () => _exportSingleLedgerCsv(
                  filename: 'Releve_${ref}_${s.name.replaceAll(' ', '_')}.csv',
                  tierRef: ref,
                  tierName: s.name,
                  lines: ledger,
                  isSupplier: true,
                ),
                icon: const Icon(Icons.table_chart_rounded, size: 16),
                label: const Text('Excel'),
              ),
              OutlinedButton.icon(
                onPressed: () => _exportSingleLedgerPdf(
                  store: store,
                  tierRef: ref,
                  tierName: s.name,
                  tierSubtitle:
                      'Fournisseur ${s.category} · Tél: ${s.phone}${s.nif.isNotEmpty ? ' · NIF: ${s.nif}' : ''}',
                  currentBalanceMru: due,
                  lines: ledger,
                  isSupplier: true,
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                label: const Text('Relevé PDF'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  final sb = StringBuffer()
                    ..writeln('📑 *Relevé Fournisseur ($ref) — ${s.name}*')
                    ..writeln('🏢 ${store.tenantName}')
                    ..writeln('')
                    ..writeln('• Total Achats : ${_fmtMoney(totalAch)}')
                    ..writeln('• Total Payé : ${_fmtMoney(totalPaid)}')
                    ..writeln('• *Solde Dû : ${_fmtMoney(due)}*');
                  final digits = s.phone.replaceAll(RegExp(r'[^0-9]'), '');
                  final fullPhone = digits.length == 8 ? '222$digits' : digits;
                  final url = fullPhone.isNotEmpty
                      ? 'https://wa.me/$fullPhone?text=${Uri.encodeComponent(sb.toString())}'
                      : 'https://wa.me/?text=${Uri.encodeComponent(sb.toString())}';
                  openExternalUrl(url);
                },
                icon: const Icon(Icons.share_rounded, size: 16),
                label: const Text('WhatsApp'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _kpiCard(p, 'Total Réceptions / Achats', _fmtMoney(totalAch),
                  Colors.blue, Icons.inventory_2_outlined),
              const SizedBox(width: 10),
              _kpiCard(p, 'Total Payé / Avoirs', _fmtMoney(totalPaid),
                  Colors.green, Icons.check_circle_outline),
              const SizedBox(width: 10),
              _kpiCard(
                  p,
                  'Reste à Payer (401)',
                  due < 0 ? 'Avance ${_fmtMoney(-due)}' : _fmtMoney(due),
                  due > 0 ? Colors.redAccent : Colors.teal,
                  Icons.account_balance_wallet_outlined),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                selected: _detailSubTab == 0,
                onSelected: (_) => setState(() => _detailSubTab = 0),
                label: Text('📒 Grand Livre (${ledger.length})'),
              ),
              ChoiceChip(
                selected: _detailSubTab == 1,
                onSelected: (_) => setState(() => _detailSubTab = 1),
                label: Text('📦 Réceptions BL (${purchases.length})'),
              ),
              ChoiceChip(
                selected: _detailSubTab == 2,
                onSelected: (_) => setState(() => _detailSubTab = 2),
                label: Text('📊 Entrées Stock Articles ($totalStockLines)'),
              ),
              if (_detailSubTab == 2) ...[
                OutlinedButton.icon(
                  onPressed: () =>
                      _exportSupplierStockEntriesCsv(store, s, purchases),
                  icon: const Icon(Icons.table_chart_rounded, size: 15),
                  label: const Text('Excel Entrées Stock'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      _exportSupplierStockEntriesPdf(store, s, purchases),
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                  label: const Text('PDF Entrées Stock'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: _detailSubTab == 0
                  ? _buildLedgerTable(store, p, ledger, isSupplier: true)
                  : _detailSubTab == 1
                      ? ListView(
                          padding: const EdgeInsets.all(10),
                          children: [
                            if (purchases.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(20),
                                child: Center(
                                  child: Text(
                                    'Aucune réception d\'achat enregistrée pour ce fournisseur.',
                                    style: TextStyle(color: p.textMuted),
                                  ),
                                ),
                              ),
                            ...purchases.map((ach) => ExpansionTile(
                                  title: Text(
                                    '${ach.docNumber.isNotEmpty ? ach.docNumber : 'ACH-${ach.id}'} · ${_fmtMoney(ach.totalTtcMru)} · ${ach.status}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13),
                                  ),
                                  subtitle: Text(
                                    'Date: ${ach.docDate} · Payé: ${_fmtMoney(ach.paidMru)} · Reste: ${_fmtMoney(ach.remainingMru)}${ach.notes.isNotEmpty ? ' · ${ach.notes}' : ''}',
                                    style: TextStyle(
                                        color: p.textMuted, fontSize: 11),
                                  ),
                                  trailing: OutlinedButton(
                                    onPressed: () => _printSupplierPurchaseA4(
                                        store, s, ach),
                                    child: const Text('🖨️ Bon Stock A4',
                                        style: TextStyle(fontSize: 11)),
                                  ),
                                  children: [
                                    ...ach.items.map((it) => ListTile(
                                          dense: true,
                                          title: Text(
                                              '${it.qty.toStringAsFixed(2)} ${it.unit} × ${it.name}'),
                                          subtitle: Text(
                                              'PU: ${_fmtMoney(it.unitCostMru)}'),
                                          trailing:
                                              Text(_fmtMoney(it.lineTotalMru)),
                                        )),
                                    if (ach.remainingMru > 0)
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            16, 4, 16, 10),
                                        child: Align(
                                          alignment: Alignment.centerRight,
                                          child: FilledButton.tonalIcon(
                                            onPressed: () async {
                                              final err =
                                                  await store.payRestoPurchase(
                                                      ach.id, ach.remainingMru,
                                                      payMethod:
                                                          'Caisse Centrale');
                                              _toast(err ??
                                                  '✅ Réception ${ach.docNumber} soldée.');
                                            },
                                            icon: const Icon(
                                                Icons.check_rounded,
                                                size: 16),
                                            label: Text(
                                                'Solder cette réception (${_fmtMoney(ach.remainingMru)})'),
                                          ),
                                        ),
                                      ),
                                  ],
                                )),
                          ],
                        )
                      : _buildSupplierStockEntriesTable(p, purchases),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSupplierStockEntriesTable(
      PosPalette p, List<RestoPurchase> purchases) {
    final rows = <DataRow>[];
    for (final ach in purchases) {
      final doc = ach.docNumber.isNotEmpty ? ach.docNumber : 'ACH-${ach.id}';
      for (final it in ach.items) {
        rows.add(DataRow(cells: [
          DataCell(Text(ach.docDate, style: const TextStyle(fontSize: 12))),
          DataCell(Text(doc,
              style: const TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  fontSize: 12))),
          DataCell(Text(it.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
          DataCell(Text('${it.qty.toStringAsFixed(2)} ${it.unit}',
              style: const TextStyle(fontSize: 12))),
          DataCell(Text(_fmtMoney(it.unitCostMru),
              style: const TextStyle(fontSize: 12))),
          DataCell(Text(_fmtMoney(it.lineTotalMru),
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: p.primary,
                  fontSize: 12))),
        ]));
      }
    }
    if (rows.isEmpty) {
      return Center(
        child: Text(
          'Aucune ligne d\'entrée en stock trouvée pour ce fournisseur.',
          style: TextStyle(color: p.textMuted),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 38,
          dataRowMinHeight: 40,
          dataRowMaxHeight: 46,
          columnSpacing: 18,
          columns: const [
            DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('N° BL / Achat', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Article entré en stock', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Quantité', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
            DataColumn(label: Text('PU Achat', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
            DataColumn(label: Text('Total Ligne', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
          ],
          rows: rows,
        ),
      ),
    );
  }

  Color _ledgerTypeColor(String type) {
    final t = type.toUpperCase();
    if (t.contains('REAJUST') || t.contains('AJUST')) {
      return const Color(0xFF8B5CF6);
    }
    if (t.contains('COMPENS')) return const Color(0xFF14B8A6);
    if (t.contains('AVOIR') || t.contains('RETOUR')) {
      return const Color(0xFFEF4444);
    }
    if (t.contains('REGLEMENT') || t.contains('PAIEMENT') || t.contains('ACOMPTE')) {
      return const Color(0xFF10B981);
    }
    return const Color(0xFF0EA5E9);
  }

  bool _matchesLedgerPeriod(DateTime dt, String period) {
    if (period == 'ALL') return true;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    switch (period) {
      case 'TODAY':
        return d == today;
      case 'WEEK':
        return !d.isBefore(today.subtract(const Duration(days: 6)));
      case 'MONTH':
        return d.year == now.year && d.month == now.month;
      case 'YEAR':
        return d.year == now.year;
      default:
        return true;
    }
  }

  bool _matchesLedgerType(_LedgerLine l, String filter) {
    if (filter == 'ALL') return true;
    final t = l.type.toUpperCase();
    switch (filter) {
      case 'REGLEMENT':
        return t.contains('REGLEMENT') ||
            t.contains('PAIEMENT') ||
            t.contains('ACOMPTE');
      case 'REAJUSTEMENT':
        return t.contains('REAJUST') || t.contains('AJUST');
      case 'COMPENSATION':
        return t.contains('COMPENS');
      case 'AVOIR':
        return t.contains('AVOIR') || t.contains('RETOUR');
      case 'FACTURE':
        return !t.contains('REGLEMENT') &&
            !t.contains('PAIEMENT') &&
            !t.contains('ACOMPTE') &&
            !t.contains('REAJUST') &&
            !t.contains('AJUST') &&
            !t.contains('COMPENS') &&
            !t.contains('AVOIR') &&
            !t.contains('RETOUR');
      default:
        return true;
    }
  }

  Widget _buildLedgerTable(PosStore store, PosPalette p, List<_LedgerLine> lines,
      {required bool isSupplier}) {
    if (lines.isEmpty) {
      return Center(
        child: Text(
          'Aucune écriture dans le grand livre de ce tiers.',
          style: TextStyle(color: p.textMuted),
        ),
      );
    }
    // Compute true running balance on full chronological ledger first
    final runningMap = <_LedgerLine, double>{};
    double acc = 0;
    for (final l in lines) {
      acc += l.credit - l.debit;
      runningMap[l] = acc;
    }
    final filtered = lines
        .where((l) =>
            _matchesLedgerType(l, _ledgerTypeFilter) &&
            _matchesLedgerPeriod(l.date.toLocal(), _ledgerPeriodFilter))
        .toList();
    final sumDebit = filtered.fold<double>(0, (s, l) => s + l.debit);
    final sumCredit = filtered.fold<double>(0, (s, l) => s + l.credit);

    final rows = <DataRow>[];
    for (final l in filtered) {
      final running = runningMap[l] ?? 0;
      final typeColor = _ledgerTypeColor(l.type);
      rows.add(DataRow(cells: [
        DataCell(Text(_fmtDate(l.date), style: const TextStyle(fontSize: 12))),
        DataCell(Text(l.docRef,
            style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
                fontSize: 12))),
        DataCell(Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: typeColor.withValues(alpha: 0.16),
            border: Border.all(color: typeColor.withValues(alpha: 0.55)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(l.type,
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: typeColor)),
        )),
        DataCell(ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Text(l.label,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12)),
        )),
        DataCell(Text(l.method, style: const TextStyle(fontSize: 12))),
        DataCell(Text(
          l.debit > 0 ? _fmtMoney(l.debit) : '—',
          style: const TextStyle(fontSize: 12),
        )),
        DataCell(Text(
          l.credit > 0 ? _fmtMoney(l.credit) : '—',
          style: const TextStyle(fontSize: 12),
        )),
        DataCell(Text(
          '${running > 0 && !isSupplier ? '+' : ''}${_fmtMoney(running)}',
          style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 12,
              color: running < 0
                  ? Colors.redAccent
                  : (running > 0 && isSupplier
                      ? Colors.amber.shade700
                      : Colors.green)),
        )),
        DataCell(l.settlement != null
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Imprimer Reçu A4',
                    onPressed: () => _printSettlementReceiptA4OrA5(
                        store, l.settlement!,
                        isA5: false),
                    icon: const Icon(Icons.print_rounded, size: 17),
                  ),
                  TextButton(
                    onPressed: () => _printSettlementReceiptA4OrA5(
                        store, l.settlement!,
                        isA5: true),
                    child: const Text('A5', style: TextStyle(fontSize: 11)),
                  ),
                ],
              )
            : const Text('—')),
      ]));
    }

    final typeOptions = [
      ('ALL', 'Tous (${lines.length})', p.primary),
      (
        'FACTURE',
        isSupplier ? '📦 Achats / Réceptions' : '🧾 Factures / Ventes',
        const Color(0xFF0EA5E9),
      ),
      ('REGLEMENT', '💳 Règlements', const Color(0xFF10B981)),
      ('REAJUSTEMENT', '⚖️ Réajustements', const Color(0xFF8B5CF6)),
      ('COMPENSATION', '🔄 Compensations', const Color(0xFF14B8A6)),
      ('AVOIR', '↩️ Avoirs / Retours', const Color(0xFFEF4444)),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: p.bg.withValues(alpha: 0.45),
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Wrap(
            spacing: 7,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final opt in typeOptions)
                ChoiceChip(
                  selected: _ledgerTypeFilter == opt.$1,
                  selectedColor: opt.$3.withValues(alpha: 0.22),
                  backgroundColor: opt.$3.withValues(alpha: 0.07),
                  side: BorderSide(
                    color: _ledgerTypeFilter == opt.$1
                        ? opt.$3
                        : opt.$3.withValues(alpha: 0.35),
                    width: _ledgerTypeFilter == opt.$1 ? 1.5 : 1,
                  ),
                  checkmarkColor: opt.$3,
                  label: Text(
                    opt.$2,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: _ledgerTypeFilter == opt.$1
                          ? opt.$3
                          : p.textPrimary,
                    ),
                  ),
                  onSelected: (_) =>
                      setState(() => _ledgerTypeFilter = opt.$1),
                ),
              DropdownButton<String>(
                value: _ledgerPeriodFilter,
                underline: const SizedBox.shrink(),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary),
                items: const [
                  DropdownMenuItem(value: 'TODAY', child: Text("📅 Aujourd'hui")),
                  DropdownMenuItem(value: 'WEEK', child: Text('📅 7 jours')),
                  DropdownMenuItem(value: 'MONTH', child: Text('📅 Ce mois')),
                  DropdownMenuItem(value: 'YEAR', child: Text('📅 Cette année')),
                  DropdownMenuItem(value: 'ALL', child: Text('📅 Toutes dates')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _ledgerPeriodFilter = v);
                },
              ),
              _miniBadge('${filtered.length} écriture(s)', p.primary),
              _miniBadge('Débit : ${_fmtMoney(sumDebit)}', Colors.deepOrange),
              _miniBadge('Crédit : ${_fmtMoney(sumCredit)}', Colors.green),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    'Aucune écriture ne correspond à ces filtres.',
                    style: TextStyle(color: p.textMuted),
                  ),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.vertical,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      headingRowHeight: 38,
                      dataRowMinHeight: 42,
                      dataRowMaxHeight: 48,
                      columnSpacing: 14,
                      columns: const [
                        DataColumn(
                            label: Text('Date',
                                style: TextStyle(fontWeight: FontWeight.w800))),
                        DataColumn(
                            label: Text('N° Pièce',
                                style: TextStyle(fontWeight: FontWeight.w800))),
                        DataColumn(
                            label: Text('Type',
                                style: TextStyle(fontWeight: FontWeight.w800))),
                        DataColumn(
                            label: Text('Libellé',
                                style: TextStyle(fontWeight: FontWeight.w800))),
                        DataColumn(
                            label: Text('Mode',
                                style: TextStyle(fontWeight: FontWeight.w800))),
                        DataColumn(
                            label: Text('Débit',
                                style: TextStyle(fontWeight: FontWeight.w800)),
                            numeric: true),
                        DataColumn(
                            label: Text('Crédit',
                                style: TextStyle(fontWeight: FontWeight.w800)),
                            numeric: true),
                        DataColumn(
                            label: Text('Solde',
                                style: TextStyle(fontWeight: FontWeight.w800)),
                            numeric: true),
                        DataColumn(
                            label: Text('Reçu A4/A5',
                                style: TextStyle(fontWeight: FontWeight.w800))),
                      ],
                      rows: rows.reversed.toList(),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
