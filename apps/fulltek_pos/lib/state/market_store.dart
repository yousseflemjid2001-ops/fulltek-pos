import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/market_models.dart';
import '../services/depot_pos_link_service.dart';
import '../services/document_barcode_helper.dart';
import '../services/local_storage.dart';
import '../services/web_printer.dart';

/// Dedicated Full·Tek Market MDM Store (Étape 1: Taxonomy/Brands/VAT + Étape 2: Product Master Data).
class MarketStore extends ChangeNotifier {
  String _tenantKey = 'default';

  final List<MarketTaxonomyNode> taxonomy = [];
  final List<MarketBrand> brands = [];
  final List<MarketArticle> articles = [];
  int catalogUpdatedAtMs = 0;
  final Set<String> deletedTaxonomyIds = <String>{};
  final Set<String> deletedBrandIds = <String>{};
  final Set<String> deletedArticleIds = <String>{};
  final Set<String> deletedPromoIds = <String>{};

  void _touchCatalog() {
    final now = DateTime.now().millisecondsSinceEpoch;
    catalogUpdatedAtMs = now > catalogUpdatedAtMs ? now : catalogUpdatedAtMs + 1;
  }
  final List<MarketStockLot> lots = [];
  final List<MarketStockMovement> movements = [];
  final List<MarketGoodsReceipt> receipts = [];
  final List<MarketSaleLineRecord> saleRecords = [];
  final List<MarketPromotion> promotions = [];
  final List<MarketInventorySession> inventorySessions = [];
  final List<MarketKioskTicket> kioskTickets = [];
  final List<MarketKioskTicket> parkedTickets = [];
  final List<MarketVoidLog> voidLogs = [];
  final List<MarketTerminal> terminals = [];
  final List<MarketDraftOrder> draftOrders = [];
  bool reserveStockOnDraftInvoices = false; // Option activable par client
  bool blockZeroNegativeStockSale = false; // Option activable : interdire vente si stock <= 0
  bool blockNegativeTreasuryPayout = false; // Option activable : interdire règlement si compte trésorerie <= 0
  // Paramétrage Alerte Perte / Marge faible à la vente
  bool alertLossOnSale = true;
  bool alertLowMarginOnSale = true;
  double lowMarginThresholdPercent = 5.0;
  /// Base de calcul de la marge brute : 'PMP' (Prix Moyen Pondéré) ou 'LAST_PURCHASE' (Dernier Prix d'Achat).
  String marginCostBasis = 'PMP';

  double costBasisForArticle(MarketArticle art) {
    if (marginCostBasis == 'LAST_PURCHASE') {
      return art.purchasePriceHtMru > 0
          ? art.purchasePriceHtMru
          : art.effectiveCostMru;
    }
    return art.effectiveCostMru;
  }

  void setMarginCostBasis(String mode) {
    final normalized = mode == 'LAST_PURCHASE' ? 'LAST_PURCHASE' : 'PMP';
    if (marginCostBasis == normalized) return;
    marginCostBasis = normalized;
    _save(immediateCloud: true);
    notifyListeners();
  }
  bool blockSaleAtLossOrLowMargin = false;
  // Paramétrage Impression Solde Client sur BL / Facture / Reçu Paiement
  bool printClientBalanceOnBl = false;
  bool printClientBalanceOnInvoice = false;
  bool printClientBalanceOnReceipt = false;
  // Paramétrage Gouvernance Facturation, Numérotation & Calculette Dimensions
  int initialQuoteNumber = 1;
  int initialBlNumber = 1001;
  int initialInvoiceNumber = 1001;
  bool allowChangeInvoiceNumber = false;
  bool allowChangeInvoiceDate = false;
  bool allowChangeBlDate = true;
  bool allowChangePaymentDate = false;
  bool enableDuplicateArticleCheck = true;
  bool enableDimensionCalculator = false;
  bool enableBarcodeDocAccess = true;
  bool printBarcodeQrOnThermalTicket = true;
  bool printBarcodeOnDocs = true; // Code-Barres (Code-128) sur Factures A4 & Tickets 80mm
  bool printQrOnDocs = true; // QR Code sur Factures A4 & Tickets 80mm

  void _syncBarcodeQrGlobals() {
    DocumentBarcodeHelper.globalShowBarcodeOnDocs =
        enableBarcodeDocAccess && printBarcodeOnDocs;
    DocumentBarcodeHelper.globalShowQrOnDocs =
        enableBarcodeDocAccess && printQrOnDocs;
    globalThermalBarcodeQrEnabled =
        printBarcodeQrOnThermalTicket && (printBarcodeOnDocs || printQrOnDocs);
    globalThermalBarcodeEnabled =
        printBarcodeQrOnThermalTicket && printBarcodeOnDocs;
    globalThermalQrEnabled = printBarcodeQrOnThermalTicket && printQrOnDocs;
  }
  // Paramétrage Ticket Code-Barres Balance (CAB) — 100% configurable (Dibal, Rongta, Aclas, Suprema)
  String scaleBarcodePrefix = '22'; // ex: 22, 25, 216 (2 ou 3 chiffres)
  int scaleBarcodePluDigits = 5; // 4 ou 5 caractères pour le PLU
  int scaleBarcodeValueDigits = 5; // 4, 5 ou 6 caractères pour Poids/Montant
  bool scaleBarcodeContainsWeight = true; // true = Poids (g), false = Montant
  bool scaleBarcodeInverseQty = true; // Calculer la Qté à l'inverse (Montant / PU)
  int scaleBarcodeAmountDecimals = 0; // 0 (MRU entier), 2 ou 3 décimales
  String cashRoundingMode = 'FLOOR'; // FLOOR (Faveur Client / Zéro Tatfif) | EXACT (2 décimales) | NEAREST (Standard)
  String dibalLabelTemplateB64 = ''; // Modèle étiquette + MRU + EAN Dibal 500 (capturé 1 fois -> réutilisable partout)
  // Branding « 100 % Mon Enseigne » & Expérience Visuelle (Login, QG Back-Office, Vitrine Client)
  String brandedLoginTheme = 'supermarket'; // supermarket | minimarket | restaurant | fastfood | cafe | wholesale
  String brandedLoginTagline = '';
  String brandedLoginBgUrl = '';
  bool enableVisualHqBackoffice = true;
  bool enableVitrineCustomerDisplay = true;
  final Set<String> pendingPriceLabelArticleIds = {};
  final List<MarketNetworkScale> networkScales = [];
  int _kioskSeq = 1001;
  int _parkedSeq = 1;
  String posInputMode = 'TOUCH'; // 'TOUCH' | 'KEYBOARD' (sans écran tactile)
  String _activeTerminalId = 'term-c1';
  bool hasConfirmedTerminalThisSession = false;

  String get _terminalStorageKey => 'fulltek_market_terminal_id_$_tenantKey';
  String get _autoStartLockStorageKey =>
      'fulltek_market_autostart_lock_$_tenantKey';

  bool get isAutoStartLockedOnThisDevice {
    try {
      return localStorageRead(_autoStartLockStorageKey) == 'true';
    } catch (_) {
      return false;
    }
  }

  void setAutoStartLockForThisDevice(bool locked) {
    try {
      localStorageWrite(_autoStartLockStorageKey, locked ? 'true' : 'false');
    } catch (_) {}
    notifyListeners();
  }

  void pingActiveTerminal({String? staffName}) {
    final t = activeTerminal;
    final idx = terminals.indexWhere((e) => e.id == t.id);
    if (idx == -1) return;
    final cleanStaff = (staffName ?? '').trim();
    terminals[idx] = terminals[idx].copyWith(
      lastHeartbeatAt: DateTime.now(),
      activeStaffName:
          cleanStaff.isNotEmpty ? cleanStaff : terminals[idx].activeStaffName,
      occupiedAt: cleanStaff.isNotEmpty
          ? (terminals[idx].occupiedAt ?? DateTime.now())
          : terminals[idx].occupiedAt,
    );
    _save();
    notifyListeners();
  }

  void toggleTerminalActive(String terminalId, bool active) {
    final idx = terminals.indexWhere((t) => t.id == terminalId);
    if (idx == -1) return;
    terminals[idx] = terminals[idx].copyWith(
      active: active,
      clearOccupied: !active,
    );
    _save(immediateCloud: true);
    notifyListeners();
  }

  void ensureRecommendedPostTypes() {
    final existingRoles = terminals.map((t) => t.role).toSet();
    final defaults = defaultMarketTerminals();
    bool added = false;
    for (final d in defaults) {
      if (!existingRoles.contains(d.role) &&
          !terminals.any((t) => t.code.toUpperCase() == d.code.toUpperCase())) {
        terminals.add(d);
        added = true;
      }
    }
    if (added) {
      _save(immediateCloud: true);
      notifyListeners();
    }
  }

  MarketTerminal get activeTerminal {
    if (terminals.isEmpty) {
      terminals.addAll(defaultMarketTerminals());
    }
    for (final t in terminals) {
      if (t.id == _activeTerminalId && t.active) return t;
    }
    for (final t in terminals) {
      if (t.active) return t;
    }
    return terminals.first;
  }

  List<MarketTerminal> get activeTerminals {
    if (terminals.isEmpty) {
      terminals.addAll(defaultMarketTerminals());
    }
    return terminals.where((t) => t.active).toList();
  }

  late final String localTerminalDeviceId = _initLocalTerminalDeviceId();

  static String _initLocalTerminalDeviceId() {
    try {
      final saved = localStorageRead('fulltek_mkt_term_device_v1');
      if (saved != null && saved.trim().isNotEmpty) return saved.trim();
      final gen = 'MKTDEV-${DateTime.now().microsecondsSinceEpoch}';
      localStorageWrite('fulltek_mkt_term_device_v1', gen);
      return gen;
    } catch (_) {
      return 'MKTDEV-LOCAL';
    }
  }

  String? selectActiveTerminal(
    String terminalId, {
    bool markConfirmed = true,
    String? staffName,
    bool forceTakeover = false,
  }) {
    final idx = terminals.indexWhere((t) => t.id == terminalId);
    if (idx == -1) return 'Terminal introuvable.';
    if (!terminals[idx].active) {
      return '🔴 Le poste ${terminals[idx].code} est désactivé. Réactivez-le dans la gestion des postes.';
    }
    final cleanStaff = (staffName ?? '').trim();
    final isSameLocalTerm = terminalId == _activeTerminalId;
    if (!forceTakeover &&
        terminals[idx].isOccupiedByOther(
          cleanStaff,
          currentDeviceId: localTerminalDeviceId,
          isCurrentLocalTerminal: isSameLocalTerm,
        )) {
      return '🔒 Le terminal ${terminals[idx].code} est déjà ouvert par « ${terminals[idx].activeStaffName} » sur un autre poste.';
    }
    // Libérer uniquement l'ancien terminal qui était occupé par CE MÊME PC physique
    for (int i = 0; i < terminals.length; i++) {
      if (i != idx &&
          terminals[i].activeDeviceId.isNotEmpty &&
          terminals[i].activeDeviceId == localTerminalDeviceId) {
        terminals[i] = terminals[i].copyWith(clearOccupied: true);
      }
    }
    terminals[idx] = terminals[idx].copyWith(
      activeStaffName: cleanStaff.isNotEmpty
          ? cleanStaff
          : terminals[idx].activeStaffName,
      activeDeviceId: localTerminalDeviceId,
      occupiedAt: DateTime.now(),
      lastHeartbeatAt: DateTime.now(),
    );
    _activeTerminalId = terminalId;
    if (markConfirmed) hasConfirmedTerminalThisSession = true;
    try {
      localStorageWrite(_terminalStorageKey, terminalId);
    } catch (_) {}
    _save(immediateCloud: true);
    notifyListeners();
    return null;
  }

  void releaseTerminal(String terminalId) {
    final idx = terminals.indexWhere((t) => t.id == terminalId);
    if (idx == -1) return;
    terminals[idx] = terminals[idx].copyWith(clearOccupied: true);
    _save(immediateCloud: true);
    notifyListeners();
  }

  String nextTicketNumberForActiveTerminal() {
    final t = activeTerminal;
    final idx = terminals.indexWhere((e) => e.id == t.id);
    final prefix = '${t.code.trim().toUpperCase()}-';
    int maxUsed = 1000;
    for (final sr in saleRecords) {
      final tk = sr.ticketNumber.trim().toUpperCase();
      if (tk.startsWith(prefix)) {
        final parsed = int.tryParse(tk.substring(prefix.length));
        if (parsed != null && parsed > maxUsed) {
          maxUsed = parsed;
        }
      }
    }
    final seq = t.nextTicketSeq > maxUsed ? t.nextTicketSeq : (maxUsed + 1);
    if (idx != -1) {
      terminals[idx] = t.copyWith(nextTicketSeq: seq + 1);
      _save(immediateCloud: true);
    }
    return '${t.code}-$seq';
  }

  void upsertTerminal(MarketTerminal terminal) {
    final cleanCode = terminal.code.trim().toUpperCase();
    final updated = terminal.copyWith(
      code: cleanCode.isEmpty ? 'C${terminals.length + 1}' : cleanCode,
      name: terminal.name.trim().isEmpty
          ? 'Caisse ${terminals.length + 1}'
          : terminal.name.trim(),
    );
    final idx = terminals.indexWhere((t) => t.id == updated.id);
    if (idx == -1) {
      terminals.add(updated);
    } else {
      terminals[idx] = updated;
    }
    _save(immediateCloud: true);
    notifyListeners();
  }

  bool deleteTerminal(String id) {
    if (terminals.length <= 1) return false;
    terminals.removeWhere((t) => t.id == id);
    if (_activeTerminalId == id && terminals.isNotEmpty) {
      _activeTerminalId = terminals.first.id;
      try {
        localStorageWrite(_terminalStorageKey, _activeTerminalId);
      } catch (_) {}
    }
    _save(immediateCloud: true);
    notifyListeners();
    return true;
  }

  bool get isKeyboardMode => posInputMode == 'KEYBOARD';

  String get _localInputModeKey => 'fulltek_pos_input_mode_$_tenantKey';

  void setPosInputMode(String mode) {
    final normalized = mode == 'KEYBOARD' ? 'KEYBOARD' : 'TOUCH';
    if (posInputMode == normalized) return;
    posInputMode = normalized;
    localStorageWrite(_localInputModeKey, normalized);
    // Paramètre strictement local au poste (ne pas écraser les autres caisses via Cloud)
    _suppressCloudNotify = true;
    try {
      _save();
    } finally {
      _suppressCloudNotify = false;
    }
    notifyListeners();
  }

  MarketStore() {
    _seedDefaults();
  }

  String get _storageKey => 'fulltek_market_mdm_v1_$_tenantKey';
  String get _articlesIdbKey => 'fulltek_market_articles_idb_v1_$_tenantKey';
  String get _kioskStorageKey => 'fulltek_market_kiosk_v1_$_tenantKey';
  Timer? _idbSaveTimer;
  bool _idbHydrationInFlight = false;
  bool _idbHydratedOnce = false;
  String _lastKioskRaw = '';
  VoidCallback? onLocalChange;
  VoidCallback? onImmediateCloudChange;
  bool _suppressCloudNotify = false;

