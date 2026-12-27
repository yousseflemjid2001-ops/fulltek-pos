import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _ChartAccount {
  final String code;
  final String label;
  final int accountClass; // 1..7
  final bool custom;

  const _ChartAccount({
    required this.code,
    required this.label,
    required this.accountClass,
    this.custom = false,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'label': label,
        'accountClass': accountClass,
        'custom': custom,
      };

  factory _ChartAccount.fromJson(Map<String, dynamic> m) => _ChartAccount(
        code: '${m['code'] ?? ''}',
        label: '${m['label'] ?? ''}',
        accountClass: ((m['accountClass'] ?? 6) as num).toInt().clamp(1, 7),
        custom: m['custom'] == true,
      );
}

class _JournalLine {
  final String id;
  final String date; // YYYY-MM-DD
  final String journal; // VT | AC | CH | TR | PA | OD
  final String ref;
  final String accountCode;
  final String accountLabel;
  final String description;
  final double debit;
  final double credit;
  final bool isManual;

  const _JournalLine({
    required this.id,
    required this.date,
    required this.journal,
    required this.ref,
    required this.accountCode,
    required this.accountLabel,
    required this.description,
    this.debit = 0,
    this.credit = 0,
    this.isManual = false,
  });
}

class _ManualOdEntry {
  final String id;
  final String date;
  final String journal;
  final String ref;
  final String debitAccount;
  final String creditAccount;
  final String description;
  final double amountMru;

  const _ManualOdEntry({
    required this.id,
    required this.date,
    required this.journal,
    required this.ref,
    required this.debitAccount,
    required this.creditAccount,
    required this.description,
    required this.amountMru,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'journal': journal,
        'ref': ref,
        'debitAccount': debitAccount,
        'creditAccount': creditAccount,
        'description': description,
        'amountMru': amountMru,
      };

  factory _ManualOdEntry.fromJson(Map<String, dynamic> m) => _ManualOdEntry(
        id: '${m['id'] ?? ''}',
        date: '${m['date'] ?? ''}',
        journal: '${m['journal'] ?? 'OD'}',
        ref: '${m['ref'] ?? ''}',
        debitAccount: '${m['debitAccount'] ?? '560'}',
        creditAccount: '${m['creditAccount'] ?? '100'}',
        description: '${m['description'] ?? ''}',
        amountMru: ((m['amountMru'] ?? 0) as num).toDouble(),
      );
}

class _BalanceRow {
  final String code;
  final String label;
  double totalDebit = 0;
  double totalCredit = 0;

  _BalanceRow(this.code, this.label);

  double get soldeDebiteur =>
      totalDebit > totalCredit ? totalDebit - totalCredit : 0;
  double get soldeCrediteur =>
      totalCredit > totalDebit ? totalCredit - totalDebit : 0;
}

class _StandardCodes {
  final String id; // PCM | SYSCOHADA | PCG
  final String label;
  final String capital;
  final String resultat;
  final String immob;
  final String amort;
  final String stock;
  final String fournisseur;
  final String client;
  final String personnel;
  final String tvaColl;
  final String tvaDed;
  final String etatImpots;
  final String banque;
  final String caisse;
  final String achats;
  final String eauElec;
  final String loyer;
  final String entretien;
  final String transport;
  final String fraisBanque;
  final String autresCharges;
  final String salaires;
  final String impotsCharge;
  final String dotAmort;
  final String ventesPos;
  final String ventesB2b;
  final String produitsAnnexes;

  const _StandardCodes({
    required this.id,
    required this.label,
    required this.capital,
    required this.resultat,
    required this.immob,
    required this.amort,
    required this.stock,
    required this.fournisseur,
    required this.client,
    required this.personnel,
    required this.tvaColl,
    required this.tvaDed,
    required this.etatImpots,
    required this.banque,
    required this.caisse,
    required this.achats,
    required this.eauElec,
    required this.loyer,
    required this.entretien,
    required this.transport,
    required this.fraisBanque,
    required this.autresCharges,
    required this.salaires,
    required this.impotsCharge,
    required this.dotAmort,
    required this.ventesPos,
    required this.ventesB2b,
    required this.produitsAnnexes,
  });
}

/// Suite Comptable Complète — Plan Comptable Mauritanien (PCM Officiel par défaut) + SYSCOHADA + PCG :
/// Bilan Actif/Passif, Compte de Résultat + SIG + TVA DGI 16%, Journal Partie Double + OD Manuelles,
/// Balance Générale 6 colonnes, Grand Livre par compte & Plan Comptable personnalisable.
class AccountingSuitePanel extends StatefulWidget {
  final PosStore store;
  final int mode; // 0: Compte de Résultat & TVA, 1: Bilan, 2: Journal & OD, 3: Balance, 4: Grand Livre & Plan Comptable

  const AccountingSuitePanel({
    super.key,
    required this.store,
    required this.mode,
  });

  @override
  State<AccountingSuitePanel> createState() => _AccountingSuitePanelState();
}

class _AccountingSuitePanelState extends State<AccountingSuitePanel> {
  static const _pcmStd = _StandardCodes(
    id: 'PCM',
    label: '🇲🇷 PCM Mauritanie (Officiel)',
    capital: '100',
    resultat: '130',
    immob: '214',
    amort: '281',
    stock: '300',
    fournisseur: '400',
    client: '410',
    personnel: '420',
    tvaColl: '443',
    tvaDed: '444',
    etatImpots: '447',
    banque: '550',
    caisse: '560',
    achats: '600',
    eauElec: '605',
    loyer: '612',
    entretien: '614',
    transport: '620',
    fraisBanque: '670',
    autresCharges: '628',
    salaires: '640',
    impotsCharge: '660',
    dotAmort: '681',
    ventesPos: '700',
    ventesB2b: '701',
    produitsAnnexes: '706',
  );

  static const _syscohadaStd = _StandardCodes(
    id: 'SYSCOHADA',
    label: '🌍 SYSCOHADA (OHADA)',
    capital: '101',
    resultat: '131',
    immob: '241',
    amort: '284',
    stock: '311',
    fournisseur: '401',
    client: '411',
    personnel: '422',
    tvaColl: '443',
    tvaDed: '445',
    etatImpots: '447',
    banque: '521',
    caisse: '571',
    achats: '601',
    eauElec: '605',
    loyer: '622',
    entretien: '624',
    transport: '618',
    fraisBanque: '631',
    autresCharges: '638',
    salaires: '661',
    impotsCharge: '641',
    dotAmort: '681',
    ventesPos: '701',
    ventesB2b: '706',
    produitsAnnexes: '707',
  );

  static const _pcgStd = _StandardCodes(
    id: 'PCG',
    label: '🇫🇷 PCG International',
    capital: '101',
    resultat: '120',
    immob: '215',
    amort: '281',
    stock: '370',
    fournisseur: '401',
    client: '411',
    personnel: '421',
    tvaColl: '4455',
    tvaDed: '4456',
    etatImpots: '447',
    banque: '512',
    caisse: '530',
    achats: '601',
    eauElec: '606',
    loyer: '613',
    entretien: '615',
    transport: '624',
    fraisBanque: '627',
    autresCharges: '628',
    salaires: '641',
    impotsCharge: '635',
    dotAmort: '681',
    ventesPos: '701',
    ventesB2b: '706',
    produitsAnnexes: '708',
  );

  /// Plan Comptable Mauritanien Officiel (PCM) — Classes 1 à 7
  static const List<_ChartAccount> _pcmCoa = [
    // Classe 1 — Capitaux Permanents
    _ChartAccount(code: '100', label: 'Capital Social / Individuel', accountClass: 1),
    _ChartAccount(code: '108', label: 'Compte de l\'Exploitant', accountClass: 1),
    _ChartAccount(code: '110', label: 'Réserves Légales & Statutaires', accountClass: 1),
    _ChartAccount(code: '120', label: 'Report à Nouveau', accountClass: 1),
    _ChartAccount(code: '130', label: 'Résultat Net (Bénéfice)', accountClass: 1),
    _ChartAccount(code: '139', label: 'Résultat Net (Perte)', accountClass: 1),
    _ChartAccount(code: '162', label: 'Emprunts Établissements de Crédit', accountClass: 1),
    // Classe 2 — Valeurs Immobilisées
    _ChartAccount(code: '205', label: 'Valeurs Incorporelles (Fonds, Logiciels)', accountClass: 2),
    _ChartAccount(code: '212', label: 'Constructions & Aménagements', accountClass: 2),
    _ChartAccount(code: '214', label: 'Matériel & Outillage (Cuisine / POS)', accountClass: 2),
    _ChartAccount(code: '215', label: 'Matériel de Transport & Livraison', accountClass: 2),
    _ChartAccount(code: '218', label: 'Mobilier & Matériel de Bureau', accountClass: 2),
    _ChartAccount(code: '281', label: 'Amortissements des Immobilisations', accountClass: 2),
    // Classe 3 — Stocks
    _ChartAccount(code: '300', label: 'Stocks de Marchandises', accountClass: 3),
    _ChartAccount(code: '310', label: 'Matières Premières & Approvisionnements', accountClass: 3),
    _ChartAccount(code: '320', label: 'Stocks d\'Emballages', accountClass: 3),
    // Classe 4 — Comptes de Tiers
    _ChartAccount(code: '400', label: 'Fournisseurs Ordinaires', accountClass: 4),
    _ChartAccount(code: '409', label: 'Fournisseurs — Avances & Acomptes', accountClass: 4),
    _ChartAccount(code: '410', label: 'Clients Ordinaires (Karni & B2B)', accountClass: 4),
    _ChartAccount(code: '419', label: 'Clients — Avances & Acomptes Reçus', accountClass: 4),
    _ChartAccount(code: '420', label: 'Personnel — Rémunérations & Avances', accountClass: 4),
    _ChartAccount(code: '430', label: 'CNSS & Organismes Sociaux', accountClass: 4),
    _ChartAccount(code: '443', label: 'État — TVA Collectée / Facturée (16%)', accountClass: 4),
    _ChartAccount(code: '444', label: 'État — TVA Déductible / Récupérable', accountClass: 4),
    _ChartAccount(code: '447', label: 'État — Impôts, Patente & Taxes à Payer', accountClass: 4),
    _ChartAccount(code: '450', label: 'Comptes Courants Associés', accountClass: 4),
    // Classe 5 — Comptes Financiers (Trésorerie)
    _ChartAccount(code: '550', label: 'Banques & Wallets (Bankily, Masrivi, Sedad)', accountClass: 5),
    _ChartAccount(code: '554', label: 'Chèques Postaux / Trésor', accountClass: 5),
    _ChartAccount(code: '560', label: 'Caisse Siège (Espèces)', accountClass: 5),
    _ChartAccount(code: '570', label: 'Régies d\'Avances & Accréditifs', accountClass: 5),
    // Classe 6 — Charges par Nature
    _ChartAccount(code: '600', label: 'Achats de Marchandises', accountClass: 6),
    _ChartAccount(code: '601', label: 'Achats Matières Premières & Approvisionnements', accountClass: 6),
    _ChartAccount(code: '602', label: 'Achats d\'Emballages', accountClass: 6),
    _ChartAccount(code: '605', label: 'Eau (SNDE), Électricité (SOMELEC) & Gaz', accountClass: 6),
    _ChartAccount(code: '612', label: 'Loyers & Charges Locatives', accountClass: 6),
    _ChartAccount(code: '614', label: 'Entretien, Réparations & Maintenance', accountClass: 6),
    _ChartAccount(code: '616', label: 'Primes d\'Assurance', accountClass: 6),
    _ChartAccount(code: '620', label: 'Transports, Carburant & Livraison', accountClass: 6),
    _ChartAccount(code: '626', label: 'Frais de Télécommunication & Internet', accountClass: 6),
    _ChartAccount(code: '628', label: 'Autres Services Extérieurs & Pertes', accountClass: 6),
    _ChartAccount(code: '630', label: 'Honoraires & Intermédiaires', accountClass: 6),
    _ChartAccount(code: '640', label: 'Charges de Personnel (Salaires & Primes)', accountClass: 6),
    _ChartAccount(code: '660', label: 'Impôts, Patente & Taxes (DGI)', accountClass: 6),
    _ChartAccount(code: '670', label: 'Charges Financières & Frais Bancaires/Wallets', accountClass: 6),
    _ChartAccount(code: '681', label: 'Dotations aux Amortissements', accountClass: 6),
    // Classe 7 — Produits par Nature
    _ChartAccount(code: '700', label: 'Ventes de Marchandises / Caisse POS (HT)', accountClass: 7),
    _ChartAccount(code: '701', label: 'Productions & Factures Clients B2B (HT)', accountClass: 7),
    _ChartAccount(code: '706', label: 'Produits Activités Annexes (Parking / Enfants)', accountClass: 7),
    _ChartAccount(code: '758', label: 'Autres Produits de Gestion Courante', accountClass: 7),
  ];

  static const List<_ChartAccount> _syscohadaCoa = [
    _ChartAccount(code: '101', label: 'Capital Social', accountClass: 1),
    _ChartAccount(code: '131', label: 'Résultat Net (Bénéfice / Perte)', accountClass: 1),
    _ChartAccount(code: '241', label: 'Matériel & Outillage', accountClass: 2),
    _ChartAccount(code: '284', label: 'Amortissements du Matériel', accountClass: 2),
    _ChartAccount(code: '311', label: 'Marchandises en Stock', accountClass: 3),
    _ChartAccount(code: '401', label: 'Fournisseurs', accountClass: 4),
    _ChartAccount(code: '411', label: 'Clients', accountClass: 4),
    _ChartAccount(code: '422', label: 'Personnel — Rémunérations Dues', accountClass: 4),
    _ChartAccount(code: '443', label: 'État — TVA Facturée (Collectée)', accountClass: 4),
    _ChartAccount(code: '445', label: 'État — TVA Récupérable (Déductible)', accountClass: 4),
    _ChartAccount(code: '447', label: 'État — Impôts Retenus & Taxes', accountClass: 4),
    _ChartAccount(code: '521', label: 'Banques & Wallets', accountClass: 5),
    _ChartAccount(code: '571', label: 'Caisse Espèces', accountClass: 5),
    _ChartAccount(code: '601', label: 'Achats de Marchandises', accountClass: 6),
    _ChartAccount(code: '605', label: 'Eau, Électricité & Gaz', accountClass: 6),
    _ChartAccount(code: '618', label: 'Transports & Livraison', accountClass: 6),
    _ChartAccount(code: '622', label: 'Locations & Loyers', accountClass: 6),
    _ChartAccount(code: '624', label: 'Entretien & Réparations', accountClass: 6),
    _ChartAccount(code: '631', label: 'Frais Bancaires & Commissions', accountClass: 6),
    _ChartAccount(code: '638', label: 'Autres Charges Externes', accountClass: 6),
    _ChartAccount(code: '641', label: 'Impôts & Taxes Directs', accountClass: 6),
    _ChartAccount(code: '661', label: 'Rémunérations Directes du Personnel', accountClass: 6),
    _ChartAccount(code: '681', label: 'Dotations aux Amortissements', accountClass: 6),
    _ChartAccount(code: '701', label: 'Ventes de Marchandises (POS HT)', accountClass: 7),
    _ChartAccount(code: '706', label: 'Services Vendus & Factures B2B (HT)', accountClass: 7),
    _ChartAccount(code: '707', label: 'Produits Accessoires (Parking / Enfants)', accountClass: 7),
  ];

  static const List<_ChartAccount> _pcgCoa = [
    _ChartAccount(code: '101', label: 'Capital Social', accountClass: 1),
    _ChartAccount(code: '120', label: 'Résultat de l\'Exercice', accountClass: 1),
    _ChartAccount(code: '215', label: 'Installations & Matériel', accountClass: 2),
    _ChartAccount(code: '281', label: 'Amortissements des Immobilisations', accountClass: 2),
    _ChartAccount(code: '370', label: 'Stocks de Marchandises', accountClass: 3),
    _ChartAccount(code: '401', label: 'Fournisseurs', accountClass: 4),
    _ChartAccount(code: '411', label: 'Clients', accountClass: 4),
    _ChartAccount(code: '421', label: 'Personnel — Rémunérations Dues', accountClass: 4),
    _ChartAccount(code: '4455', label: 'TVA Collectée / À Décaisser', accountClass: 4),
    _ChartAccount(code: '4456', label: 'TVA Déductible', accountClass: 4),
    _ChartAccount(code: '447', label: 'Autres Impôts & Taxes', accountClass: 4),
    _ChartAccount(code: '512', label: 'Banques & Wallets', accountClass: 5),
    _ChartAccount(code: '530', label: 'Caisse', accountClass: 5),
    _ChartAccount(code: '601', label: 'Achats Stockés', accountClass: 6),
    _ChartAccount(code: '606', label: 'Eau, Électricité & Fournitures', accountClass: 6),
    _ChartAccount(code: '613', label: 'Locations & Loyers', accountClass: 6),
    _ChartAccount(code: '615', label: 'Entretien & Réparations', accountClass: 6),
    _ChartAccount(code: '624', label: 'Transports & Livraisons', accountClass: 6),
    _ChartAccount(code: '627', label: 'Services Bancaires', accountClass: 6),
    _ChartAccount(code: '628', label: 'Diverses Charges Externes', accountClass: 6),
    _ChartAccount(code: '635', label: 'Impôts & Taxes', accountClass: 6),
    _ChartAccount(code: '641', label: 'Rémunérations du Personnel', accountClass: 6),
    _ChartAccount(code: '681', label: 'Dotations aux Amortissements', accountClass: 6),
    _ChartAccount(code: '701', label: 'Ventes Caisse POS (HT)', accountClass: 7),
    _ChartAccount(code: '706', label: 'Factures B2B & Prestations (HT)', accountClass: 7),
    _ChartAccount(code: '708', label: 'Produits des Activités Annexes', accountClass: 7),
  ];

  final List<_ChartAccount> _customAccounts = [];
  /// Maps a default account code (e.g. '443') to a user-edited code (e.g. '4431')
  /// so modifying any account code updates the Plan Comptable AND all journals/reports!
  final Map<String, String> _codeAliases = {};
  final List<_ManualOdEntry> _manualEntries = [];

  String _standardId = 'PCM'; // PCM | SYSCOHADA | PCG
  String _period = 'ALL'; // ALL | TODAY | MONTH | YEAR
  String _journalFilter = 'ALL';
  String _journalQuery = '';
  String _selectedLedgerAccount = '560';
  bool _showPlanComptable = false;

  String _resolveCode(String baseCode) => _codeAliases[baseCode] ?? baseCode;

  _StandardCodes get _std => switch (_standardId) {
        'SYSCOHADA' => _syscohadaStd,
        'PCG' => _pcgStd,
        _ => _pcmStd,
      };

  List<_ChartAccount> get _baseCoa => switch (_standardId) {
        'SYSCOHADA' => _syscohadaCoa,
        'PCG' => _pcgCoa,
        _ => _pcmCoa,
      };

  String get _tenantSuffix {
    final code = widget.store.tenantCode.trim();
    return code.isNotEmpty ? '_$code' : '';
  }

  String get _odStorageKey => 'fulltek_accounting_od_v1$_tenantSuffix';
  String get _coaStorageKey => 'fulltek_accounting_coa_v1$_tenantSuffix';
  String get _aliasesStorageKey => 'fulltek_accounting_aliases_v1$_tenantSuffix';
  String get _stdStorageKey => 'fulltek_accounting_standard_v1$_tenantSuffix';
  String get _capitalStorageKey => 'fulltek_accounting_capital_v1$_tenantSuffix';

  @override
  void initState() {
    super.initState();
    _loadPersisted();
  }

  void _loadPersisted() {
    try {
      final savedStd = localStorageRead(_stdStorageKey);
      if (savedStd == 'PCM' || savedStd == 'SYSCOHADA' || savedStd == 'PCG') {
        _standardId = savedStd!;
      }
      _selectedLedgerAccount = _std.caisse;
    } catch (_) {}
    try {
      final rawOd = localStorageRead(_odStorageKey);
      if (rawOd != null && rawOd.trim().isNotEmpty) {
        final list = jsonDecode(rawOd);
        _manualEntries.clear();
        if (list is List) {
          for (final item in list.whereType<Map>()) {
            _manualEntries
                .add(_ManualOdEntry.fromJson(Map<String, dynamic>.from(item)));
          }
        }
      }
    } catch (_) {}
    try {
      final rawCoa = localStorageRead(_coaStorageKey);
      if (rawCoa != null && rawCoa.trim().isNotEmpty) {
        final list = jsonDecode(rawCoa);
        _customAccounts.clear();
        if (list is List) {
          for (final item in list.whereType<Map>()) {
            _customAccounts
                .add(_ChartAccount.fromJson(Map<String, dynamic>.from(item)));
          }
        }
      }
    } catch (_) {}
    try {
      final rawAliases = localStorageRead(_aliasesStorageKey);
      if (rawAliases != null && rawAliases.trim().isNotEmpty) {
        final m = jsonDecode(rawAliases);
        _codeAliases.clear();
        if (m is Map) {
          for (final e in m.entries) {
            _codeAliases['${e.key}'] = '${e.value}';
          }
        }
      }
    } catch (_) {}
  }

  void _setStandard(String std) {
    setState(() {
      _standardId = std;
      _selectedLedgerAccount = _resolveCode(_std.caisse);
    });
    try {
      localStorageWrite(_stdStorageKey, std);
    } catch (_) {}
  }

  void _saveManualEntries() {
    try {
      localStorageWrite(
        _odStorageKey,
        jsonEncode(_manualEntries.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  void _saveCustomAccounts() {
    try {
      localStorageWrite(
        _coaStorageKey,
        jsonEncode(_customAccounts.map((a) => a.toJson()).toList()),
      );
      localStorageWrite(_aliasesStorageKey, jsonEncode(_codeAliases));
    } catch (_) {}
  }

  List<_ChartAccount> get _allAccounts {
    final map = <String, _ChartAccount>{};
    for (final a in _baseCoa) {
      final mappedCode = _resolveCode(a.code);
      map[mappedCode] = _ChartAccount(
        code: mappedCode,
        label: a.label,
        accountClass: int.tryParse(mappedCode[0]) ?? a.accountClass,
      );
    }
    for (final a in _customAccounts) {
      map[a.code] = a;
    }
    final list = map.values.toList()..sort((a, b) => a.code.compareTo(b.code));
    return list;
  }

  String _accountName(String code) {
    for (final a in _allAccounts) {
      if (a.code == code) return a.label;
    }
    return 'Compte $code';
  }

  ({double capital, double assetsBrut, double accumAmort, double monthlyAmort})
      _readCapitalAndAssets() {
    double capital = 0;
    double brut = 0;
    double accum = 0;
    double monthly = 0;
    try {
      final raw = localStorageRead(_capitalStorageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) {
          capital = ((m['capitalSocialMru'] ?? 0) as num).toDouble();
          final assets = m['assets'];
          if (assets is List) {
            final now = DateTime.now();
            for (final a in assets.whereType<Map>()) {
              final val = ((a['purchaseValueMru'] ?? 0) as num).toDouble();
              final yrs = ((a['usefulLifeYears'] ?? 5) as num).toInt().clamp(1, 50);
              final dt = DateTime.tryParse('${a['acquisitionDate'] ?? ''}');
              brut += val;
              final mAmort = (val / yrs) / 12.0;
              monthly += mAmort;
              if (dt != null) {
                final months = ((now.year - dt.year) * 12 + (now.month - dt.month))
                    .clamp(0, yrs * 12);
                accum += (mAmort * months).clamp(0.0, val);
              }
            }
          }
        }
      }
    } catch (_) {}
    return (
      capital: capital,
      assetsBrut: brut,
      accumAmort: accum,
      monthlyAmort: monthly,
    );
  }

  String _fmtDate(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  bool _matchesPeriod(String ymd) {
    if (_period == 'ALL') return true;
    final dt = DateTime.tryParse(ymd.length >= 10 ? ymd.substring(0, 10) : ymd);
    if (dt == null) return true;
    final now = DateTime.now();
    if (_period == 'TODAY') {
      return dt.year == now.year && dt.month == now.month && dt.day == now.day;
    }
    if (_period == 'MONTH') {
      return dt.year == now.year && dt.month == now.month;
    }
    if (_period == 'YEAR') {
      return dt.year == now.year;
    }
    return true;
  }

  String _expenseAccountForCategory(String cat) {
    final s = _std;
    final c = cat.toLowerCase();
    if (c.contains('loyer') || c.contains('locat')) return s.loyer;
    if (c.contains('eau') ||
        c.contains('elec') ||
        c.contains('élec') ||
        c.contains('gaz') ||
        c.contains('somelec') ||
        c.contains('snde')) {
      return s.eauElec;
    }
    if (c.contains('entretien') || c.contains('répar') || c.contains('maint')) {
      return s.entretien;
    }
    if (c.contains('transport') || c.contains('livrais') || c.contains('carbur')) {
      return s.transport;
    }
    if (c.contains('banq') || c.contains('commiss') || c.contains('wallet')) {
      return s.fraisBanque;
    }
    if (c.contains('imp') || c.contains('taxe') || c.contains('patent')) {
      return s.impotsCharge;
    }
    if (c.contains('salair') || c.contains('paie') || c.contains('person')) {
      return s.salaires;
    }
    return s.autresCharges;
  }

  bool _isCashMethod(String method) {
    final m = method.toLowerCase();
    return m.isEmpty ||
        m.contains('cash') ||
        m.contains('esp') ||
        m.contains('caisse');
  }

  /// Generates the full balanced double-entry journal using the active accounting standard (PCM by default).
  List<_JournalLine> _buildJournalLines() {
    final store = widget.store;
    final std = _std;
    final lines = <_JournalLine>[];
    int seq = 0;

    void addLine({
      required String date,
      required String journal,
      required String ref,
      required String account,
      required String desc,
      double debit = 0,
      double credit = 0,
      bool isManual = false,
      String? customId,
    }) {
      if (debit <= 0.001 && credit <= 0.001) return;
      final resolvedAcc = isManual ? account : _resolveCode(account);
      lines.add(_JournalLine(
        id: customId ?? 'JL-${seq++}',
        date: date,
        journal: journal,
        ref: ref,
        accountCode: resolvedAcc,
        accountLabel: _accountName(resolvedAcc),
        description: desc,
        debit: debit,
        credit: credit,
        isManual: isManual,
      ));
    }

    // 1. Ventes Caisse POS (VT)
    for (final o in store.completedOrders) {
      final ymd = _fmtDate(o.createdAt);
      if (!_matchesPeriod(ymd)) continue;
      final ttc = o.netTotal;
      if (ttc <= 0) continue;
      final tva = o.tvaAmountMru.clamp(0.0, ttc).toDouble();
      final ht = (ttc - tva).clamp(0.0, ttc).toDouble();
      final ref = o.id;

      double allocated = 0;
      for (final pay in o.payments) {
        if (pay.amountMru <= 0) continue;
        final acc = pay.method == PaymentMethod.cash
            ? std.caisse
            : (pay.method == PaymentMethod.karni ? std.client : std.banque);
        addLine(
          date: ymd,
          journal: 'VT',
          ref: ref,
          account: acc,
          desc: 'Encaissement Vente $ref (${pay.displayLabel})',
          debit: pay.amountMru,
        );
        allocated += pay.amountMru;
      }
      if (allocated < ttc - 0.01) {
        addLine(
          date: ymd,
          journal: 'VT',
          ref: ref,
          account: std.caisse,
          desc: 'Encaissement Vente $ref (Caisse)',
          debit: ttc - allocated,
        );
      }
      addLine(
        date: ymd,
        journal: 'VT',
        ref: ref,
        account: std.ventesPos,
        desc: 'Vente Caisse HT $ref',
        credit: ht,
      );
      if (tva > 0.01) {
        addLine(
          date: ymd,
          journal: 'VT',
          ref: ref,
          account: std.tvaColl,
          desc: 'TVA Collectée 16% $ref',
          credit: tva,
        );
      }
    }

    // 2. Factures, BL actifs & Avoirs B2B (VT) — hors Devis & documents Convertis
    for (final inv in store.restoInvoices
        .where((i) => !i.isDevis && !i.isConverted)) {
      final ymd = inv.docDate.isNotEmpty ? inv.docDate : _fmtDate(DateTime.now());
      if (!_matchesPeriod(ymd)) continue;
      if (inv.isAvoir || inv.totalTtcMru < 0) {
        final ttcAbs = inv.totalTtcMru.abs();
        if (ttcAbs <= 0.01) continue;
        final tvaAbs = inv.tvaMru.abs().clamp(0.0, ttcAbs).toDouble();
        final htAbs = (ttcAbs - tvaAbs).clamp(0.0, ttcAbs).toDouble();
        final refundedAbs = inv.paidMru < 0 ? inv.paidMru.abs().clamp(0.0, ttcAbs).toDouble() : 0.0;
        final creditClientAbs = (ttcAbs - refundedAbs).clamp(0.0, ttcAbs).toDouble();
        addLine(
          date: ymd,
          journal: 'VT',
          ref: inv.docNumber,
          account: std.ventesB2b,
          desc: 'Avoir Client HT ${inv.docNumber} (${inv.clientName})',
          debit: htAbs,
        );
        if (tvaAbs > 0.01) {
          addLine(
            date: ymd,
            journal: 'VT',
            ref: inv.docNumber,
            account: std.tvaColl,
            desc: 'TVA Collectée annulée (Avoir ${inv.docNumber})',
            debit: tvaAbs,
          );
        }
        if (refundedAbs > 0.01) {
          addLine(
            date: ymd,
            journal: 'VT',
            ref: inv.docNumber,
            account: _isCashMethod(inv.payMethod) ? std.caisse : std.banque,
            desc: 'Remboursement Avoir ${inv.docNumber} (${inv.clientName})',
            credit: refundedAbs,
          );
        }
        if (creditClientAbs > 0.01) {
          addLine(
            date: ymd,
            journal: 'VT',
            ref: inv.docNumber,
            account: std.client,
            desc: 'Crédit Compte Client 411 (${inv.docNumber})',
            credit: creditClientAbs,
          );
        }
        continue;
      }
      final ttc = inv.totalTtcMru;
      if (ttc <= 0) continue;
      final tva = inv.tvaMru.clamp(0.0, ttc).toDouble();
      final ht = (ttc - tva).clamp(0.0, ttc).toDouble();
      final paid = inv.paidMru.clamp(0.0, ttc).toDouble();
      final unpaid = (ttc - paid).clamp(0.0, ttc).toDouble();

      if (paid > 0.01) {
        addLine(
          date: ymd,
          journal: 'VT',
          ref: inv.docNumber,
          account: _isCashMethod(inv.payMethod) ? std.caisse : std.banque,
          desc: 'Règlement Facture ${inv.docNumber} (${inv.clientName})',
          debit: paid,
        );
      }
      if (unpaid > 0.01) {
        addLine(
          date: ymd,
          journal: 'VT',
          ref: inv.docNumber,
          account: std.client,
          desc: 'Créance Client ${inv.clientName} (${inv.docNumber})',
          debit: unpaid,
        );
      }
      addLine(
        date: ymd,
        journal: 'VT',
        ref: inv.docNumber,
        account: std.ventesB2b,
        desc: 'Facture B2B HT ${inv.docNumber} (${inv.clientName})',
        credit: ht,
      );
      if (tva > 0.01) {
        addLine(
          date: ymd,
          journal: 'VT',
          ref: inv.docNumber,
          account: std.tvaColl,
          desc: 'TVA Collectée B2B ${inv.docNumber}',
          credit: tva,
        );
      }
    }

    // 3. Achats Fournisseurs (AC)
    for (final pur in store.restoPurchases) {
      final ymd = pur.docDate.isNotEmpty ? pur.docDate : _fmtDate(DateTime.now());
      if (!_matchesPeriod(ymd)) continue;
      final ttc = pur.totalTtcMru;
      if (ttc <= 0) continue;
      final tva = pur.tvaMru.clamp(0.0, ttc).toDouble();
      final ht = (ttc - tva).clamp(0.0, ttc).toDouble();
      final paid = pur.paidMru.clamp(0.0, ttc).toDouble();
      final unpaid = (ttc - paid).clamp(0.0, ttc).toDouble();

      addLine(
        date: ymd,
        journal: 'AC',
        ref: pur.docNumber,
        account: std.achats,
        desc: 'Achat HT ${pur.supplierName} (${pur.docNumber})',
        debit: ht,
      );
      if (tva > 0.01) {
        addLine(
          date: ymd,
          journal: 'AC',
          ref: pur.docNumber,
          account: std.tvaDed,
          desc: 'TVA Déductible Achat ${pur.docNumber}',
          debit: tva,
        );
      }
      if (paid > 0.01) {
        addLine(
          date: ymd,
          journal: 'AC',
          ref: pur.docNumber,
          account: _isCashMethod(pur.payMethod) ? std.caisse : std.banque,
          desc: 'Paiement Fournisseur ${pur.supplierName}',
          credit: paid,
        );
      }
      if (unpaid > 0.01) {
        addLine(
          date: ymd,
          journal: 'AC',
          ref: pur.docNumber,
          account: std.fournisseur,
          desc: 'Dette Fournisseur ${pur.supplierName} (${pur.docNumber})',
          credit: unpaid,
        );
      }
    }

    // 4. Charges d'Exploitation (CH)
    for (final ex in store.restoExpenses) {
      final ymd =
          ex.expenseDate.isNotEmpty ? ex.expenseDate : _fmtDate(DateTime.now());
      if (!_matchesPeriod(ymd)) continue;
      final ttc = ex.amountMru;
      if (ttc <= 0) continue;
      final tva = ex.tvaMru.clamp(0.0, ttc).toDouble();
      final ht = (ttc - tva).clamp(0.0, ttc).toDouble();
      final acc = _expenseAccountForCategory(ex.category);
      final ref = ex.ref.isNotEmpty ? ex.ref : 'CH-${ex.id}';

      addLine(
        date: ymd,
        journal: 'CH',
        ref: ref,
        account: acc,
        desc: '${ex.category} · ${ex.label}',
        debit: ht,
      );
      if (tva > 0.01) {
        addLine(
          date: ymd,
          journal: 'CH',
          ref: ref,
          account: std.tvaDed,
          desc: 'TVA Déductible Charge $ref',
          debit: tva,
        );
      }
      addLine(
        date: ymd,
        journal: 'CH',
        ref: ref,
        account: _isCashMethod(ex.payMethod) ? std.caisse : std.banque,
        desc: 'Décaissement ${ex.label} (${ex.payMethod})',
        credit: ttc,
      );
    }

    // 5. Règlements Tiers (TR)
    for (final s in store.thirdPartySettlements) {
      final ymd = _fmtDate(s.createdAt);
      if (!_matchesPeriod(ymd)) continue;
      if (s.amountMru <= 0) continue;
      final treso = _isCashMethod(s.paymentMethod) ? std.caisse : std.banque;
      if (s.tierType == 'CLIENT_411') {
        addLine(
          date: ymd,
          journal: 'TR',
          ref: s.id,
          account: treso,
          desc: 'Encaissement Client ${s.tierName} (${s.paymentMethod})',
          debit: s.amountMru,
        );
        addLine(
          date: ymd,
          journal: 'TR',
          ref: s.id,
          account: std.client,
          desc: 'Règlement Client ${s.tierName}',
          credit: s.amountMru,
        );
      } else {
        addLine(
          date: ymd,
          journal: 'TR',
          ref: s.id,
          account: std.fournisseur,
          desc: 'Règlement Fournisseur ${s.tierName}',
          debit: s.amountMru,
        );
        addLine(
          date: ymd,
          journal: 'TR',
          ref: s.id,
          account: treso,
          desc: 'Décaissement Fournisseur ${s.tierName} (${s.paymentMethod})',
          credit: s.amountMru,
        );
      }
    }

    // 6. Paie & Personnel (PA)
    for (final pt in store.payrollTransactions) {
      final ymd = _fmtDate(pt.createdAt);
      if (!_matchesPeriod(ymd)) continue;
      if (pt.amountMru <= 0) continue;
      final treso = _isCashMethod(pt.treasuryAccount) ? std.caisse : std.banque;
      final debitAcc = pt.type == 'SALARY_PAYOUT' ? std.salaires : std.personnel;
      addLine(
        date: ymd,
        journal: 'PA',
        ref: pt.id,
        account: debitAcc,
        desc: '${pt.type} · ${pt.employeeName}',
        debit: pt.amountMru,
      );
      addLine(
        date: ymd,
        journal: 'PA',
        ref: pt.id,
        account: treso,
        desc: 'Décaissement Paie ${pt.employeeName} (${pt.treasuryAccount})',
        credit: pt.amountMru,
      );
    }

    // 7. Capital Social, Immobilisations & Amortissements (OD auto)
    final cap = _readCapitalAndAssets();
    final todayStr = _fmtDate(DateTime.now());
    if (cap.capital > 0) {
      addLine(
        date: todayStr,
        journal: 'OD',
        ref: 'CAP-INIT',
        account: std.banque,
        desc: 'Apport Capital Social (Banque / Fonds Propres)',
        debit: cap.capital,
      );
      addLine(
        date: todayStr,
        journal: 'OD',
        ref: 'CAP-INIT',
        account: std.capital,
        desc: 'Capital Social Souscrit & Libéré',
        credit: cap.capital,
      );
    }
    if (cap.assetsBrut > 0) {
      addLine(
        date: todayStr,
        journal: 'OD',
        ref: 'IMM-ACQ',
        account: std.immob,
        desc: 'Immobilisations Corporelles (Valeur Brute)',
        debit: cap.assetsBrut,
      );
      addLine(
        date: todayStr,
        journal: 'OD',
        ref: 'IMM-ACQ',
        account: std.banque,
        desc: 'Financement Immobilisations',
        credit: cap.assetsBrut,
      );
    }
    if (cap.accumAmort > 0) {
      addLine(
        date: todayStr,
        journal: 'OD',
        ref: 'AMORT',
        account: std.dotAmort,
        desc: 'Dotation aux Amortissements Cumulés',
        debit: cap.accumAmort,
      );
      addLine(
        date: todayStr,
        journal: 'OD',
        ref: 'AMORT',
        account: std.amort,
        desc: 'Amortissements Cumulés Matériel',
        credit: cap.accumAmort,
      );
    }

    // 8. Écritures Manuelles OD
    for (final od in _manualEntries) {
      if (!_matchesPeriod(od.date)) continue;
      if (od.amountMru <= 0) continue;
      addLine(
        date: od.date,
        journal: od.journal,
        ref: od.ref.isNotEmpty ? od.ref : od.id,
        account: od.debitAccount,
        desc: od.description,
        debit: od.amountMru,
        isManual: true,
        customId: od.id,
      );
      addLine(
        date: od.date,
        journal: od.journal,
        ref: od.ref.isNotEmpty ? od.ref : od.id,
        account: od.creditAccount,
        desc: od.description,
        credit: od.amountMru,
        isManual: true,
        customId: od.id,
      );
    }

    lines.sort((a, b) => b.date.compareTo(a.date));
    return lines;
  }

  List<_BalanceRow> _buildBalance(List<_JournalLine> lines) {
    final map = <String, _BalanceRow>{};
    for (final l in lines) {
      final row = map.putIfAbsent(
          l.accountCode, () => _BalanceRow(l.accountCode, l.accountLabel));
      row.totalDebit += l.debit;
      row.totalCredit += l.credit;
    }
    final list = map.values.toList()..sort((a, b) => a.code.compareTo(b.code));
    return list;
  }

  Future<void> _openAddManualOdDialog() async {
    final isAr = widget.store.lang == 'ar';
    final accounts = _allAccounts;
    final std = _std;
    String debitAcc = std.banque;
    String creditAcc = std.caisse;
    String journal = 'OD';
    final dateCtrl = TextEditingController(text: _fmtDate(DateTime.now()));
    final refCtrl = TextEditingController(
        text: 'OD-${(_manualEntries.length + 1).toString().padLeft(3, '0')}');
    final descCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(
            isAr
                ? '📝 قيد محاسبي يدوي (قيد مزدوج)'
                : '📝 Nouvelle Écriture Comptable (OD — ${std.id})',
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: Text('🏦 Caisse (${std.caisse}) → Banque (${std.banque})',
                            style: const TextStyle(fontSize: 11)),
                        onPressed: () => setD(() {
                          debitAcc = std.banque;
                          creditAcc = std.caisse;
                          descCtrl.text = 'Versement espèces en banque / wallet';
                        }),
                      ),
                      ActionChip(
                        label: Text('💰 Apport Capital (${std.capital})',
                            style: const TextStyle(fontSize: 11)),
                        onPressed: () => setD(() {
                          debitAcc = std.banque;
                          creditAcc = std.capital;
                          descCtrl.text = 'Apport capital associé';
                        }),
                      ),
                      ActionChip(
                        label: Text('🏛️ Impôt / Patente (${std.impotsCharge})',
                            style: const TextStyle(fontSize: 11)),
                        onPressed: () => setD(() {
                          debitAcc = std.impotsCharge;
                          creditAcc = std.banque;
                          descCtrl.text = 'Paiement impôt / patente DGI';
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (err != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(err!,
                          style: const TextStyle(
                              color: Colors.redAccent, fontWeight: FontWeight.w700)),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: dateCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Date (AAAA-MM-JJ)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: refCtrl,
                          decoration:
                              const InputDecoration(labelText: 'N° Pièce'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 90,
                        child: DropdownButtonFormField<String>(
                          initialValue: journal,
                          decoration:
                              const InputDecoration(labelText: 'Journal'),
                          items: const ['OD', 'TR', 'VT', 'AC', 'CH', 'PA']
                              .map((j) =>
                                  DropdownMenuItem(value: j, child: Text(j)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setD(() => journal = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: accounts.any((a) => a.code == debitAcc)
                        ? debitAcc
                        : accounts.first.code,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Compte au DÉBIT (+) *'),
                    items: accounts
                        .map((a) => DropdownMenuItem(
                              value: a.code,
                              child: Text('${a.code} — ${a.label}',
                                  overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => debitAcc = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: accounts.any((a) => a.code == creditAcc)
                        ? creditAcc
                        : accounts.first.code,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Compte au CRÉDIT (-) *'),
                    items: accounts
                        .map((a) => DropdownMenuItem(
                              value: a.code,
                              child: Text('${a.code} — ${a.label}',
                                  overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => creditAcc = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Libellé de l\'écriture *',
                      hintText: 'Ex: Virement bancaire, Régularisation loyer...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Montant (MRU) *',
                      suffixText: 'MRU',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(isAr ? 'إلغاء' : 'Annuler')),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 17),
              label: Text(isAr ? 'حفظ القيد' : 'Valider Écriture'),
              onPressed: () {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                if (debitAcc == creditAcc) {
                  setD(() => err =
                      'Les comptes Débit et Crédit doivent être différents.');
                  return;
                }
                if (descCtrl.text.trim().isEmpty || amt <= 0) {
                  setD(() => err = 'Libellé et montant (> 0) requis.');
                  return;
                }
                setState(() {
                  _manualEntries.insert(
                    0,
                    _ManualOdEntry(
                      id: 'OD-${DateTime.now().millisecondsSinceEpoch}',
                      date: dateCtrl.text.trim().isEmpty
                          ? _fmtDate(DateTime.now())
                          : dateCtrl.text.trim(),
                      journal: journal,
                      ref: refCtrl.text.trim(),
                      debitAccount: debitAcc,
                      creditAccount: creditAcc,
                      description: descCtrl.text.trim(),
                      amountMru: amt,
                    ),
                  );
                });
                _saveManualEntries();
                Navigator.of(ctx).pop();
              },
            ),
          ],
        ),
      ),
    );
    dateCtrl.dispose();
    refCtrl.dispose();
    descCtrl.dispose();
    amtCtrl.dispose();
  }

  Future<void> _openAddChartAccountDialog({_ChartAccount? existing}) async {
    final isEdit = existing != null;
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final labelCtrl = TextEditingController(text: existing?.label ?? '');
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(isEdit
              ? '✏️ Modifier le Compte ${existing.code}'
              : '📋 Ajouter un Compte (${_std.id})'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!,
                        style: const TextStyle(color: Colors.redAccent)),
                  ),
                TextField(
                  controller: codeCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText:
                        'N° de Compte (ex: ${_std.banque}1, ${_std.loyer}1) *',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Intitulé du Compte *',
                    hintText: 'Ex: Banque BMCI, Compte Bankily Pro...',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                final c = codeCtrl.text.trim();
                final l = labelCtrl.text.trim();
                if (c.isEmpty || l.isEmpty || int.tryParse(c[0]) == null) {
                  setD(() => err =
                      'Code numérique (Classes 1 à 7) et intitulé requis.');
                  return;
                }
                final cls = int.parse(c[0]).clamp(1, 7);
                setState(() {
                  if (existing != null && existing.code != c) {
                    // Remap base account alias if this code originated from a base account
                    String? baseKey;
                    for (final b in _baseCoa) {
                      if (_resolveCode(b.code) == existing.code) {
                        baseKey = b.code;
                        break;
                      }
                    }
                    if (baseKey != null) {
                      _codeAliases[baseKey] = c;
                    }
                    _customAccounts.removeWhere((a) => a.code == existing.code);
                    if (_selectedLedgerAccount == existing.code) {
                      _selectedLedgerAccount = c;
                    }
                  }
                  _customAccounts.removeWhere((a) => a.code == c);
                  _customAccounts.add(_ChartAccount(
                    code: c,
                    label: l,
                    accountClass: cls,
                    custom: existing == null || existing.custom,
                  ));
                });
                _saveCustomAccounts();
                Navigator.of(ctx).pop();
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    labelCtrl.dispose();
  }

  Widget _periodBar(PosPalette p) {
    final isAr = widget.store.lang == 'ar';
    final periods = <(String, String)>[
      ('ALL', isAr ? 'الكل' : 'Tout'),
      ('TODAY', isAr ? 'اليوم' : 'Aujourd\'hui'),
      ('MONTH', isAr ? 'هذا الشهر' : 'Ce mois'),
      ('YEAR', isAr ? 'هذه السنة' : 'Cette année'),
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(Icons.date_range_rounded, size: 16, color: p.textMuted),
        ...periods.map((item) => ChoiceChip(
              label: Text(item.$2, style: const TextStyle(fontSize: 11.5)),
              selected: _period == item.$1,
              onSelected: (_) => setState(() => _period = item.$1),
            )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final lines = _buildJournalLines();
    final balance = _buildBalance(lines);

    return switch (widget.mode) {
      1 => _buildBilanView(p, balance),
      2 => _buildJournalView(p, lines),
      3 => _buildBalanceView(p, balance),
      4 => _buildLedgerAndCoaView(p, lines),
      _ => _buildIncomeStatementAndTvaView(p, balance),
    };
  }

  // ==================== 0. COMPTE DE RÉSULTAT COMPLET + SIG + TVA ====================
  Widget _buildIncomeStatementAndTvaView(
      PosPalette p, List<_BalanceRow> balance) {
    final store = widget.store;
    final isAr = store.lang == 'ar';
    final std = _std;

    double creditOf(String code) => balance
        .where((r) => r.code == code || r.code.startsWith(code))
        .fold<double>(0, (s, r) => s + (r.totalCredit - r.totalDebit));
    double debitOf(String code) => balance
        .where((r) => r.code == code || r.code.startsWith(code))
        .fold<double>(0, (s, r) => s + (r.totalDebit - r.totalCredit));

    final ventesCaisseHt = creditOf(std.ventesPos);
    final ventesB2bHt = creditOf(std.ventesB2b);
    final autresProduits = creditOf(std.produitsAnnexes) + creditOf('75');
    final totalProduits = ventesCaisseHt + ventesB2bHt + autresProduits;

    final achatsHt = debitOf(std.achats) +
        (std.id == 'PCM' ? debitOf('601') + debitOf('602') : 0);
    final totalChargesExt = debitOf(std.eauElec) +
        debitOf(std.loyer) +
        debitOf(std.entretien) +
        debitOf(std.transport) +
        debitOf(std.fraisBanque) +
        debitOf(std.impotsCharge) +
        debitOf(std.autresCharges);
    final salaires = debitOf(std.salaires);
    final amortissements = debitOf(std.dotAmort);
    final totalCharges = achatsHt + totalChargesExt + salaires + amortissements;

    final margeBrute = totalProduits - achatsHt;
    final ebe = margeBrute - totalChargesExt - salaires;
    final resultatNet = totalProduits - totalCharges;
    final margeNetPct =
        totalProduits > 0 ? (resultatNet / totalProduits * 100) : 0.0;

    final tvaCollectee = creditOf(std.tvaColl);
    final tvaDeductible = debitOf(std.tvaDed);
    final tvaNette = tvaCollectee - tvaDeductible;

    void exportPdf() {
      final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:10px;">
  <h2 style="margin:0 0 4px;color:#1e3a8a;">Compte de Résultat & TVA (${std.label}) — ${store.tenantName}</h2>
  <div style="font-size:11.5px;color:#475569;margin-bottom:12px;">Période : $_period · Édité le ${_fmtDate(DateTime.now())}</div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:12px;margin-bottom:14px;">
    <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
      <tr><th style="text-align:left;">Compte / Poste</th><th style="text-align:right;">Montant (MRU)</th></tr>
    </thead>
    <tbody>
      <tr><td>${std.ventesPos} · Ventes Caisse POS (HT)</td><td style="text-align:right;">${ventesCaisseHt.toStringAsFixed(0)}</td></tr>
      <tr><td>${std.ventesB2b} · Factures Clients B2B (HT)</td><td style="text-align:right;">${ventesB2bHt.toStringAsFixed(0)}</td></tr>
      <tr><td>${std.produitsAnnexes} · Autres Produits</td><td style="text-align:right;">${autresProduits.toStringAsFixed(0)}</td></tr>
      <tr style="background:#f8fafc;font-weight:800;"><td>TOTAL PRODUITS (CLASSE 7)</td><td style="text-align:right;">${totalProduits.toStringAsFixed(0)} MRU</td></tr>
      <tr><td>${std.achats} · Achats Matières & Marchandises (HT)</td><td style="text-align:right;">- ${achatsHt.toStringAsFixed(0)}</td></tr>
      <tr style="background:#f8fafc;font-weight:700;"><td>= MARGE COMMERCIALE / BRUTE</td><td style="text-align:right;">${margeBrute.toStringAsFixed(0)} MRU</td></tr>
      <tr><td>Charges Externes, Loyers, Impôts & Frais</td><td style="text-align:right;">- ${totalChargesExt.toStringAsFixed(0)}</td></tr>
      <tr><td>${std.salaires} · Charges de Personnel (Salaires)</td><td style="text-align:right;">- ${salaires.toStringAsFixed(0)}</td></tr>
      <tr style="background:#f8fafc;font-weight:700;"><td>= EBE (Excédent Brut d'Exploitation)</td><td style="text-align:right;">${ebe.toStringAsFixed(0)} MRU</td></tr>
      <tr><td>${std.dotAmort} · Dotations aux Amortissements</td><td style="text-align:right;">- ${amortissements.toStringAsFixed(0)}</td></tr>
      <tr style="background:#e2e8f0;font-weight:900;"><td>= RÉSULTAT NET COMPTABLE (${margeNetPct.toStringAsFixed(1)} %)</td><td style="text-align:right;">${resultatNet.toStringAsFixed(0)} MRU</td></tr>
    </tbody>
  </table>
  <h3 style="margin:8px 0 6px;color:#1e3a8a;">Déclaration TVA Mauritanie — DGI (16 %)</h3>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:12px;">
    <tr><td>${std.tvaColl} · TVA Collectée</td><td style="text-align:right;">${tvaCollectee.toStringAsFixed(0)} MRU</td></tr>
    <tr><td>${std.tvaDed} · TVA Déductible</td><td style="text-align:right;">- ${tvaDeductible.toStringAsFixed(0)} MRU</td></tr>
    <tr style="background:#f8fafc;font-weight:800;"><td>${tvaNette >= 0 ? 'TVA NETTE À PAYER (DGI)' : 'CRÉDIT DE TVA À REPORTER'}</td><td style="text-align:right;">${tvaNette.abs().toStringAsFixed(0)} MRU</td></tr>
  </table>
</div>''';
      printReportA4Html('Compte de Résultat — ${store.tenantName}', html);
    }

    void shareWa() {
      final msg = '''📊 *Compte de Résultat (${std.id}) — ${store.tenantName}*
• Produits HT (Cl. 7) : ${totalProduits.toStringAsFixed(0)} MRU
• Achats HT (${std.achats}) : -${achatsHt.toStringAsFixed(0)} MRU
• Marge Brute : ${margeBrute.toStringAsFixed(0)} MRU
• Charges Externes : -${totalChargesExt.toStringAsFixed(0)} MRU
• Salaires (${std.salaires}) : -${salaires.toStringAsFixed(0)} MRU
• Amortissements (${std.dotAmort}) : -${amortissements.toStringAsFixed(0)} MRU
✅ *Résultat Net* : *${resultatNet.toStringAsFixed(0)} MRU* (${margeNetPct.toStringAsFixed(1)}%)
🏛️ *TVA ${tvaNette >= 0 ? 'à payer' : 'Crédit'}* : ${tvaNette.abs().toStringAsFixed(0)} MRU''';
      openExternalUrl('https://wa.me/?text=${Uri.encodeComponent(msg)}');
    }

    return ListView(
      children: [
        Row(
          children: [
            Expanded(child: _periodBar(p)),
            OutlinedButton.icon(
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
              label: const Text('PDF A4'),
              onPressed: exportPdf,
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              icon: const Icon(Icons.share_rounded, size: 16),
              label: const Text('WhatsApp'),
              onPressed: shareWa,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _sectionCard(
          p: p,
          title: isAr
              ? '📈 حساب النتائج المفصل (${std.label})'
              : '📈 Compte de Résultat & SIG — ${std.label}',
          rows: [
            ('${std.ventesPos} · Ventes Caisse POS (HT)', '${ventesCaisseHt.toStringAsFixed(0)} MRU', p.textPrimary, false),
            ('${std.ventesB2b} · Factures Clients B2B (HT)', '${ventesB2bHt.toStringAsFixed(0)} MRU', p.textPrimary, false),
            if (autresProduits > 0)
              ('${std.produitsAnnexes} · Autres Produits', '${autresProduits.toStringAsFixed(0)} MRU', p.textPrimary, false),
            ('TOTAL PRODUITS D\'EXPLOITATION (CLASSE 7)', '${totalProduits.toStringAsFixed(0)} MRU', p.primary, true),
            ('(-) ${std.achats} · Achats Matières & Marchandises (HT)', '- ${achatsHt.toStringAsFixed(0)} MRU', p.warning, false),
            ('= MARGE COMMERCIALE / BRUTE', '${margeBrute.toStringAsFixed(0)} MRU', p.accent, true),
            ('(-) Services Extérieurs, Loyers, Impôts & Frais', '- ${totalChargesExt.toStringAsFixed(0)} MRU', p.danger, false),
            ('(-) ${std.salaires} · Charges de Personnel (Salaires)', '- ${salaires.toStringAsFixed(0)} MRU', p.danger, false),
            ('= EBE (Excédent Brut d\'Exploitation)', '${ebe.toStringAsFixed(0)} MRU', ebe >= 0 ? p.primary : p.danger, true),
            ('(-) ${std.dotAmort} · Dotations aux Amortissements', '- ${amortissements.toStringAsFixed(0)} MRU', p.warning, false),
            ('= RÉSULTAT NET COMPTABLE (${margeNetPct.toStringAsFixed(1)} %)', '${resultatNet.toStringAsFixed(0)} MRU', resultatNet >= 0 ? p.success : p.danger, true),
          ],
        ),
        const SizedBox(height: 12),
        _sectionCard(
          p: p,
          title: isAr
              ? '🏛️ تصريح الضريبة على القيمة المضافة (TVA 16%)'
              : '🏛️ Déclaration TVA Mauritanie — DGI (16 %)',
          rows: [
            ('${std.tvaColl} · TVA Collectée (Ventes Caisse & B2B)', '${tvaCollectee.toStringAsFixed(0)} MRU', p.primary, false),
            ('(-) ${std.tvaDed} · TVA Déductible (Achats & Charges)', '- ${tvaDeductible.toStringAsFixed(0)} MRU', p.success, false),
            (
              tvaNette >= 0
                  ? '= TVA NETTE À PAYER (DGI)'
                  : '= CRÉDIT DE TVA À REPORTER',
              '${tvaNette.abs().toStringAsFixed(0)} MRU',
              tvaNette >= 0 ? p.warning : p.success,
              true
            ),
          ],
        ),
      ],
    );
  }

  // ==================== 1. BILAN COMPTABLE (ACTIF / PASSIF) ====================
  Widget _buildBilanView(PosPalette p, List<_BalanceRow> balance) {
    final store = widget.store;
    final isAr = store.lang == 'ar';
    final std = _std;
    final cap = _readCapitalAndAssets();

    final immBrut = cap.assetsBrut;
    final immAmort = cap.accumAmort;
    final immNet = immBrut > 0
        ? (immBrut - immAmort).clamp(0.0, immBrut).toDouble()
        : 0.0;

    final stockPmp = store.ingredients.fold<double>(
        0, (s, ing) => s + (ing.currentStock > 0 ? ing.currentStock * ing.pmpCostMru : 0));

    final creancesKarni = store.karniCustomers.fold<double>(
        0, (s, c) => s + store.effectiveClientBalanceDueMru(c));
    final registeredClientNames = store.karniCustomers
        .map((c) => c.name.trim().toLowerCase())
        .toSet();
    final creancesB2bWalkIn = store.restoInvoices
        .where((i) =>
            !i.isDevis &&
            !i.isAvoir &&
            !i.isConverted &&
            !i.isCredited &&
            i.totalTtcMru > 0 &&
            !registeredClientNames.contains(i.clientName.trim().toLowerCase()))
        .fold<double>(
            0,
            (s, i) =>
                s + (i.totalTtcMru - i.paidMru).clamp(0.0, i.totalTtcMru).toDouble());
    final totalCreances = creancesKarni + creancesB2bWalkIn;

    final dettesFournisseurs = store.restoPurchases
        .where((pur) => pur.totalTtcMru > 0)
        .fold<double>(
            0,
            (s, pur) =>
                s +
                (pur.totalTtcMru - pur.paidMru)
                    .clamp(0.0, pur.totalTtcMru)
                    .toDouble());

    double balDebit(String code) => balance
        .where((r) => r.code == code)
        .fold<double>(0, (s, r) => s + (r.totalDebit - r.totalCredit));
    double balCredit(String code) => balance
        .where((r) => r.code == code)
        .fold<double>(0, (s, r) => s + (r.totalCredit - r.totalDebit));

    final caisseSolde = balDebit(std.caisse);
    final banqueSolde = balDebit(std.banque);
    final tvaNette = balCredit(std.tvaColl) - balDebit(std.tvaDed);
    final creditTva = tvaNette < 0 ? tvaNette.abs() : 0.0;
    final tvaAPayer = tvaNette > 0 ? tvaNette : 0.0;

    final totalActif =
        immNet + stockPmp + totalCreances + creditTva + caisseSolde + banqueSolde;

    final capitalSocial = cap.capital;
    final dettesPersonnel = store.payrollEmployees
        .fold<double>(0, (s, e) => s + e.baseSalaryMru);
    final resultatExercice =
        totalActif - capitalSocial - dettesFournisseurs - dettesPersonnel - tvaAPayer;
    final totalPassif =
        capitalSocial + resultatExercice + dettesFournisseurs + dettesPersonnel + tvaAPayer;

    void exportBilanPdf() {
      final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:10px;">
  <h2 style="margin:0 0 4px;color:#1e3a8a;">Bilan Comptable (${std.label}) — ${store.tenantName}</h2>
  <div style="font-size:11.5px;color:#475569;margin-bottom:12px;">Arrêté au ${_fmtDate(DateTime.now())}</div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
      <tr><th style="width:35%;text-align:left;">ACTIF</th><th style="width:15%;text-align:right;">MRU</th><th style="width:35%;text-align:left;">PASSIF</th><th style="width:15%;text-align:right;">MRU</th></tr>
    </thead>
    <tbody>
      <tr><td>${std.immob} · Immobilisations Brutes</td><td style="text-align:right;">${immBrut.toStringAsFixed(0)}</td><td>${std.capital} · Capital Social</td><td style="text-align:right;">${capitalSocial.toStringAsFixed(0)}</td></tr>
      <tr><td>(-) ${std.amort} · Amortissements Cumulés</td><td style="text-align:right;">- ${immAmort.toStringAsFixed(0)}</td><td>${std.resultat} · Résultat de l'Exercice</td><td style="text-align:right;">${resultatExercice.toStringAsFixed(0)}</td></tr>
      <tr><td><b>Actif Immobilisé Net (VNC)</b></td><td style="text-align:right;"><b>${immNet.toStringAsFixed(0)}</b></td><td>${std.fournisseur} · Dettes Fournisseurs</td><td style="text-align:right;">${dettesFournisseurs.toStringAsFixed(0)}</td></tr>
      <tr><td>${std.stock} · Stocks Marchandises (PMP)</td><td style="text-align:right;">${stockPmp.toStringAsFixed(0)}</td><td>${std.personnel} · Dettes Personnel</td><td style="text-align:right;">${dettesPersonnel.toStringAsFixed(0)}</td></tr>
      <tr><td>${std.client} · Créances Clients (Karni & B2B)</td><td style="text-align:right;">${totalCreances.toStringAsFixed(0)}</td><td>${std.tvaColl} · État — TVA à Payer</td><td style="text-align:right;">${tvaAPayer.toStringAsFixed(0)}</td></tr>
      <tr><td>${std.tvaDed} · Crédit de TVA</td><td style="text-align:right;">${creditTva.toStringAsFixed(0)}</td><td></td><td></td></tr>
      <tr><td>${std.caisse} · Trésorerie Caisse Espèces</td><td style="text-align:right;">${caisseSolde.toStringAsFixed(0)}</td><td></td><td></td></tr>
      <tr><td>${std.banque} · Banques & Wallets</td><td style="text-align:right;">${banqueSolde.toStringAsFixed(0)}</td><td></td><td></td></tr>
      <tr style="background:#e2e8f0;font-weight:900;"><td>TOTAL ACTIF</td><td style="text-align:right;">${totalActif.toStringAsFixed(0)} MRU</td><td>TOTAL PASSIF</td><td style="text-align:right;">${totalPassif.toStringAsFixed(0)} MRU</td></tr>
    </tbody>
  </table>
</div>''';
      printReportA4Html('Bilan Comptable — ${store.tenantName}', html);
    }

    return ListView(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isAr
                    ? '📊 الميزانية المحاسبية (${std.label})'
                    : '📊 Bilan Comptable — Actif / Passif (${std.label})',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w900, color: p.textPrimary),
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
              label: const Text('PDF A4 Bilan'),
              onPressed: exportBilanPdf,
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (ctx, box) {
            final actifCard = _sectionCard(
              p: p,
              title: isAr ? 'الأصول (ACTIF)' : 'ACTIF (Emplois)',
              rows: [
                ('${std.immob} · Immobilisations Brutes', '${immBrut.toStringAsFixed(0)} MRU', p.textPrimary, false),
                ('(-) ${std.amort} · Amortissements Cumulés', '- ${immAmort.toStringAsFixed(0)} MRU', p.warning, false),
                ('= Actif Immobilisé Net (VNC)', '${immNet.toStringAsFixed(0)} MRU', p.primary, true),
                ('${std.stock} · Stocks Marchandises (PMP)', '${stockPmp.toStringAsFixed(0)} MRU', p.textPrimary, false),
                ('${std.client} · Créances Clients (Karni & B2B)', '${totalCreances.toStringAsFixed(0)} MRU', p.textPrimary, false),
                if (creditTva > 0)
                  ('${std.tvaDed} · Crédit de TVA', '${creditTva.toStringAsFixed(0)} MRU', p.success, false),
                ('${std.caisse} · Caisse Espèces', '${caisseSolde.toStringAsFixed(0)} MRU', p.textPrimary, false),
                ('${std.banque} · Banques & Wallets', '${banqueSolde.toStringAsFixed(0)} MRU', p.textPrimary, false),
                ('TOTAL ACTIF', '${totalActif.toStringAsFixed(0)} MRU', p.success, true),
              ],
            );
            final passifCard = _sectionCard(
              p: p,
              title: isAr ? 'الخصوم (PASSIF)' : 'PASSIF (Ressources)',
              rows: [
                ('${std.capital} · Capital Social', '${capitalSocial.toStringAsFixed(0)} MRU', p.primary, false),
                ('${std.resultat} · Résultat Net / Capitaux Propres', '${resultatExercice.toStringAsFixed(0)} MRU', resultatExercice >= 0 ? p.success : p.danger, false),
                ('${std.fournisseur} · Dettes Fournisseurs', '${dettesFournisseurs.toStringAsFixed(0)} MRU', p.warning, false),
                ('${std.personnel} · Dettes Personnel (Masse Salariale)', '${dettesPersonnel.toStringAsFixed(0)} MRU', p.warning, false),
                ('${std.tvaColl} · État — TVA à Payer (DGI)', '${tvaAPayer.toStringAsFixed(0)} MRU', p.danger, false),
                ('TOTAL PASSIF', '${totalPassif.toStringAsFixed(0)} MRU', p.success, true),
              ],
            );
            if (box.maxWidth >= 760) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: actifCard),
                  const SizedBox(width: 12),
                  Expanded(child: passifCard),
                ],
              );
            }
            return Column(
              children: [
                actifCard,
                const SizedBox(height: 12),
                passifCard,
              ],
            );
          },
        ),
      ],
    );
  }

  // ==================== 2. JOURNAL GÉNÉRAL & ÉCRITURES OD ====================
  Widget _buildJournalView(PosPalette p, List<_JournalLine> allLines) {
    final q = _journalQuery.trim().toLowerCase();
    final filtered = allLines.where((l) {
      if (_journalFilter != 'ALL' && l.journal != _journalFilter) return false;
      if (q.isNotEmpty) {
        return l.accountCode.toLowerCase().contains(q) ||
            l.accountLabel.toLowerCase().contains(q) ||
            l.description.toLowerCase().contains(q) ||
            l.ref.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final sumD = filtered.fold<double>(0, (s, l) => s + l.debit);
    final sumC = filtered.fold<double>(0, (s, l) => s + l.credit);
    final balanced = (sumD - sumC).abs() < 1.0;

    void exportCsv() {
      final rows = <List<String>>[
        ['Date', 'Journal', 'Piece', 'Compte', 'Intitule', 'Libelle', 'Debit_MRU', 'Credit_MRU'],
        ...filtered.map((l) => [
              l.date,
              l.journal,
              l.ref,
              l.accountCode,
              l.accountLabel,
              l.description,
              l.debit.toStringAsFixed(2),
              l.credit.toStringAsFixed(2),
            ]),
      ];
      downloadTextFile(
        'journal_general_${_std.id}_${_fmtDate(DateTime.now())}.csv',
        '\uFEFF${rows.map((r) => r.map((c) => '"${c.replaceAll('"', '""')}"').join(';')).join('\n')}',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _periodBar(p),
            Wrap(
              spacing: 6,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.table_view_rounded, size: 16),
                  label: const Text('Excel / CSV'),
                  onPressed: exportCsv,
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('+ Écriture OD'),
                  onPressed: _openAddManualOdDialog,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ...['ALL', 'VT', 'AC', 'CH', 'TR', 'PA', 'OD'].map((j) => ChoiceChip(
                  label: Text(j == 'ALL' ? 'Tous Journaux' : j,
                      style: const TextStyle(fontSize: 11.5)),
                  selected: _journalFilter == j,
                  onSelected: (_) => setState(() => _journalFilter = j),
                )),
            SizedBox(
              width: 220,
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Filtrer compte, pièce, libellé...',
                  isDense: true,
                  prefixIcon: Icon(Icons.search_rounded, size: 17),
                ),
                onChanged: (v) => setState(() => _journalQuery = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: (balanced ? p.success : p.warning).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: (balanced ? p.success : p.warning).withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Icon(balanced ? Icons.verified_rounded : Icons.warning_amber_rounded,
                  size: 16, color: balanced ? p.success : p.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '[${_std.id}] ${filtered.length} lignes · Total Débit : ${sumD.toStringAsFixed(0)} MRU · Total Crédit : ${sumC.toStringAsFixed(0)} MRU${balanced ? ' (Équilibré ✓)' : ''}',
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w800, color: p.textPrimary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: filtered.isEmpty
                ? Center(
                    child: Text('Aucune écriture sur cette période.',
                        style: TextStyle(color: p.textMuted)))
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: p.border),
                    itemBuilder: (_, idx) {
                      final l = filtered[idx];
                      return ListTile(
                        dense: true,
                        leading: Container(
                          width: 48,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: p.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            l.accountCode,
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                                color: p.primary),
                          ),
                        ),
                        title: Text(
                          '${l.description}  (${l.accountLabel})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 12.5),
                        ),
                        subtitle: Text(
                          '${l.date} · [${l.journal}] ${l.ref}',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (l.debit > 0)
                              Text(
                                'D: ${l.debit.toStringAsFixed(0)}',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12.5,
                                    color: p.success),
                              ),
                            if (l.credit > 0)
                              Text(
                                'C: ${l.credit.toStringAsFixed(0)}',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12.5,
                                    color: p.danger),
                              ),
                            if (l.isManual)
                              IconButton(
                                tooltip: 'Supprimer OD manuelle',
                                icon: Icon(Icons.delete_outline,
                                    size: 16, color: p.danger),
                                onPressed: () {
                                  setState(() => _manualEntries
                                      .removeWhere((m) => m.id == l.id));
                                  _saveManualEntries();
                                },
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  // ==================== 3. BALANCE GÉNÉRALE (6 COLONNES) ====================
  Widget _buildBalanceView(PosPalette p, List<_BalanceRow> balance) {
    final totD = balance.fold<double>(0, (s, r) => s + r.totalDebit);
    final totC = balance.fold<double>(0, (s, r) => s + r.totalCredit);
    final totSD = balance.fold<double>(0, (s, r) => s + r.soldeDebiteur);
    final totSC = balance.fold<double>(0, (s, r) => s + r.soldeCrediteur);

    void exportBalancePdf() {
      final rows = balance
          .map((r) => '<tr>'
              '<td style="padding:5px;border-bottom:1px solid #e2e8f0;font-weight:800;">${r.code}</td>'
              '<td style="padding:5px;border-bottom:1px solid #e2e8f0;">${r.label}</td>'
              '<td style="padding:5px;border-bottom:1px solid #e2e8f0;text-align:right;">${r.totalDebit.toStringAsFixed(0)}</td>'
              '<td style="padding:5px;border-bottom:1px solid #e2e8f0;text-align:right;">${r.totalCredit.toStringAsFixed(0)}</td>'
              '<td style="padding:5px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:700;">${r.soldeDebiteur > 0 ? r.soldeDebiteur.toStringAsFixed(0) : '-'}</td>'
              '<td style="padding:5px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:700;">${r.soldeCrediteur > 0 ? r.soldeCrediteur.toStringAsFixed(0) : '-'}</td>'
              '</tr>')
          .join('');
      final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:10px;">
  <h2 style="margin:0 0 6px;color:#1e3a8a;">Balance Générale (${_std.label}) — ${widget.store.tenantName}</h2>
  <div style="font-size:11.5px;color:#475569;margin-bottom:10px;">Période : $_period · Édité le ${_fmtDate(DateTime.now())}</div>
  <table border="1" cellspacing="0" cellpadding="5" style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
      <tr><th>Compte</th><th style="text-align:left;">Intitulé</th><th style="text-align:right;">Total Débit</th><th style="text-align:right;">Total Crédit</th><th style="text-align:right;">Solde Débiteur</th><th style="text-align:right;">Solde Créditeur</th></tr>
    </thead>
    <tbody>
      $rows
      <tr style="background:#e2e8f0;font-weight:900;">
        <td colspan="2">TOTAUX</td>
        <td style="text-align:right;">${totD.toStringAsFixed(0)}</td>
        <td style="text-align:right;">${totC.toStringAsFixed(0)}</td>
        <td style="text-align:right;">${totSD.toStringAsFixed(0)}</td>
        <td style="text-align:right;">${totSC.toStringAsFixed(0)}</td>
      </tr>
    </tbody>
  </table>
</div>''';
      printReportA4Html('Balance Générale — ${widget.store.tenantName}', html);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _periodBar(p)),
            OutlinedButton.icon(
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
              label: const Text('PDF A4 Balance'),
              onPressed: exportBalancePdf,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SingleChildScrollView(
                child: DataTable(
                  columnSpacing: 20,
                  headingRowColor: WidgetStatePropertyAll(p.surfaceAlt),
                  columns: const [
                    DataColumn(label: Text('Compte', style: TextStyle(fontWeight: FontWeight.w900))),
                    DataColumn(label: Text('Intitulé', style: TextStyle(fontWeight: FontWeight.w900))),
                    DataColumn(numeric: true, label: Text('Total Débit', style: TextStyle(fontWeight: FontWeight.w900))),
                    DataColumn(numeric: true, label: Text('Total Crédit', style: TextStyle(fontWeight: FontWeight.w900))),
                    DataColumn(numeric: true, label: Text('Solde Débiteur', style: TextStyle(fontWeight: FontWeight.w900))),
                    DataColumn(numeric: true, label: Text('Solde Créditeur', style: TextStyle(fontWeight: FontWeight.w900))),
                  ],
                  rows: [
                    ...balance.map((r) => DataRow(cells: [
                          DataCell(Text(r.code,
                              style: TextStyle(
                                  fontWeight: FontWeight.w900, color: p.primary))),
                          DataCell(Text(r.label)),
                          DataCell(Text(r.totalDebit.toStringAsFixed(0))),
                          DataCell(Text(r.totalCredit.toStringAsFixed(0))),
                          DataCell(Text(
                            r.soldeDebiteur > 0 ? r.soldeDebiteur.toStringAsFixed(0) : '-',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, color: p.success),
                          )),
                          DataCell(Text(
                            r.soldeCrediteur > 0 ? r.soldeCrediteur.toStringAsFixed(0) : '-',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, color: p.danger),
                          )),
                        ])),
                    DataRow(
                      color: WidgetStatePropertyAll(p.primary.withValues(alpha: 0.1)),
                      cells: [
                        const DataCell(Text('TOTAUX', style: TextStyle(fontWeight: FontWeight.w900))),
                        DataCell(Text('${balance.length} comptes', style: const TextStyle(fontWeight: FontWeight.w800))),
                        DataCell(Text(totD.toStringAsFixed(0), style: const TextStyle(fontWeight: FontWeight.w900))),
                        DataCell(Text(totC.toStringAsFixed(0), style: const TextStyle(fontWeight: FontWeight.w900))),
                        DataCell(Text(totSD.toStringAsFixed(0), style: const TextStyle(fontWeight: FontWeight.w900))),
                        DataCell(Text(totSC.toStringAsFixed(0), style: const TextStyle(fontWeight: FontWeight.w900))),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==================== 4. GRAND LIVRE & PLAN COMPTABLE ====================
  Widget _buildLedgerAndCoaView(PosPalette p, List<_JournalLine> allLines) {
    final accounts = _allAccounts;
    final ledgerLines = allLines
        .where((l) => l.accountCode == _selectedLedgerAccount)
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));

    double running = 0;
    final ledgerWithBal = ledgerLines.map((l) {
      running += (l.debit - l.credit);
      return (l, running);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('📚 Grand Livre par Compte'),
                  selected: !_showPlanComptable,
                  onSelected: (_) => setState(() => _showPlanComptable = false),
                ),
                ChoiceChip(
                  label: Text('📋 Plan Comptable ${_std.id} (${accounts.length})'),
                  selected: _showPlanComptable,
                  onSelected: (_) => setState(() => _showPlanComptable = true),
                ),
              ],
            ),
            if (_showPlanComptable)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 235,
                    child: DropdownButtonFormField<String>(
                      initialValue: _standardId,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Référentiel / Pays',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'PCM',
                            child: Text('🇲🇷 PCM Mauritanie (Officiel)')),
                        DropdownMenuItem(
                            value: 'SYSCOHADA',
                            child: Text('🌍 SYSCOHADA (OHADA)')),
                        DropdownMenuItem(
                            value: 'PCG',
                            child: Text('🇫🇷 PCG International')),
                      ],
                      onChanged: (v) {
                        if (v != null) _setStandard(v);
                      },
                    ),
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('+ Nouveau Compte'),
                    onPressed: _openAddChartAccountDialog,
                  ),
                ],
              )
            else
              SizedBox(
                width: 300,
                child: DropdownButtonFormField<String>(
                  initialValue: accounts.any((a) => a.code == _selectedLedgerAccount)
                      ? _selectedLedgerAccount
                      : accounts.first.code,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Compte à consulter',
                    isDense: true,
                  ),
                  items: accounts
                      .map((a) => DropdownMenuItem(
                            value: a.code,
                            child: Text('${a.code} — ${a.label}',
                                overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedLedgerAccount = v);
                  },
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _showPlanComptable
              ? Container(
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: ListView.separated(
                    itemCount: accounts.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: p.border),
                    itemBuilder: (_, i) {
                      final a = accounts[i];
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: p.primary.withValues(alpha: 0.14),
                          child: Text('C${a.accountClass}',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  color: p.primary)),
                        ),
                        title: Text('${a.code} — ${a.label}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Modifier le N° ou l\'intitulé du compte',
                              icon: Icon(Icons.edit_outlined,
                                  size: 16, color: p.primary),
                              onPressed: () =>
                                  _openAddChartAccountDialog(existing: a),
                            ),
                            TextButton(
                              onPressed: () => setState(() {
                                _selectedLedgerAccount = a.code;
                                _showPlanComptable = false;
                              }),
                              child: const Text('Grand Livre →'),
                            ),
                            if (a.custom)
                              IconButton(
                                icon: Icon(Icons.delete_outline,
                                    size: 16, color: p.danger),
                                onPressed: () {
                                  setState(() => _customAccounts
                                      .removeWhere((x) => x.code == a.code));
                                  _saveCustomAccounts();
                                },
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                )
              : Container(
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: ledgerWithBal.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun mouvement sur le compte $_selectedLedgerAccount (${_accountName(_selectedLedgerAccount)}).',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: ledgerWithBal.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: p.border),
                          itemBuilder: (_, idx) {
                            final (l, bal) = ledgerWithBal[idx];
                            return ListTile(
                              dense: true,
                              title: Text(l.description,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700, fontSize: 12.5)),
                              subtitle: Text('${l.date} · [${l.journal}] ${l.ref}',
                                  style: TextStyle(
                                      fontSize: 11, color: p.textMuted)),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    l.debit > 0
                                        ? '+${l.debit.toStringAsFixed(0)} D'
                                        : '-${l.credit.toStringAsFixed(0)} C',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                      color: l.debit > 0 ? p.success : p.danger,
                                    ),
                                  ),
                                  Text(
                                    'Solde: ${bal.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: p.textMuted),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
        ),
      ],
    );
  }

  Widget _sectionCard({
    required PosPalette p,
    required String title,
    required List<(String, String, Color, bool)> rows,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w900,
              color: p.textPrimary,
            ),
          ),
          const Divider(height: 16),
          ...rows.map((r) => Container(
                padding: EdgeInsets.symmetric(
                    vertical: r.$4 ? 7 : 5, horizontal: r.$4 ? 8 : 2),
                margin: EdgeInsets.only(bottom: r.$4 ? 4 : 0),
                decoration: r.$4
                    ? BoxDecoration(
                        color: r.$3.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      )
                    : null,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        r.$1,
                        style: TextStyle(
                          fontSize: r.$4 ? 13 : 12.5,
                          fontWeight: r.$4 ? FontWeight.w900 : FontWeight.w600,
                          color: r.$4 ? r.$3 : p.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      r.$2,
                      style: TextStyle(
                        fontSize: r.$4 ? 13.5 : 12.5,
                        fontWeight: FontWeight.w900,
                        color: r.$3,
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }
}