  bool get hasLocalSavedData {
    try {
      final raw = localStorageRead(_storageKey);
      return raw != null && raw.trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  int get localUpdatedAtMs {
    try {
      final raw = localStorageRead(_storageKey);
      if (raw == null || raw.trim().isEmpty) return 0;
      final m = jsonDecode(raw);
      if (m is Map && m['updatedAtMs'] is num) {
        return (m['updatedAtMs'] as num).toInt();
      }
    } catch (_) {}
    return 0;
  }

  bool _loadedForTenant = false;

  void bindTenant(String tenantCode) {
    final clean = tenantCode.trim().isEmpty ? 'default' : tenantCode.trim();
    if (_tenantKey == clean && _loadedForTenant) return;
    _tenantKey = clean;
    _loadedForTenant = true;
    _load();
  }

  /// Force une sauvegarde locale + push Cloud immédiat (ex: fin d'import CSV massif).
  void flushImmediateCloudSync() {
    _save(immediateCloud: true);
    notifyListeners();
  }

  bool get _isDemoTenant {
    final k = _tenantKey.trim().toUpperCase();
    return k.isEmpty || k == 'DEFAULT' || k == 'DEMO' || k == 'FT-2088';
  }

  void _seedDefaults() {
    terminals
      ..clear()
      ..addAll(defaultMarketTerminals());
    taxonomy.clear();
    brands.clear();
    articles.clear();
    lots.clear();
    movements.clear();
    receipts.clear();
    saleRecords.clear();
    promotions.clear();
    inventorySessions.clear();

    // Only populate demo catalog/families in Demo/Test mode; all new client bases start 100% empty!
    if (!_isDemoTenant) return;

    taxonomy.addAll(defaultMarketTaxonomy());
    brands.addAll(defaultMarketBrands());
    articles.addAll(defaultMarketArticles());
    final now = DateTime.now();
    lots.addAll([
      MarketStockLot(
        id: 'lot-init-lait-1',
        articleId: 'mkt-002',
        lotNumber: 'LOT-TL-26A',
        expiryDate: now.add(const Duration(days: 6)),
        initialQtyBase: 24,
        remainingQtyBase: 24,
        unitCostHtMru: 45,
        receivedAt: now.subtract(const Duration(days: 10)),
        supplierName: 'Top Lait Distribution',
        receiptRef: 'BR-INIT',
      ),
      MarketStockLot(
        id: 'lot-init-lait-2',
        articleId: 'mkt-002',
        lotNumber: 'LOT-TL-26B',
        expiryDate: now.add(const Duration(days: 45)),
        initialQtyBase: 24,
        remainingQtyBase: 24,
        unitCostHtMru: 45,
        receivedAt: now.subtract(const Duration(days: 2)),
        supplierName: 'Top Lait Distribution',
        receiptRef: 'BR-INIT',
      ),
      MarketStockLot(
        id: 'lot-init-pommes-1',
        articleId: 'mkt-004',
        lotNumber: 'LOT-FR-04',
        expiryDate: now.add(const Duration(days: 3)),
        initialQtyBase: 28,
        remainingQtyBase: 28,
        unitCostHtMru: 110,
        receivedAt: now.subtract(const Duration(days: 1)),
        supplierName: 'Marché Central Nouakchott',
        receiptRef: 'BR-INIT',
      ),
    ]);
    promotions.addAll([
      const MarketPromotion(
        id: 'promo-init-2plus1',
        name: 'Offre 2+1 Eau Minérale Tijirit 1.5L',
        type: 'BUY_X_GET_Y',
        targetScope: 'ARTICLE',
        targetId: 'mkt-001',
        buyQty: 2,
        freeQty: 1,
        active: true,
      ),
    ]);
  }

  void _applyJsonMap(Map m) {
    final tList = m['taxonomy'];
    if (tList is List) {
      taxonomy
        ..clear()
        ..addAll(tList
            .whereType<Map>()
            .map((e) =>
                MarketTaxonomyNode.fromJson(Map<String, dynamic>.from(e))));
    }
    final bList = m['brands'];
    if (bList is List) {
      brands
        ..clear()
        ..addAll(bList
            .whereType<Map>()
            .map((e) => MarketBrand.fromJson(Map<String, dynamic>.from(e))));
    }
    final aList = m['articles'];
    if (aList is List) {
      articles
        ..clear()
        ..addAll(aList
            .whereType<Map>()
            .map((e) => MarketArticle.fromJson(Map<String, dynamic>.from(e))));
    }
    final lList = m['lots'];
    if (lList is List) {
      lots
        ..clear()
        ..addAll(lList
            .whereType<Map>()
            .map((e) => MarketStockLot.fromJson(Map<String, dynamic>.from(e))));
    }
    final mvList = m['movements'];
    if (mvList is List) {
      movements
        ..clear()
        ..addAll(mvList
            .whereType<Map>()
            .map((e) =>
                MarketStockMovement.fromJson(Map<String, dynamic>.from(e))));
    }
    final rcList = m['receipts'];
    if (rcList is List) {
      receipts
        ..clear()
        ..addAll(rcList
            .whereType<Map>()
            .map((e) =>
                MarketGoodsReceipt.fromJson(Map<String, dynamic>.from(e))));
    }
    final srList = m['saleRecords'];
    if (srList is List) {
      saleRecords
        ..clear()
        ..addAll(srList
            .whereType<Map>()
            .map((e) =>
                MarketSaleLineRecord.fromJson(Map<String, dynamic>.from(e))));
    }
    final prList = m['promotions'];
    if (prList is List) {
      promotions
        ..clear()
        ..addAll(prList
            .whereType<Map>()
            .map((e) => MarketPromotion.fromJson(Map<String, dynamic>.from(e))));
    }
    final invList = m['inventorySessions'];
    if (invList is List) {
      inventorySessions
        ..clear()
        ..addAll(invList
            .whereType<Map>()
            .map((e) =>
                MarketInventorySession.fromJson(Map<String, dynamic>.from(e))));
    }
    final vList = m['voidLogs'];
    if (vList is List) {
      voidLogs
        ..clear()
        ..addAll(vList
            .whereType<Map>()
            .map((e) => MarketVoidLog.fromJson(Map<String, dynamic>.from(e))));
    }
    final sraList = m['stockRepairAudits'];
    if (sraList is List) {
      stockRepairAudits
        ..clear()
        ..addAll(sraList.whereType<Map>().map((e) =>
            MarketStockRepairAudit.fromJson(Map<String, dynamic>.from(e))));
    }
      final localSavedMode = localStorageRead(_localInputModeKey);
      if (localSavedMode == 'KEYBOARD' || localSavedMode == 'TOUCH') {
        posInputMode = localSavedMode!;
      } else if (m['posInputMode'] == 'KEYBOARD' ||
          m['posInputMode'] == 'TOUCH') {
        posInputMode = '${m['posInputMode']}';
      }
    if (m['kioskSeq'] is num) {
      _kioskSeq = (m['kioskSeq'] as num).toInt();
    }
    final ktList = m['kioskTickets'];
    if (ktList is List) {
      kioskTickets
        ..clear()
        ..addAll(ktList
            .whereType<Map>()
            .map((e) =>
                MarketKioskTicket.fromJson(Map<String, dynamic>.from(e))));
    }
    if (m['parkedSeq'] is num) {
      _parkedSeq = (m['parkedSeq'] as num).toInt();
    }
    final pkList = m['parkedTickets'];
    if (pkList is List) {
      parkedTickets
        ..clear()
        ..addAll(pkList
            .whereType<Map>()
            .map((e) =>
                MarketKioskTicket.fromJson(Map<String, dynamic>.from(e))));
    }
    final pplList = m['pendingPriceLabelArticleIds'];
    if (pplList is List) {
      pendingPriceLabelArticleIds
        ..clear()
        ..addAll(pplList.map((e) => '$e').where((e) => e.isNotEmpty));
    }
    final termList = m['terminals'];
    if (termList is List && termList.isNotEmpty) {
      terminals
        ..clear()
        ..addAll(termList
            .whereType<Map>()
            .map((e) => MarketTerminal.fromJson(Map<String, dynamic>.from(e))));
    } else if (terminals.isEmpty) {
      terminals.addAll(defaultMarketTerminals());
    }
    reserveStockOnDraftInvoices = m['reserveStockOnDraftInvoices'] == true;
    blockZeroNegativeStockSale = m['blockZeroNegativeStockSale'] == true;
    blockNegativeTreasuryPayout = m['blockNegativeTreasuryPayout'] == true;
    alertLossOnSale = m['alertLossOnSale'] != false;
    alertLowMarginOnSale = m['alertLowMarginOnSale'] != false;
    if (m['lowMarginThresholdPercent'] is num) {
      lowMarginThresholdPercent =
          (m['lowMarginThresholdPercent'] as num).toDouble().clamp(0.0, 100.0);
    }
    if (m['marginCostBasis'] == 'LAST_PURCHASE' ||
        m['marginCostBasis'] == 'PMP') {
      marginCostBasis = '${m['marginCostBasis']}';
    }
    blockSaleAtLossOrLowMargin = m['blockSaleAtLossOrLowMargin'] == true;
    printClientBalanceOnBl = m['printClientBalanceOnBl'] == true;
    printClientBalanceOnInvoice = m['printClientBalanceOnInvoice'] == true;
    printClientBalanceOnReceipt = m['printClientBalanceOnReceipt'] == true;
    if (m['initialQuoteNumber'] is num) {
      initialQuoteNumber = (m['initialQuoteNumber'] as num).toInt().clamp(1, 999999);
    }
    if (m['initialBlNumber'] is num) {
      initialBlNumber = (m['initialBlNumber'] as num).toInt().clamp(1, 999999);
    }
    if (m['initialInvoiceNumber'] is num) {
      initialInvoiceNumber = (m['initialInvoiceNumber'] as num).toInt().clamp(1, 999999);
    }
    allowChangeInvoiceNumber = m['allowChangeInvoiceNumber'] == true;
    allowChangeInvoiceDate = m['allowChangeInvoiceDate'] == true;
    allowChangeBlDate = m['allowChangeBlDate'] != false;
    allowChangePaymentDate = m['allowChangePaymentDate'] == true;
    enableDuplicateArticleCheck = m['enableDuplicateArticleCheck'] != false;
    enableDimensionCalculator = m['enableDimensionCalculator'] == true;
    enableBarcodeDocAccess = m['enableBarcodeDocAccess'] != false;
    printBarcodeQrOnThermalTicket = m['printBarcodeQrOnThermalTicket'] != false;
    printBarcodeOnDocs = m['printBarcodeOnDocs'] != false;
    printQrOnDocs = m['printQrOnDocs'] != false;
    _syncBarcodeQrGlobals();
    if (m['multiDepotLedger'] is Map) {
      DepotPosLinkService.importJsonMap(
        _tenantKey,
        Map<String, dynamic>.from(m['multiDepotLedger'] as Map),
      );
    }
    if (m['scaleBarcodePrefix'] != null &&
        '${m['scaleBarcodePrefix']}'.trim().isNotEmpty) {
      scaleBarcodePrefix = '${m['scaleBarcodePrefix']}'
          .replaceAll(RegExp(r'\D'), '');
      if (scaleBarcodePrefix.isEmpty) scaleBarcodePrefix = '22';
    }
    if (m['scaleBarcodePluDigits'] is num) {
      scaleBarcodePluDigits =
          (m['scaleBarcodePluDigits'] as num).toInt().clamp(3, 6);
    }
    if (m['scaleBarcodeValueDigits'] is num) {
      scaleBarcodeValueDigits =
          (m['scaleBarcodeValueDigits'] as num).toInt().clamp(4, 6);
    }
    if (m['scaleBarcodeContainsWeight'] is bool) {
      scaleBarcodeContainsWeight = m['scaleBarcodeContainsWeight'] as bool;
    }
    if (m['scaleBarcodeInverseQty'] is bool) {
      scaleBarcodeInverseQty = m['scaleBarcodeInverseQty'] as bool;
    }
    if (m['scaleBarcodeAmountDecimals'] is num) {
      scaleBarcodeAmountDecimals =
          (m['scaleBarcodeAmountDecimals'] as num).toInt().clamp(0, 3);
    }
    if (m['cashRoundingMode'] == 'FLOOR' ||
        m['cashRoundingMode'] == 'EXACT' ||
        m['cashRoundingMode'] == 'NEAREST') {
      cashRoundingMode = '${m['cashRoundingMode']}';
    }
    if (m['dibalLabelTemplateB64'] is String) {
      dibalLabelTemplateB64 = (m['dibalLabelTemplateB64'] as String).trim();
    }
    brandedLoginTheme = '${m['brandedLoginTheme'] ?? 'supermarket'}';
    brandedLoginTagline = '${m['brandedLoginTagline'] ?? ''}';
    brandedLoginBgUrl = '${m['brandedLoginBgUrl'] ?? ''}';
    enableVisualHqBackoffice = m['enableVisualHqBackoffice'] != false;
    enableVitrineCustomerDisplay = m['enableVitrineCustomerDisplay'] != false;
    final drList = m['draftOrders'];
    if (drList is List) {
      draftOrders
        ..clear()
        ..addAll(drList
            .whereType<Map>()
            .map((e) => MarketDraftOrder.fromJson(Map<String, dynamic>.from(e))));
    }
    final scList = m['networkScales'];
    if (scList is List) {
      networkScales
        ..clear()
        ..addAll(scList
            .whereType<Map>()
            .map((e) =>
                MarketNetworkScale.fromJson(Map<String, dynamic>.from(e))));
    }
    if (m['catalogUpdatedAtMs'] is num) {
      catalogUpdatedAtMs = (m['catalogUpdatedAtMs'] as num).toInt();
    }
    if (m['deletedTaxonomyIds'] is List) {
      deletedTaxonomyIds
        ..clear()
        ..addAll((m['deletedTaxonomyIds'] as List).map((e) => '$e').where((s) => s.isNotEmpty));
    }
    if (m['deletedBrandIds'] is List) {
      deletedBrandIds
        ..clear()
        ..addAll((m['deletedBrandIds'] as List).map((e) => '$e').where((s) => s.isNotEmpty));
    }
    if (m['deletedArticleIds'] is List) {
      deletedArticleIds
        ..clear()
        ..addAll((m['deletedArticleIds'] as List).map((e) => '$e').where((s) => s.isNotEmpty));
    }
    if (m['deletedPromoIds'] is List) {
      deletedPromoIds
        ..clear()
        ..addAll((m['deletedPromoIds'] as List).map((e) => '$e').where((s) => s.isNotEmpty));
    }
    // Keep per-device selected terminal strictly local to this PC/browser
    try {
      final savedTermId = localStorageRead(_terminalStorageKey);
      if (savedTermId != null &&
          savedTermId.trim().isNotEmpty &&
          terminals.any((t) => t.id == savedTermId.trim())) {
        _activeTerminalId = savedTermId.trim();
      }
    } catch (_) {}
  }

  void _load() {
    _seedDefaults();
    try {
      final raw = localStorageRead(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) {
          _applyJsonMap(m);
        }
      }
    } catch (_) {
      // keep defaults if localStorage unavailable or corrupted
    }
    syncKioskTicketsFromStorage(notify: false);
    if (articles.isEmpty) {
      _idbHydratedOnce = false;
      unawaited(_restoreArticlesFromIdbAsync());
    }
    notifyListeners();
  }

  Future<void> _restoreArticlesFromIdbAsync() async {
    if (_idbHydrationInFlight || _idbHydratedOnce) return;
    _idbHydrationInFlight = true;
    final expectedTenant = _tenantKey;
    try {
      final raw = await localLargeReadAsync(_articlesIdbKey);
      if (raw == null || raw.trim().isEmpty) return;
      if (_tenantKey != expectedTenant) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final savedTenant = '${decoded['tenant'] ?? ''}';
      if (savedTenant.isNotEmpty && savedTenant != expectedTenant) return;
      final idbArts = decoded['articles'];
      if (idbArts is! List || idbArts.isEmpty) return;
      final idbCatTs = (decoded['catalogUpdatedAtMs'] as num?)?.toInt() ?? 0;
      // Ne jamais écraser un catalogue plus récent déjà chargé depuis le Cloud
      if (articles.isNotEmpty && idbCatTs < catalogUpdatedAtMs) return;
      if (articles.length >= idbArts.length && idbCatTs <= catalogUpdatedAtMs) {
        return;
      }
      final parsed = idbArts
          .whereType<Map>()
          .map((e) => MarketArticle.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      if (parsed.isEmpty || _tenantKey != expectedTenant) return;
      if (articles.isNotEmpty && idbCatTs < catalogUpdatedAtMs) return;
      articles
        ..clear()
        ..addAll(parsed);
      if (idbCatTs > catalogUpdatedAtMs) {
        catalogUpdatedAtMs = idbCatTs;
      }
      _idbHydratedOnce = true;
      notifyListeners();
    } catch (_) {
    } finally {
      _idbHydrationInFlight = false;
    }
  }

  void _scheduleArticlesIdbSave({bool immediate = false}) {
    _idbSaveTimer?.cancel();
    final key = _articlesIdbKey;
    final tenant = _tenantKey;
    _idbSaveTimer = Timer(
      Duration(milliseconds: immediate ? 250 : 900),
      () {
        _idbSaveTimer = null;
        if (_tenantKey != tenant) return;
        if (articles.isEmpty) {
          unawaited(localLargeRemoveAsync(key));
          return;
        }
        try {
          final encoded = jsonEncode({
            'tenant': tenant,
            'catalogUpdatedAtMs': catalogUpdatedAtMs,
            'savedAtMs': DateTime.now().millisecondsSinceEpoch,
            'articles': articles.map((a) => a.toJson()).toList(),
          });
          unawaited(localLargeWriteAsync(key, encoded));
        } catch (_) {}
      },
    );
  }

  Map<String, dynamic> exportSnapshot() => {
        'taxonomy': taxonomy.map((e) => e.toJson()).toList(),
        'brands': brands.map((e) => e.toJson()).toList(),
        'articles': articles.map((e) => e.toJson()).toList(),
        'lots': lots.map((e) => e.toJson()).toList(),
        'movements': movements.take(2000).map((e) => e.toJson()).toList(),
        'receipts': receipts.take(200).map((e) => e.toJson()).toList(),
        'saleRecords': saleRecords.take(1000).map((e) => e.toJson()).toList(),
        'stockRepairAudits':
            stockRepairAudits.take(100).map((e) => e.toJson()).toList(),
        'promotions': promotions.map((e) => e.toJson()).toList(),
        'inventorySessions':
            inventorySessions.take(200).map((e) => e.toJson()).toList(),
        'voidLogs': voidLogs.take(300).map((e) => e.toJson()).toList(),
        'posInputMode': posInputMode,
        'kioskSeq': _kioskSeq,
        'kioskTickets': kioskTickets.take(100).map((e) => e.toJson()).toList(),
        'parkedSeq': _parkedSeq,
        'parkedTickets':
            parkedTickets.take(100).map((e) => e.toJson()).toList(),
        'pendingPriceLabelArticleIds': pendingPriceLabelArticleIds.toList(),
        'terminals': terminals.map((e) => e.toJson()).toList(),
        'reserveStockOnDraftInvoices': reserveStockOnDraftInvoices,
        'blockZeroNegativeStockSale': blockZeroNegativeStockSale,
        'blockNegativeTreasuryPayout': blockNegativeTreasuryPayout,
        'alertLossOnSale': alertLossOnSale,
        'alertLowMarginOnSale': alertLowMarginOnSale,
        'lowMarginThresholdPercent': lowMarginThresholdPercent,
        'marginCostBasis': marginCostBasis,
        'blockSaleAtLossOrLowMargin': blockSaleAtLossOrLowMargin,
        'printClientBalanceOnBl': printClientBalanceOnBl,
        'printClientBalanceOnInvoice': printClientBalanceOnInvoice,
        'printClientBalanceOnReceipt': printClientBalanceOnReceipt,
        'initialQuoteNumber': initialQuoteNumber,
        'initialBlNumber': initialBlNumber,
        'initialInvoiceNumber': initialInvoiceNumber,
        'allowChangeInvoiceNumber': allowChangeInvoiceNumber,
        'allowChangeInvoiceDate': allowChangeInvoiceDate,
        'allowChangeBlDate': allowChangeBlDate,
        'allowChangePaymentDate': allowChangePaymentDate,
        'enableDuplicateArticleCheck': enableDuplicateArticleCheck,
        'enableDimensionCalculator': enableDimensionCalculator,
        'enableBarcodeDocAccess': enableBarcodeDocAccess,
        'printBarcodeQrOnThermalTicket': printBarcodeQrOnThermalTicket,
        'printBarcodeOnDocs': printBarcodeOnDocs,
        'printQrOnDocs': printQrOnDocs,
        'scaleBarcodePrefix': scaleBarcodePrefix,
        'scaleBarcodePluDigits': scaleBarcodePluDigits,
        'scaleBarcodeValueDigits': scaleBarcodeValueDigits,
        'scaleBarcodeContainsWeight': scaleBarcodeContainsWeight,
        'scaleBarcodeInverseQty': scaleBarcodeInverseQty,
        'scaleBarcodeAmountDecimals': scaleBarcodeAmountDecimals,
        'cashRoundingMode': cashRoundingMode,
        'dibalLabelTemplateB64': dibalLabelTemplateB64,
        'brandedLoginTheme': brandedLoginTheme,
        'brandedLoginTagline': brandedLoginTagline,
        'brandedLoginBgUrl': brandedLoginBgUrl,
        'enableVisualHqBackoffice': enableVisualHqBackoffice,
        'enableVitrineCustomerDisplay': enableVitrineCustomerDisplay,
        'draftOrders': draftOrders.take(200).map((e) => e.toJson()).toList(),
        'networkScales': networkScales.map((e) => e.toJson()).toList(),
        'multiDepotLedger':
            DepotPosLinkService.exportJsonMap(_tenantKey, isMarket: true),
        'explicitEmpty': articles.isEmpty && taxonomy.isEmpty,
        'catalogUpdatedAtMs': catalogUpdatedAtMs,
        'deletedTaxonomyIds': deletedTaxonomyIds.toList(),
        'deletedBrandIds': deletedBrandIds.toList(),
        'deletedArticleIds': deletedArticleIds.toList(),
        'deletedPromoIds': deletedPromoIds.toList(),
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      };

  /// Fusionne sans jamais écraser les journaux multi-caisses (Ventes C1/C2, Mouvements, BR, Inventaires, Annulations).
  /// Immunisé contre les décalages d'horloge Windows entre PC 1 et PC 2 !
  bool mergeTransactionalLedgers(Map<String, dynamic> cloudMap,
      {bool notify = true,
      bool applyStockDeltas = true,
      bool syncArticlesFromCloud = false}) {
    bool changed = false;
    _suppressCloudNotify = true;
    try {
      final srList = cloudMap['saleRecords'];
      if (srList is List && srList.isNotEmpty) {
        final existingIds = saleRecords.map((e) => e.id).toSet();
        for (final raw in srList.whereType<Map>()) {
          final item = MarketSaleLineRecord.fromJson(
              Map<String, dynamic>.from(raw));
          if (existingIds.add(item.id)) {
            saleRecords.add(item);
            changed = true;
          }
        }
        if (changed) {
          saleRecords.sort((a, b) => b.soldAt.compareTo(a.soldAt));
          if (saleRecords.length > 1500) {
            saleRecords.removeRange(1500, saleRecords.length);
          }
        }
      }
      final mvList = cloudMap['movements'];
      if (mvList is List && mvList.isNotEmpty) {
        final existingIds = movements.map((e) => e.id).toSet();
        bool mvAdded = false;
        for (final raw in mvList.whereType<Map>()) {
          final item =
              MarketStockMovement.fromJson(Map<String, dynamic>.from(raw));
          if (existingIds.add(item.id)) {
            movements.add(item);
            mvAdded = true;
            // Appliquer le delta de stock de tout mouvement distant (ex: vente B2B ou caisse faite sur PC3)
            if (applyStockDeltas && item.qtyDeltaBase.abs() > 0.00001) {
              final aIdx = articles.indexWhere((a) => a.id == item.articleId);
              if (aIdx != -1 &&
                  !dirtyCloudArticleIds.contains(item.articleId) &&
                  !_shouldSkipReplayingMovement(articles[aIdx], item)) {
                articles[aIdx] = articles[aIdx].copyWith(
                  currentStockBaseUnit:
                      articles[aIdx].currentStockBaseUnit + item.qtyDeltaBase,
                );
              }
            }
          }
        }
        if (mvAdded) {
          movements.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          if (applyStockDeltas) {
            DepotPosLinkService.reconcileWithCatalog(
              _tenantKey,
              isMarket: true,
              catalogStockByItemId: {
                for (final a in articles) a.id: a.currentStockBaseUnit,
              },
            );
          }
          changed = true;
        }
      }
      final rcList = cloudMap['receipts'];
      if (rcList is List && rcList.isNotEmpty) {
        final existingIds = receipts.map((e) => e.id).toSet();
        bool rcAdded = false;
        for (final raw in rcList.whereType<Map>()) {
          final item =
              MarketGoodsReceipt.fromJson(Map<String, dynamic>.from(raw));
          if (existingIds.add(item.id)) {
            receipts.add(item);
            rcAdded = true;
          }
        }
        if (rcAdded) {
          receipts.sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
          changed = true;
        }
      }
      final invList = cloudMap['inventorySessions'];
      if (invList is List && invList.isNotEmpty) {
        final existingIds = inventorySessions.map((e) => e.id).toSet();
        bool invAdded = false;
        for (final raw in invList.whereType<Map>()) {
          final item = MarketInventorySession.fromJson(
              Map<String, dynamic>.from(raw));
          if (existingIds.add(item.id)) {
            inventorySessions.add(item);
            invAdded = true;
          }
        }
        if (invAdded) {
          inventorySessions.sort((a, b) => b.countedAt.compareTo(a.countedAt));
          changed = true;
        }
      }
      final vList = cloudMap['voidLogs'];
      if (vList is List && vList.isNotEmpty) {
        final existingIds = voidLogs.map((e) => e.id).toSet();
        bool vAdded = false;
        for (final raw in vList.whereType<Map>()) {
          final item = MarketVoidLog.fromJson(Map<String, dynamic>.from(raw));
          if (existingIds.add(item.id)) {
            voidLogs.add(item);
            vAdded = true;
          }
        }
        if (vAdded) {
          voidLogs.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          changed = true;
        }
      }
      // Anti-résurrection : tout ticket déjà annulé (SALE_REFUND dans voidLogs) ne doit JAMAIS réapparaître dans saleRecords
      final refundedSet = _refundedTicketNumbers;
      if (refundedSet.isNotEmpty) {
        final beforeSr = saleRecords.length;
        saleRecords.removeWhere(
            (r) => refundedSet.contains(r.ticketNumber.trim().toUpperCase()));
        if (saleRecords.length != beforeSr) changed = true;
      }
      // Fusion sécurisée du catalogue (Familles, Marques, Promos) basée sur catalogUpdatedAtMs
      final cloudCatTs = (cloudMap['catalogUpdatedAtMs'] as num?)?.toInt() ?? 0;
      final cloudDelTax = ((cloudMap['deletedTaxonomyIds'] as List?) ?? const [])
          .map((e) => '$e')
          .where((s) => s.isNotEmpty)
          .toSet();
      if (cloudDelTax.isNotEmpty) {
        deletedTaxonomyIds.addAll(cloudDelTax);
        final before = taxonomy.length;
        taxonomy.removeWhere((t) => deletedTaxonomyIds.contains(t.id));
        if (taxonomy.length != before) changed = true;
      }
      final cloudDelBr = ((cloudMap['deletedBrandIds'] as List?) ?? const [])
          .map((e) => '$e')
          .where((s) => s.isNotEmpty)
          .toSet();
      if (cloudDelBr.isNotEmpty) {
        deletedBrandIds.addAll(cloudDelBr);
        final before = brands.length;
        brands.removeWhere((b) => deletedBrandIds.contains(b.id));
        if (brands.length != before) changed = true;
      }
      final cloudDelPr = ((cloudMap['deletedPromoIds'] as List?) ?? const [])
          .map((e) => '$e')
          .where((s) => s.isNotEmpty)
          .toSet();
      if (cloudDelPr.isNotEmpty) {
        deletedPromoIds.addAll(cloudDelPr);
        final before = promotions.length;
        promotions.removeWhere((p) => deletedPromoIds.contains(p.id));
        if (promotions.length != before) changed = true;
      }
      final cloudCatalogNewer = cloudCatTs > catalogUpdatedAtMs;
      final cTaxList = cloudMap['taxonomy'];
      if (cTaxList is List && cTaxList.isNotEmpty) {
        for (final raw in cTaxList.whereType<Map>()) {
          final node =
              MarketTaxonomyNode.fromJson(Map<String, dynamic>.from(raw));
          if (deletedTaxonomyIds.contains(node.id)) continue;
          final idx = taxonomy.indexWhere((t) => t.id == node.id);
          if (idx == -1) {
            taxonomy.add(node);
            changed = true;
          } else if (cloudCatalogNewer &&
              (taxonomy[idx].nameFr != node.nameFr ||
                  taxonomy[idx].nameAr != node.nameAr ||
                  taxonomy[idx].code != node.code ||
                  taxonomy[idx].parentId != node.parentId ||
                  taxonomy[idx].defaultVatPercent != node.defaultVatPercent ||
                  taxonomy[idx].targetMarginPercent !=
                      node.targetMarginPercent)) {
            taxonomy[idx] = node;
            changed = true;
          }
        }
      }
      final cBrList = cloudMap['brands'];
      if (cBrList is List && cBrList.isNotEmpty) {
        for (final raw in cBrList.whereType<Map>()) {
          final b = MarketBrand.fromJson(Map<String, dynamic>.from(raw));
          if (deletedBrandIds.contains(b.id)) continue;
          final idx = brands.indexWhere((x) => x.id == b.id);
          if (idx == -1) {
            brands.add(b);
            changed = true;
          } else if (cloudCatalogNewer && brands[idx].name != b.name) {
            brands[idx] = b;
            changed = true;
          }
        }
      }
      final cPrList = cloudMap['promotions'];
      if (cPrList is List && cPrList.isNotEmpty) {
        for (final raw in cPrList.whereType<Map>()) {
          final pr = MarketPromotion.fromJson(Map<String, dynamic>.from(raw));
          if (deletedPromoIds.contains(pr.id)) continue;
          final idx = promotions.indexWhere((x) => x.id == pr.id);
          if (idx == -1) {
            promotions.add(pr);
            changed = true;
          } else if (cloudCatalogNewer) {
            promotions[idx] = pr;
            changed = true;
          }
        }
      }
      if (cloudCatTs > catalogUpdatedAtMs) {
        catalogUpdatedAtMs = cloudCatTs;
        changed = true;
      }
      // Synchroniser aussi les fiches articles (PMP, Prix, Famille, Stock autoritaire Cloud)
      final cloudDelArt = ((cloudMap['deletedArticleIds'] as List?) ?? const [])
          .map((e) => '$e')
          .where((s) => s.isNotEmpty)
          .toSet();
      if (cloudDelArt.isNotEmpty) {
        deletedArticleIds.addAll(cloudDelArt);
        final before = articles.length;
        articles.removeWhere((a) => deletedArticleIds.contains(a.id));
        if (articles.length != before) changed = true;
      }
      final cArtList = cloudMap['articles'];
      if (cArtList is List &&
          cArtList.isNotEmpty &&
          (syncArticlesFromCloud || cloudCatalogNewer)) {
        bool artStockUpdated = false;
        // O(1) index map to support 15,000-20,000+ articles without O(N²) browser freeze
        final artIdxById = <String, int>{
          for (int i = 0; i < articles.length; i++) articles[i].id: i,
        };
        for (final raw in cArtList.whereType<Map>()) {
          final remoteArt =
              MarketArticle.fromJson(Map<String, dynamic>.from(raw));
          if (deletedArticleIds.contains(remoteArt.id)) continue;
          // Ne JAMAIS écraser un article modifié localement tant que son envoi Cloud Delta n'est pas confirmé !
          if (dirtyCloudArticleIds.contains(remoteArt.id)) continue;
          final idx = artIdxById[remoteArt.id];
          if (idx == null) {
            artIdxById[remoteArt.id] = articles.length;
            articles.add(remoteArt);
            artStockUpdated = true;
            changed = true;
          } else {
            final cur = articles[idx];
            final nextStock = syncArticlesFromCloud
                ? remoteArt.currentStockBaseUnit
                : cur.currentStockBaseUnit;
            final diff = (cur.currentStockBaseUnit - nextStock).abs() > 0.001 ||
                (cur.pmpCostMru - remoteArt.pmpCostMru).abs() > 0.01 ||
                (cur.purchasePriceHtMru - remoteArt.purchasePriceHtMru).abs() >
                    0.01 ||
                cur.nameFr != remoteArt.nameFr ||
                cur.retailPriceMru != remoteArt.retailPriceMru ||
                cur.familleId != remoteArt.familleId ||
                cur.primaryBarcode != remoteArt.primaryBarcode ||
                cur.pluCode != remoteArt.pluCode ||
                cur.status != remoteArt.status ||
                cur.aliasBarcodes.join('|') !=
                    remoteArt.aliasBarcodes.join('|');
            if (diff) {
              // Toujours préserver la Référence SKU d'origine (non modifiable)
              articles[idx] = remoteArt.copyWith(
                sku: cur.sku,
                currentStockBaseUnit: nextStock,
              );
              artStockUpdated = true;
              changed = true;
            }
          }
        }
        if (artStockUpdated) {
          DepotPosLinkService.reconcileWithCatalog(
            _tenantKey,
            isMarket: true,
            catalogStockByItemId: {
              for (final a in articles) a.id: a.currentStockBaseUnit,
            },
          );
        }
      }
      if (changed && articles.length <= 4500) {
        final snap = exportSnapshot();
        if (cloudMap['updatedAtMs'] is num) {
          snap['updatedAtMs'] = cloudMap['updatedAtMs'];
        }
        localStorageWrite(_storageKey, jsonEncode(snap));
      }
    } catch (_) {
    } finally {
      _suppressCloudNotify = false;
    }
    if (changed && notify) notifyListeners();
    return changed;
  }

  /// Fusionne en temps réel sur le Réseau Local (Wi-Fi / LAN sans Internet)
  /// les ventes, mouvements de stock (avec delta sur le stock live), réceptions BR,
  /// annulations, compteurs tickets monotones et ajouts/modifications catalogue d'un autre poste Caisse.
  bool mergeLanPeerSnapshot(Map<String, dynamic> peer, {bool notify = true}) {
    final prevMoveIds = movements.map((m) => m.id).toSet();
    final curLocalTs = localUpdatedAtMs;
    bool changed = mergeTransactionalLedgers(peer, notify: false, applyStockDeltas: false);

    _suppressCloudNotify = true;
    try {
      // 1. Appliquer les nouveaux articles / familles / marques / promos créés hors-ligne sur un autre poste
      final peerCatTs = (peer['catalogUpdatedAtMs'] as num?)?.toInt() ?? 0;
      final peerCatalogNewer = peerCatTs > catalogUpdatedAtMs;
      final rawTax = peer['taxonomy'];
      if (rawTax is List && rawTax.isNotEmpty) {
        final byId = {for (final t in taxonomy) t.id: t};
        for (final r in rawTax.whereType<Map>()) {
          final node =
              MarketTaxonomyNode.fromJson(Map<String, dynamic>.from(r));
          if (deletedTaxonomyIds.contains(node.id)) continue;
          if (!byId.containsKey(node.id) || peerCatalogNewer) {
            final idx = taxonomy.indexWhere((x) => x.id == node.id);
            if (idx == -1) {
              taxonomy.add(node);
              changed = true;
            } else if (peerCatalogNewer &&
                (taxonomy[idx].nameFr != node.nameFr ||
                    taxonomy[idx].nameAr != node.nameAr ||
                    taxonomy[idx].code != node.code)) {
              taxonomy[idx] = node;
              changed = true;
            }
          }
        }
      }

      final rawBrands = peer['brands'];
      if (rawBrands is List && rawBrands.isNotEmpty) {
        final byId = {for (final b in brands) b.id: b};
        for (final r in rawBrands.whereType<Map>()) {
          final b = MarketBrand.fromJson(Map<String, dynamic>.from(r));
          if (!byId.containsKey(b.id)) {
            brands.add(b);
            changed = true;
          }
        }
      }

      final rawPromos = peer['promotions'];
      if (rawPromos is List && rawPromos.isNotEmpty) {
        final byId = {for (final pr in promotions) pr.id: pr};
        for (final r in rawPromos.whereType<Map>()) {
          final pr = MarketPromotion.fromJson(Map<String, dynamic>.from(r));
          if (!byId.containsKey(pr.id)) {
            promotions.add(pr);
            changed = true;
          }
        }
      }

      final newlyImportedArticleIds = <String>{};
      final artIdxById = <String, int>{
        for (int i = 0; i < articles.length; i++) articles[i].id: i,
      };
      final rawArtsCombined = <dynamic>[
        if (peer['articles'] is List) ...(peer['articles'] as List),
        if (peer['updatedArticles'] is List) ...(peer['updatedArticles'] as List),
      ];
      if (rawArtsCombined.isNotEmpty) {
        for (final r in rawArtsCombined.whereType<Map>()) {
          final art = MarketArticle.fromJson(Map<String, dynamic>.from(r));
          if (deletedArticleIds.contains(art.id)) continue;
          if (dirtyCloudArticleIds.contains(art.id)) continue;
          final idx = artIdxById[art.id];
          if (idx == null) {
            artIdxById[art.id] = articles.length;
            articles.add(art);
            newlyImportedArticleIds.add(art.id);
            changed = true;
          } else if (peerCatTs > curLocalTs ||
              peer['updatedArticles'] is List) {
            // Mettre à jour fiche (code-barres, PLU, prix, désignation) tout en conservant SKU & stock local
            final cur = articles[idx];
            final updated = art.copyWith(
              sku: cur.sku,
              currentStockBaseUnit: cur.currentStockBaseUnit,
            );
            if (cur.nameFr != updated.nameFr ||
                cur.nameAr != updated.nameAr ||
                cur.retailPriceMru != updated.retailPriceMru ||
                cur.purchasePriceHtMru != updated.purchasePriceHtMru ||
                cur.pmpCostMru != updated.pmpCostMru ||
                cur.familleId != updated.familleId ||
                cur.primaryBarcode != updated.primaryBarcode ||
                cur.pluCode != updated.pluCode ||
                cur.status != updated.status ||
                cur.aliasBarcodes.join('|') !=
                    updated.aliasBarcodes.join('|')) {
              articles[idx] = updated;
              changed = true;
            }
          }
        }
      }

      // 2. Appliquer les deltas de stock des NOUVEAUX mouvements reçus d'une autre caisse LAN
      bool lanStockChanged = false;
      for (final mv in movements) {
        if (prevMoveIds.contains(mv.id)) continue;
        if (newlyImportedArticleIds.contains(mv.articleId)) continue;
        final aIdx = artIdxById[mv.articleId];
        if (aIdx != null &&
            !dirtyCloudArticleIds.contains(mv.articleId) &&
            !_shouldSkipReplayingMovement(articles[aIdx], mv)) {
          articles[aIdx] = articles[aIdx].copyWith(
            currentStockBaseUnit:
                articles[aIdx].currentStockBaseUnit + mv.qtyDeltaBase,
          );
          lanStockChanged = true;
          changed = true;
        }
      }
      if (lanStockChanged) {
        DepotPosLinkService.reconcileWithCatalog(
          _tenantKey,
          isMarket: true,
          catalogStockByItemId: {
            for (final a in articles) a.id: a.currentStockBaseUnit,
          },
        );
      }

      // 2b. Fusionner les lots DLC, sessions d'inventaire, brouillons/commandes et tickets en attente
      final rawLots = peer['lots'];
      if (rawLots is List && rawLots.isNotEmpty) {
        final byId = {for (final l in lots) l.id: l};
        for (final r in rawLots.whereType<Map>()) {
          final lot = MarketStockLot.fromJson(Map<String, dynamic>.from(r));
          if (!byId.containsKey(lot.id)) {
            lots.add(lot);
            changed = true;
          }
        }
      }

      final rawInv = peer['inventorySessions'];
      if (rawInv is List && rawInv.isNotEmpty) {
        final byId = {for (final s in inventorySessions) s.id: s};
        for (final r in rawInv.whereType<Map>()) {
          final sess =
              MarketInventorySession.fromJson(Map<String, dynamic>.from(r));
          if (!byId.containsKey(sess.id)) {
            inventorySessions.insert(0, sess);
            changed = true;
          }
        }
      }

      final rawDrafts = peer['draftOrders'];
      if (rawDrafts is List && rawDrafts.isNotEmpty) {
        for (final r in rawDrafts.whereType<Map>()) {
          final d = MarketDraftOrder.fromJson(Map<String, dynamic>.from(r));
          final idx = draftOrders.indexWhere((x) => x.id == d.id);
          if (idx == -1) {
            draftOrders.insert(0, d);
            changed = true;
          } else if (d.status != draftOrders[idx].status &&
              d.status == 'RECEIVED') {
            draftOrders[idx] = d;
            changed = true;
          }
        }
      }

      final rawParked = peer['parkedTickets'];
      if (rawParked is List && rawParked.isNotEmpty) {
        final byId = {for (final p in parkedTickets) p.id: p};
        for (final r in rawParked.whereType<Map>()) {
          final pt = MarketKioskTicket.fromJson(Map<String, dynamic>.from(r));
          if (!byId.containsKey(pt.id)) {
            parkedTickets.insert(0, pt);
            changed = true;
          }
        }
      }

      // 3. Synchroniser les caisses (C1/C2/C3) et verrouiller nextTicketSeq de façon monotone
      final rawTerms = peer['terminals'];
      if (rawTerms is List && rawTerms.isNotEmpty) {
        for (final r in rawTerms.whereType<Map>()) {
          final pt = MarketTerminal.fromJson(Map<String, dynamic>.from(r));
          final idx = terminals.indexWhere((t) => t.id == pt.id);
          if (idx == -1) {
            terminals.add(pt);
            changed = true;
          } else if (pt.nextTicketSeq > terminals[idx].nextTicketSeq) {
            terminals[idx] =
                terminals[idx].copyWith(nextTicketSeq: pt.nextTicketSeq);
            changed = true;
          }
        }
      }

      final maxUsedByCode = <String, int>{};
      for (final sr in saleRecords) {
        final tk = sr.ticketNumber.trim().toUpperCase();
        final dash = tk.lastIndexOf('-');
        if (dash > 0) {
          final code = tk.substring(0, dash);
          final parsed = int.tryParse(tk.substring(dash + 1));
          if (parsed != null && parsed > (maxUsedByCode[code] ?? 0)) {
            maxUsedByCode[code] = parsed;
          }
        }
      }
      for (int ti = 0; ti < terminals.length; ti++) {
        final t = terminals[ti];
        final usedMax = maxUsedByCode[t.code.trim().toUpperCase()] ?? 1000;
        if (usedMax + 1 > t.nextTicketSeq) {
          terminals[ti] = t.copyWith(nextTicketSeq: usedMax + 1);
          changed = true;
        }
      }

      if (changed && articles.length <= 4500) {
        final snap = exportSnapshot();
        final nextTs = peerCatTs > curLocalTs
            ? peerCatTs
            : DateTime.now().millisecondsSinceEpoch;
        snap['updatedAtMs'] = nextTs;
        localStorageWrite(_storageKey, jsonEncode(snap));
      }
    } catch (_) {
    } finally {
      _suppressCloudNotify = false;
    }
    if (changed && notify) notifyListeners();
    return changed;
  }

  bool _shouldSkipReplayingMovement(MarketArticle art, MarketStockMovement mv) {
    if (!art.trackStock || mv.qtyDeltaBase.abs() <= 0.00001) return true;
    // Si le stock courant reflète déjà stockAfterBase, ne jamais ré-appliquer le delta (évite les doublons Cloud/LAN)
    if (mv.stockAfterBase.isFinite &&
        (art.currentStockBaseUnit - mv.stockAfterBase).abs() < 0.001) {
      return true;
    }
    // Pour une réception/entrée positive, si le stock courant est déjà >= stockAfterBase, ne jamais doubler
    if ((mv.type == 'RECEPTION' || mv.type == 'OPENING') &&
        mv.qtyDeltaBase > 0 &&
        mv.stockAfterBase.isFinite &&
        art.currentStockBaseUnit >= mv.stockAfterBase - 0.001) {
      return true;
    }
    return false;
  }

  /// Hydrate le catalogue & stock Market depuis le serveur Cloud VPS (sans reboucler un push).
  void importSnapshot(Map<String, dynamic> snapshot, {bool notify = true}) {
    _suppressCloudNotify = true;
    try {
      // Preserve local multi-terminal transactions, active terminal identity & local input mode before applying catalog snapshot
      final prevActiveTermId = _activeTerminalId;
      final prevInputMode = posInputMode;
      final prevTermSeqById = <String, int>{
        for (final t in terminals) t.id: t.nextTicketSeq,
      };
      final prevSales = List<MarketSaleLineRecord>.from(saleRecords);
      final prevMoves = List<MarketStockMovement>.from(movements);
      final prevReceipts = List<MarketGoodsReceipt>.from(receipts);
      final prevInvs = List<MarketInventorySession>.from(inventorySessions);
      final prevVoids = List<MarketVoidLog>.from(voidLogs);
      final prevRepairAudits =
          List<MarketStockRepairAudit>.from(stockRepairAudits);
      final prevDirtyArticles = <String, MarketArticle>{
        for (final a in articles)
          if (dirtyCloudArticleIds.contains(a.id)) a.id: a,
      };

      _applyJsonMap(snapshot);

      // Restaurer les articles modifiés localement et pas encore confirmés par le Cloud
      if (prevDirtyArticles.isNotEmpty) {
        final idxById = <String, int>{
          for (int i = 0; i < articles.length; i++) articles[i].id: i,
        };
        for (final entry in prevDirtyArticles.entries) {
          final i = idxById[entry.key];
          if (i != null) {
            articles[i] = entry.value;
          } else {
            articles.add(entry.value);
          }
        }
      }

      if (prevActiveTermId.isNotEmpty &&
          terminals.any((t) => t.id == prevActiveTermId)) {
        _activeTerminalId = prevActiveTermId;
      }
      posInputMode = prevInputMode;

      // Union-restore any local records not yet in Cloud snapshot
      final sIds = saleRecords.map((e) => e.id).toSet();
      for (final s in prevSales) {
        if (sIds.add(s.id)) saleRecords.add(s);
      }
      saleRecords.sort((a, b) => b.soldAt.compareTo(a.soldAt));

      // Never allow nextTicketSeq to regress below local counter or highest existing ticket in saleRecords
      final maxUsedByCode = <String, int>{};
      for (final sr in saleRecords) {
        final tk = sr.ticketNumber.trim().toUpperCase();
        final dash = tk.lastIndexOf('-');
        if (dash > 0) {
          final code = tk.substring(0, dash);
          final parsed = int.tryParse(tk.substring(dash + 1));
          if (parsed != null && parsed > (maxUsedByCode[code] ?? 0)) {
            maxUsedByCode[code] = parsed;
          }
        }
      }
      for (int ti = 0; ti < terminals.length; ti++) {
        final t = terminals[ti];
        final prevSeq = prevTermSeqById[t.id] ?? 1001;
        final usedMax = maxUsedByCode[t.code.trim().toUpperCase()] ?? 1000;
        var bestSeq = t.nextTicketSeq;
        if (prevSeq > bestSeq) bestSeq = prevSeq;
        if (usedMax + 1 > bestSeq) bestSeq = usedMax + 1;
        if (bestSeq != t.nextTicketSeq) {
          terminals[ti] = t.copyWith(nextTicketSeq: bestSeq);
        }
      }

      final mIds = movements.map((e) => e.id).toSet();
      bool restoredLocalMoves = false;
      for (final m in prevMoves) {
        if (mIds.add(m.id)) {
          movements.add(m);
          restoredLocalMoves = true;
          if (m.qtyDeltaBase.abs() > 0.00001) {
            final aIdx = articles.indexWhere((a) => a.id == m.articleId);
            if (aIdx != -1 &&
                !prevDirtyArticles.containsKey(m.articleId) &&
                !_shouldSkipReplayingMovement(articles[aIdx], m)) {
              articles[aIdx] = articles[aIdx].copyWith(
                currentStockBaseUnit:
                    articles[aIdx].currentStockBaseUnit + m.qtyDeltaBase,
              );
            }
          }
        }
      }
      movements.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (restoredLocalMoves) {
        DepotPosLinkService.reconcileWithCatalog(
          _tenantKey,
          isMarket: true,
          catalogStockByItemId: {
            for (final a in articles) a.id: a.currentStockBaseUnit,
          },
        );
      }

      final rIds = receipts.map((e) => e.id).toSet();
      for (final r in prevReceipts) {
        if (rIds.add(r.id)) receipts.add(r);
      }
      receipts.sort((a, b) => b.receivedAt.compareTo(a.receivedAt));

      final repIds = stockRepairAudits.map((e) => e.repairUid).toSet();
      for (final ra in prevRepairAudits) {
        if (repIds.add(ra.repairUid)) stockRepairAudits.add(ra);
      }
      stockRepairAudits.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      final iIds = inventorySessions.map((e) => e.id).toSet();
      for (final i in prevInvs) {
        if (iIds.add(i.id)) inventorySessions.add(i);
      }
      inventorySessions.sort((a, b) => b.countedAt.compareTo(a.countedAt));

      final vIds = voidLogs.map((e) => e.id).toSet();
      for (final v in prevVoids) {
        if (vIds.add(v.id)) voidLogs.add(v);
      }
      voidLogs.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      // Anti-résurrection : tout ticket annulé (SALE_REFUND) est purgé de saleRecords
      final refundedSet = _refundedTicketNumbers;
      if (refundedSet.isNotEmpty) {
        saleRecords.removeWhere(
            (r) => refundedSet.contains(r.ticketNumber.trim().toUpperCase()));
      }

      dirtyCloudArticleIds.clear();
      ensurePermanentWeighedPluCodes();
      final snap = exportSnapshot();
      if (snapshot['updatedAtMs'] is num) {
        snap['updatedAtMs'] = snapshot['updatedAtMs'];
      }
      if (articles.length > 4500) {
        snap.remove('articles');
      }
      localStorageWrite(_storageKey, jsonEncode(snap));
      _scheduleArticlesIdbSave(immediate: true);
      _saveKioskTickets();
    } catch (_) {
    } finally {
      _suppressCloudNotify = false;
    }
    if (notify) notifyListeners();
  }

  Timer? _localSaveTimer;

  void _flushLocalSaveNow() {
    _localSaveTimer?.cancel();
    _localSaveTimer = null;
    try {
      final snap = exportSnapshot();
      if (articles.length > 4500) {
        // Métadonnées rapides (<100 Ko : familles, marques, factures, mouvements, paramètres) dans localStorage
        snap.remove('articles');
      }
      localStorageWrite(_storageKey, jsonEncode(snap));
      // Catalogue complet (15 000 à 150 000+ articles) persisté en asynchrone dans IndexedDB (500 Mo+)
      _scheduleArticlesIdbSave();
      _saveKioskTickets();
    } catch (_) {}
  }

  void _save({bool immediateCloud = false}) {
    // Sauvegarde locale non-bloquante (coalescée sur 250ms) pour garder l'UI 100% fluide
    _localSaveTimer?.cancel();
    _localSaveTimer = Timer(
      Duration(milliseconds: immediateCloud ? 60 : 250),
      _flushLocalSaveNow,
    );
    if (!_suppressCloudNotify) {
      if (immediateCloud && onImmediateCloudChange != null) {
        onImmediateCloudChange!.call();
      } else {
        onLocalChange?.call();
      }
    }
  }

  void _saveKioskTickets() {
    try {
      final encoded = jsonEncode({
        'kioskSeq': _kioskSeq,
        'tickets': kioskTickets.take(100).map((e) => e.toJson()).toList(),
      });
      _lastKioskRaw = encoded;
      localStorageWrite(_kioskStorageKey, encoded);
    } catch (_) {}
  }

  /// Synchronise les tickets Borne (Scan & Go) entre onglets (Borne ↔ Caisse) via localStorage.
  bool syncKioskTicketsFromStorage({bool notify = true}) {
    try {
      final raw = localStorageRead(_kioskStorageKey);
      if (raw == null || raw.trim().isEmpty || raw == _lastKioskRaw) {
        return false;
      }
      _lastKioskRaw = raw;
      final m = jsonDecode(raw);
      if (m is Map) {
        if (m['kioskSeq'] is num) {
          final seq = (m['kioskSeq'] as num).toInt();
          if (seq > _kioskSeq) _kioskSeq = seq;
        }
        final list = m['tickets'];
        if (list is List) {
          kioskTickets
            ..clear()
            ..addAll(list
                .whereType<Map>()
                .map((e) =>
                    MarketKioskTicket.fromJson(Map<String, dynamic>.from(e))));
          if (notify) notifyListeners();
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  // ── Étape 1 : Taxonomy (Rayon L1 -> Famille L2 -> Sous-Famille L3) ─────────

  List<MarketTaxonomyNode> get rayons =>
      taxonomy.where((t) => t.level == 1).toList();

  List<MarketTaxonomyNode> famillesOf(String? rayonId) => taxonomy
      .where((t) =>
          t.level == 2 && (rayonId == null || t.parentId == rayonId))
      .toList();

  List<MarketTaxonomyNode> sousFamillesOf(String? familleId) => taxonomy
      .where((t) =>
          t.level == 3 && (familleId == null || t.parentId == familleId))
      .toList();

  MarketTaxonomyNode? nodeById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final n in taxonomy) {
      if (n.id == id) return n;
    }
    return null;
  }

  MarketBrand? brandById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final b in brands) {
      if (b.id == id) return b;
    }
    return null;
  }

  String fullCategoryPath(MarketArticle art) {
    final parts = <String>[];
    final r = nodeById(art.rayonId);
    final f = nodeById(art.familleId);
    final sf = nodeById(art.sousFamilleId);
    if (r != null) parts.add(r.nameFr);
    if (f != null) parts.add(f.nameFr);
    if (sf != null) parts.add(sf.nameFr);
    return parts.isEmpty ? 'Non classé' : parts.join(' › ');
  }

  double targetMarginForArticle(MarketArticle art) {
    return nodeById(art.sousFamilleId)?.targetMarginPercent ??
        nodeById(art.familleId)?.targetMarginPercent ??
        nodeById(art.rayonId)?.targetMarginPercent ??
        12.0;
  }

  String nextTaxonomyCode(int level) {
    final prefix = level == 1 ? 'RAY' : (level == 2 ? 'FAM' : 'SF');
    int maxSeq = taxonomy.where((t) => t.level == level).length;
    for (final t in taxonomy.where((t) => t.level == level)) {
      final m = RegExp(r'(\d+)$').firstMatch(t.code);
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxSeq) maxSeq = n;
      }
    }
    return '$prefix-${(maxSeq + 1).toString().padLeft(3, '0')}';
  }

  MarketTaxonomyNode upsertTaxonomyNode({
    String? existingId,
    String? code,
    required String nameFr,
    String nameAr = '',
    required int level,
    String? parentId,
    String colorHex = '#0EA5E9',
    double defaultVatPercent = 0.0,
    double targetMarginPercent = 15.0,
  }) {
    final cleanFr = nameFr.trim();
    final cleanCode = (code ?? '').trim().toUpperCase();
    if (existingId != null) {
      final idx = taxonomy.indexWhere((t) => t.id == existingId);
      if (idx != -1) {
        final updated = taxonomy[idx].copyWith(
          code: cleanCode.isNotEmpty ? cleanCode : taxonomy[idx].code,
          nameFr: cleanFr,
          nameAr: nameAr.trim(),
          level: level.clamp(1, 3),
          parentId: parentId,
          clearParent: parentId == null || parentId.isEmpty,
          colorHex: colorHex,
          defaultVatPercent: defaultVatPercent.clamp(0.0, 50.0),
          targetMarginPercent: targetMarginPercent.clamp(0.0, 95.0),
        );
        taxonomy[idx] = updated;
        deletedTaxonomyIds.remove(updated.id);
        _touchCatalog();
        _save(immediateCloud: true);
        notifyListeners();
        return updated;
      }
    }
    final prefix = level == 1 ? 'RAY' : (level == 2 ? 'FAM' : 'SF');
    final autoCode = cleanCode.isNotEmpty ? cleanCode : nextTaxonomyCode(level);
    final created = MarketTaxonomyNode(
      id: '${prefix.toLowerCase()}-${DateTime.now().millisecondsSinceEpoch}-${taxonomy.length + 1}',
      code: autoCode,
      nameFr: cleanFr,
      nameAr: nameAr.trim(),
      level: level.clamp(1, 3),
      parentId: (parentId != null && parentId.isNotEmpty) ? parentId : null,
      colorHex: colorHex,
      defaultVatPercent: defaultVatPercent.clamp(0.0, 50.0),
      targetMarginPercent: targetMarginPercent.clamp(0.0, 95.0),
    );
    taxonomy.add(created);
    deletedTaxonomyIds.remove(created.id);
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
    return created;
  }

  /// Protège l'intégrité comptable & stock : interdit de supprimer une Famille / Rayon / Sous-Famille
  /// qui contient encore des articles rattachés.
  String? deleteTaxonomyNode(String id) {
    final node = nodeById(id);
    final childIds = taxonomy
        .where((t) => t.parentId == id)
        .map((t) => t.id)
        .toSet();
    final grandChildIds = taxonomy
        .where((t) => childIds.contains(t.parentId))
        .map((t) => t.id)
        .toSet();
    final toRemove = {id, ...childIds, ...grandChildIds};

    final linkedCount = articles.where((a) =>
        (a.rayonId != null && toRemove.contains(a.rayonId)) ||
        (a.familleId != null && toRemove.contains(a.familleId)) ||
        (a.sousFamilleId != null && toRemove.contains(a.sousFamilleId))).length;
    if (linkedCount > 0) {
      return '🚫 Suppression interdite : « ${node?.nameFr ?? 'Catégorie'} » est déjà rattachée à $linkedCount article(s). Déplacez ou supprimez ces articles d’abord.';
    }

    taxonomy.removeWhere((t) => toRemove.contains(t.id));
    deletedTaxonomyIds.addAll(toRemove);
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
    return null;
  }

  // ── Étape 1 : Brands (Marques) ─────────────────────────────────────────────

  MarketBrand upsertBrand({
    String? existingId,
    required String name,
    String origin = '',
    String notes = '',
  }) {
    final clean = name.trim();
    if (existingId != null) {
      final idx = brands.indexWhere((b) => b.id == existingId);
      if (idx != -1) {
        final updated = brands[idx].copyWith(
          name: clean,
          origin: origin.trim(),
          notes: notes.trim(),
        );
        brands[idx] = updated;
        deletedBrandIds.remove(updated.id);
        _touchCatalog();
        _save(immediateCloud: true);
        notifyListeners();
        return updated;
      }
    }
    final created = MarketBrand(
      id: 'br-${DateTime.now().millisecondsSinceEpoch}-${brands.length + 1}',
      name: clean,
      origin: origin.trim(),
      notes: notes.trim(),
    );
    brands.add(created);
    deletedBrandIds.remove(created.id);
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
    return created;
  }

  String? deleteBrand(String id) {
    final linked = articleCountForBrand(id);
    if (linked > 0) {
      final b = brandById(id);
      return '🚫 Suppression interdite : la marque « ${b?.name ?? id} » est utilisée par $linked article(s).';
    }
    brands.removeWhere((b) => b.id == id);
    deletedBrandIds.add(id);
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
    return null;
  }

  int articleCountForBrand(String brandId) =>
      articles.where((a) => a.brandId == brandId).length;

  // ── Étape 2 : Supermarket Product Master Data (Articles MDM Pro) ───────────

  String get nextSku {
    int maxSeq = articles.length;
    for (final a in articles) {
      final m = RegExp(r'(\d+)$').firstMatch(a.sku);
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxSeq) maxSeq = n;
      }
    }
    return 'ART-${(maxSeq + 1).toString().padLeft(6, '0')}';
  }

  MarketArticle upsertArticle(MarketArticle article, {String initialLotNumber = ''}) {
    final idx = articles.indexWhere((a) => a.id == article.id);
    if (idx != -1) {
      final prev = articles[idx];
      if ((prev.retailPriceMru - article.retailPriceMru).abs() > 0.001) {
        pendingPriceLabelArticleIds.add(article.id);
      }
      if (article.trackStock &&
          (prev.currentStockBaseUnit - article.currentStockBaseUnit).abs() >
              0.001) {
        final now = DateTime.now();
        final delta = article.currentStockBaseUnit - prev.currentStockBaseUnit;
        movements.insert(
          0,
          MarketStockMovement(
            id: 'mv-fiche-${now.microsecondsSinceEpoch}',
            articleId: article.id,
            articleName: article.nameFr,
            type: 'ADJUSTMENT',
            qtyDeltaBase: delta,
            stockAfterBase: article.currentStockBaseUnit,
            unitCostMru: article.effectiveCostMru,
            refDoc: 'FICHE-ART',
            note:
                'Ajustement manuel Fiche Article (${prev.currentStockBaseUnit.toStringAsFixed(article.isWeighed ? 3 : 0)} → ${article.currentStockBaseUnit.toStringAsFixed(article.isWeighed ? 3 : 0)} ${article.baseUnit})',
            staffName: 'Gérant',
            createdAt: now,
          ),
        );
      }
      articles[idx] = article;
    } else {
      articles.insert(0, article);
      pendingPriceLabelArticleIds.add(article.id);
    }

    // If an expiration date (DLC) was entered directly in Article Creation/Edition,
    // automatically create or update its tracked FEFO lot!
    if (article.defaultExpiryDate != null) {
      final initLotId = 'lot-art-${article.id}';
      final lotIdx = lots.indexWhere((l) => l.id == initLotId);
      final lotQty = article.currentStockBaseUnit > 0
          ? article.currentStockBaseUnit
          : 1.0;
      final lotNo = initialLotNumber.trim().isNotEmpty
          ? initialLotNumber.trim()
          : 'LOT-${article.sku}';
      if (lotIdx != -1) {
        final oldLot = lots[lotIdx];
        lots[lotIdx] = MarketStockLot(
          id: oldLot.id,
          articleId: oldLot.articleId,
          lotNumber: initialLotNumber.trim().isNotEmpty
              ? initialLotNumber.trim()
              : oldLot.lotNumber,
          expiryDate: article.defaultExpiryDate,
          initialQtyBase: oldLot.initialQtyBase,
          remainingQtyBase: lotQty,
          unitCostHtMru: article.effectiveCostMru,
          receivedAt: oldLot.receivedAt,
          supplierName: oldLot.supplierName,
          receiptRef: oldLot.receiptRef,
        );
      } else {
        lots.insert(
          0,
          MarketStockLot(
            id: initLotId,
            articleId: article.id,
            lotNumber: lotNo,
            expiryDate: article.defaultExpiryDate,
            initialQtyBase: lotQty,
            remainingQtyBase: lotQty,
            unitCostHtMru: article.effectiveCostMru,
            receivedAt: DateTime.now(),
            supplierName: article.suppliers.isNotEmpty
                ? article.suppliers.first.supplierName
                : 'Stock Initial',
            receiptRef: 'FICHE-ART',
          ),
        );
      }
    }

    deletedArticleIds.remove(article.id);
    dirtyCloudArticleIds.add(article.id);
    recentLanEditedArticleIds.remove(article.id);
    recentLanEditedArticleIds.insert(0, article.id);
    if (recentLanEditedArticleIds.length > 100) {
      recentLanEditedArticleIds.removeRange(
          100, recentLanEditedArticleIds.length);
    }
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
    return article;
  }

  /// Ensemble des IDs d'articles créés/modifiés localement à pousser au Cloud en mode Delta.
  final Set<String> dirtyCloudArticleIds = <String>{};

  /// Liste des 100 derniers articles modifiés individuellement (code-barres, prix, désignation, PLU)
  /// pour propagation temps réel (< 3s) sur le Relais LAN même sur un catalogue de 150 000 articles !
  final List<String> recentLanEditedArticleIds = <String>[];

  /// Assigne de façon permanente un code PLU fixe (00001, 00002...) à tout article pesé sans PLU
  /// afin que Balance Dibal et Scanner Caisse pointent TOUJOURS sur le même article.
  int ensurePermanentWeighedPluCodes() {
    final usedPlus = <int>{};
    for (final a in articles) {
      final raw = a.pluCode.replaceAll(RegExp(r'\D'), '');
      final n = int.tryParse(raw);
      if (n != null && n > 0) usedPlus.add(n);
    }
    int nextPlu = 1;
    int assigned = 0;
    for (int i = 0; i < articles.length; i++) {
      final a = articles[i];
      if (!a.isWeighed || a.pluCode.trim().isNotEmpty) continue;
      while (usedPlus.contains(nextPlu)) {
        nextPlu++;
      }
      usedPlus.add(nextPlu);
      final fixedPlu = nextPlu.toString().padLeft(5, '0');
      articles[i] = a.copyWith(pluCode: fixedPlu);
      dirtyCloudArticleIds.add(a.id);
      assigned++;
    }
    return assigned;
  }

  /// Import / mise à jour en masse O(N) (3 500 à 20 000+ articles sans geler le navigateur).
  void bulkUpsertArticles(List<MarketArticle> items) {
    if (items.isEmpty) return;
    final idxById = <String, int>{};
    for (int i = 0; i < articles.length; i++) {
      idxById[articles[i].id] = i;
    }
    final newItems = <MarketArticle>[];
    for (final article in items) {
      final idx = idxById[article.id];
      if (idx != null) {
        final prev = articles[idx];
        if ((prev.retailPriceMru - article.retailPriceMru).abs() > 0.001) {
          pendingPriceLabelArticleIds.add(article.id);
        }
        articles[idx] = article;
      } else {
        newItems.add(article);
      }
      deletedArticleIds.remove(article.id);
      dirtyCloudArticleIds.add(article.id);
    }
    if (newItems.isNotEmpty) {
      articles.addAll(newItems);
    }
    ensurePermanentWeighedPluCodes();
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
  }

  /// Vide la file automatique « Prix modifiés » (tout ou seulement les articles imprimés).
  void clearPendingPriceLabels([Iterable<String>? articleIds]) {
    if (articleIds == null) {
      if (pendingPriceLabelArticleIds.isEmpty) return;
      pendingPriceLabelArticleIds.clear();
    } else {
      bool removed = false;
      for (final id in articleIds) {
        if (pendingPriceLabelArticleIds.remove(id)) removed = true;
      }
      if (!removed) return;
    }
    _save();
    notifyListeners();
  }

  /// Génère en masse des codes-barres internes GS1 EAN-13 (préfixe 29 + clé Modulo-10)
  /// pour tous les articles standards sans code-barres (et leurs cartons/packs optionnels).
  int generateMissingInternalBarcodes({bool includePackagings = true}) {
    final used = <String>{};
    for (final a in articles) {
      if (a.primaryBarcode.trim().isNotEmpty) used.add(a.primaryBarcode.trim());
      for (final pk in a.packagings) {
        if (pk.barcode.trim().isNotEmpty) used.add(pk.barcode.trim());
      }
    }
    int seed = (DateTime.now().millisecondsSinceEpoch % 8000000) + 100000;
    String nextUniqueEan() {
      String candidate;
      do {
        seed++;
        candidate = generateInternalEan13(seed);
      } while (used.contains(candidate));
      used.add(candidate);
      return candidate;
    }

    int generated = 0;
    for (int i = 0; i < articles.length; i++) {
      final a = articles[i];
      if (a.isWeighed) continue;
      String newPrimary = a.primaryBarcode.trim();
      bool changed = false;
      if (newPrimary.isEmpty) {
        newPrimary = nextUniqueEan();
        generated++;
        changed = true;
      }
      List<MarketPackagingUnit> newPacks = a.packagings;
      if (includePackagings && a.packagings.isNotEmpty) {
        bool packChanged = false;
        final updatedPacks = <MarketPackagingUnit>[];
        for (final pk in a.packagings) {
          if (pk.barcode.trim().isEmpty) {
            updatedPacks.add(MarketPackagingUnit(
              id: pk.id,
              label: pk.label,
              labelAr: pk.labelAr,
              conversionFactor: pk.conversionFactor,
              barcode: nextUniqueEan(),
              sellingPriceMru: pk.sellingPriceMru,
              purchasePriceMru: pk.purchasePriceMru,
            ));
            generated++;
            packChanged = true;
          } else {
            updatedPacks.add(pk);
          }
        }
        if (packChanged) {
          newPacks = updatedPacks;
          changed = true;
        }
      }
      if (changed) {
        articles[i] = a.copyWith(
          primaryBarcode: newPrimary,
          packagings: newPacks,
        );
      }
    }
    if (generated > 0) {
      _touchCatalog();
      _save(immediateCloud: true);
      notifyListeners();
    }
    return generated;
  }

  /// Retourne la DLC la plus proche parmi les lots FEFO actifs d'un article.
  DateTime? nextExpiryForArticle(String articleId) {
    final active = activeLotsSortedFefo
        .where((l) => l.articleId == articleId && l.expiryDate != null);
    return active.isEmpty ? null : active.first.expiryDate;
  }

  /// Protège l'intégrité comptable & stock : interdit de supprimer un article déjà mouvementé
  /// (stock non nul, ventes caisse, réceptions BR, mouvements de stock ou lots DLC).
  String? deleteArticle(String id) {
    final art = articles.where((a) => a.id == id).firstOrNull;
    if (art != null) {
      final mvCount = movements.where((m) => m.articleId == id).length;
      final saleCount = saleRecords.where((s) => s.articleId == id).length;
      final brCount =
          receipts.where((r) => r.lines.any((l) => l.articleId == id)).length;
      final lotCount = lots.where((l) => l.articleId == id).length;
      if (art.currentStockBaseUnit.abs() > 0.001 ||
          mvCount > 0 ||
          saleCount > 0 ||
          brCount > 0 ||
          lotCount > 0) {
        return '🚫 Suppression interdite : « ${art.nameFr} » est déjà mouvementé '
            '(Stock: ${art.currentStockBaseUnit.toStringAsFixed(0)} ${art.baseUnit}, '
            '$saleCount vente(s), $brCount BR, $mvCount mouvement(s)). '
            'Passez son statut à « En sommeil » ou « Bloqué » pour préserver l’historique.';
      }
    }
    articles.removeWhere((a) => a.id == id);
    deletedArticleIds.add(id);
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
    return null;
  }

  /// High-speed indexed search designed for catalogs up to 100,000+ articles.
  /// - Prefix matches rank first, followed by substring matches (FR, AR, SKU, EAN-13, PLU)
  /// - Capped to [limit] results so UI rendering stays 60fps even with huge catalogs.
  String _lastFastSearchKey = '';
  int _lastFastSearchCatalogTs = -1;
  int _lastFastSearchLen = -1;
  ({List<MarketArticle> items, int totalMatches})? _lastFastSearchResult;

  ({List<MarketArticle> items, int totalMatches}) searchArticlesFast(
    String rawQuery, {
    String rayonFilter = 'ALL',
    int limit = 60,
  }) {
    final q = rawQuery.trim().toLowerCase();
    final cacheKey = '$q|$rayonFilter|$limit';
    if (_lastFastSearchResult != null &&
        _lastFastSearchKey == cacheKey &&
        _lastFastSearchCatalogTs == catalogUpdatedAtMs &&
        _lastFastSearchLen == articles.length) {
      return _lastFastSearchResult!;
    }
    final hasQuery = q.isNotEmpty && !RegExp(r'^\d+\*').hasMatch(q);

    final prefixHits = <MarketArticle>[];
    final containsHits = <MarketArticle>[];
    int total = 0;

    for (int i = 0; i < articles.length; i++) {
      final a = articles[i];
      if (a.status != 'ACTIVE') continue;

      // When user types a search query, search across ALL articles regardless of rayon chip!
      if (!hasQuery) {
        if (rayonFilter == 'WEIGHED') {
          if (!a.isWeighed && a.primaryBarcode.isNotEmpty) continue;
        } else if (rayonFilter != 'ALL' &&
            a.rayonId != rayonFilter &&
            a.familleId != rayonFilter) {
          continue;
        }
        total++;
        if (prefixHits.length < limit) prefixHits.add(a);
        continue;
      }

      final nameFr = a.nameFr.toLowerCase();
      if (nameFr.startsWith(q) || a.primaryBarcode.startsWith(q) || a.pluCode.startsWith(q)) {
        total++;
        if (prefixHits.length < limit) prefixHits.add(a);
        continue;
      }
      if (nameFr.contains(q) ||
          a.nameAr.toLowerCase().contains(q) ||
          a.sku.toLowerCase().contains(q) ||
          a.primaryBarcode.contains(q) ||
          a.pluCode.contains(q)) {
        total++;
        if (prefixHits.length + containsHits.length < limit) {
          containsHits.add(a);
        }
      }
    }

    final res = prefixHits.length >= limit
        ? (items: prefixHits.take(limit).toList(), totalMatches: total)
        : (
            items: <MarketArticle>[
              ...prefixHits,
              ...containsHits.take(limit - prefixHits.length),
            ],
            totalMatches: total,
          );
    _lastFastSearchKey = cacheKey;
    _lastFastSearchCatalogTs = catalogUpdatedAtMs;
    _lastFastSearchLen = articles.length;
    _lastFastSearchResult = res;
    return res;
  }

  /// Resolves ANY scanned barcode (primary EAN-13, alias barcode, OR Multi-UoM Pack/Carton barcode).
  ({MarketArticle article, MarketPackagingUnit? packaging})? findByBarcode(
      String rawBarcode) {
    final code = rawBarcode.trim();
    if (code.isEmpty) return null;
    for (final art in articles) {
      if (art.primaryBarcode.trim() == code ||
          art.aliasBarcodes.any((b) => b.trim() == code)) {
        return (article: art, packaging: null);
      }
      for (final pk in art.packagings) {
        if (pk.barcode.trim() == code) {
          return (article: art, packaging: pk);
        }
      }
    }
    return null;
  }

  /// Resolves a 4- or 5-digit scale PLU code (Dibal, Rongta, Aclas).
  /// Supports both explicit `art.pluCode` AND the auto-assigned sequential PLU (1, 2, 3...)
  /// used by `Export PLU Balances` when an imported weighed article has an empty `pluCode`.
  MarketArticle? findByPlu(String rawPlu) {
    final clean = rawPlu.trim().replaceFirst(RegExp(r'^0+'), '');
    if (clean.isEmpty) return null;
    for (final art in articles) {
      final artPlu = art.pluCode.trim().replaceFirst(RegExp(r'^0+'), '');
      if (artPlu.isNotEmpty && artPlu == clean) return art;
    }
    final targetIdx = int.tryParse(clean);
    if (targetIdx != null && targetIdx > 0) {
      int seq = 0;
      for (final art in articles) {
        if (!art.isWeighed && art.pluCode.trim().isEmpty) continue;
        seq++;
        if (seq == targetIdx && art.pluCode.trim().isEmpty) {
          return art;
        }
      }
    }
    return null;
  }

  /// Converts unshifted French AZERTY top-row characters (`&é"'(-è_çà`) into digits (`1234567890`)
  /// so USB HID barcode scanners work 100% identically whether Caps Lock is ON or OFF.
  static String normalizeAzertyDigits(String raw) {
    const map = <String, String>{
      '&': '1',
      'é': '2',
      'É': '2',
      '"': '3',
      "'": '4',
      '(': '5',
      '-': '6',
      '§': '6',
      'è': '7',
      'È': '7',
      '_': '8',
      'ç': '9',
      'Ç': '9',
      'à': '0',
      'À': '0',
      'µ': '*',
    };
    final sb = StringBuffer();
    for (int i = 0; i < raw.length; i++) {
      final ch = raw[i];
      sb.write(map[ch] ?? ch);
    }
    return sb.toString();
  }

  /// Universal Supermarket Scanner Decoder:
  /// 1. Quantity multiplier prefix: `5*6130001000012` or `5x6130001000012`
  /// 2. Weighing scale EAN-13 barcodes (`20`–`25` weight in grams, `26`–`29` price in MRU)
  ///    Format: PP (2) + PLU (5) + VALUE (5) + CHECK (1)
  /// 3. Standard EAN-13, alias barcodes, & Multi-UoM Pack/Carton barcodes
  /// 4. Direct PLU code (4-5 digits) or SKU fallback
  /// 5. Auto-fallback for French AZERTY scanners when Caps Lock is OFF (`&é"'(-è_çà` → `1234567890`)
  ({
    MarketArticle article,
    MarketPackagingUnit? packaging,
    double qty,
    double? overrideUnitPriceMru,
    bool fromScaleBarcode,
  })? decodeAndResolveScan(String rawInput, {bool isAzertyRetry = false}) {
    var input = rawInput.trim();
    if (input.isEmpty) return null;

    double multiplier = 1.0;
    final multMatch = RegExp(r'^(\d+(?:[.,]\d+)?)\s*[*xX]\s*(.+)$').firstMatch(input);
    if (multMatch != null) {
      multiplier = double.tryParse(multMatch.group(1)!.replaceAll(',', '.')) ?? 1.0;
      if (multiplier <= 0) multiplier = 1.0;
      input = multMatch.group(2)!.trim();
    }

    // 1. Check direct barcode match first (EAN-13, alias, Pack/Carton)
    final direct = findByBarcode(input);
    if (direct != null) {
      return (
        article: direct.article,
        packaging: direct.packaging,
        qty: multiplier,
        overrideUnitPriceMru: direct.packaging?.sellingPriceMru,
        fromScaleBarcode: false,
      );
    }

    // 2A. Check Configured Weighing Scale Barcode (CAB — supports 2- or 3-digit prefix e.g. 22, 25, 216, 4/5-digit PLU, Weight or Amount + Inverse Qty)
    final cfgPrefix = scaleBarcodePrefix.replaceAll(RegExp(r'\D'), '');
    if (cfgPrefix.isNotEmpty &&
        RegExp(r'^\d{12,13}$').hasMatch(input) &&
        input.startsWith(cfgPrefix)) {
      final pluStart = cfgPrefix.length;
      final pluEnd = pluStart + scaleBarcodePluDigits;
      final valEnd = pluEnd + scaleBarcodeValueDigits;
      if (valEnd <= input.length) {
        final rawPlu = input.substring(pluStart, pluEnd);
        final rawVal = int.tryParse(input.substring(pluEnd, valEnd)) ?? 0;
        final art = findByPlu(rawPlu);
        if (art != null) {
          if (scaleBarcodeContainsWeight) {
            final weightKg = (rawVal / 1000.0).clamp(0.001, 999.0);
            return (
              article: art,
              packaging: null,
              qty: weightKg * multiplier,
              overrideUnitPriceMru: art.retailPriceMru,
              fromScaleBarcode: true,
            );
          } else {
            final divisor = scaleBarcodeAmountDecimals == 3
                ? 1000.0
                : (scaleBarcodeAmountDecimals == 2
                    ? 100.0
                    : (scaleBarcodeAmountDecimals == 1 ? 10.0 : 1.0));
            final embeddedAmount = rawVal / divisor;
            if (scaleBarcodeInverseQty && art.retailPriceMru > 0) {
              final calcQty =
                  (embeddedAmount / art.retailPriceMru).clamp(0.001, 999.0);
              return (
                article: art,
                packaging: null,
                qty: calcQty * multiplier,
                overrideUnitPriceMru: art.retailPriceMru,
                fromScaleBarcode: true,
              );
            } else {
              return (
                article: art,
                packaging: null,
                qty: 1.0 * multiplier,
                overrideUnitPriceMru: embeddedAmount,
                fromScaleBarcode: true,
              );
            }
          }
        }
      }
    }

    // 2B. Fallback standard Weighing Scale EAN-13 barcode (13 digits starting with 20..29)
    if (RegExp(r'^2[0-9]\d{11}$').hasMatch(input)) {
      final prefix = int.parse(input.substring(0, 2));
      final plu5 = input.substring(2, 7);
      final val5 = int.tryParse(input.substring(7, 12)) ?? 0;
      final art = findByPlu(plu5);
      if (art != null) {
        if (prefix <= 25) {
          // Weight-embedded in grams (e.g. 01250 = 1.250 kg)
          final weightKg = (val5 / 1000.0).clamp(0.001, 999.0);
          return (
            article: art,
            packaging: null,
            qty: weightKg * multiplier,
            overrideUnitPriceMru: art.retailPriceMru,
            fromScaleBarcode: true,
          );
        } else {
          // Price-embedded in MRU
          final embeddedPrice = val5.toDouble();
          final estWeight = art.retailPriceMru > 0
              ? (embeddedPrice / art.retailPriceMru)
              : 1.0;
          return (
            article: art,
            packaging: null,
            qty: estWeight * multiplier,
            overrideUnitPriceMru: art.retailPriceMru,
            fromScaleBarcode: true,
          );
        }
      }
    }

    // 3. Direct PLU code (4-5 digits)
    if (RegExp(r'^\d{3,5}$').hasMatch(input)) {
      final art = findByPlu(input);
      if (art != null) {
        return (
          article: art,
          packaging: null,
          qty: multiplier,
          overrideUnitPriceMru: null,
          fromScaleBarcode: false,
        );
      }
    }

    // 4. SKU exact match
    final lower = input.toLowerCase();
    for (final art in articles) {
      if (art.sku.toLowerCase() == lower) {
        return (
          article: art,
          packaging: null,
          qty: multiplier,
          overrideUnitPriceMru: null,
          fromScaleBarcode: false,
        );
      }
    }
    // 5. French AZERTY auto-fallback when Caps Lock is OFF (`&é"'(-è_çà` -> `1234567890`)
    if (!isAzertyRetry) {
      final normalized = normalizeAzertyDigits(rawInput);
      if (normalized != rawInput) {
        return decodeAndResolveScan(normalized, isAzertyRetry: true);
      }
    }
    return null;
  }

  /// Deducts base-unit stock for a completed Market sale (respects Multi-UoM conversionFactor).
  void deductStockForLines(
      List<({String articleId, double baseUnitsQty})> lines) {
    deductStockForSaleLines(
      ticketNumber: 'MKT',
      paymentMethod: 'Espèces',
      staffName: 'Caisse',
      lines: lines
          .map((l) => (
                articleId: l.articleId,
                qtySold: l.baseUnitsQty,
                baseUnitsQty: l.baseUnitsQty,
                unitPriceTtcMru: 0.0,
                lineTotalTtcMru: 0.0,
              ))
          .toList(),
      recordSalesAnalytics: false,
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // M1: GOODS RECEIPT (BR), AUTO-PMP & FEFO LOTS / DLC
  // ═══════════════════════════════════════════════════════════════════════════

  String get nextReceiptNumber =>
      'BR-${(1001 + receipts.length).toString()}';

  /// Records a Supplier Goods Receipt (Bon de Réception):
  /// - Updates base-unit stock & recalculates Weighted Average Cost (PMP) automatically
  /// - Creates a tracked Lot with DLC (expiry date) for FEFO rotation
  /// - Logs a RECEPTION entry on each article's Stock Card (Carte de Stock)
  /// Annule / décrémente le stock Market lors d'un Retour ou Annulation d'un Bon d'Entrée / Achat.
  void reversePurchaseStock({
    required List<({String articleId, String articleName, double qtyBase, double unitCostHtMru})>
        lines,
    required String ref,
    String reason = 'Retour / Annulation Bon d\'Entrée',
    String staffName = 'Gérant',
  }) {
    if (lines.isEmpty) return;
    final now = DateTime.now();
    bool changed = false;
    final recDepot = DepotPosLinkService.receiptDepot(_tenantKey, isMarket: true);

    for (final line in lines) {
      if (line.qtyBase <= 0) continue;
      int idx = articles.indexWhere((a) => a.id == line.articleId);
      if (idx == -1 && line.articleName.trim().isNotEmpty) {
        final norm = line.articleName.trim().toLowerCase();
        idx = articles.indexWhere((a) =>
            a.nameFr.trim().toLowerCase() == norm ||
            a.sku.trim().toLowerCase() == norm);
      }
      if (idx == -1) continue;

      final art = articles[idx];
      final oldStock = art.currentStockBaseUnit;
      final newStock = (oldStock - line.qtyBase).clamp(0.0, double.infinity);
      final actualRemoved = oldStock - newStock;
      articles[idx] = art.copyWith(currentStockBaseUnit: newStock);

      DepotPosLinkService.recordAutoDepotDelta(
        _tenantKey,
        isMarket: true,
        depotId: recDepot.id,
        itemId: art.id,
        qtyDelta: -actualRemoved,
        currentTotalBeforeDelta: oldStock,
      );

      // Decrement matching stock lots (newest first)
      double toRemoveFromLots = actualRemoved;
      for (int i = 0; i < lots.length && toRemoveFromLots > 0; i++) {
        final lot = lots[i];
        if (lot.articleId != art.id || lot.remainingQtyBase <= 0) continue;
        final take = lot.remainingQtyBase >= toRemoveFromLots
            ? toRemoveFromLots
            : lot.remainingQtyBase;
        lots[i] = lot.copyWith(remainingQtyBase: lot.remainingQtyBase - take);
        toRemoveFromLots -= take;
      }

      movements.insert(
        0,
        MarketStockMovement(
          id: 'mv-ret-${now.microsecondsSinceEpoch}-$idx',
          articleId: art.id,
          articleName: art.nameFr,
          type: 'RETURN_SUPPLIER',
          qtyDeltaBase: -actualRemoved,
          stockAfterBase: newStock,
          unitCostMru: line.unitCostHtMru > 0
              ? line.unitCostHtMru
              : art.effectiveCostMru,
          refDoc: ref,
          note: reason,
          staffName: staffName,
          createdAt: now,
        ),
      );
      changed = true;
    }

    if (changed) {
      _save(immediateCloud: true);
      notifyListeners();
    }
  }

  /// Résout l'article Market exact (et son éventuel facteur de conditionnement)
  /// à partir d'une ligne de Facture / BL / Avoir Back-Office.
  ({int index, double inferredFactor}) _resolveArticleForB2bLine({
    String articleId = '',
    String sku = '',
    required String label,
    double explicitFactor = 1.0,
  }) {
    final cleanId = articleId.trim();
    final cleanSku = sku.trim().toLowerCase();
    final cleanLbl = label.trim().toLowerCase();

    int idx = -1;
    if (cleanId.isNotEmpty) {
      idx = articles.indexWhere(
          (a) => a.id == cleanId || a.sku.toLowerCase() == cleanId.toLowerCase());
    }
    if (idx == -1 && cleanSku.isNotEmpty) {
      idx = articles.indexWhere((a) =>
          a.sku.trim().toLowerCase() == cleanSku ||
          a.primaryBarcode.trim().toLowerCase() == cleanSku);
    }
    if (idx == -1 && cleanLbl.isNotEmpty) {
      idx = articles.indexWhere((a) =>
          a.nameFr.trim().toLowerCase() == cleanLbl ||
          a.sku.trim().toLowerCase() == cleanLbl ||
          a.wholesaleLabel.trim().toLowerCase() == cleanLbl ||
          a.semiWholesaleLabel.trim().toLowerCase() == cleanLbl);
    }
    // Check if label matches "<Article Name> (<Packaging Label>)"
    double factor = explicitFactor > 0 ? explicitFactor : 1.0;
    if (idx == -1 && cleanLbl.contains('(') && cleanLbl.endsWith(')')) {
      final openIdx = cleanLbl.lastIndexOf('(');
      final baseName = cleanLbl.substring(0, openIdx).trim();
      final packLbl = cleanLbl.substring(openIdx + 1, cleanLbl.length - 1).trim();
      idx = articles.indexWhere((a) => a.nameFr.trim().toLowerCase() == baseName);
      if (idx >= 0 && factor == 1.0) {
        final pk = articles[idx]
            .packagings
            .where((p) => p.label.trim().toLowerCase() == packLbl)
            .firstOrNull;
        if (pk != null && pk.conversionFactor > 0) {
          factor = pk.conversionFactor;
        }
      }
    } else if (idx >= 0 && factor == 1.0 && cleanLbl.contains('(') && cleanLbl.endsWith(')')) {
      final openIdx = cleanLbl.lastIndexOf('(');
      final packLbl = cleanLbl.substring(openIdx + 1, cleanLbl.length - 1).trim();
      final pk = articles[idx]
          .packagings
          .where((p) => p.label.trim().toLowerCase() == packLbl)
          .firstOrNull;
      if (pk != null && pk.conversionFactor > 0) {
        factor = pk.conversionFactor;
      }
    }
    return (index: idx, inferredFactor: factor);
  }

  /// Sortie de stock officielle pour un BL ou une Facture B2B directe (jamais pour un Devis ni une Facture issue d'un BL).
  /// Idempotente par [refDoc] pour empêcher toute double décrémentation.
  void deductB2bDocumentStock({
    required String refDoc,
    required String docType,
    required String clientName,
    required List<
            ({
              String articleId,
              String sku,
              String label,
              double qty,
              double conversionFactor,
              String depotId,
            })>
        lines,
    String defaultDepotId = '',
    String staffName = 'Back-Office',
  }) {
    final cleanRef = refDoc.trim();
    if (lines.isEmpty || cleanRef.isEmpty) return;
    if (movements.any((m) =>
        m.refDoc.trim().toUpperCase() == cleanRef.toUpperCase() &&
        m.type == 'SALE_B2B')) {
      return;
    }
    final now = DateTime.now();
    final ledger = DepotPosLinkService.load(_tenantKey, isMarket: true);
    final fallbackDepot = ledger.depots.isNotEmpty
        ? ledger.depots.firstWhere(
            (d) => d.id == defaultDepotId,
            orElse: () => ledger.depots.first,
          )
        : DepotPosLinkService.linkedDepotForTerminal(_tenantKey, 'C1', isMarket: true);
    bool changed = false;

    for (int i = 0; i < lines.length; i++) {
      final ln = lines[i];
      if (ln.qty <= 0) continue;
      final res = _resolveArticleForB2bLine(
        articleId: ln.articleId,
        sku: ln.sku,
        label: ln.label,
        explicitFactor: ln.conversionFactor,
      );
      if (res.index < 0) continue;
      final art = articles[res.index];
      if (!art.trackStock) continue;
      final baseQty = ln.qty * res.inferredFactor;
      if (baseQty <= 0) continue;

      final targetDepotId = ln.depotId.trim().isNotEmpty
          ? ln.depotId.trim()
          : fallbackDepot.id;

      // 1. FEFO lot deduction
      double rem = baseQty;
      String consumedLotRef = '';
      final lotIndices = <int>[];
      for (int li = 0; li < lots.length; li++) {
        if (lots[li].articleId == art.id && lots[li].remainingQtyBase > 0.0001) {
          lotIndices.add(li);
        }
      }
      lotIndices.sort((a, b) {
        final ea = lots[a].expiryDate;
        final eb = lots[b].expiryDate;
        if (ea == null && eb == null) {
          return lots[a].receivedAt.compareTo(lots[b].receivedAt);
        }
        if (ea == null) return 1;
        if (eb == null) return -1;
        return ea.compareTo(eb);
      });
      for (final li in lotIndices) {
        if (rem <= 0.0001) break;
        final l = lots[li];
        final take = rem <= l.remainingQtyBase ? rem : l.remainingQtyBase;
        lots[li] = l.copyWith(remainingQtyBase: l.remainingQtyBase - take);
        if (consumedLotRef.isEmpty && l.lotNumber.isNotEmpty) {
          consumedLotRef = l.lotNumber;
        }
        rem -= take;
      }

      // 2. Article stock & Multi-Depot stock
      final oldStock = art.currentStockBaseUnit;
      final newStock = oldStock - baseQty;
      articles[res.index] = art.copyWith(currentStockBaseUnit: newStock);
      DepotPosLinkService.recordAutoDepotDelta(
        _tenantKey,
        isMarket: true,
        depotId: targetDepotId,
        itemId: art.id,
        qtyDelta: -baseQty,
        currentTotalBeforeDelta: oldStock,
        allowNegative: !blockZeroNegativeStockSale,
      );

      // 3. Stock Card movement
      movements.insert(
        0,
        MarketStockMovement(
          id: 'mv-b2b-${now.microsecondsSinceEpoch}-$i',
          articleId: art.id,
          articleName: art.nameFr,
          type: 'SALE_B2B',
          qtyDeltaBase: -baseQty,
          stockAfterBase: newStock,
          unitCostMru: art.effectiveCostMru,
          refDoc: cleanRef,
          lotNumber: consumedLotRef,
          note: '$docType $cleanRef · Client $clientName',
          staffName: staffName,
          createdAt: now,
        ),
      );
      changed = true;
    }

    if (changed) {
      _save(immediateCloud: true);
      notifyListeners();
    }
  }

  /// Réintégration de stock officielle lors d'une Facture d'Avoir Client (AVO-xxx) ou annulation d'un BL non converti.
  /// Idempotente par [refDoc] pour empêcher toute double réintégration.
  void restoreB2bClientReturnStock({
    required String refDoc,
    required String sourceDocNumber,
    required String clientName,
    required List<
            ({
              String articleId,
              String sku,
              String label,
              double qty,
              double conversionFactor,
              String depotId,
            })>
        lines,
    String defaultDepotId = '',
    String reason = 'Retour marchandise client (Avoir)',
    String staffName = 'Back-Office',
  }) {
    final cleanRef = refDoc.trim();
    if (lines.isEmpty || cleanRef.isEmpty) return;
    if (movements.any((m) =>
        m.refDoc.trim().toUpperCase() == cleanRef.toUpperCase() &&
        m.type == 'RETURN_CLIENT')) {
      return;
    }
    final now = DateTime.now();
    final ledger = DepotPosLinkService.load(_tenantKey, isMarket: true);
    final fallbackDepot = ledger.depots.isNotEmpty
        ? ledger.depots.firstWhere(
            (d) => d.id == defaultDepotId,
            orElse: () => ledger.depots.first,
          )
        : DepotPosLinkService.linkedDepotForTerminal(_tenantKey, 'C1', isMarket: true);
    bool changed = false;

    for (int i = 0; i < lines.length; i++) {
      final ln = lines[i];
      final absQty = ln.qty.abs();
      if (absQty <= 0) continue;
      final res = _resolveArticleForB2bLine(
        articleId: ln.articleId,
        sku: ln.sku,
        label: ln.label,
        explicitFactor: ln.conversionFactor,
      );
      if (res.index < 0) continue;
      final art = articles[res.index];
      if (!art.trackStock) continue;
      final baseQty = absQty * res.inferredFactor;
      if (baseQty <= 0) continue;

      final targetDepotId = ln.depotId.trim().isNotEmpty
          ? ln.depotId.trim()
          : fallbackDepot.id;

      final oldStock = art.currentStockBaseUnit;
      final newStock = oldStock + baseQty;
      articles[res.index] = art.copyWith(currentStockBaseUnit: newStock);
      DepotPosLinkService.recordAutoDepotDelta(
        _tenantKey,
        isMarket: true,
        depotId: targetDepotId,
        itemId: art.id,
        qtyDelta: baseQty,
        currentTotalBeforeDelta: oldStock,
        allowNegative: true,
      );

      movements.insert(
        0,
        MarketStockMovement(
          id: 'mv-avo-${now.microsecondsSinceEpoch}-$i',
          articleId: art.id,
          articleName: art.nameFr,
          type: 'RETURN_CLIENT',
          qtyDeltaBase: baseQty,
          stockAfterBase: newStock,
          unitCostMru: art.effectiveCostMru,
          refDoc: cleanRef,
          note: 'Retour Client $cleanRef (sur $sourceDocNumber · $clientName) · $reason',
          staffName: staffName,
          createdAt: now,
        ),
      );
      changed = true;
    }

    if (changed) {
      _save(immediateCloud: true);
      notifyListeners();
    }
  }

  MarketGoodsReceipt recordGoodsReceipt({
    String supplierId = '',
    required String supplierName,
    String invoiceRef = '',
    String paymentMode = 'CREDIT_401',
    required List<MarketGoodsReceiptLine> lines,
    String staffName = 'Gérant',
    String? destinationDepotId,
  }) {
    final now = DateTime.now();
    final brId = nextReceiptNumber;
    final receipt = MarketGoodsReceipt(
      id: brId,
      supplierId: supplierId,
      supplierName: supplierName.trim().isEmpty ? 'Fournisseur Divers' : supplierName.trim(),
      invoiceRef: invoiceRef.trim(),
      paymentMode: paymentMode,
      lines: lines,
      staffName: staffName,
      receivedAt: now,
    );

    for (final line in lines) {
      final idx = articles.indexWhere((a) => a.id == line.articleId);
      if (idx == -1) continue;
      final art = articles[idx];
      final addedBase = line.addedBaseUnits;
      if (addedBase <= 0) continue;

      final realOldStock = art.currentStockBaseUnit;
      final pmpOldQty = realOldStock > 0 ? realOldStock : 0.0;
      final oldPmp = art.effectiveCostMru;
      final unitCostBase = line.unitCostBaseHtMru;
      final newStock = realOldStock + addedBase;
      final pmpDenom = pmpOldQty + addedBase;
      final newPmp = pmpDenom > 0
          ? ((pmpOldQty * oldPmp) + (addedBase * unitCostBase)) / pmpDenom
          : unitCostBase;

      articles[idx] = art.copyWith(
        currentStockBaseUnit: newStock,
        purchasePriceHtMru: unitCostBase,
        pmpCostMru: newPmp,
      );
      dirtyCloudArticleIds.add(art.id);
      recentLanEditedArticleIds.remove(art.id);
      recentLanEditedArticleIds.insert(0, art.id);
      if (recentLanEditedArticleIds.length > 100) {
        recentLanEditedArticleIds.removeRange(
            100, recentLanEditedArticleIds.length);
      }
      final recDepot = (destinationDepotId != null &&
              destinationDepotId.trim().isNotEmpty)
          ? DepotPosLinkService.load(_tenantKey, isMarket: true)
              .depots
              .firstWhere(
                (d) => d.id == destinationDepotId.trim(),
                orElse: () =>
                    DepotPosLinkService.receiptDepot(_tenantKey, isMarket: true),
              )
          : DepotPosLinkService.receiptDepot(_tenantKey, isMarket: true);
      DepotPosLinkService.recordAutoDepotDelta(
        _tenantKey,
        isMarket: true,
        depotId: recDepot.id,
        itemId: art.id,
        qtyDelta: addedBase,
        currentTotalBeforeDelta: realOldStock,
      );

      final lotNo = line.lotNumber.trim().isNotEmpty
          ? line.lotNumber.trim()
          : 'LOT-${brId.replaceAll('BR-', '')}-${idx + 1}';

      if (line.expiryDate != null || line.lotNumber.trim().isNotEmpty || art.isPerishable) {
        lots.insert(
          0,
          MarketStockLot(
            id: 'lot-${now.microsecondsSinceEpoch}-${idx + 1}',
            articleId: art.id,
            lotNumber: lotNo,
            expiryDate: line.expiryDate,
            initialQtyBase: addedBase,
            remainingQtyBase: addedBase,
            unitCostHtMru: unitCostBase,
            receivedAt: now,
            supplierName: receipt.supplierName,
            receiptRef: brId,
          ),
        );
      }

      movements.insert(
        0,
        MarketStockMovement(
          id: 'mv-${now.microsecondsSinceEpoch}-${idx + 1}',
          articleId: art.id,
          articleName: art.nameFr,
          type: 'RECEPTION',
          qtyDeltaBase: addedBase,
          stockAfterBase: newStock,
          unitCostMru: unitCostBase,
          refDoc: brId,
          lotNumber: lotNo,
          note:
              '${receipt.supplierName}${receipt.invoiceRef.isNotEmpty ? ' · BL/Fact ${receipt.invoiceRef}' : ''} (${line.qtyUom.toStringAsFixed(0)} ${line.uomLabel})',
          staffName: staffName,
          createdAt: now,
        ),
      );
    }

    receipts.insert(0, receipt);
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
    return receipt;
  }

  /// Journal permanent des réparations de stock validées (Dry-Run -> Confirmation -> Audit).
  final List<MarketStockRepairAudit> stockRepairAudits = <MarketStockRepairAudit>[];

  /// Analyse non destructive (Simulation / Dry-Run) en O(N + M) sur 15 000+ articles :
  /// reconstruit le stock réel attendu à partir du point d'ancrage (stock initial avant 1er mouvement
  /// ou dernier inventaire physique / ajustement fiche) + Σ mouvements uniques, sans rien modifier.
  List<MarketStockDiscrepancy> diagnoseStockDiscrepancies() {
    if (movements.isEmpty || articles.isEmpty) return const [];

    final seenIds = <String>{};
    final seenExactSignatures = <String>{};
    final movesByArt = <String, List<MarketStockMovement>>{};
    final dupIdsByArt = <String, List<String>>{};

    // Parcourir de la fin vers le début (ordre chronologique d'insertion)
    for (int i = movements.length - 1; i >= 0; i--) {
      final m = movements[i];
      if (m.articleId.isEmpty) continue;
      if (!seenIds.add(m.id)) {
        (dupIdsByArt[m.articleId] ??= <String>[]).add(m.id);
        continue;
      }
      if (m.refDoc.trim().isNotEmpty && m.stockAfterBase.isFinite) {
        final sig =
            '${m.articleId}|${m.type}|${m.refDoc.trim()}|${m.qtyDeltaBase.toStringAsFixed(3)}|${m.stockAfterBase.toStringAsFixed(3)}';
        if (!seenExactSignatures.add(sig)) {
          (dupIdsByArt[m.articleId] ??= <String>[]).add(m.id);
          continue;
        }
      }
      (movesByArt[m.articleId] ??= <MarketStockMovement>[]).add(m);
    }

    final results = <MarketStockDiscrepancy>[];
    for (final a in articles) {
      if (!a.trackStock) continue;
      final chrono = movesByArt[a.id];
      final dups = dupIdsByArt[a.id] ?? const <String>[];
      if ((chrono == null || chrono.isEmpty) && dups.isEmpty) continue;
      if (chrono == null || chrono.isEmpty) continue;

      // Tri chronologique stable (en cas d'horodatages hors-ordre inter-caisses)
      final indexed = <({int idx, MarketStockMovement mv})>[
        for (int i = 0; i < chrono.length; i++) (idx: i, mv: chrono[i]),
      ]..sort((x, y) {
          final cmp = x.mv.createdAt.compareTo(y.mv.createdAt);
          return cmp != 0 ? cmp : x.idx.compareTo(y.idx);
        });

      // Chercher le dernier point d'ancrage absolu (Inventaire physique ou modification directe Fiche Article)
      int anchorPos = -1;
      for (int i = indexed.length - 1; i >= 0; i--) {
        final mv = indexed[i].mv;
        final t = mv.type.toUpperCase();
        final ref = mv.refDoc.trim().toUpperCase();
        if (mv.stockAfterBase.isFinite &&
            (mv.id.startsWith('mv-inv-') ||
                mv.id.startsWith('mv-fiche-') ||
                ref.startsWith('INV-') ||
                ref == 'FICHE-ART' ||
                t == 'INVENTORY' ||
                t == 'INVENTAIRE')) {
          anchorPos = i;
          break;
        }
      }

      double baseStock;
      double netDelta = 0.0;
      if (anchorPos != -1) {
        baseStock = indexed[anchorPos].mv.stockAfterBase;
        for (int i = anchorPos + 1; i < indexed.length; i++) {
          netDelta += indexed[i].mv.qtyDeltaBase;
        }
      } else {
        final first = indexed.first.mv;
        baseStock = first.stockAfterBase.isFinite
            ? (first.stockAfterBase - first.qtyDeltaBase)
            : 0.0;
        for (final entry in indexed) {
          netDelta += entry.mv.qtyDeltaBase;
        }
      }

      final expected = baseStock + netDelta;
      final diff = a.currentStockBaseUnit - expected;
      if (diff.abs() <= 0.001 && dups.isEmpty) continue;

      String cause;
      MarketStockMovement? matchedRec;
      MarketStockMovement? matchedSale;
      for (final entry in indexed) {
        final mv = entry.mv;
        if (mv.type == 'RECEPTION' &&
            mv.qtyDeltaBase > 0 &&
            ((diff - mv.qtyDeltaBase).abs() < 0.01 ||
                (diff - 2 * mv.qtyDeltaBase).abs() < 0.01)) {
          matchedRec = mv;
          break;
        }
        if ((mv.type == 'SALE' || mv.type == 'SALE_B2B') &&
            mv.qtyDeltaBase < 0 &&
            ((diff - mv.qtyDeltaBase.abs()).abs() < 0.01 ||
                (diff + mv.qtyDeltaBase.abs()).abs() < 0.01)) {
          matchedSale = mv;
        }
      }

      final dec = a.isWeighed ? 3 : 0;
      if (matchedRec != null) {
        cause =
            'Réception comptée en double (+${matchedRec.qtyDeltaBase.toStringAsFixed(dec)} ${a.baseUnit}${matchedRec.refDoc.isNotEmpty ? ' · ${matchedRec.refDoc}' : ''})';
      } else if (dups.isNotEmpty) {
        cause =
            'Mouvement(s) dupliqué(s) lors d\'une synchro (${dups.length} doublon(s))';
      } else if (matchedSale != null) {
        cause = diff > 0
            ? 'Sortie vente non déduite (${matchedSale.refDoc})'
            : 'Sortie vente déduite en double (${matchedSale.refDoc})';
      } else {
        cause =
            'Écart synchro stock / mouvements (${diff > 0 ? '+' : ''}${diff.toStringAsFixed(dec)} ${a.baseUnit})';
      }

      results.add(MarketStockDiscrepancy(
        articleId: a.id,
        sku: a.sku,
        barcode: a.primaryBarcode,
        articleName: a.nameFr,
        unit: a.baseUnit,
        isWeighed: a.isWeighed,
        currentStock: a.currentStockBaseUnit,
        anchorOrOpeningStock: baseStock,
        netMovementsDelta: netDelta,
        expectedStock: expected,
        movementCount: indexed.length,
        duplicateMovementIds: dups,
        probableCause: cause,
      ));
    }

    results.sort((x, y) => y.diff.abs().compareTo(x.diff.abs()));
    return results;
  }

  /// Étape 2 & 3 : Sauvegarde l'état avant réparation, corrige uniquement les articles sélectionnés,
  /// propage en Delta Cloud + LAN et enregistre une trace d'audit permanente.
  MarketStockRepairAudit? applyAuditedStockRepair({
    required List<MarketStockDiscrepancy> selected,
    String actor = 'Gérant',
    String reason = 'Réparation contrôlée (Diagnostic Stock Dry-Run)',
  }) {
    if (selected.isEmpty) return null;
    final now = DateTime.now();
    final repairUid = 'REP-${now.millisecondsSinceEpoch}';
    final idxById = <String, int>{
      for (int i = 0; i < articles.length; i++) articles[i].id: i,
    };

    // 1. Sauvegarde locale immédiate avant toute écriture
    final preBackupPayload = <String, dynamic>{
      'repairUid': repairUid,
      'tenantKey': _tenantKey,
      'actor': actor,
      'reason': reason,
      'createdAt': now.toIso8601String(),
      'articlesBefore': [
        for (final d in selected)
          if (idxById.containsKey(d.articleId))
            articles[idxById[d.articleId]!].toJson(),
      ],
    };
    try {
      localStorageWrite(
        'fulltek_stock_repair_last_backup_$_tenantKey',
        jsonEncode(preBackupPayload),
      );
    } catch (_) {}

    final auditItems = <MarketStockRepairItemAudit>[];
    final dupMoveIdsToClean = <String>{};
    final recDepot =
        DepotPosLinkService.receiptDepot(_tenantKey, isMarket: true);

    for (final d in selected) {
      final idx = idxById[d.articleId];
      if (idx == null) continue;
      final cur = articles[idx];
      final oldStock = cur.currentStockBaseUnit;
      final newStock = d.expectedStock;
      dupMoveIdsToClean.addAll(d.duplicateMovementIds);

      if ((oldStock - newStock).abs() <= 0.001 &&
          d.duplicateMovementIds.isEmpty) {
        continue;
      }

      articles[idx] = cur.copyWith(currentStockBaseUnit: newStock);
      dirtyCloudArticleIds.add(cur.id);
      recentLanEditedArticleIds.remove(cur.id);
      recentLanEditedArticleIds.insert(0, cur.id);
      if (recentLanEditedArticleIds.length > 100) {
        recentLanEditedArticleIds.removeRange(
            100, recentLanEditedArticleIds.length);
      }

      if ((newStock - oldStock).abs() > 0.001) {
        DepotPosLinkService.recordAutoDepotDelta(
          _tenantKey,
          isMarket: true,
          depotId: recDepot.id,
          itemId: cur.id,
          qtyDelta: newStock - oldStock,
          currentTotalBeforeDelta: oldStock,
        );
      }

      auditItems.add(MarketStockRepairItemAudit(
        articleId: cur.id,
        sku: cur.sku,
        barcode: cur.primaryBarcode,
        articleName: cur.nameFr,
        unit: cur.baseUnit,
        stockBefore: oldStock,
        stockAfter: newStock,
        cause: d.probableCause,
      ));
    }

    if (dupMoveIdsToClean.isNotEmpty) {
      final keptOnce = <String>{};
      movements.removeWhere((m) {
        if (!dupMoveIdsToClean.contains(m.id)) return false;
        // Garder la 1ère occurrence si l'ID lui-même était dupliqué, supprimer les copies excédentaires
        return !keptOnce.add(m.id);
      });
    }

    if (auditItems.isEmpty && dupMoveIdsToClean.isEmpty) return null;

    final audit = MarketStockRepairAudit(
      repairUid: repairUid,
      actor: actor.trim().isEmpty ? 'Gérant' : actor.trim(),
      reason: reason.trim().isEmpty
          ? 'Diagnostic & Réparation de Stock'
          : reason.trim(),
      createdAt: now,
      items: auditItems,
    );
    stockRepairAudits.insert(0, audit);
    if (stockRepairAudits.length > 100) {
      stockRepairAudits.removeRange(100, stockRepairAudits.length);
    }

    voidLogs.insert(
      0,
      MarketVoidLog(
        id: 'vlog-$repairUid',
        type: 'STOCK_REPAIR_AUDIT',
        refDoc: repairUid,
        description:
            'Réparation Stock (${auditItems.length} article(s)) : ${auditItems.take(3).map((x) => '${x.articleName} (${x.stockBefore.toStringAsFixed(0)}→${x.stockAfter.toStringAsFixed(0)})').join(', ')}${auditItems.length > 3 ? '…' : ''}',
        amountMru: 0,
        reason: audit.reason,
        staffName: audit.actor,
        createdAt: now,
      ),
    );

    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
    return audit;
  }

  /// Recalcule mathématiquement le stock réel (`currentStockBaseUnit`) via le moteur sécurisé
  /// qui préserve le stock initial d'ouverture (ex: import CSV) et journalise l'audit.
  int reconcileStockFromMovements() {
    final diffs = diagnoseStockDiscrepancies();
    if (diffs.isEmpty) return 0;
    final audit = applyAuditedStockRepair(
      selected: diffs,
      actor: 'Gérant',
      reason: 'Alignement global stock / mouvements',
    );
    return audit?.items.length ?? 0;
  }

  /// M1 + M2: Deducts stock in FEFO order (earliest expiry lot first),
  /// writes Stock Card (SALE) movements, and logs line-level sales & realized margin.
  void deductStockForSaleLines({
    required String ticketNumber,
    required String paymentMethod,
    required String staffName,
    required List<
            ({
              String articleId,
              double qtySold,
              double baseUnitsQty,
              double unitPriceTtcMru,
              double lineTotalTtcMru,
            })>
        lines,
    List<double>? lineDiscountsMru,
    bool recordSalesAnalytics = true,
  }) {
    final now = DateTime.now();
    bool changed = false;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final idx = articles.indexWhere((a) => a.id == line.articleId);
      if (idx == -1) continue;
      final art = articles[idx];
      double costPerBase = art.effectiveCostMru;
      String consumedLotRef = '';

      if (art.isKit && line.baseUnitsQty > 0) {
        // Kit / Panier Composé : déduit automatiquement le stock de chaque composant (FEFO + Carte Stock)
        double computedKitCost = 0.0;
        for (int ki = 0; ki < art.kitLinks.length; ki++) {
          final kLink = art.kitLinks[ki];
          final cIdx = articles.indexWhere((a) => a.id == kLink.targetArticleId);
          if (cIdx == -1) continue;
          final comp = articles[cIdx];
          final compDeduct = line.baseUnitsQty * kLink.qtyPerUnit;
          if (compDeduct <= 0) continue;
          computedKitCost += kLink.qtyPerUnit * comp.effectiveCostMru;
          if (!comp.trackStock) continue;

          // FEFO lots on component
          double remComp = compDeduct;
          String compLotRef = '';
          final compLotsIdx = <int>[];
          for (int li = 0; li < lots.length; li++) {
            if (lots[li].articleId == comp.id &&
                lots[li].remainingQtyBase > 0.0001) {
              compLotsIdx.add(li);
            }
          }
          compLotsIdx.sort((a, b) {
            final ea = lots[a].expiryDate;
            final eb = lots[b].expiryDate;
            if (ea == null && eb == null) {
              return lots[a].receivedAt.compareTo(lots[b].receivedAt);
            }
            if (ea == null) return 1;
            if (eb == null) return -1;
            return ea.compareTo(eb);
          });
          for (final li in compLotsIdx) {
            if (remComp <= 0.0001) break;
            final lot = lots[li];
            final take =
                lot.remainingQtyBase >= remComp ? remComp : lot.remainingQtyBase;
            lots[li] =
                lot.copyWith(remainingQtyBase: lot.remainingQtyBase - take);
            remComp -= take;
            if (compLotRef.isEmpty) compLotRef = lot.lotNumber;
          }

          final newCompStock = comp.currentStockBaseUnit - compDeduct;
          articles[cIdx] = comp.copyWith(currentStockBaseUnit: newCompStock);
          dirtyCloudArticleIds.add(comp.id);
          recentLanEditedArticleIds.remove(comp.id);
          recentLanEditedArticleIds.insert(0, comp.id);
          if (recentLanEditedArticleIds.length > 100) {
            recentLanEditedArticleIds.removeRange(
                100, recentLanEditedArticleIds.length);
          }
          movements.insert(
            0,
            MarketStockMovement(
              id: 'mv-kit-${now.microsecondsSinceEpoch}-$i-$ki',
              articleId: comp.id,
              articleName: comp.nameFr,
              type: 'SALE',
              qtyDeltaBase: -compDeduct,
              stockAfterBase: newCompStock,
              unitCostMru: comp.effectiveCostMru,
              refDoc: ticketNumber,
              lotNumber: compLotRef,
              note: 'Composant Kit : ${art.nameFr} ($paymentMethod)',
              staffName: staffName,
              createdAt: now,
            ),
          );
          changed = true;
        }
        if (costPerBase <= 0 && computedKitCost > 0) {
          costPerBase = computedKitCost;
        }
      } else if (art.trackStock && line.baseUnitsQty > 0) {
        // 1. FEFO Lot deduction (First Expired, First Out)
        double remToDeduct = line.baseUnitsQty;
        final activeLotsIdx = <int>[];
        for (int li = 0; li < lots.length; li++) {
          if (lots[li].articleId == art.id && lots[li].remainingQtyBase > 0.0001) {
            activeLotsIdx.add(li);
          }
        }
        activeLotsIdx.sort((a, b) {
          final ea = lots[a].expiryDate;
          final eb = lots[b].expiryDate;
          if (ea == null && eb == null) {
            return lots[a].receivedAt.compareTo(lots[b].receivedAt);
          }
          if (ea == null) return 1;
          if (eb == null) return -1;
          return ea.compareTo(eb);
        });
        for (final li in activeLotsIdx) {
          if (remToDeduct <= 0.0001) break;
          final lot = lots[li];
          final take =
              lot.remainingQtyBase >= remToDeduct ? remToDeduct : lot.remainingQtyBase;
          lots[li] = lot.copyWith(remainingQtyBase: lot.remainingQtyBase - take);
          remToDeduct -= take;
          if (consumedLotRef.isEmpty) consumedLotRef = lot.lotNumber;
        }

        // 2. Update article stock (allow real negative stock when blockZeroNegativeStockSale is OFF, e.g. 0 - 33 = -33)
        final prevArtStock = art.currentStockBaseUnit;
        final newStock = prevArtStock - line.baseUnitsQty;
        articles[idx] = art.copyWith(currentStockBaseUnit: newStock);
        final posDepot = DepotPosLinkService.linkedDepotForTerminal(
          _tenantKey,
          activeTerminal.code,
          isMarket: true,
        );
        DepotPosLinkService.recordAutoDepotDelta(
          _tenantKey,
          isMarket: true,
          depotId: posDepot.id,
          itemId: art.id,
          qtyDelta: -line.baseUnitsQty,
          currentTotalBeforeDelta: prevArtStock,
          allowNegative: !blockZeroNegativeStockSale,
        );

        // 3. Write Stock Card movement (SALE) + mark article dirty for Cloud/LAN delta sync
        dirtyCloudArticleIds.add(art.id);
        recentLanEditedArticleIds.remove(art.id);
        recentLanEditedArticleIds.insert(0, art.id);
        if (recentLanEditedArticleIds.length > 100) {
          recentLanEditedArticleIds.removeRange(
              100, recentLanEditedArticleIds.length);
        }
        movements.insert(
          0,
          MarketStockMovement(
            id: 'mv-${now.microsecondsSinceEpoch}-$i',
            articleId: art.id,
            articleName: art.nameFr,
            type: 'SALE',
            qtyDeltaBase: -line.baseUnitsQty,
            stockAfterBase: newStock,
            unitCostMru: costPerBase,
            refDoc: ticketNumber,
            lotNumber: consumedLotRef,
            note: 'Vente Caisse ${activeTerminal.code} (${posDepot.name} · $paymentMethod)',
            staffName: staffName,
            createdAt: now,
          ),
        );
        changed = true;
      }

      // 4. Record line-level sales analytics (Top Ventes & Realized Margin)
      if (recordSalesAnalytics && line.lineTotalTtcMru > 0) {
        final lDisc = (lineDiscountsMru != null && i < lineDiscountsMru.length)
            ? lineDiscountsMru[i].clamp(0.0, 1e12)
            : 0.0;
        saleRecords.insert(
          0,
          MarketSaleLineRecord(
            id: 'msl-${now.microsecondsSinceEpoch}-$i',
            ticketNumber: ticketNumber,
            articleId: art.id,
            sku: art.sku,
            articleName: art.nameFr,
            rayonId: art.rayonId,
            brandId: art.brandId,
            qtySold: line.qtySold,
            baseUnitsDeducted: line.baseUnitsQty,
            unitPriceTtcMru: line.unitPriceTtcMru,
            lineTotalTtcMru: line.lineTotalTtcMru,
            lineDiscountMru: lDisc,
            lineCostMru: line.baseUnitsQty * costPerBase,
            paymentMethod: paymentMethod,
            soldAt: now,
            terminalCode: activeTerminal.code,
          ),
        );
        changed = true;
      }
    }

    if (changed) {
      _save();
      notifyListeners();
    }
  }

  MarketArticle? articleById(String id) {
    for (final a in articles) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Stock théorique disponible pour un Kit (calculé d'après le composant le plus bas).
  double kitAvailableStock(MarketArticle art) {
    if (!art.isKit) return art.currentStockBaseUnit;
    double? minKits;
    for (final l in art.kitLinks) {
      final comp = articleById(l.targetArticleId);
      if (comp == null || l.qtyPerUnit <= 0) continue;
      final possible = (comp.currentStockBaseUnit / l.qtyPerUnit).floorToDouble();
      if (minKits == null || possible < minKits) minKits = possible;
    }
    return minKits ?? 0.0;
  }

  /// Dégroupage rapide 1 clic : convertit X cartons/sacs (Parent) en X*facteur unités (Enfant)
  /// avec recalcul PMP proportionnel et écriture double sur la Carte de Stock.
  ({bool ok, String message}) unpackParentToChild({
    required String parentArticleId,
    required String childArticleId,
    required double parentQtyToUnpack,
    required double childUnitsPerParent,
    String staffName = 'Gérant',
  }) {
    if (parentQtyToUnpack <= 0 || childUnitsPerParent <= 0) {
      return (ok: false, message: 'Quantité de dégroupage invalide.');
    }
    final pIdx = articles.indexWhere((a) => a.id == parentArticleId);
    final cIdx = articles.indexWhere((a) => a.id == childArticleId);
    if (pIdx == -1 || cIdx == -1) {
      return (ok: false, message: 'Article parent ou enfant introuvable.');
    }
    final parent = articles[pIdx];
    final child = articles[cIdx];
    if (parent.currentStockBaseUnit + 0.0001 < parentQtyToUnpack) {
      return (
        ok: false,
        message:
            'Stock insuffisant sur ${parent.nameFr} (${parent.currentStockBaseUnit.toStringAsFixed(1)} ${parent.baseUnit} dispo).'
      );
    }

    final now = DateTime.now();
    final ref = 'DEG-${now.millisecondsSinceEpoch.toString().substring(7)}';
    final addedChildQty = parentQtyToUnpack * childUnitsPerParent;
    final newParentStock =
        (parent.currentStockBaseUnit - parentQtyToUnpack).clamp(0.0, 1e9);
    final newChildStock = child.currentStockBaseUnit + addedChildQty;

    // Recalcul PMP enfant si le parent a un coût renseigné
    double nextChildPmp = child.effectiveCostMru;
    if (parent.effectiveCostMru > 0) {
      final unitIncomingCost = parent.effectiveCostMru / childUnitsPerParent;
      final oldVal = child.currentStockBaseUnit * child.effectiveCostMru;
      final newVal = addedChildQty * unitIncomingCost;
      nextChildPmp = newChildStock > 0 ? (oldVal + newVal) / newChildStock : unitIncomingCost;
    }

    articles[pIdx] = parent.copyWith(currentStockBaseUnit: newParentStock);
    articles[cIdx] = child.copyWith(
      currentStockBaseUnit: newChildStock,
      pmpCostMru: nextChildPmp > 0 ? nextChildPmp : child.pmpCostMru,
    );

    movements.insert(
      0,
      MarketStockMovement(
        id: 'mv-deg-p-${now.microsecondsSinceEpoch}',
        articleId: parent.id,
        articleName: parent.nameFr,
        type: 'ADJUSTMENT',
        qtyDeltaBase: -parentQtyToUnpack,
        stockAfterBase: newParentStock,
        unitCostMru: parent.effectiveCostMru,
        refDoc: ref,
        note:
            'Dégroupage vers ${child.nameFr} (+${addedChildQty.toStringAsFixed(0)} ${child.baseUnit})',
        staffName: staffName,
        createdAt: now,
      ),
    );
    movements.insert(
      0,
      MarketStockMovement(
        id: 'mv-deg-c-${now.microsecondsSinceEpoch}',
        articleId: child.id,
        articleName: child.nameFr,
        type: 'ADJUSTMENT',
        qtyDeltaBase: addedChildQty,
        stockAfterBase: newChildStock,
        unitCostMru: nextChildPmp,
        refDoc: ref,
        note:
            'Issu du dégroupage de ${parentQtyToUnpack.toStringAsFixed(0)}× ${parent.nameFr}',
        staffName: staffName,
        createdAt: now,
      ),
    );

    _save(immediateCloud: true);
    notifyListeners();
    return (
      ok: true,
      message:
          '🔀 Dégroupage validé : -${parentQtyToUnpack.toStringAsFixed(0)} ${parent.nameFr} → +${addedChildQty.toStringAsFixed(0)} ${child.nameFr} ($ref)'
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // M2: STOCK CARD, FEFO DLC ALERTS & LINE-LEVEL SALES ANALYTICS
  // ═══════════════════════════════════════════════════════════════════════════

  List<MarketStockMovement> movementsForArticle(String articleId) =>
      movements.where((m) => m.articleId == articleId).toList();

  List<MarketStockLot> lotsForArticle(String articleId) {
    final res = lots
        .where((l) => l.articleId == articleId && l.remainingQtyBase > 0.0001)
        .toList();
    res.sort((a, b) {
      if (a.expiryDate == null && b.expiryDate == null) return 0;
      if (a.expiryDate == null) return 1;
      if (b.expiryDate == null) return -1;
      return a.expiryDate!.compareTo(b.expiryDate!);
    });
    return res;
  }

  List<MarketStockLot> get activeLotsSortedFefo {
    final validArticleIds = articles.map((a) => a.id).toSet();
    final res = lots
        .where((l) =>
            l.remainingQtyBase > 0.0001 &&
            validArticleIds.contains(l.articleId))
        .toList();
    res.sort((a, b) {
      if (a.expiryDate == null && b.expiryDate == null) {
        return b.receivedAt.compareTo(a.receivedAt);
      }
      if (a.expiryDate == null) return 1;
      if (b.expiryDate == null) return -1;
      return a.expiryDate!.compareTo(b.expiryDate!);
    });
    return res;
  }

  int get expiredLotsCount =>
      activeLotsSortedFefo.where((l) => l.isExpired).length;

  int get expiringSoonLotsCount => activeLotsSortedFefo.where((l) {
        final art = articles.where((a) => a.id == l.articleId).firstOrNull;
        return l.isExpiringSoon(art?.expiryAlertDays ?? 15);
      }).length;

  double get totalSalesRevenueMru =>
      saleRecords.fold<double>(0.0, (s, r) => s + r.lineTotalTtcMru);

  double get totalSalesMarginMru =>
      saleRecords.fold<double>(0.0, (s, r) => s + r.lineMarginMru);

  List<
      ({
        String articleId,
        String sku,
        String name,
        double qtyBase,
        double revenueMru,
        double costMru,
        double marginMru,
      })> topSellingArticles() {
    final byId = <String,
        ({
          String articleId,
          String sku,
          String name,
          double qtyBase,
          double revenueMru,
          double costMru,
          double marginMru,
        })>{};
    for (final r in saleRecords) {
      final cur = byId[r.articleId];
      if (cur == null) {
        byId[r.articleId] = (
          articleId: r.articleId,
          sku: r.sku,
          name: r.articleName,
          qtyBase: r.baseUnitsDeducted,
          revenueMru: r.lineTotalTtcMru,
          costMru: r.lineCostMru,
          marginMru: r.lineMarginMru,
        );
      } else {
        byId[r.articleId] = (
          articleId: cur.articleId,
          sku: cur.sku,
          name: cur.name,
          qtyBase: cur.qtyBase + r.baseUnitsDeducted,
          revenueMru: cur.revenueMru + r.lineTotalTtcMru,
          costMru: cur.costMru + r.lineCostMru,
          marginMru: cur.marginMru + r.lineMarginMru,
        );
      }
    }
    final list = byId.values.toList()
      ..sort((a, b) => b.revenueMru.compareTo(a.revenueMru));
    return list;
  }

  List<({String rayonName, double revenueMru, double marginMru})>
      salesByRayon() {
    final map = <String, ({double rev, double mar})>{};
    for (final r in saleRecords) {
      final rayName = nodeById(r.rayonId)?.nameFr ?? 'Non classé';
      final cur = map[rayName];
      map[rayName] = (
        rev: (cur?.rev ?? 0) + r.lineTotalTtcMru,
        mar: (cur?.mar ?? 0) + r.lineMarginMru,
      );
    }
    final list = map.entries
        .map((e) => (
              rayonName: e.key,
              revenueMru: e.value.rev,
              marginMru: e.value.mar,
            ))
        .toList()
      ..sort((a, b) => b.revenueMru.compareTo(a.revenueMru));
    return list;
  }

  int _kpiCachedCatalogTs = -1;
  int _kpiCachedLen = -1;
  int _kpiWeighed = 0;
  int _kpiPerishable = 0;
  int _kpiLowStock = 0;
  int _kpiLoss = 0;

  void _ensureKpiCache() {
    if (_kpiCachedCatalogTs == catalogUpdatedAtMs &&
        _kpiCachedLen == articles.length) {
      return;
    }
    int w = 0, p = 0, l = 0, loss = 0;
    for (final a in articles) {
      if (a.isWeighed) w++;
      if (a.isPerishable) p++;
      if (a.isLowStock) l++;
      if (a.isSellingAtLoss) loss++;
    }
    _kpiWeighed = w;
    _kpiPerishable = p;
    _kpiLowStock = l;
    _kpiLoss = loss;
    _kpiCachedCatalogTs = catalogUpdatedAtMs;
    _kpiCachedLen = articles.length;
  }

  int get weighedArticlesCount {
    _ensureKpiCache();
    return _kpiWeighed;
  }

  int get perishableArticlesCount {
    _ensureKpiCache();
    return _kpiPerishable;
  }

  int get lowStockArticlesCount {
    _ensureKpiCache();
    return _kpiLowStock;
  }

  int get sellingAtLossCount {
    _ensureKpiCache();
    return _kpiLoss;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // M4: PROMOTIONS ENGINE (2+1, % OFF, FIXED PRICE) & CYCLE COUNT INVENTORY
  // ═══════════════════════════════════════════════════════════════════════════

  MarketPromotion upsertPromotion(MarketPromotion promo) {
    final idx = promotions.indexWhere((p) => p.id == promo.id);
    if (idx != -1) {
      promotions[idx] = promo;
    } else {
      promotions.insert(0, promo);
    }
    deletedPromoIds.remove(promo.id);
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
    return promo;
  }

  void togglePromotion(String id) {
    final idx = promotions.indexWhere((p) => p.id == id);
    if (idx == -1) return;
    promotions[idx] = promotions[idx].copyWith(active: !promotions[idx].active);
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
  }

  void deletePromotion(String id) {
    promotions.removeWhere((p) => p.id == id);
    deletedPromoIds.add(id);
    _touchCatalog();
    _save(immediateCloud: true);
    notifyListeners();
  }

  /// Evaluates all active promotions for a cart line and returns the best savings for the customer.
  ({MarketPromotion promo, double discountMru})? bestPromoForLine({
    required MarketArticle article,
    required double qty,
    required double unitPriceMru,
    bool isPackaging = false,
    double packMultiplier = 1.0,
    DateTime? now,
  }) {
    MarketPromotion? best;
    double bestAmt = 0.0;
    for (final p in promotions) {
      final d = p.computeLineDiscountMru(
        article: article,
        qty: qty,
        unitPriceMru: unitPriceMru,
        isPackaging: isPackaging,
        packMultiplier: packMultiplier,
        now: now,
      );
      if (d > bestAmt + 0.001) {
        bestAmt = d;
        best = p;
      }
    }
    if (best == null || bestAmt <= 0.001) return null;
    return (promo: best, discountMru: bestAmt);
  }

  String get nextInventoryNumber =>
      'INV-${(1001 + inventorySessions.length).toString()}';

  double get totalShrinkageValueMru =>
      inventorySessions.fold<double>(0.0, (s, inv) => s + inv.totalShrinkageMru);

  String get nextLossVoucherNumber {
    final existingCount =
        inventorySessions.where((s) => s.isLossVoucher).length;
    return 'BPP-${(existingCount + 1).toString().padLeft(4, '0')}';
  }

  List<MarketInventorySession> get casseAvariesSessions =>
      inventorySessions.where((s) => s.isLossVoucher).toList();

  double get casseAvariesTotalValueMru => casseAvariesSessions.fold<double>(
      0.0, (s, inv) => s + inv.totalShrinkageMru);

  double get casseAvariesTotalQtyBase => casseAvariesSessions.fold<double>(
      0.0, (s, inv) => s + inv.totalLostQtyBase);

  /// Records a Cycle Count / Shrinkage Inventory Session or Bon de Passage en Perte (BPP-XXXX -> Dépôt CASSE ET AVARIES):
  /// - Sets each article's base-unit stock to countedQtyBase
  /// - Logs ADJUSTMENT or LOSS movement on Stock Card for every non-zero variance
  /// - Adjusts FEFO lots when stock is reduced (casse / périmé / démarque)
  MarketInventorySession recordInventorySession({
    required List<MarketInventoryCountLine> lines,
    String note = '',
    String staffName = 'Gérant',
    bool isLossVoucher = false,
    String sourceDepot = 'CENTRAL',
    String destDepot = '',
  }) {
    final now = DateTime.now();
    final autoLoss = isLossVoucher ||
        (lines.isNotEmpty &&
            lines.every((l) => l.reason != 'INVENTAIRE' && l.varianceQty < 0));
    final invId = autoLoss ? nextLossVoucherNumber : nextInventoryNumber;
    final resolvedDest =
        destDepot.trim().isNotEmpty ? destDepot.trim() : (autoLoss ? 'CASSE ET AVARIES' : '');
    final session = MarketInventorySession(
      id: invId,
      note: note.trim(),
      staffName: staffName,
      countedAt: now,
      lines: lines,
      sourceDepot: sourceDepot.trim().isEmpty ? 'CENTRAL' : sourceDepot.trim(),
      destDepot: resolvedDest,
    );

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final idx = articles.indexWhere((a) => a.id == line.articleId);
      if (idx == -1) continue;
      final art = articles[idx];
      final prevStock = art.currentStockBaseUnit;
      final newStock = line.countedQtyBase.clamp(0.0, 1e9);
      final delta = newStock - prevStock;
      articles[idx] = art.copyWith(currentStockBaseUnit: newStock);

      // If shrinkage (negative delta), consume from earliest FEFO lots
      if (delta < -0.0001) {
        double rem = delta.abs();
        final activeLotsIdx = <int>[];
        for (int li = 0; li < lots.length; li++) {
          if (lots[li].articleId == art.id && lots[li].remainingQtyBase > 0.0001) {
            activeLotsIdx.add(li);
          }
        }
        activeLotsIdx.sort((a, b) {
          final ea = lots[a].expiryDate;
          final eb = lots[b].expiryDate;
          if (ea == null && eb == null) return 0;
          if (ea == null) return 1;
          if (eb == null) return -1;
          return ea.compareTo(eb);
        });
        for (final li in activeLotsIdx) {
          if (rem <= 0.0001) break;
          final lot = lots[li];
          final take = lot.remainingQtyBase >= rem ? rem : lot.remainingQtyBase;
          lots[li] = lot.copyWith(remainingQtyBase: lot.remainingQtyBase - take);
          rem -= take;
        }
      }

      if (delta.abs() > 0.0001) {
        final mvType = (delta < 0 && line.reason != 'INVENTAIRE')
            ? 'LOSS'
            : 'ADJUSTMENT';
        final negRegNote = prevStock < -0.0001
            ? ' · Régularisation stock négatif (${prevStock.toStringAsFixed(0)} → ${newStock.toStringAsFixed(0)}, +${delta.toStringAsFixed(0)})'
            : '';
        movements.insert(
          0,
          MarketStockMovement(
            id: 'mv-inv-${now.microsecondsSinceEpoch}-$i',
            articleId: art.id,
            articleName: art.nameFr,
            type: mvType,
            qtyDeltaBase: delta,
            stockAfterBase: newStock,
            unitCostMru: art.effectiveCostMru,
            refDoc: invId,
            note:
                '${line.reason}${note.trim().isNotEmpty ? ' · ${note.trim()}' : ''}$negRegNote',
            staffName: staffName,
            createdAt: now,
          ),
        );
      }
    }

    inventorySessions.insert(0, session);
    _save(immediateCloud: true);
    notifyListeners();
    return session;
  }

  /// Génère le HTML A4 officiel du « BON DE PASSAGE EN PERTE N° BPP-XXXX » (Dépôt Source → CASSE ET AVARIES).
  String formatLossVoucherA4Html(
    MarketInventorySession inv, {
    required String storeName,
  }) {
    final d = inv.countedAt.toLocal();
    final dateStr =
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final rows = StringBuffer();
    double totQty = 0;
    double totVal = 0;
    for (final l in inv.lines) {
      final qty = l.varianceQty.abs();
      final val = qty * l.unitCostMru;
      totQty += qty;
      totVal += val;
      final art = articleById(l.articleId);
      final unit = art?.baseUnit ?? 'pcs';
      rows.writeln('''
      <tr>
        <td>${l.sku}</td>
        <td><b>${l.articleName}</b> <span style="color:#64748b;font-size:11px;">(${l.reason})</span></td>
        <td style="text-align:right;font-weight:700;">${qty.toStringAsFixed(qty == qty.roundToDouble() ? 0 : 2)}</td>
        <td style="text-align:center;">$unit</td>
        <td style="text-align:right;">${l.unitCostMru.toStringAsFixed(0)} MRU</td>
        <td style="text-align:right;font-weight:700;color:#be123c;">${val.toStringAsFixed(0)} MRU</td>
      </tr>''');
    }
    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;padding:12px;">
  <div style="display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2px solid #0f172a;padding-bottom:10px;margin-bottom:14px;">
    <div>
      <div style="font-size:18px;font-weight:900;letter-spacing:0.3px;">$storeName</div>
      <div style="font-size:12px;color:#475569;">Full·Tek Market ERP · Gestion des Pertes &amp; Avaries</div>
    </div>
    <div style="text-align:right;">
      <div style="font-size:17px;font-weight:900;color:#be123c;">BON DE PASSAGE EN PERTE N° ${inv.id}</div>
      <div style="font-size:12px;color:#334155;">Date : $dateStr</div>
    </div>
  </div>
  <div style="display:flex;gap:14px;margin-bottom:14px;font-size:12.5px;">
    <div style="flex:1;background:#f8fafc;border:1px solid #cbd5e1;border-radius:6px;padding:8px 10px;">
      <b>Dépôt Source :</b> ${inv.sourceDepot}
    </div>
    <div style="flex:1;background:#fff1f2;border:1px solid #fecdd3;border-radius:6px;padding:8px 10px;color:#9f1239;">
      <b>Dépôt Destination :</b> ${inv.destDepot.isEmpty ? 'CASSE ET AVARIES' : inv.destDepot}
    </div>
    <div style="flex:1;background:#f8fafc;border:1px solid #cbd5e1;border-radius:6px;padding:8px 10px;">
      <b>Opérateur :</b> ${inv.staffName.isEmpty ? 'Caisse' : inv.staffName}
    </div>
  </div>
  <table style="width:100%;border-collapse:collapse;font-size:12.5px;margin-bottom:14px;">
    <thead>
      <tr style="background:#0f172a;color:#ffffff;">
        <th style="padding:7px;text-align:left;">Réf.</th>
        <th style="padding:7px;text-align:left;">Désignation &amp; Motif</th>
        <th style="padding:7px;text-align:right;">Qté</th>
        <th style="padding:7px;text-align:center;">Unité</th>
        <th style="padding:7px;text-align:right;">PMP</th>
        <th style="padding:7px;text-align:right;">Tot. Valeur</th>
      </tr>
    </thead>
    <tbody>
      ${rows.toString()}
    </tbody>
    <tfoot>
      <tr style="background:#f1f5f9;font-weight:900;border-top:2px solid #0f172a;">
        <td colspan="2" style="padding:8px;">TOTAL BON DE PERTE</td>
        <td style="padding:8px;text-align:right;">${totQty.toStringAsFixed(totQty == totQty.roundToDouble() ? 0 : 2)}</td>
        <td></td>
        <td></td>
        <td style="padding:8px;text-align:right;color:#be123c;font-size:14px;">${totVal.toStringAsFixed(0)} MRU</td>
      </tr>
    </tfoot>
  </table>
  <div style="display:flex;gap:18px;margin-top:24px;">
    <div style="flex:1;border:1px solid #94a3b8;border-radius:8px;padding:10px;min-height:92px;">
      <div style="font-size:11.5px;font-weight:800;color:#475569;margin-bottom:6px;">Notes / Justifications :</div>
      <div style="font-size:12px;color:#0f172a;">${inv.note.isEmpty ? '—' : inv.note}</div>
    </div>
    <div style="flex:1;border:1px solid #94a3b8;border-radius:8px;padding:10px;min-height:92px;">
      <div style="font-size:11.5px;font-weight:800;color:#475569;margin-bottom:8px;">Signature et cachet :</div>
      <div style="font-size:12px;color:#334155;">Responsable magasin : ...............................................</div>
    </div>
  </div>
  ${DocumentBarcodeHelper.buildA4DocumentBarcodeStrip(
    docNumber: inv.id,
    docType: 'BPP',
    storeName: storeName,
    totalMru: totVal,
  )}
  <div style="margin-top:14px;padding-top:8px;border-top:1px solid #cbd5e1;display:flex;justify-content:space-between;font-size:11px;color:#64748b;">
    <span>Fait par ${inv.staffName.isEmpty ? 'Full·Tek Market' : inv.staffName}</span>
    <span>Imprimé le $dateStr · Full·Tek Market POS &amp; ERP</span>
  </div>
</div>
''';
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // OPTION STOCK RÉSERVÉ : FACTURES / BL OUVERTS (B2B / RESTO)
  // ═══════════════════════════════════════════════════════════════════════════

  void setReserveStockOnDraftInvoices(bool enabled) {
    if (reserveStockOnDraftInvoices == enabled) return;
    reserveStockOnDraftInvoices = enabled;
    _save(immediateCloud: true);
    notifyListeners();
  }

  void setBlockZeroNegativeStockSale(bool enabled) {
    if (blockZeroNegativeStockSale == enabled) return;
    blockZeroNegativeStockSale = enabled;
    _save(immediateCloud: true);
    notifyListeners();
  }

  void setBlockNegativeTreasuryPayout(bool enabled) {
    if (blockNegativeTreasuryPayout == enabled) return;
    blockNegativeTreasuryPayout = enabled;
    _save(immediateCloud: true);
    notifyListeners();
  }

  void setCommercialSettings({
    bool? alertLoss,
    bool? alertLowMargin,
    double? lowMarginPct,
    bool? blockAtLossOrLowMargin,
    bool? printBalBl,
    bool? printBalInvoice,
    bool? printBalReceipt,
    int? initQuoteNum,
    int? initBlNum,
    int? initInvoiceNum,
    bool? allowChangeInvNum,
    bool? allowChangeInvDate,
    bool? allowChangeBlDt,
    bool? allowChangePayDate,
    bool? dupArticleCheck,
    bool? dimCalc,
    bool? barcodeDocAccess,
    bool? printBarcodeQrThermal,
    bool? printBarcodeDocs,
    bool? printQrDocs,
  }) {
    if (alertLoss != null) alertLossOnSale = alertLoss;
    if (alertLowMargin != null) alertLowMarginOnSale = alertLowMargin;
    if (lowMarginPct != null) {
      lowMarginThresholdPercent = lowMarginPct.clamp(0.0, 100.0);
    }
    if (blockAtLossOrLowMargin != null) {
      blockSaleAtLossOrLowMargin = blockAtLossOrLowMargin;
    }
    if (printBalBl != null) printClientBalanceOnBl = printBalBl;
    if (printBalInvoice != null) printClientBalanceOnInvoice = printBalInvoice;
    if (printBalReceipt != null) printClientBalanceOnReceipt = printBalReceipt;
    if (initQuoteNum != null && initQuoteNum >= 1) {
      initialQuoteNumber = initQuoteNum;
    }
    if (initBlNum != null && initBlNum >= 1) initialBlNumber = initBlNum;
    if (initInvoiceNum != null && initInvoiceNum >= 1) {
      initialInvoiceNumber = initInvoiceNum;
    }
    if (allowChangeInvNum != null) allowChangeInvoiceNumber = allowChangeInvNum;
    if (allowChangeInvDate != null) allowChangeInvoiceDate = allowChangeInvDate;
    if (allowChangeBlDt != null) allowChangeBlDate = allowChangeBlDt;
    if (allowChangePayDate != null) allowChangePaymentDate = allowChangePayDate;
    if (dupArticleCheck != null) enableDuplicateArticleCheck = dupArticleCheck;
    if (dimCalc != null) enableDimensionCalculator = dimCalc;
    if (barcodeDocAccess != null) enableBarcodeDocAccess = barcodeDocAccess;
    if (printBarcodeQrThermal != null) {
      printBarcodeQrOnThermalTicket = printBarcodeQrThermal;
    }
    if (printBarcodeDocs != null) printBarcodeOnDocs = printBarcodeDocs;
    if (printQrDocs != null) printQrOnDocs = printQrDocs;
    _syncBarcodeQrGlobals();
    _save(immediateCloud: true);
    notifyListeners();
  }

  double applyCashRounding(double raw) {
    final safe = raw.clamp(0.0, 1e12).toDouble();
    return switch (cashRoundingMode) {
      'EXACT' => (safe * 100.0).round() / 100.0,
      'NEAREST' => safe.roundToDouble(),
      _ => (safe + 1e-6).floorToDouble(), // FLOOR: 42.6 -> 42.0 (Zéro Tatfif), while keeping exact 42.000000 -> 42.0
    };
  }

  String formatCashMru(double raw) {
    final v = applyCashRounding(raw);
    if (cashRoundingMode == 'EXACT' && (v - v.roundToDouble()).abs() > 0.001) {
      return v.toStringAsFixed(2);
    }
    return v.toStringAsFixed(0);
  }

  void setScaleBarcodeSettings({
    String? prefix,
    int? pluDigits,
    int? valueDigits,
    bool? containsWeight,
    bool? inverseQty,
    int? amountDecimals,
    String? roundingMode,
  }) {
    if (prefix != null) {
      final clean = prefix.replaceAll(RegExp(r'\D'), '');
      if (clean.isNotEmpty) scaleBarcodePrefix = clean;
    }
    if (pluDigits != null) scaleBarcodePluDigits = pluDigits.clamp(3, 6);
    if (valueDigits != null) scaleBarcodeValueDigits = valueDigits.clamp(4, 6);
    if (containsWeight != null) scaleBarcodeContainsWeight = containsWeight;
    if (inverseQty != null) scaleBarcodeInverseQty = inverseQty;
    if (amountDecimals != null) {
      scaleBarcodeAmountDecimals = amountDecimals.clamp(0, 3);
    }
    if (roundingMode == 'FLOOR' ||
        roundingMode == 'EXACT' ||
        roundingMode == 'NEAREST') {
      cashRoundingMode = roundingMode!;
    }
    _save(immediateCloud: true);
    notifyListeners();
  }

  void setDibalLabelTemplateB64(String b64) {
    dibalLabelTemplateB64 = b64.trim();
    _save(immediateCloud: true);
    notifyListeners();
  }

  void setBrandingVisualSettings({
    String? loginTheme,
    String? loginTagline,
    String? loginBgUrl,
    bool? visualHqBackoffice,
    bool? vitrineCustomerDisplay,
  }) {
    if (loginTheme != null && loginTheme.trim().isNotEmpty) {
      brandedLoginTheme = loginTheme.trim();
    }
    if (loginTagline != null) brandedLoginTagline = loginTagline.trim();
    if (loginBgUrl != null) brandedLoginBgUrl = loginBgUrl.trim();
    if (visualHqBackoffice != null) {
      enableVisualHqBackoffice = visualHqBackoffice;
    }
    if (vitrineCustomerDisplay != null) {
      enableVitrineCustomerDisplay = vitrineCustomerDisplay;
    }
    _save(immediateCloud: true);
    notifyListeners();
  }

  void upsertNetworkScale(MarketNetworkScale scale) {
    final idx = networkScales.indexWhere((s) => s.id == scale.id);
    if (idx >= 0) {
      networkScales[idx] = scale;
    } else {
      networkScales.add(scale);
    }
    _save(immediateCloud: true);
    notifyListeners();
  }

  void deleteNetworkScale(String scaleId) {
    networkScales.removeWhere((s) => s.id == scaleId);
    _save(immediateCloud: true);
    notifyListeners();
  }

  void recordNetworkScaleSync(
    String scaleId, {
    required bool ok,
    required int count,
    required String message,
  }) {
    final idx = networkScales.indexWhere((s) => s.id == scaleId);
    if (idx == -1) return;
    networkScales[idx] = networkScales[idx].copyWith(
      lastSyncAt: DateTime.now(),
      lastSyncStatus: ok ? 'OK' : 'ERROR',
      lastSyncCount: count,
      lastSyncMessage: message,
    );
    _save();
    notifyListeners();
  }

  List<MarketDraftOrder> get openDraftOrders =>
      draftOrders.where((d) => d.isOpen).toList();

  List<MarketDraftOrder> get validatedDraftOrders =>
      draftOrders.where((d) => d.isValidated).toList();

  double reservedQtyForArticle(String articleId) {
    if (!reserveStockOnDraftInvoices) return 0.0;
    double sum = 0.0;
    for (final d in draftOrders) {
      if (!d.isOpen) continue;
      for (final l in d.lines) {
        if (l.articleId == articleId) sum += l.qtyBase;
      }
    }
    return sum;
  }

  double availableStockForArticle(MarketArticle art) =>
      (art.currentStockBaseUnit - reservedQtyForArticle(art.id))
          .clamp(0.0, 1e9);

  MarketDraftOrder createDraftOrder({
    String customerId = '',
    required String customerName,
    String customerPhone = '',
    required List<MarketDraftOrderLine> lines,
    String note = '',
    String staffName = 'Gérant',
    DateTime? docDate,
  }) {
    final now = DateTime.now();
    final docNo = 'BL-${(initialBlNumber + draftOrders.length).toString()}';
    final draft = MarketDraftOrder(
      id: 'draft-${now.microsecondsSinceEpoch}',
      docNumber: docNo,
      customerId: customerId,
      customerName: customerName.trim().isEmpty ? 'Client B2B' : customerName.trim(),
      customerPhone: customerPhone.trim(),
      status: 'OPEN',
      note: note.trim(),
      staffName: staffName,
      createdAt: (allowChangeBlDate && docDate != null) ? docDate : now,
      lines: lines,
    );
    draftOrders.insert(0, draft);
    _save(immediateCloud: true);
    notifyListeners();
    return draft;
  }

  /// Modifie les lignes (ajout / suppression / changement Qté ou P.U) d'un BL / Facture Ouvert avant validation.
  /// Met automatiquement à jour le stock réservé et synchronise Cloud + LAN.
  MarketDraftOrder? updateDraftOrder(
    String draftId, {
    required List<MarketDraftOrderLine> lines,
    String? note,
  }) {
    final idx = draftOrders.indexWhere((d) => d.id == draftId);
    if (idx == -1 || !draftOrders[idx].isOpen || lines.isEmpty) return null;
    final updated = draftOrders[idx].copyWith(
      lines: lines,
      note: note != null ? note.trim() : draftOrders[idx].note,
    );
    draftOrders[idx] = updated;
    _save(immediateCloud: true);
    notifyListeners();
    return updated;
  }

  MarketDraftOrder? validateDraftOrder(
    String draftId, {
    String staffName = 'Gérant',
    String paymentMode = 'CREDIT_411',
    bool deductStockAndSales = true,
    String? assignedDocNumber,
  }) {
    final idx = draftOrders.indexWhere((d) => d.id == draftId);
    if (idx == -1 || !draftOrders[idx].isOpen) return null;
    final draft = draftOrders[idx];
    if (deductStockAndSales) {
      deductStockForSaleLines(
        ticketNumber: assignedDocNumber?.trim().isNotEmpty == true
            ? assignedDocNumber!.trim()
            : draft.docNumber,
        paymentMethod: paymentMode == 'CREDIT_411'
            ? 'Compte Client (${draft.customerName})'
            : paymentMode,
        staffName: staffName,
        lines: draft.lines
            .map((l) => (
                  articleId: l.articleId,
                  qtySold: l.qtyBase,
                  baseUnitsQty: l.qtyBase,
                  unitPriceTtcMru: l.unitPriceMru,
                  lineTotalTtcMru: l.lineTotalMru,
                ))
            .toList(),
      );
    }
    // Attribution d'un vrai numéro de Facture séquentiel (FAC-XXXX) lors de la validation d'un BL
    String finalDocNumber = (assignedDocNumber != null &&
            assignedDocNumber.trim().isNotEmpty)
        ? assignedDocNumber.trim()
        : draft.docNumber;
    String finalNote = draft.note;
    if (assignedDocNumber != null &&
        assignedDocNumber.trim().isNotEmpty &&
        assignedDocNumber.trim() != draft.docNumber) {
      final origBl = draft.docNumber;
      finalNote = finalNote.trim().isEmpty
          ? 'Réf. BL d\'origine : $origBl'
          : '$finalNote · Réf. BL : $origBl';
    } else if (!finalDocNumber.toUpperCase().startsWith('FAC-') &&
        !finalDocNumber.toUpperCase().startsWith('FA-')) {
      int nextInv = initialInvoiceNumber;
      for (final d in draftOrders) {
        final m = RegExp(r'^FAC-(\d+)$', caseSensitive: false)
            .firstMatch(d.docNumber.trim());
        if (m != null) {
          final n = int.tryParse(m.group(1)!) ?? 0;
          if (n < 100000 && n >= nextInv) nextInv = n + 1;
        }
      }
      final origBl = finalDocNumber;
      finalDocNumber = 'FAC-$nextInv';
      finalNote = finalNote.trim().isEmpty
          ? 'Réf. BL d\'origine : $origBl'
          : '$finalNote · Réf. BL : $origBl';
    }
    final updated = draft.copyWith(
      docNumber: finalDocNumber,
      note: finalNote,
      status: 'VALIDATED',
      paymentMode: paymentMode,
      closedAt: DateTime.now(),
    );
    draftOrders[idx] = updated;
    _save(immediateCloud: true);
    notifyListeners();
    return updated;
  }

  String formatDraftInvoiceA4Html(
    MarketDraftOrder d, {
    required String storeName,
    String address = '',
    String phone = '',
    String nif = '',
    String rc = '',
    bool showPrices = true,
    double? clientBalanceMru,
  }) {
    final dt = (d.closedAt ?? d.createdAt).toLocal();
    final dateStr =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final effectivePrices = d.isValidated ? true : showPrices;
    final showClientBal = clientBalanceMru != null &&
        ((d.isValidated && printClientBalanceOnInvoice) ||
            (!d.isValidated && printClientBalanceOnBl));
    final displayDocNo = (d.isValidated &&
            d.docNumber.toUpperCase().startsWith('BL-'))
        ? 'FAC-${d.docNumber.substring(3)}'
        : d.docNumber;
    final docTitle = d.isValidated
        ? 'FACTURE N° $displayDocNo'
        : (effectivePrices
            ? 'BON DE LIVRAISON / FACTURE PROVISOIRE N° $displayDocNo'
            : 'BON DE LIVRAISON (SANS PRIX) N° $displayDocNo');
    final statusBadge = d.isValidated
        ? '<span style="background:#dcfce7;color:#166534;padding:3px 9px;border-radius:99px;font-weight:800;font-size:11px;">VALIDÉE · ${d.paymentMode == 'CREDIT_411' ? 'Compte Client 411' : d.paymentMode}</span>'
        : '<span style="background:#fef3c7;color:#92400e;padding:3px 9px;border-radius:99px;font-weight:800;font-size:11px;">EN ATTENTE DE VALIDATION (STOCK RÉSERVÉ)</span>';
    final rows = StringBuffer();
    double totQty = 0;
    for (final l in d.lines) {
      totQty += l.qtyBase;
      rows.writeln('''
      <tr>
        <td>${l.sku}</td>
        <td><b>${l.articleName}</b></td>
        <td style="text-align:right;font-weight:700;">${l.qtyBase.toStringAsFixed(l.qtyBase == l.qtyBase.roundToDouble() ? 0 : 2)} ${l.baseUnit}</td>
        ${effectivePrices ? '<td style="text-align:right;">${l.unitPriceMru.toStringAsFixed(0)} MRU</td><td style="text-align:right;font-weight:800;">${l.lineTotalMru.toStringAsFixed(0)} MRU</td>' : ''}
      </tr>''');
    }
    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;padding:14px;">
  <div style="display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2px solid #0f172a;padding-bottom:10px;margin-bottom:14px;">
    <div>
      <div style="font-size:19px;font-weight:900;">$storeName</div>
      ${address.isNotEmpty ? '<div style="font-size:12px;color:#475569;">$address</div>' : ''}
      ${phone.isNotEmpty ? '<div style="font-size:12px;color:#475569;">Tél : $phone</div>' : ''}
      ${(nif.isNotEmpty || rc.isNotEmpty) ? '<div style="font-size:11px;color:#64748b;">NIF: $nif · RC: $rc</div>' : ''}
    </div>
    <div style="text-align:right;">
      <div style="font-size:17px;font-weight:900;color:#0f766e;">$docTitle</div>
      <div style="font-size:12px;color:#334155;margin:4px 0;">Date : $dateStr</div>
      $statusBadge
    </div>
  </div>
  <div style="background:#f8fafc;border:1px solid #cbd5e1;border-radius:8px;padding:10px 12px;margin-bottom:14px;font-size:12.5px;">
    <b>Client :</b> ${d.customerName} ${d.customerPhone.isNotEmpty ? '· Tél : ${d.customerPhone}' : ''}
    ${showClientBal ? '<div style="margin-top:4px;color:#0f766e;font-weight:800;">Solde Compte Client (411) : ${clientBalanceMru.toStringAsFixed(0)} MRU</div>' : ''}
    ${d.note.isNotEmpty ? '<div style="margin-top:4px;color:#475569;"><b>Note :</b> ${d.note}</div>' : ''}
  </div>
  <table style="width:100%;border-collapse:collapse;font-size:12.5px;margin-bottom:14px;">
    <thead>
      <tr style="background:#0f172a;color:#ffffff;">
        <th style="padding:7px;text-align:left;">Réf.</th>
        <th style="padding:7px;text-align:left;">Désignation</th>
        <th style="padding:7px;text-align:right;">Qté</th>
        ${effectivePrices ? '<th style="padding:7px;text-align:right;">P.U. TTC</th><th style="padding:7px;text-align:right;">Total TTC</th>' : ''}
      </tr>
    </thead>
    <tbody>
      ${rows.toString()}
    </tbody>
    <tfoot>
      ${effectivePrices ? '''<tr style="background:#f1f5f9;font-weight:900;border-top:2px solid #0f172a;">
        <td colspan="4" style="padding:9px;text-align:right;">TOTAL NET À PAYER (TTC)</td>
        <td style="padding:9px;text-align:right;font-size:15px;color:#0f766e;">${d.totalMru.toStringAsFixed(0)} MRU</td>
      </tr>''' : '''<tr style="background:#f1f5f9;font-weight:900;border-top:2px solid #0f172a;">
        <td colspan="2" style="padding:9px;text-align:right;">TOTAL QUANTITÉ LIVRÉE</td>
        <td style="padding:9px;text-align:right;font-size:14px;color:#0f766e;">${totQty.toStringAsFixed(totQty == totQty.roundToDouble() ? 0 : 2)}</td>
      </tr>'''}
    </tfoot>
  </table>
  <div style="display:flex;gap:18px;margin-top:26px;">
    <div style="flex:1;border:1px solid #94a3b8;border-radius:8px;padding:10px;min-height:86px;">
      <div style="font-size:11.5px;font-weight:800;color:#475569;">Signature Client (${d.customerName}) :</div>
    </div>
    <div style="flex:1;border:1px solid #94a3b8;border-radius:8px;padding:10px;min-height:86px;">
      <div style="font-size:11.5px;font-weight:800;color:#475569;">Cachet &amp; Signature Magasin :</div>
    </div>
  </div>
  ${DocumentBarcodeHelper.buildA4DocumentBarcodeStrip(
    docNumber: d.docNumber,
    docType: d.isValidated ? 'FACTURE' : 'BL',
    storeName: storeName,
    totalMru: effectivePrices ? d.totalMru : null,
  )}
  <div style="margin-top:14px;padding-top:8px;border-top:1px solid #cbd5e1;display:flex;justify-content:space-between;font-size:11px;color:#64748b;">
    <span>Établi par : ${d.staffName.isEmpty ? 'Full·Tek Market' : d.staffName}</span>
    <span>Full·Tek Market POS &amp; ERP</span>
  </div>
</div>
''';
  }

  bool cancelDraftOrder(String draftId) {
    final idx = draftOrders.indexWhere((d) => d.id == draftId);
    if (idx == -1 || !draftOrders[idx].isOpen) return false;
    draftOrders[idx] = draftOrders[idx].copyWith(
      status: 'CANCELLED',
      closedAt: DateTime.now(),
    );
    _save(immediateCloud: true);
    notifyListeners();
    return true;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // BORNE LIBRE-SERVICE MARKET (SCAN & GO -> TICKET BRN-XXXX -> CAISSE)
  // ═══════════════════════════════════════════════════════════════════════════

  MarketKioskTicket createKioskTicket(List<MarketKioskTicketLine> lines) {
    syncKioskTicketsFromStorage(notify: false);
    final tk = MarketKioskTicket(
      id: 'BRN-${_kioskSeq++}',
      createdAt: DateTime.now(),
      lines: List<MarketKioskTicketLine>.from(lines),
    );
    kioskTickets.insert(0, tk);
    _saveKioskTickets();
    _save();
    notifyListeners();
    return tk;
  }

  MarketKioskTicket? consumeKioskTicketByCode(String rawCode) {
    syncKioskTicketsFromStorage(notify: false);
    final code = rawCode.trim().toUpperCase();
    final idx = kioskTickets.indexWhere((t) => t.id.toUpperCase() == code);
    if (idx == -1) return null;
    final tk = kioskTickets.removeAt(idx);
    _saveKioskTickets();
    _save();
    notifyListeners();
    return tk;
  }

  void removeKioskTicket(String id) {
    syncKioskTicketsFromStorage(notify: false);
    kioskTickets.removeWhere((t) => t.id == id);
    _saveKioskTickets();
    _save();
    notifyListeners();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // MISE EN ATTENTE CAISSE MARKET (PERSISTÉE ENTRE ÉCRANS & RECHARGEMENTS)
  // ═══════════════════════════════════════════════════════════════════════════

  MarketKioskTicket createParkedTicket(
    List<MarketKioskTicketLine> lines, {
    double discountPercent = 0.0,
  }) {
    final tk = MarketKioskTicket(
      id: 'ATT-${_parkedSeq++}',
      createdAt: DateTime.now(),
      lines: List<MarketKioskTicketLine>.from(lines),
      discountPercent: discountPercent,
    );
    parkedTickets.insert(0, tk);
    _save();
    notifyListeners();
    return tk;
  }

  MarketKioskTicket? consumeParkedTicketById(String id) {
    final idx = parkedTickets.indexWhere((t) => t.id == id);
    if (idx == -1) return null;
    final tk = parkedTickets.removeAt(idx);
    _save();
    notifyListeners();
    return tk;
  }

  void removeParkedTicket(String id) {
    parkedTickets.removeWhere((t) => t.id == id);
    _save();
    notifyListeners();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ANNULATIONS, RETOURS CLIENTS & JOURNAL ANTI-FRAUDE
  // ═══════════════════════════════════════════════════════════════════════════

  MarketVoidLog recordVoidLog({
    required String type, // 'LINE_VOID' | 'TICKET_VOID' | 'SALE_REFUND'
    required String refDoc,
    required String description,
    required double amountMru,
    required String reason,
    String staffName = 'Caissier',
  }) {
    final log = MarketVoidLog(
      id: 'void-${DateTime.now().microsecondsSinceEpoch}',
      type: type,
      refDoc: refDoc,
      description: description,
      amountMru: amountMru,
      reason: reason.trim().isEmpty ? 'Non précisé' : reason.trim(),
      staffName: staffName,
      createdAt: DateTime.now(),
    );
    voidLogs.insert(0, log);
    _save();
    notifyListeners();
    return log;
  }

  Set<String> get _refundedTicketNumbers => voidLogs
      .where((v) => v.type.toUpperCase() == 'SALE_REFUND')
      .map((v) => v.refDoc.trim().toUpperCase())
      .where((s) => s.isNotEmpty)
      .toSet();

  /// Returns recent sold tickets grouped by ticketNumber (for Refund / Cancellation).
  List<({String ticketNumber, DateTime soldAt, String paymentMethod, int lineCount, double totalMru})>
      get recentSoldTickets {
    final refunded = _refundedTicketNumbers;
    final map = <String,
        ({
          String ticketNumber,
          DateTime soldAt,
          String paymentMethod,
          int lineCount,
          double totalMru,
        })>{};
    for (final r in saleRecords) {
      if (refunded.contains(r.ticketNumber.trim().toUpperCase())) continue;
      final cur = map[r.ticketNumber];
      if (cur == null) {
        map[r.ticketNumber] = (
          ticketNumber: r.ticketNumber,
          soldAt: r.soldAt,
          paymentMethod: r.paymentMethod,
          lineCount: 1,
          totalMru: r.lineTotalTtcMru,
        );
      } else {
        map[r.ticketNumber] = (
          ticketNumber: cur.ticketNumber,
          soldAt: cur.soldAt,
          paymentMethod: cur.paymentMethod,
          lineCount: cur.lineCount + 1,
          totalMru: cur.totalMru + r.lineTotalTtcMru,
        );
      }
    }
    return map.values.toList()..sort((a, b) => b.soldAt.compareTo(a.soldAt));
  }

  /// Cancels / refunds a sold Market ticket:
  /// - Restores base-unit stock for every line on that ticket
  /// - Logs RETURN (+) movements on the Stock Card
  /// - Removes the refunded lines from saleRecords so stats/margins stay exact
  /// - Writes a SALE_REFUND audit entry in voidLogs
  ({double refundedMru, int restoredLines})? refundSoldTicket({
    required String ticketNumber,
    required String reason,
    String staffName = 'Gérant',
  }) {
    final normTk = ticketNumber.trim().toUpperCase();
    // Verrou anti-double-annulation : impossible d'annuler/restocker 2 fois le même ticket
    if (_refundedTicketNumbers.contains(normTk)) {
      saleRecords.removeWhere((r) => r.ticketNumber.trim().toUpperCase() == normTk);
      _save(immediateCloud: true);
      notifyListeners();
      return null;
    }
    final ticketLines = saleRecords
        .where((r) => r.ticketNumber.trim().toUpperCase() == normTk)
        .toList();
    if (ticketLines.isEmpty) return null;

    final now = DateTime.now();
    double totalRefunded = 0;

    for (int i = 0; i < ticketLines.length; i++) {
      final line = ticketLines[i];
      totalRefunded += line.lineTotalTtcMru;
      final idx = articles.indexWhere((a) => a.id == line.articleId);
      if (idx != -1) {
        final art = articles[idx];
        final newStock = art.currentStockBaseUnit + line.baseUnitsDeducted;
        articles[idx] = art.copyWith(currentStockBaseUnit: newStock);
        movements.insert(
          0,
          MarketStockMovement(
            id: 'mv-ret-${now.microsecondsSinceEpoch}-$i',
            articleId: art.id,
            articleName: art.nameFr,
            type: 'RETURN',
            qtyDeltaBase: line.baseUnitsDeducted,
            stockAfterBase: newStock,
            unitCostMru: art.effectiveCostMru,
            refDoc: 'AVOIR-$ticketNumber',
            note: 'Annulation / Retour ticket $ticketNumber · $reason',
            staffName: staffName,
            createdAt: now,
          ),
        );
      }
    }

    saleRecords.removeWhere((r) => r.ticketNumber.trim().toUpperCase() == normTk);
    DepotPosLinkService.reconcileWithCatalog(
      _tenantKey,
      isMarket: true,
      catalogStockByItemId: {
        for (final a in articles) a.id: a.currentStockBaseUnit,
      },
    );
    voidLogs.insert(
      0,
      MarketVoidLog(
        id: 'void-ref-${now.microsecondsSinceEpoch}',
        type: 'SALE_REFUND',
        refDoc: ticketNumber,
        description:
            'Annulation ticket $ticketNumber (${ticketLines.length} ligne(s) remises en stock)',
        amountMru: totalRefunded,
        reason: reason.trim().isEmpty ? 'Retour Client' : reason.trim(),
        staffName: staffName,
        createdAt: now,
      ),
    );
    _save(immediateCloud: true);
    notifyListeners();
    return (refundedMru: totalRefunded, restoredLines: ticketLines.length);
  }

  /// Annulation / Retour par scan d'un article isolé :
  /// Restaure la quantité en stock, crée un mouvement RETURN (+) et enregistre le log SALE_REFUND.
  ({double refundedMru, double newStockBase})? returnSingleArticleByScan({
    required String articleId,
    required double qtyBase,
    double? unitRefundMru,
    String ticketRef = '',
    required String reason,
    String staffName = 'Caissier',
  }) {
    if (qtyBase <= 0) return null;
    final idx = articles.indexWhere((a) => a.id == articleId);
    if (idx == -1) return null;
    final art = articles[idx];
    final unitPrice = unitRefundMru ?? art.retailPriceMru;
    final refundMru = unitPrice * qtyBase;
    final now = DateTime.now();
    final newStock = art.currentStockBaseUnit + qtyBase;
    articles[idx] = art.copyWith(currentStockBaseUnit: newStock);

    final ref = ticketRef.trim().isNotEmpty
        ? 'AVOIR-${ticketRef.trim()}'
        : 'RET-${now.millisecondsSinceEpoch.toString().substring(7)}';

    movements.insert(
      0,
      MarketStockMovement(
        id: 'mv-ret-art-${now.microsecondsSinceEpoch}',
        articleId: art.id,
        articleName: art.nameFr,
        type: 'RETURN',
        qtyDeltaBase: qtyBase,
        stockAfterBase: newStock,
        unitCostMru: art.effectiveCostMru,
        refDoc: ref,
        note: 'Retour article au scan (${qtyBase.toStringAsFixed(art.articleType == 'WEIGHED' ? 3 : 0)} ${art.baseUnit}) · $reason',
        staffName: staffName,
        createdAt: now,
      ),
    );

    voidLogs.insert(
      0,
      MarketVoidLog(
        id: 'void-art-${now.microsecondsSinceEpoch}',
        type: 'SALE_REFUND',
        refDoc: ref,
        description:
            'Annulation article : ${qtyBase.toStringAsFixed(art.articleType == 'WEIGHED' ? 3 : 0)}× ${art.nameFr}',
        amountMru: refundMru,
        reason: reason.trim().isEmpty ? 'Retour Client (Scan article)' : reason.trim(),
        staffName: staffName,
        createdAt: now,
      ),
    );
    _save();
    notifyListeners();
    return (refundedMru: refundMru, newStockBase: newStock);
  }

  /// Purge sélective ou totale des données Full·Tek Market (appelée depuis PosStore.purgeDatabaseWithOptions).
  void purgeMarketData({
    bool purgeSales = false,
    bool zeroStock = false,
    bool purgePurchasesExpenses = false,
    bool purgeCatalog = false,
  }) {
    if (purgeSales) {
      saleRecords.clear();
      kioskTickets.clear();
      parkedTickets.clear();
      draftOrders.clear();
      voidLogs.clear();
      _kioskSeq = 1001;
      _parkedSeq = 1;
    }
    if (zeroStock) {
      lots.clear();
      movements.clear();
      inventorySessions.clear();
      stockRepairAudits.clear();
      for (int i = 0; i < articles.length; i++) {
        articles[i] = articles[i].copyWith(currentStockBaseUnit: 0);
      }
      DepotPosLinkService.zeroAllDepotStocks(_tenantKey, isMarket: true);
      _touchCatalog();
      _scheduleArticlesIdbSave(immediate: true);
    }
    if (purgePurchasesExpenses) {
      receipts.clear();
      inventorySessions.clear();
      movements.removeWhere((m) =>
          m.type == 'RECEPTION' ||
          m.type == 'RECEIPT' ||
          m.type == 'INVENTORY' ||
          m.type == 'RETURN_SUPPLIER');
    }
    if (purgeCatalog) {
      articles.clear();
      taxonomy.clear();
      brands.clear();
      promotions.clear();
      lots.clear();
      movements.clear();
      receipts.clear();
      inventorySessions.clear();
      stockRepairAudits.clear();
      dirtyCloudArticleIds.clear();
      recentLanEditedArticleIds.clear();
      deletedArticleIds.clear();
      pendingPriceLabelArticleIds.clear();
      _touchCatalog();
      unawaited(localLargeRemoveAsync(_articlesIdbKey));
    }
    _save(immediateCloud: true);
    _saveKioskTickets();
    notifyListeners();
  }
}
