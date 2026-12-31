import 'dart:math';

/// Valid EAN-13 check digit (Modulo 10) for internal store barcodes (prefix 29...).
String generateInternalEan13(int seed) {
  final base12 = '29${(seed.abs() % 10000000000).toString().padLeft(10, '0')}';
  int sum = 0;
  for (int i = 0; i < 12; i++) {
    final d = int.parse(base12[i]);
    sum += (i % 2 == 0) ? d : d * 3;
  }
  final check = (10 - (sum % 10)) % 10;
  return '$base12$check';
}

/// 3-level Supermarket Taxonomy Node:
/// level 1 = Rayon (Département)
/// level 2 = Famille
/// level 3 = Sous-Famille
class MarketTaxonomyNode {
  final String id;
  final String code; // ex: RAY-01, FAM-0101, SF-010101
  final String nameFr;
  final String nameAr;
  final int level; // 1, 2, or 3
  final String? parentId;
  final String colorHex;
  final double defaultVatPercent; // 0.0 (Exonéré RIM) or 16.0 (Normal RIM)
  final double targetMarginPercent; // ex: 15.0%

  const MarketTaxonomyNode({
    required this.id,
    required this.code,
    required this.nameFr,
    this.nameAr = '',
    required this.level,
    this.parentId,
    this.colorHex = '#0EA5E9',
    this.defaultVatPercent = 0.0,
    this.targetMarginPercent = 15.0,
  });

  MarketTaxonomyNode copyWith({
    String? code,
    String? nameFr,
    String? nameAr,
    int? level,
    String? parentId,
    bool clearParent = false,
    String? colorHex,
    double? defaultVatPercent,
    double? targetMarginPercent,
  }) {
    return MarketTaxonomyNode(
      id: id,
      code: code ?? this.code,
      nameFr: nameFr ?? this.nameFr,
      nameAr: nameAr ?? this.nameAr,
      level: level ?? this.level,
      parentId: clearParent ? null : (parentId ?? this.parentId),
      colorHex: colorHex ?? this.colorHex,
      defaultVatPercent: defaultVatPercent ?? this.defaultVatPercent,
      targetMarginPercent: targetMarginPercent ?? this.targetMarginPercent,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'nameFr': nameFr,
        'nameAr': nameAr,
        'level': level,
        'parentId': parentId,
        'colorHex': colorHex,
        'defaultVatPercent': defaultVatPercent,
        'targetMarginPercent': targetMarginPercent,
      };

  factory MarketTaxonomyNode.fromJson(Map<String, dynamic> j) =>
      MarketTaxonomyNode(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? ''}',
        nameFr: '${j['nameFr'] ?? ''}',
        nameAr: '${j['nameAr'] ?? ''}',
        level: ((j['level'] ?? 1) as num).toInt().clamp(1, 3),
        parentId: j['parentId'] == null || '${j['parentId']}'.isEmpty
            ? null
            : '${j['parentId']}',
        colorHex: '${j['colorHex'] ?? '#0EA5E9'}',
        defaultVatPercent: ((j['defaultVatPercent'] ?? 0) as num).toDouble(),
        targetMarginPercent:
            ((j['targetMarginPercent'] ?? 15) as num).toDouble(),
      );
}

/// Brand (Marque) entity for supermarket catalog filtering & brand-wide promos.
class MarketBrand {
  final String id;
  final String name;
  final String origin; // ex: Mauritanie, Maroc, Europe, Asie
  final String notes;

  const MarketBrand({
    required this.id,
    required this.name,
    this.origin = '',
    this.notes = '',
  });

  MarketBrand copyWith({
    String? name,
    String? origin,
    String? notes,
  }) =>
      MarketBrand(
        id: id,
        name: name ?? this.name,
        origin: origin ?? this.origin,
        notes: notes ?? this.notes,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'origin': origin,
        'notes': notes,
      };

  factory MarketBrand.fromJson(Map<String, dynamic> j) => MarketBrand(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        origin: '${j['origin'] ?? ''}',
        notes: '${j['notes'] ?? ''}',
      );
}

/// Multi-UoM Packaging row (ex: Pack de 6, Carton de 24) with dedicated barcode & price.
class MarketPackagingUnit {
  final String id;
  final String label; // ex: 'Pack de 6', 'Carton de 24'
  final String labelAr; // ex: 'كرتونة تيجيريت 12'
  final double conversionFactor; // ex: 6.0, 24.0 (in base units)
  final String barcode; // dedicated EAN-13 / ITF-14
  final double sellingPriceMru;
  final double purchasePriceMru;

  const MarketPackagingUnit({
    required this.id,
    required this.label,
    this.labelAr = '',
    required this.conversionFactor,
    this.barcode = '',
    required this.sellingPriceMru,
    this.purchasePriceMru = 0.0,
  });

  MarketPackagingUnit copyWith({
    String? label,
    String? labelAr,
    double? conversionFactor,
    String? barcode,
    double? sellingPriceMru,
    double? purchasePriceMru,
  }) =>
      MarketPackagingUnit(
        id: id,
        label: label ?? this.label,
        labelAr: labelAr ?? this.labelAr,
        conversionFactor: conversionFactor ?? this.conversionFactor,
        barcode: barcode ?? this.barcode,
        sellingPriceMru: sellingPriceMru ?? this.sellingPriceMru,
        purchasePriceMru: purchasePriceMru ?? this.purchasePriceMru,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'labelAr': labelAr,
        'conversionFactor': conversionFactor,
        'barcode': barcode,
        'sellingPriceMru': sellingPriceMru,
        'purchasePriceMru': purchasePriceMru,
      };

  factory MarketPackagingUnit.fromJson(Map<String, dynamic> j) =>
      MarketPackagingUnit(
        id: '${j['id'] ?? ''}',
        label: '${j['label'] ?? ''}',
        labelAr: '${j['labelAr'] ?? ''}',
        conversionFactor:
            max(0.001, ((j['conversionFactor'] ?? 1) as num).toDouble()),
        barcode: '${j['barcode'] ?? ''}',
        sellingPriceMru: ((j['sellingPriceMru'] ?? 0) as num).toDouble(),
        purchasePriceMru: ((j['purchasePriceMru'] ?? 0) as num).toDouble(),
      );
}

/// Supplier mapping for a Supermarket Article (Primary / Secondary vendor 401).
class MarketSupplierLink {
  final String supplierId;
  final String supplierName;
  final String supplierSku;
  final String purchaseUomLabel; // ex: 'Carton 24'
  final double lastPurchasePriceMru;
  final int leadTimeDays;
  final bool isPrimary;

  const MarketSupplierLink({
    required this.supplierId,
    required this.supplierName,
    this.supplierSku = '',
    this.purchaseUomLabel = 'Unité',
    this.lastPurchasePriceMru = 0.0,
    this.leadTimeDays = 2,
    this.isPrimary = false,
  });

  MarketSupplierLink copyWith({
    String? supplierName,
    String? supplierSku,
    String? purchaseUomLabel,
    double? lastPurchasePriceMru,
    int? leadTimeDays,
    bool? isPrimary,
  }) =>
      MarketSupplierLink(
        supplierId: supplierId,
        supplierName: supplierName ?? this.supplierName,
        supplierSku: supplierSku ?? this.supplierSku,
        purchaseUomLabel: purchaseUomLabel ?? this.purchaseUomLabel,
        lastPurchasePriceMru: lastPurchasePriceMru ?? this.lastPurchasePriceMru,
        leadTimeDays: leadTimeDays ?? this.leadTimeDays,
        isPrimary: isPrimary ?? this.isPrimary,
      );

  Map<String, dynamic> toJson() => {
        'supplierId': supplierId,
        'supplierName': supplierName,
        'supplierSku': supplierSku,
        'purchaseUomLabel': purchaseUomLabel,
        'lastPurchasePriceMru': lastPurchasePriceMru,
        'leadTimeDays': leadTimeDays,
        'isPrimary': isPrimary,
      };

  factory MarketSupplierLink.fromJson(Map<String, dynamic> j) =>
      MarketSupplierLink(
        supplierId: '${j['supplierId'] ?? ''}',
        supplierName: '${j['supplierName'] ?? ''}',
        supplierSku: '${j['supplierSku'] ?? ''}',
        purchaseUomLabel: '${j['purchaseUomLabel'] ?? 'Unité'}',
        lastPurchasePriceMru:
            ((j['lastPurchasePriceMru'] ?? 0) as num).toDouble(),
        leadTimeDays: ((j['leadTimeDays'] ?? 2) as num).toInt(),
        isPrimary: j['isPrimary'] == true,
      );
}

/// Complete Supermarket Product Master Data (Fiche Article Supermarché Pro — 5 Tabs).
class MarketArticle {
  // Tab 1 — Identification & Classification
  final String id;
  final String sku;
  final String nameFr;
  final String nameAr;
  final String shortTicketLabel; // <= 24 chars for 80mm receipt
  final String? rayonId;
  final String? familleId;
  final String? sousFamilleId;
  final String? brandId;
  final String articleType; // 'STANDARD' | 'WEIGHED' | 'SERVICE'
  final String photoUrl;
  final String status; // 'ACTIVE' | 'DORMANT' | 'BLOCKED'

  // Tab 2 — Barcodes, Balance PLU & Multi-UoM
  final String primaryBarcode;
  final List<String> aliasBarcodes;
  final String pluCode; // 4-5 digits for Dibal/Rongta/Aclas scales
  final String baseUnit; // 'pcs' | 'kg' | 'g' | 'L' | 'Pack' | 'Carton' | 'Sac' | 'Boîte'
  final List<MarketPackagingUnit> packagings;

  // Tab 3 — Pricing, Margins, VAT & Wholesale Tiers
  final double purchasePriceHtMru;
  final double pmpCostMru;
  final double vatPercent; // 0.0 or 16.0 or custom
  final double retailPriceMru;
  final double semiWholesalePriceMru;
  final double semiWholesaleMinQty;
  final String semiWholesaleLabel; // ex: 'Pack Eau Minérale Tijirit 1.5L'
  final double wholesalePriceMru;
  final double wholesaleMinQty;
  final String wholesaleLabel; // ex: 'Carton Eau Minérale Tijirit 1.5L'
  final bool allowOpenPrice;
  final bool allowDiscount;

  // Tab 4 — Stock, Lots / DLC (Expiry) & Shelf Location
  final bool trackStock;
  final double currentStockBaseUnit;
  final double minStockAlert;
  final double maxStockTarget;
  final String aisleLocation; // ex: 'Allée 2 · Étagère B'
  final String storageZone; // 'AMBIENT' | 'CHILLED' | 'FROZEN'
  final bool isPerishable;
  final int expiryAlertDays;
  final DateTime? defaultExpiryDate; // Initial DLC entered at article creation

  // Tab 5 — Suppliers
  final List<MarketSupplierLink> suppliers;

  // Tab 6 — Liens entre Articles (Kit / Consigne / Dégroupage / Vente Croisée)
  final List<MarketArticleLink> linkedArticles;

  const MarketArticle({
    required this.id,
    required this.sku,
    required this.nameFr,
    this.nameAr = '',
    this.shortTicketLabel = '',
    this.rayonId,
    this.familleId,
    this.sousFamilleId,
    this.brandId,
    this.articleType = 'STANDARD',
    this.photoUrl = '',
    this.status = 'ACTIVE',
    this.primaryBarcode = '',
    this.aliasBarcodes = const [],
    this.pluCode = '',
    this.baseUnit = 'pcs',
    this.packagings = const [],
    this.purchasePriceHtMru = 0.0,
    this.pmpCostMru = 0.0,
    this.vatPercent = 0.0,
    required this.retailPriceMru,
    this.semiWholesalePriceMru = 0.0,
    this.semiWholesaleMinQty = 6.0,
    this.semiWholesaleLabel = '',
    this.wholesalePriceMru = 0.0,
    this.wholesaleMinQty = 24.0,
    this.wholesaleLabel = '',
    this.allowOpenPrice = false,
    this.allowDiscount = true,
    this.trackStock = true,
    this.currentStockBaseUnit = 0.0,
    this.minStockAlert = 5.0,
    this.maxStockTarget = 50.0,
    this.aisleLocation = '',
    this.storageZone = 'AMBIENT',
    this.isPerishable = false,
    this.expiryAlertDays = 15,
    this.defaultExpiryDate,
    this.suppliers = const [],
    this.linkedArticles = const [],
  });

  List<MarketArticleLink> get kitLinks =>
      linkedArticles.where((l) => l.linkType == 'KIT').toList();

  List<MarketArticleLink> get consigneLinks =>
      linkedArticles.where((l) => l.linkType == 'CONSIGNE').toList();

  List<MarketArticleLink> get crossSellLinks =>
      linkedArticles.where((l) => l.linkType == 'CROSS_SELL').toList();

  List<MarketArticleLink> get degroupageLinks =>
      linkedArticles.where((l) => l.linkType == 'DEGROUPAGE').toList();

  bool get isKit => kitLinks.isNotEmpty;

  double get effectiveCostMru =>
      pmpCostMru > 0 ? pmpCostMru : purchasePriceHtMru;

  double get retailPriceHtMru =>
      vatPercent > 0 ? retailPriceMru / (1 + vatPercent / 100.0) : retailPriceMru;

  double get grossMarginMru => retailPriceHtMru - effectiveCostMru;

  double get grossMarginPercent =>
      retailPriceHtMru > 0 ? (grossMarginMru / retailPriceHtMru) * 100.0 : 0.0;

  bool get isSellingAtLoss =>
      effectiveCostMru > 0 && retailPriceHtMru < effectiveCostMru - 0.001;

  bool get isLowStock =>
      trackStock && currentStockBaseUnit <= minStockAlert;

  bool get isWeighed => articleType == 'WEIGHED';

  /// Finds the largest multi-unit packaging (e.g. Carton 24, Carton 12, Pack 6)
  /// configured in Tab 2 whose conversionFactor <= qty and sellingPriceMru > 0.
  MarketPackagingUnit? matchingPackagingForQty(double qty) {
    if (packagings.isEmpty || qty <= 1) return null;
    MarketPackagingUnit? best;
    for (final pk in packagings) {
      if (pk.conversionFactor > 1 &&
          pk.sellingPriceMru > 0 &&
          qty + 0.0001 >= pk.conversionFactor) {
        if (best == null || pk.conversionFactor > best.conversionFactor) {
          best = pk;
        }
      }
    }
    return best;
  }

  /// Returns the effective unit selling price for a given quantity:
  /// Détail -> Demi-Gros -> Gros -> Multi-UoM Packaging (Pack / Carton Tab 2).
  double unitPriceForQty(double qty) {
    if (wholesalePriceMru > 0 &&
        wholesaleMinQty > 0 &&
        qty >= wholesaleMinQty) {
      return wholesalePriceMru;
    }
    if (semiWholesalePriceMru > 0 &&
        semiWholesaleMinQty > 0 &&
        qty >= semiWholesaleMinQty) {
      return semiWholesalePriceMru;
    }
    final pk = matchingPackagingForQty(qty);
    if (pk != null) {
      return pk.sellingPriceMru / pk.conversionFactor;
    }
    return retailPriceMru;
  }

  /// Returns the automatic designation for Caisse & 80mm Ticket based on quantity tier:
  /// Détail -> Demi-Gros (Pack) -> Gros (Carton) -> Multi-UoM Packaging (Tab 2).
  String displayLabelForQty(double qty, {bool forTicket = false}) {
    if (wholesalePriceMru > 0 &&
        wholesaleMinQty > 0 &&
        qty >= wholesaleMinQty) {
      return wholesaleLabel.trim().isNotEmpty
          ? wholesaleLabel.trim()
          : 'Carton $nameFr';
    }
    if (semiWholesalePriceMru > 0 &&
        semiWholesaleMinQty > 0 &&
        qty >= semiWholesaleMinQty) {
      return semiWholesaleLabel.trim().isNotEmpty
          ? semiWholesaleLabel.trim()
          : 'Pack $nameFr';
    }
    final pk = matchingPackagingForQty(qty);
    if (pk != null) {
      return pk.label.trim().isNotEmpty ? pk.label.trim() : nameFr;
    }
    return (forTicket && shortTicketLabel.trim().isNotEmpty)
        ? shortTicketLabel.trim()
        : nameFr;
  }

  /// Returns the customer-facing ticket breakdown when Detail qty converts into Pack / Carton:
  /// e.g. qty=12 (Carton of 12 @ 21 MRU/u) -> qtyLabel: "1x", designation: "Carton ...",
  /// displayedUnitPriceMru: 252 MRU (Carton price), while stock still deducts 12 base units!
  ({
    String qtyLabel,
    String designation,
    double displayedUnitPriceMru,
    double baseUnitsToDeduct,
  }) displayBreakdownForQty(double qty, {bool forTicket = false}) {
    final unitP = unitPriceForQty(qty);
    // 1. Gros / Carton tier
    if (wholesalePriceMru > 0 &&
        wholesaleMinQty > 0 &&
        qty >= wholesaleMinQty) {
      final label = wholesaleLabel.trim().isNotEmpty
          ? wholesaleLabel.trim()
          : 'Carton $nameFr';
      final cartons = qty / wholesaleMinQty;
      if ((cartons - cartons.roundToDouble()).abs() < 0.001) {
        return (
          qtyLabel: '${cartons.round()}x',
          designation: label,
          displayedUnitPriceMru: unitP * wholesaleMinQty,
          baseUnitsToDeduct: qty,
        );
      }
      return (
        qtyLabel: '${qty.toStringAsFixed(0)}x',
        designation: label,
        displayedUnitPriceMru: unitP,
        baseUnitsToDeduct: qty,
      );
    }
    // 2. Demi-Gros / Pack tier
    if (semiWholesalePriceMru > 0 &&
        semiWholesaleMinQty > 0 &&
        qty >= semiWholesaleMinQty) {
      final label = semiWholesaleLabel.trim().isNotEmpty
          ? semiWholesaleLabel.trim()
          : 'Pack $nameFr';
      final packs = qty / semiWholesaleMinQty;
      if ((packs - packs.roundToDouble()).abs() < 0.001) {
        return (
          qtyLabel: '${packs.round()}x',
          designation: label,
          displayedUnitPriceMru: unitP * semiWholesaleMinQty,
          baseUnitsToDeduct: qty,
        );
      }
      return (
        qtyLabel: '${qty.toStringAsFixed(0)}x',
        designation: label,
        displayedUnitPriceMru: unitP,
        baseUnitsToDeduct: qty,
      );
    }
    // 2b. Multi-UoM Packaging configured in Tab 2 (e.g. CARTON ROSE 12X0.5L @ 330 MRU)
    final pk = matchingPackagingForQty(qty);
    if (pk != null) {
      final label = pk.label.trim().isNotEmpty ? pk.label.trim() : nameFr;
      final packs = qty / pk.conversionFactor;
      if ((packs - packs.roundToDouble()).abs() < 0.001) {
        return (
          qtyLabel: '${packs.round()}x',
          designation: label,
          displayedUnitPriceMru: pk.sellingPriceMru,
          baseUnitsToDeduct: qty,
        );
      }
      return (
        qtyLabel: '${qty.toStringAsFixed(0)}x',
        designation: label,
        displayedUnitPriceMru: unitP,
        baseUnitsToDeduct: qty,
      );
    }
    // 3. Standard Détail tier
    final baseLabel = (forTicket && shortTicketLabel.trim().isNotEmpty)
        ? shortTicketLabel.trim()
        : nameFr;
    final hasDecimals = (qty - qty.roundToDouble()).abs() > 0.0001;
    final unitLower = baseUnit.trim().toLowerCase();
    final isWeightOrMeasureUnit = isWeighed ||
        unitLower == 'kg' ||
        unitLower == 'g' ||
        unitLower == 'l' ||
        unitLower == 'm' ||
        unitLower == 'm2' ||
        unitLower == 'm²' ||
        unitLower == 'm3' ||
        unitLower == 'm³';
    String fmtQty(double q) {
      if ((q - q.roundToDouble()).abs() <= 0.0001) {
        return q.round().toString();
      }
      var s = q.toStringAsFixed(3);
      s = s.replaceFirst(RegExp(r'0+$'), '');
      s = s.replaceFirst(RegExp(r'\.$'), '');
      return s;
    }

    final qtyLabel = isWeightOrMeasureUnit
        ? '${fmtQty(qty)} $baseUnit ×'
        : (hasDecimals ? '${fmtQty(qty)}x' : '${qty.round()}x');
    return (
      qtyLabel: qtyLabel,
      designation: baseLabel,
      displayedUnitPriceMru: unitP,
      baseUnitsToDeduct: qty,
    );
  }

  MarketArticle copyWith({
    String? sku,
    String? nameFr,
    String? nameAr,
    String? shortTicketLabel,
    String? rayonId,
    bool clearRayon = false,
    String? familleId,
    bool clearFamille = false,
    String? sousFamilleId,
    bool clearSousFamille = false,
    String? brandId,
    bool clearBrand = false,
    String? articleType,
    String? photoUrl,
    String? status,
    String? primaryBarcode,
    List<String>? aliasBarcodes,
    String? pluCode,
    String? baseUnit,
    List<MarketPackagingUnit>? packagings,
    double? purchasePriceHtMru,
    double? pmpCostMru,
    double? vatPercent,
    double? retailPriceMru,
    double? semiWholesalePriceMru,
    double? semiWholesaleMinQty,
    String? semiWholesaleLabel,
    double? wholesalePriceMru,
    double? wholesaleMinQty,
    String? wholesaleLabel,
    bool? allowOpenPrice,
    bool? allowDiscount,
    bool? trackStock,
    double? currentStockBaseUnit,
    double? minStockAlert,
    double? maxStockTarget,
    String? aisleLocation,
    String? storageZone,
    bool? isPerishable,
    int? expiryAlertDays,
    DateTime? defaultExpiryDate,
    bool clearDefaultExpiryDate = false,
    List<MarketSupplierLink>? suppliers,
    List<MarketArticleLink>? linkedArticles,
  }) {
    return MarketArticle(
      id: id,
      sku: sku ?? this.sku,
      nameFr: nameFr ?? this.nameFr,
      nameAr: nameAr ?? this.nameAr,
      shortTicketLabel: shortTicketLabel ?? this.shortTicketLabel,
      rayonId: clearRayon ? null : (rayonId ?? this.rayonId),
      familleId: clearFamille ? null : (familleId ?? this.familleId),
      sousFamilleId:
          clearSousFamille ? null : (sousFamilleId ?? this.sousFamilleId),
      brandId: clearBrand ? null : (brandId ?? this.brandId),
      articleType: articleType ?? this.articleType,
      photoUrl: photoUrl ?? this.photoUrl,
      status: status ?? this.status,
      primaryBarcode: primaryBarcode ?? this.primaryBarcode,
      aliasBarcodes: aliasBarcodes ?? this.aliasBarcodes,
      pluCode: pluCode ?? this.pluCode,
      baseUnit: baseUnit ?? this.baseUnit,
      packagings: packagings ?? this.packagings,
      purchasePriceHtMru: purchasePriceHtMru ?? this.purchasePriceHtMru,
      pmpCostMru: pmpCostMru ?? this.pmpCostMru,
      vatPercent: vatPercent ?? this.vatPercent,
      retailPriceMru: retailPriceMru ?? this.retailPriceMru,
      semiWholesalePriceMru:
          semiWholesalePriceMru ?? this.semiWholesalePriceMru,
      semiWholesaleMinQty: semiWholesaleMinQty ?? this.semiWholesaleMinQty,
      semiWholesaleLabel: semiWholesaleLabel ?? this.semiWholesaleLabel,
      wholesalePriceMru: wholesalePriceMru ?? this.wholesalePriceMru,
      wholesaleMinQty: wholesaleMinQty ?? this.wholesaleMinQty,
      wholesaleLabel: wholesaleLabel ?? this.wholesaleLabel,
      allowOpenPrice: allowOpenPrice ?? this.allowOpenPrice,
      allowDiscount: allowDiscount ?? this.allowDiscount,
      trackStock: trackStock ?? this.trackStock,
      currentStockBaseUnit: currentStockBaseUnit ?? this.currentStockBaseUnit,
      minStockAlert: minStockAlert ?? this.minStockAlert,
      maxStockTarget: maxStockTarget ?? this.maxStockTarget,
      aisleLocation: aisleLocation ?? this.aisleLocation,
      storageZone: storageZone ?? this.storageZone,
      isPerishable: isPerishable ?? this.isPerishable,
      expiryAlertDays: expiryAlertDays ?? this.expiryAlertDays,
      defaultExpiryDate: clearDefaultExpiryDate
          ? null
          : (defaultExpiryDate ?? this.defaultExpiryDate),
      suppliers: suppliers ?? this.suppliers,
      linkedArticles: linkedArticles ?? this.linkedArticles,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sku': sku,
        'nameFr': nameFr,
        'nameAr': nameAr,
        'shortTicketLabel': shortTicketLabel,
        'rayonId': rayonId,
        'familleId': familleId,
        'sousFamilleId': sousFamilleId,
        'brandId': brandId,
        'articleType': articleType,
        'photoUrl': photoUrl,
        'status': status,
        'primaryBarcode': primaryBarcode,
        'aliasBarcodes': aliasBarcodes,
        'pluCode': pluCode,
        'baseUnit': baseUnit,
        'packagings': packagings.map((p) => p.toJson()).toList(),
        'purchasePriceHtMru': purchasePriceHtMru,
        'pmpCostMru': pmpCostMru,
        'vatPercent': vatPercent,
        'retailPriceMru': retailPriceMru,
        'semiWholesalePriceMru': semiWholesalePriceMru,
        'semiWholesaleMinQty': semiWholesaleMinQty,
        'semiWholesaleLabel': semiWholesaleLabel,
        'wholesalePriceMru': wholesalePriceMru,
        'wholesaleMinQty': wholesaleMinQty,
        'wholesaleLabel': wholesaleLabel,
        'allowOpenPrice': allowOpenPrice,
        'allowDiscount': allowDiscount,
        'trackStock': trackStock,
        'currentStockBaseUnit': currentStockBaseUnit,
        'minStockAlert': minStockAlert,
        'maxStockTarget': maxStockTarget,
        'aisleLocation': aisleLocation,
        'storageZone': storageZone,
        'isPerishable': isPerishable,
        'expiryAlertDays': expiryAlertDays,
        'defaultExpiryDate': defaultExpiryDate?.toIso8601String(),
        'suppliers': suppliers.map((s) => s.toJson()).toList(),
        'linkedArticles': linkedArticles.map((l) => l.toJson()).toList(),
      };

  factory MarketArticle.fromJson(Map<String, dynamic> j) => MarketArticle(
        id: '${j['id'] ?? ''}',
        sku: '${j['sku'] ?? ''}',
        nameFr: '${j['nameFr'] ?? ''}',
        nameAr: '${j['nameAr'] ?? ''}',
        shortTicketLabel: '${j['shortTicketLabel'] ?? ''}',
        rayonId: j['rayonId'] == null || '${j['rayonId']}'.isEmpty
            ? null
            : '${j['rayonId']}',
        familleId: j['familleId'] == null || '${j['familleId']}'.isEmpty
            ? null
            : '${j['familleId']}',
        sousFamilleId:
            j['sousFamilleId'] == null || '${j['sousFamilleId']}'.isEmpty
                ? null
                : '${j['sousFamilleId']}',
        brandId: j['brandId'] == null || '${j['brandId']}'.isEmpty
            ? null
            : '${j['brandId']}',
        articleType: '${j['articleType'] ?? 'STANDARD'}',
        photoUrl: '${j['photoUrl'] ?? ''}',
        status: '${j['status'] ?? 'ACTIVE'}',
        primaryBarcode: '${j['primaryBarcode'] ?? ''}',
        aliasBarcodes: ((j['aliasBarcodes'] as List?) ?? const [])
            .map((e) => '$e')
            .where((e) => e.trim().isNotEmpty)
            .toList(),
        pluCode: '${j['pluCode'] ?? ''}',
        baseUnit: '${j['baseUnit'] ?? 'pcs'}',
        packagings: ((j['packagings'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) =>
                MarketPackagingUnit.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        purchasePriceHtMru:
            ((j['purchasePriceHtMru'] ?? 0) as num).toDouble(),
        pmpCostMru: ((j['pmpCostMru'] ?? 0) as num).toDouble(),
        vatPercent: ((j['vatPercent'] ?? 0) as num).toDouble(),
        retailPriceMru: ((j['retailPriceMru'] ?? 0) as num).toDouble(),
        semiWholesalePriceMru:
            ((j['semiWholesalePriceMru'] ?? 0) as num).toDouble(),
        semiWholesaleMinQty:
            ((j['semiWholesaleMinQty'] ?? 6) as num).toDouble(),
        semiWholesaleLabel: '${j['semiWholesaleLabel'] ?? ''}',
        wholesalePriceMru:
            ((j['wholesalePriceMru'] ?? 0) as num).toDouble(),
        wholesaleMinQty: ((j['wholesaleMinQty'] ?? 24) as num).toDouble(),
        wholesaleLabel: '${j['wholesaleLabel'] ?? ''}',
        allowOpenPrice: j['allowOpenPrice'] == true,
        allowDiscount: j['allowDiscount'] != false,
        trackStock: j['trackStock'] != false,
        currentStockBaseUnit:
            ((j['currentStockBaseUnit'] ?? 0) as num).toDouble(),
        minStockAlert: ((j['minStockAlert'] ?? 5) as num).toDouble(),
        maxStockTarget: ((j['maxStockTarget'] ?? 50) as num).toDouble(),
        aisleLocation: '${j['aisleLocation'] ?? ''}',
        storageZone: '${j['storageZone'] ?? 'AMBIENT'}',
        isPerishable: j['isPerishable'] == true,
        expiryAlertDays: ((j['expiryAlertDays'] ?? 15) as num).toInt(),
        defaultExpiryDate: j['defaultExpiryDate'] != null
            ? DateTime.tryParse('${j['defaultExpiryDate']}')
            : null,
        suppliers: ((j['suppliers'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) =>
                MarketSupplierLink.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        linkedArticles: ((j['linkedArticles'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) =>
                MarketArticleLink.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
      );
}

/// Lien entre deux articles Market :
/// - KIT : Panier/Lot composé (déduit automatiquement le stock de chaque composant à la vente)
/// - CONSIGNE : Emballage/bouteille consigné ajouté automatiquement au panier en caisse
/// - DEGROUPAGE : Lien Carton/Sac -> Unité pour dégroupage stock 1 clic
/// - CROSS_SELL : Suggestion de vente croisée affichée au caissier au scan
class MarketArticleLink {
  final String id;
  final String targetArticleId;
  final String linkType; // 'KIT' | 'CONSIGNE' | 'DEGROUPAGE' | 'CROSS_SELL'
  final double qtyPerUnit;
  final bool autoAddInPos;

  const MarketArticleLink({
    required this.id,
    required this.targetArticleId,
    required this.linkType,
    this.qtyPerUnit = 1.0,
    this.autoAddInPos = true,
  });

  String get typeLabel => switch (linkType) {
        'KIT' => '📦 Kit / Composant',
        'CONSIGNE' => '♻️ Consigne Auto',
        'DEGROUPAGE' => '🔀 Dégroupage',
        'CROSS_SELL' => '💡 Vente Croisée',
        _ => linkType,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'targetArticleId': targetArticleId,
        'linkType': linkType,
        'qtyPerUnit': qtyPerUnit,
        'autoAddInPos': autoAddInPos,
      };

  factory MarketArticleLink.fromJson(Map<String, dynamic> j) =>
      MarketArticleLink(
        id: '${j['id'] ?? ''}',
        targetArticleId: '${j['targetArticleId'] ?? ''}',
        linkType: '${j['linkType'] ?? 'KIT'}',
        qtyPerUnit: ((j['qtyPerUnit'] ?? 1.0) as num).toDouble(),
        autoAddInPos: j['autoAddInPos'] != false,
      );
}

// ═══════════════════════════════════════════════════════════════════════════
// DEFAULT MAURITANIAN SUPERMARKET SEED DATA (ÉTAPE 1 & ÉTAPE 2)
// ═══════════════════════════════════════════════════════════════════════════

const List<String> kMarketUnitsOfMeasure = [
  'pcs',
  'kg',
  'g',
  'L',
  'Pack',
  'Carton',
  'Sac',
  'Boîte',
  'Bouteille',
  'Palette',
];

List<MarketTaxonomyNode> defaultMarketTaxonomy() => const [
      // Level 1: Rayons (Départements)
      MarketTaxonomyNode(
        id: 'ray-epicerie-salee',
        code: 'RAY-01',
        nameFr: 'Épicerie Salée',
        nameAr: 'البقالة المالحة',
        level: 1,
        colorHex: '#D97706',
        defaultVatPercent: 0.0,
        targetMarginPercent: 12.0,
      ),
      MarketTaxonomyNode(
        id: 'ray-epicerie-sucree',
        code: 'RAY-02',
        nameFr: 'Épicerie Sucrée & Thé',
        nameAr: 'البقالة الحلوة والشاي',
        level: 1,
        colorHex: '#EA580C',
        defaultVatPercent: 0.0,
        targetMarginPercent: 14.0,
      ),
      MarketTaxonomyNode(
        id: 'ray-frais',
        code: 'RAY-03',
        nameFr: 'Produits Frais & Laitiers',
        nameAr: 'الألبان والمنتجات الطازجة',
        level: 1,
        colorHex: '#0284C7',
        defaultVatPercent: 0.0,
        targetMarginPercent: 18.0,
      ),
      MarketTaxonomyNode(
        id: 'ray-boissons',
        code: 'RAY-04',
        nameFr: 'Boissons & Eaux',
        nameAr: 'المشروبات والمياه',
        level: 1,
        colorHex: '#0EA5E9',
        defaultVatPercent: 16.0,
        targetMarginPercent: 18.0,
      ),
      MarketTaxonomyNode(
        id: 'ray-fruits-legumes',
        code: 'RAY-05',
        nameFr: 'Fruits, Légumes & Boucherie (Pesés)',
        nameAr: 'الفواكه والخضروات واللحوم',
        level: 1,
        colorHex: '#16A34A',
        defaultVatPercent: 0.0,
        targetMarginPercent: 22.0,
      ),
      MarketTaxonomyNode(
        id: 'ray-hygiene',
        code: 'RAY-06',
        nameFr: 'Hygiène, Entretien & Bébé',
        nameAr: 'النظافة والعناية والأطفال',
        level: 1,
        colorHex: '#7C3AED',
        defaultVatPercent: 16.0,
        targetMarginPercent: 24.0,
      ),
      MarketTaxonomyNode(
        id: 'ray-services',
        code: 'RAY-07',
        nameFr: 'Boulangerie, Gaz & Recharges',
        nameAr: 'المخبز والغاز والرصيد',
        level: 1,
        colorHex: '#475569',
        defaultVatPercent: 0.0,
        targetMarginPercent: 10.0,
      ),

      // Level 2: Familles
      MarketTaxonomyNode(
        id: 'fam-riz-pates',
        code: 'FAM-0101',
        nameFr: 'Riz & Pâtes',
        nameAr: 'الأرز والمعكرونة',
        level: 2,
        parentId: 'ray-epicerie-salee',
        defaultVatPercent: 0.0,
        targetMarginPercent: 12.0,
      ),
      MarketTaxonomyNode(
        id: 'fam-huiles',
        code: 'FAM-0102',
        nameFr: 'Huiles & Condiments',
        nameAr: 'الزيوت والتوابل',
        level: 2,
        parentId: 'ray-epicerie-salee',
        defaultVatPercent: 0.0,
        targetMarginPercent: 11.0,
      ),
      MarketTaxonomyNode(
        id: 'fam-the-sucre',
        code: 'FAM-0201',
        nameFr: 'Thé Vert (Atay) & Sucre',
        nameAr: 'الشاي الأخضر والسكر',
        level: 2,
        parentId: 'ray-epicerie-sucree',
        defaultVatPercent: 0.0,
        targetMarginPercent: 14.0,
      ),
      MarketTaxonomyNode(
        id: 'fam-laits',
        code: 'FAM-0301',
        nameFr: 'Laits & Yaourts',
        nameAr: 'الحليب والزبادي',
        level: 2,
        parentId: 'ray-frais',
        defaultVatPercent: 0.0,
        targetMarginPercent: 16.0,
      ),
      MarketTaxonomyNode(
        id: 'fam-eaux',
        code: 'FAM-0401',
        nameFr: 'Eaux Minérales',
        nameAr: 'المياه المعدنية',
        level: 2,
        parentId: 'ray-boissons',
        defaultVatPercent: 0.0,
        targetMarginPercent: 18.0,
      ),
      MarketTaxonomyNode(
        id: 'fam-jus-sodas',
        code: 'FAM-0402',
        nameFr: 'Jus & Sodas',
        nameAr: 'العصائر والمشروبات الغازية',
        level: 2,
        parentId: 'ray-boissons',
        defaultVatPercent: 16.0,
        targetMarginPercent: 20.0,
      ),
      MarketTaxonomyNode(
        id: 'fam-fruits',
        code: 'FAM-0501',
        nameFr: 'Fruits Frais (Balance)',
        nameAr: 'فواكه طازجة (ميزان)',
        level: 2,
        parentId: 'ray-fruits-legumes',
        defaultVatPercent: 0.0,
        targetMarginPercent: 22.0,
      ),
      MarketTaxonomyNode(
        id: 'fam-lessives',
        code: 'FAM-0601',
        nameFr: 'Lessives & Savons',
        nameAr: 'مساحيق الغسيل والصابون',
        level: 2,
        parentId: 'ray-hygiene',
        defaultVatPercent: 16.0,
        targetMarginPercent: 24.0,
      ),
      MarketTaxonomyNode(
        id: 'fam-recharges',
        code: 'FAM-0701',
        nameFr: 'Recharges Télécom RIM',
        nameAr: 'بطاقات التعبئة',
        level: 2,
        parentId: 'ray-services',
        defaultVatPercent: 0.0,
        targetMarginPercent: 5.0,
      ),

      // Level 3: Sous-Familles
      MarketTaxonomyNode(
        id: 'sf-eau-15l',
        code: 'SF-040101',
        nameFr: 'Eau Bouteille 1.5L',
        nameAr: 'ماء 1.5 لتر',
        level: 3,
        parentId: 'fam-eaux',
        defaultVatPercent: 0.0,
        targetMarginPercent: 18.0,
      ),
      MarketTaxonomyNode(
        id: 'sf-lait-uht',
        code: 'SF-030101',
        nameFr: 'Lait UHT Brique',
        nameAr: 'حليب طويل الأجل',
        level: 3,
        parentId: 'fam-laits',
        defaultVatPercent: 0.0,
        targetMarginPercent: 16.0,
      ),
      MarketTaxonomyNode(
        id: 'sf-riz-basmati',
        code: 'SF-010101',
        nameFr: 'Riz Basmati & Parfumé',
        nameAr: 'أرز بسمتي',
        level: 3,
        parentId: 'fam-riz-pates',
        defaultVatPercent: 0.0,
        targetMarginPercent: 12.0,
      ),
      MarketTaxonomyNode(
        id: 'sf-the-4011',
        code: 'SF-020101',
        nameFr: 'Thé Vert 4011 / Chunmee',
        nameAr: 'شاي أخضر 4011',
        level: 3,
        parentId: 'fam-the-sucre',
        defaultVatPercent: 0.0,
        targetMarginPercent: 15.0,
      ),
    ];

List<MarketBrand> defaultMarketBrands() => const [
      MarketBrand(id: 'br-tijirit', name: 'Tijirit', origin: 'Mauritanie'),
      MarketBrand(id: 'br-toplait', name: 'Top Lait', origin: 'Mauritanie'),
      MarketBrand(id: 'br-nido', name: 'Nido (Nestlé)', origin: 'International'),
      MarketBrand(id: 'br-achoura', name: 'Achoura / 4011', origin: 'Asie'),
      MarketBrand(id: 'br-omo', name: 'Omo', origin: 'International'),
      MarketBrand(id: 'br-mauritel', name: 'Mauritel', origin: 'Mauritanie'),
    ];

List<MarketArticle> defaultMarketArticles() => [
      MarketArticle(
        id: 'mkt-001',
        sku: 'ART-00001',
        nameFr: 'Eau Minérale Tijirit 1.5L',
        nameAr: 'ماء معدني تيجيريت 1.5 لتر',
        shortTicketLabel: 'EAU TIJIRIT 1.5L',
        rayonId: 'ray-boissons',
        familleId: 'fam-eaux',
        sousFamilleId: 'sf-eau-15l',
        brandId: 'br-tijirit',
        articleType: 'STANDARD',
        primaryBarcode: '6130001000012',
        aliasBarcodes: const ['6130001000098'],
        baseUnit: 'pcs',
        packagings: const [
          MarketPackagingUnit(
            id: 'pk-tij-6',
            label: 'Pack de 6',
            conversionFactor: 6,
            barcode: '6130001000067',
            sellingPriceMru: 140,
            purchasePriceMru: 112,
          ),
          MarketPackagingUnit(
            id: 'pk-tij-24',
            label: 'Carton de 24',
            conversionFactor: 24,
            barcode: '6130001000241',
            sellingPriceMru: 540,
            purchasePriceMru: 440,
          ),
        ],
        purchasePriceHtMru: 19,
        pmpCostMru: 19,
        vatPercent: 0,
        retailPriceMru: 25,
        semiWholesalePriceMru: 23,
        semiWholesaleMinQty: 6,
        wholesalePriceMru: 22,
        wholesaleMinQty: 24,
        currentStockBaseUnit: 120,
        minStockAlert: 24,
        maxStockTarget: 240,
        aisleLocation: 'Allée 1 · Rayon Boissons',
        storageZone: 'AMBIENT',
      ),
      MarketArticle(
        id: 'mkt-002',
        sku: 'ART-00002',
        nameFr: 'Lait Top Lait UHT 1L',
        nameAr: 'حليب توب ليه 1 لتر',
        shortTicketLabel: 'LAIT TOP LAIT 1L',
        rayonId: 'ray-frais',
        familleId: 'fam-laits',
        sousFamilleId: 'sf-lait-uht',
        brandId: 'br-toplait',
        articleType: 'STANDARD',
        primaryBarcode: '6130002000019',
        baseUnit: 'pcs',
        packagings: const [
          MarketPackagingUnit(
            id: 'pk-lait-12',
            label: 'Carton de 12',
            conversionFactor: 12,
            barcode: '6130002000125',
            sellingPriceMru: 640,
            purchasePriceMru: 540,
          ),
        ],
        purchasePriceHtMru: 45,
        pmpCostMru: 45,
        vatPercent: 0,
        retailPriceMru: 55,
        semiWholesalePriceMru: 53,
        semiWholesaleMinQty: 6,
        wholesalePriceMru: 51,
        wholesaleMinQty: 12,
        currentStockBaseUnit: 48,
        minStockAlert: 12,
        maxStockTarget: 96,
        aisleLocation: 'Allée 3 · Frigo Frais',
        storageZone: 'CHILLED',
        isPerishable: true,
        expiryAlertDays: 15,
      ),
      MarketArticle(
        id: 'mkt-003',
        sku: 'ART-00003',
        nameFr: 'Riz Basmati Royal 5kg',
        nameAr: 'أرز بسمتي رويال 5 كغ',
        shortTicketLabel: 'RIZ BASMATI 5KG',
        rayonId: 'ray-epicerie-salee',
        familleId: 'fam-riz-pates',
        sousFamilleId: 'sf-riz-basmati',
        articleType: 'STANDARD',
        primaryBarcode: '8901003000051',
        baseUnit: 'Sac',
        purchasePriceHtMru: 260,
        pmpCostMru: 260,
        vatPercent: 0,
        retailPriceMru: 310,
        semiWholesalePriceMru: 295,
        semiWholesaleMinQty: 5,
        wholesalePriceMru: 285,
        wholesaleMinQty: 10,
        currentStockBaseUnit: 35,
        minStockAlert: 10,
        maxStockTarget: 60,
        aisleLocation: 'Allée 2 · Épicerie Bas',
        storageZone: 'AMBIENT',
      ),
      MarketArticle(
        id: 'mkt-004',
        sku: 'ART-00004',
        nameFr: 'Pommes Rouges Import (Balance)',
        nameAr: 'تفاح أحمر (ميزان)',
        shortTicketLabel: 'POMMES ROUGES KG',
        rayonId: 'ray-fruits-legumes',
        familleId: 'fam-fruits',
        articleType: 'WEIGHED',
        pluCode: '0105',
        baseUnit: 'kg',
        purchasePriceHtMru: 110,
        pmpCostMru: 110,
        vatPercent: 0,
        retailPriceMru: 145,
        currentStockBaseUnit: 28,
        minStockAlert: 8,
        maxStockTarget: 40,
        aisleLocation: 'Îlot Fruits & Légumes',
        storageZone: 'CHILLED',
        isPerishable: true,
        expiryAlertDays: 5,
      ),
      MarketArticle(
        id: 'mkt-005',
        sku: 'ART-00005',
        nameFr: 'Lessive Omo Active 1kg',
        nameAr: 'مسحوق غسيل أومو 1 كغ',
        shortTicketLabel: 'OMO ACTIVE 1KG',
        rayonId: 'ray-hygiene',
        familleId: 'fam-lessives',
        brandId: 'br-omo',
        articleType: 'STANDARD',
        primaryBarcode: '6221155001050',
        baseUnit: 'pcs',
        purchasePriceHtMru: 95,
        pmpCostMru: 95,
        vatPercent: 16,
        retailPriceMru: 145,
        semiWholesalePriceMru: 138,
        semiWholesaleMinQty: 6,
        wholesalePriceMru: 130,
        wholesaleMinQty: 12,
        currentStockBaseUnit: 40,
        minStockAlert: 10,
        maxStockTarget: 80,
        aisleLocation: 'Allée 5 · Entretien',
        storageZone: 'AMBIENT',
      ),
      MarketArticle(
        id: 'mkt-006',
        sku: 'ART-00006',
        nameFr: 'Recharge Mauritel 100 MRU',
        nameAr: 'تعبئة موريتل 100 أوقية',
        shortTicketLabel: 'RECH MAURITEL 100',
        rayonId: 'ray-services',
        familleId: 'fam-recharges',
        brandId: 'br-mauritel',
        articleType: 'SERVICE',
        primaryBarcode: generateInternalEan13(1006),
        baseUnit: 'pcs',
        purchasePriceHtMru: 95,
        pmpCostMru: 95,
        vatPercent: 0,
        retailPriceMru: 100,
        allowDiscount: false,
        trackStock: false,
        aisleLocation: 'Comptoir Caisse',
        storageZone: 'AMBIENT',
      ),
    ];

// ═══════════════════════════════════════════════════════════════════════════
// M1 & M2 MODELS: LOTS/DLC (FEFO), GOODS RECEIPTS, STOCK CARD & ARTICLE SALES
// ═══════════════════════════════════════════════════════════════════════════

/// Batch / Lot tracking with expiry date (DLC) for FEFO (First Expired, First Out).
class MarketStockLot {
  final String id;
  final String articleId;
  final String lotNumber;
  final DateTime? expiryDate;
  final double initialQtyBase;
  final double remainingQtyBase;
  final double unitCostHtMru;
  final DateTime receivedAt;
  final String supplierName;
  final String receiptRef;

  const MarketStockLot({
    required this.id,
    required this.articleId,
    required this.lotNumber,
    this.expiryDate,
    required this.initialQtyBase,
    required this.remainingQtyBase,
    required this.unitCostHtMru,
    required this.receivedAt,
    this.supplierName = '',
    this.receiptRef = '',
  });

  int? get daysUntilExpiry {
    if (expiryDate == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final exp = DateTime(expiryDate!.year, expiryDate!.month, expiryDate!.day);
    return exp.difference(today).inDays;
  }

  bool get isExpired {
    final d = daysUntilExpiry;
    return d != null && d < 0;
  }

  bool isExpiringSoon(int alertDays) {
    final d = daysUntilExpiry;
    return d != null && d >= 0 && d <= alertDays;
  }

  MarketStockLot copyWith({double? remainingQtyBase}) => MarketStockLot(
        id: id,
        articleId: articleId,
        lotNumber: lotNumber,
        expiryDate: expiryDate,
        initialQtyBase: initialQtyBase,
        remainingQtyBase: remainingQtyBase ?? this.remainingQtyBase,
        unitCostHtMru: unitCostHtMru,
        receivedAt: receivedAt,
        supplierName: supplierName,
        receiptRef: receiptRef,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'articleId': articleId,
        'lotNumber': lotNumber,
        'expiryDate': expiryDate?.toIso8601String(),
        'initialQtyBase': initialQtyBase,
        'remainingQtyBase': remainingQtyBase,
        'unitCostHtMru': unitCostHtMru,
        'receivedAt': receivedAt.toIso8601String(),
        'supplierName': supplierName,
        'receiptRef': receiptRef,
      };

  factory MarketStockLot.fromJson(Map<String, dynamic> j) => MarketStockLot(
        id: '${j['id'] ?? ''}',
        articleId: '${j['articleId'] ?? ''}',
        lotNumber: '${j['lotNumber'] ?? ''}',
        expiryDate: j['expiryDate'] != null
            ? DateTime.tryParse('${j['expiryDate']}')
            : null,
        initialQtyBase: ((j['initialQtyBase'] ?? 0) as num).toDouble(),
        remainingQtyBase: ((j['remainingQtyBase'] ?? 0) as num).toDouble(),
        unitCostHtMru: ((j['unitCostHtMru'] ?? 0) as num).toDouble(),
        receivedAt:
            DateTime.tryParse('${j['receivedAt'] ?? ''}') ?? DateTime.now(),
        supplierName: '${j['supplierName'] ?? ''}',
        receiptRef: '${j['receiptRef'] ?? ''}',
      );
}

/// Stock Card movement log entry (Carte de Stock par Article).
class MarketStockMovement {
  final String id;
  final String articleId;
  final String articleName;
  final String type; // 'RECEPTION' | 'SALE' | 'ADJUSTMENT' | 'LOSS' | 'RETURN'
  final double qtyDeltaBase; // +in / -out
  final double stockAfterBase;
  final double unitCostMru;
  final String refDoc;
  final String lotNumber;
  final String note;
  final String staffName;
  final DateTime createdAt;

  const MarketStockMovement({
    required this.id,
    required this.articleId,
    required this.articleName,
    required this.type,
    required this.qtyDeltaBase,
    required this.stockAfterBase,
    required this.unitCostMru,
    this.refDoc = '',
    this.lotNumber = '',
    this.note = '',
    this.staffName = '',
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'articleId': articleId,
        'articleName': articleName,
        'type': type,
        'qtyDeltaBase': qtyDeltaBase,
        'stockAfterBase': stockAfterBase,
        'unitCostMru': unitCostMru,
        'refDoc': refDoc,
        'lotNumber': lotNumber,
        'note': note,
        'staffName': staffName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory MarketStockMovement.fromJson(Map<String, dynamic> j) =>
      MarketStockMovement(
        id: '${j['id'] ?? ''}',
        articleId: '${j['articleId'] ?? ''}',
        articleName: '${j['articleName'] ?? ''}',
        type: '${j['type'] ?? 'ADJUSTMENT'}',
        qtyDeltaBase: ((j['qtyDeltaBase'] ?? 0) as num).toDouble(),
        stockAfterBase: ((j['stockAfterBase'] ?? 0) as num).toDouble(),
        unitCostMru: ((j['unitCostMru'] ?? 0) as num).toDouble(),
        refDoc: '${j['refDoc'] ?? ''}',
        lotNumber: '${j['lotNumber'] ?? ''}',
        note: '${j['note'] ?? ''}',
        staffName: '${j['staffName'] ?? ''}',
        createdAt:
            DateTime.tryParse('${j['createdAt'] ?? ''}') ?? DateTime.now(),
      );
}

/// Line inside a Supplier Goods Receipt (Bon de Réception BR).
class MarketGoodsReceiptLine {
  final String articleId;
  final String articleName;
  final String uomLabel;
  final double conversionFactor;
  final double qtyUom;
  final double unitCostUomHtMru;
  final String lotNumber;
  final DateTime? expiryDate;

  const MarketGoodsReceiptLine({
    required this.articleId,
    required this.articleName,
    required this.uomLabel,
    this.conversionFactor = 1.0,
    required this.qtyUom,
    required this.unitCostUomHtMru,
    this.lotNumber = '',
    this.expiryDate,
  });

  double get addedBaseUnits => qtyUom * conversionFactor;
  double get lineTotalHtMru => qtyUom * unitCostUomHtMru;
  double get unitCostBaseHtMru =>
      conversionFactor > 0 ? unitCostUomHtMru / conversionFactor : unitCostUomHtMru;

  Map<String, dynamic> toJson() => {
        'articleId': articleId,
        'articleName': articleName,
        'uomLabel': uomLabel,
        'conversionFactor': conversionFactor,
        'qtyUom': qtyUom,
        'unitCostUomHtMru': unitCostUomHtMru,
        'lotNumber': lotNumber,
        'expiryDate': expiryDate?.toIso8601String(),
      };

  factory MarketGoodsReceiptLine.fromJson(Map<String, dynamic> j) =>
      MarketGoodsReceiptLine(
        articleId: '${j['articleId'] ?? ''}',
        articleName: '${j['articleName'] ?? ''}',
        uomLabel: '${j['uomLabel'] ?? 'pcs'}',
        conversionFactor:
            max(0.001, ((j['conversionFactor'] ?? 1) as num).toDouble()),
        qtyUom: ((j['qtyUom'] ?? 0) as num).toDouble(),
        unitCostUomHtMru: ((j['unitCostUomHtMru'] ?? 0) as num).toDouble(),
        lotNumber: '${j['lotNumber'] ?? ''}',
        expiryDate: j['expiryDate'] != null
            ? DateTime.tryParse('${j['expiryDate']}')
            : null,
      );
}

/// Supplier Goods Receipt (Bon de Réception Marchandises — feeds Stock, PMP, Lots & 401).
class MarketGoodsReceipt {
  final String id; // ex: BR-1001
  final String supplierId;
  final String supplierName;
  final String invoiceRef;
  final String paymentMode; // 'CREDIT_401' | 'CASH' | 'BANKILY' | 'VIREMENT'
  final List<MarketGoodsReceiptLine> lines;
  final String staffName;
  final DateTime receivedAt;

  const MarketGoodsReceipt({
    required this.id,
    this.supplierId = '',
    required this.supplierName,
    this.invoiceRef = '',
    this.paymentMode = 'CREDIT_401',
    required this.lines,
    this.staffName = '',
    required this.receivedAt,
  });

  double get totalHtMru =>
      lines.fold<double>(0.0, (s, l) => s + l.lineTotalHtMru);

  Map<String, dynamic> toJson() => {
        'id': id,
        'supplierId': supplierId,
        'supplierName': supplierName,
        'invoiceRef': invoiceRef,
        'paymentMode': paymentMode,
        'lines': lines.map((l) => l.toJson()).toList(),
        'staffName': staffName,
        'receivedAt': receivedAt.toIso8601String(),
      };

  factory MarketGoodsReceipt.fromJson(Map<String, dynamic> j) =>
      MarketGoodsReceipt(
        id: '${j['id'] ?? ''}',
        supplierId: '${j['supplierId'] ?? ''}',
        supplierName: '${j['supplierName'] ?? ''}',
        invoiceRef: '${j['invoiceRef'] ?? ''}',
        paymentMode: '${j['paymentMode'] ?? 'CREDIT_401'}',
        lines: ((j['lines'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) =>
                MarketGoodsReceiptLine.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        staffName: '${j['staffName'] ?? ''}',
        receivedAt:
            DateTime.tryParse('${j['receivedAt'] ?? ''}') ?? DateTime.now(),
      );
}

/// Line-level Supermarket Sale record for Top Selling Articles, Realized Margin & Rayon Analytics.
class MarketSaleLineRecord {
  final String id;
  final String ticketNumber;
  final String articleId;
  final String sku;
  final String articleName;
  final String? rayonId;
  final String? brandId;
  final double qtySold;
  final double baseUnitsDeducted;
  final double unitPriceTtcMru;
  final double lineTotalTtcMru;
  final double lineDiscountMru;
  final double lineCostMru;
  final String paymentMethod;
  final DateTime soldAt;
  final String terminalCode;

  const MarketSaleLineRecord({
    required this.id,
    required this.ticketNumber,
    required this.articleId,
    required this.sku,
    required this.articleName,
    this.rayonId,
    this.brandId,
    required this.qtySold,
    required this.baseUnitsDeducted,
    required this.unitPriceTtcMru,
    required this.lineTotalTtcMru,
    this.lineDiscountMru = 0.0,
    required this.lineCostMru,
    required this.paymentMethod,
    required this.soldAt,
    this.terminalCode = 'C1',
  });

  double get lineMarginMru => lineTotalTtcMru - lineCostMru;

  Map<String, dynamic> toJson() => {
        'id': id,
        'ticketNumber': ticketNumber,
        'articleId': articleId,
        'sku': sku,
        'articleName': articleName,
        'rayonId': rayonId,
        'brandId': brandId,
        'qtySold': qtySold,
        'baseUnitsDeducted': baseUnitsDeducted,
        'unitPriceTtcMru': unitPriceTtcMru,
        'lineTotalTtcMru': lineTotalTtcMru,
        'lineDiscountMru': lineDiscountMru,
        'lineCostMru': lineCostMru,
        'paymentMethod': paymentMethod,
        'soldAt': soldAt.toIso8601String(),
        'terminalCode': terminalCode,
      };

  factory MarketSaleLineRecord.fromJson(Map<String, dynamic> j) =>
      MarketSaleLineRecord(
        id: '${j['id'] ?? ''}',
        ticketNumber: '${j['ticketNumber'] ?? ''}',
        articleId: '${j['articleId'] ?? ''}',
        sku: '${j['sku'] ?? ''}',
        articleName: '${j['articleName'] ?? ''}',
        rayonId: j['rayonId'] == null ? null : '${j['rayonId']}',
        brandId: j['brandId'] == null ? null : '${j['brandId']}',
        qtySold: ((j['qtySold'] ?? 0) as num).toDouble(),
        baseUnitsDeducted: ((j['baseUnitsDeducted'] ?? 0) as num).toDouble(),
        unitPriceTtcMru: ((j['unitPriceTtcMru'] ?? 0) as num).toDouble(),
        lineTotalTtcMru: ((j['lineTotalTtcMru'] ?? 0) as num).toDouble(),
        lineDiscountMru: ((j['lineDiscountMru'] ?? 0) as num).toDouble(),
        lineCostMru: ((j['lineCostMru'] ?? 0) as num).toDouble(),
        paymentMethod: '${j['paymentMethod'] ?? 'Espèces'}',
        soldAt: DateTime.tryParse('${j['soldAt'] ?? ''}') ?? DateTime.now(),
        terminalCode: '${j['terminalCode'] ?? 'C1'}',
      );
}

// ═════════════════════════════════════════════════════════════════════════════
// MULTI-TERMINAUX MARKET (CAISSE 1 / C1, CAISSE 2 / C2, CAISSE 3 / C3...)
// ═════════════════════════════════════════════════════════════════════════════

class MarketTerminal {
  final String id;
  final String code; // 'C1', 'C2', 'C3', 'C4', 'TAB1', 'BRN1', 'PRX1'...
  final String name; // 'Caisse 1 (Principale)', 'Poste Comptabilité', ...
  final String location; // 'Comptoir Principal', 'Bureau Compta', 'Rayon Boissons'...
  final bool active;
  final int nextTicketSeq;
  final String activeStaffName; // Compte actuellement connecté sur ce poste
  final String activeDeviceId; // Appareil physique propriétaire de cette caisse
  final DateTime? occupiedAt;

  /// Type / Rôle du poste réseau :
  /// 'POS' | 'TABLET_POS' | 'SELF_CHECKOUT' | 'PRICE_CHECKER' | 'BACKOFFICE' | 'ACCOUNTING'
  final String role;

  /// Écran ouvert automatiquement au lancement du poste :
  /// 'pos' | 'kiosk' | 'pricechecker' | 'backoffice_stock' | 'backoffice_accounting' | 'backoffice'
  final String autoStartView;

  /// Si true, la sélection / ouverture de ce poste ouvre directement [autoStartView].
  final bool autoStartEnabled;

  /// Si true, ce poste (ex. Tablette Mobile) peut encaisser simultanément en parallèle des caisses fixes.
  final bool allowSimultaneousCheckout;

  /// Mode réseau du poste : 'HYBRID' (Cloud + Offline) | 'CLOUD_SYNC' | 'LAN_LOCAL'
  final String networkMode;

  /// Adresse IP locale / étiquette réseau (ex. '192.168.1.10', 'Wi-Fi Magasin')
  final String ipOrHost;

  /// Dernier signal réseau (heartbeat) du poste
  final DateTime? lastHeartbeatAt;

  const MarketTerminal({
    required this.id,
    required this.code,
    required this.name,
    this.location = 'Magasin',
    this.active = true,
    this.nextTicketSeq = 1001,
    this.activeStaffName = '',
    this.activeDeviceId = '',
    this.occupiedAt,
    this.role = 'POS',
    this.autoStartView = 'pos',
    this.autoStartEnabled = true,
    this.allowSimultaneousCheckout = true,
    this.networkMode = 'HYBRID',
    this.ipOrHost = 'Auto (Cloud / Wi-Fi)',
    this.lastHeartbeatAt,
  });

  String get roleLabel => switch (role) {
        'TABLET_POS' => 'Tablette Mobile (Encaissement)',
        'SELF_CHECKOUT' => 'Borne Self-Checkout',
        'PRICE_CHECKER' => 'Afficheur de Prix',
        'BACKOFFICE' => 'Poste Back-Office / Réception',
        'ACCOUNTING' => 'Poste Comptabilité / Finance',
        _ => 'Caisse Fixe (POS)',
      };

  String get roleShortLabel => switch (role) {
        'TABLET_POS' => 'Tablette',
        'SELF_CHECKOUT' => 'Borne',
        'PRICE_CHECKER' => 'Afficheur',
        'BACKOFFICE' => 'Back-Office',
        'ACCOUNTING' => 'Compta',
        _ => 'Caisse',
      };

  String get roleEmoji => switch (role) {
        'TABLET_POS' => '📱',
        'SELF_CHECKOUT' => '🛒',
        'PRICE_CHECKER' => '🏷️',
        'BACKOFFICE' => '📦',
        'ACCOUNTING' => '📊',
        _ => '🖥️',
      };

  String get autoStartLabel => switch (autoStartView) {
        'kiosk' => 'Borne Self-Checkout',
        'pricechecker' => 'Afficheur de Prix',
        'backoffice_stock' => 'Réception & Stock',
        'backoffice_accounting' => 'Comptabilité & Finance',
        'backoffice' => 'Back-Office ERP',
        _ => role == 'TABLET_POS' ? 'Caisse Tablette Mobile' : 'Caisse POS',
      };

  String get networkModeLabel => switch (networkMode) {
        'CLOUD_SYNC' => 'Cloud Temps Réel',
        'LAN_LOCAL' => 'Réseau Local (LAN / Wi-Fi)',
        _ => 'Hybride (Cloud + Hors-Ligne)',
      };

  bool get isOnlineNow {
    if (!active) return false;
    final ref = lastHeartbeatAt ?? occupiedAt;
    if (ref == null) return activeStaffName.trim().isNotEmpty;
    return DateTime.now().difference(ref).inMinutes < 20;
  }

  bool get isIdleRecently {
    if (!active) return false;
    final ref = lastHeartbeatAt ?? occupiedAt;
    if (ref == null) return false;
    final mins = DateTime.now().difference(ref).inMinutes;
    return mins >= 20 && mins < 720;
  }

  String get liveStatusLabel {
    if (!active) return '🔴 Désactivé';
    if (isOnlineNow) return '🟢 En ligne';
    if (isIdleRecently) return '🟡 En veille';
    return '⚪ Libre';
  }

  static String defaultAutoStartForRole(String role) => switch (role) {
        'SELF_CHECKOUT' => 'kiosk',
        'PRICE_CHECKER' => 'pricechecker',
        'BACKOFFICE' => 'backoffice_stock',
        'ACCOUNTING' => 'backoffice_accounting',
        _ => 'pos',
      };

  bool isOccupiedByOther(
    String currentStaffName, {
    String? currentDeviceId,
    bool isCurrentLocalTerminal = false,
  }) {
    // Les bornes publiques et afficheurs de prix ne bloquent pas par nom d'utilisateur
    if (role == 'SELF_CHECKOUT' || role == 'PRICE_CHECKER') return false;
    // Un poste déjà assigné à CET ordinateur/navigateur ne se bloque jamais lui-même après F5 / Ctrl+Shift+R !
    if (isCurrentLocalTerminal) return false;
    final cleanDev = (currentDeviceId ?? '').trim();
    if (cleanDev.isNotEmpty &&
        activeDeviceId.trim().isNotEmpty &&
        activeDeviceId.trim() == cleanDev) {
      return false;
    }
    final occ = activeStaffName.trim();
    if (occ.isEmpty) return false;
    // Si aucune empreinte d'appareil n'était enregistrée (ancien verrou) et même utilisateur -> libre
    final cur = currentStaffName.trim();
    if (activeDeviceId.trim().isEmpty &&
        cur.isNotEmpty &&
        occ.toLowerCase() == cur.toLowerCase()) {
      return false;
    }
    final ref = lastHeartbeatAt ?? occupiedAt;
    if (ref != null && DateTime.now().difference(ref).inMinutes >= 20) {
      return false;
    }
    return true;
  }

  MarketTerminal copyWith({
    String? code,
    String? name,
    String? location,
    bool? active,
    int? nextTicketSeq,
    String? activeStaffName,
    String? activeDeviceId,
    DateTime? occupiedAt,
    bool clearOccupied = false,
    String? role,
    String? autoStartView,
    bool? autoStartEnabled,
    bool? allowSimultaneousCheckout,
    String? networkMode,
    String? ipOrHost,
    DateTime? lastHeartbeatAt,
  }) =>
      MarketTerminal(
        id: id,
        code: code ?? this.code,
        name: name ?? this.name,
        location: location ?? this.location,
        active: active ?? this.active,
        nextTicketSeq: nextTicketSeq ?? this.nextTicketSeq,
        activeStaffName:
            clearOccupied ? '' : (activeStaffName ?? this.activeStaffName),
        activeDeviceId:
            clearOccupied ? '' : (activeDeviceId ?? this.activeDeviceId),
        occupiedAt: clearOccupied ? null : (occupiedAt ?? this.occupiedAt),
        role: role ?? this.role,
        autoStartView: autoStartView ?? this.autoStartView,
        autoStartEnabled: autoStartEnabled ?? this.autoStartEnabled,
        allowSimultaneousCheckout:
            allowSimultaneousCheckout ?? this.allowSimultaneousCheckout,
        networkMode: networkMode ?? this.networkMode,
        ipOrHost: ipOrHost ?? this.ipOrHost,
        lastHeartbeatAt: lastHeartbeatAt ?? this.lastHeartbeatAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'location': location,
        'active': active,
        'nextTicketSeq': nextTicketSeq,
        'activeStaffName': activeStaffName,
        'activeDeviceId': activeDeviceId,
        'occupiedAt': occupiedAt?.toIso8601String(),
        'role': role,
        'autoStartView': autoStartView,
        'autoStartEnabled': autoStartEnabled,
        'allowSimultaneousCheckout': allowSimultaneousCheckout,
        'networkMode': networkMode,
        'ipOrHost': ipOrHost,
        'lastHeartbeatAt': lastHeartbeatAt?.toIso8601String(),
      };

  factory MarketTerminal.fromJson(Map<String, dynamic> j) {
    final parsedRole = '${j['role'] ?? 'POS'}'.trim().toUpperCase();
    return MarketTerminal(
      id: '${j['id'] ?? 'term-c1'}',
      code: '${j['code'] ?? 'C1'}'.trim().toUpperCase(),
      name: '${j['name'] ?? 'Caisse 1'}',
      location: '${j['location'] ?? 'Magasin'}',
      active: j['active'] != false,
      nextTicketSeq: ((j['nextTicketSeq'] ?? 1001) as num).toInt(),
      activeStaffName: '${j['activeStaffName'] ?? ''}',
      activeDeviceId: '${j['activeDeviceId'] ?? ''}',
      occupiedAt: j['occupiedAt'] != null
          ? DateTime.tryParse('${j['occupiedAt']}')
          : null,
      role: parsedRole.isEmpty ? 'POS' : parsedRole,
      autoStartView: '${j['autoStartView'] ?? defaultAutoStartForRole(parsedRole)}',
      autoStartEnabled: j['autoStartEnabled'] != false,
      allowSimultaneousCheckout: j['allowSimultaneousCheckout'] != false,
      networkMode: '${j['networkMode'] ?? 'HYBRID'}',
      ipOrHost: '${j['ipOrHost'] ?? 'Auto (Cloud / Wi-Fi)'}',
      lastHeartbeatAt: j['lastHeartbeatAt'] != null
          ? DateTime.tryParse('${j['lastHeartbeatAt']}')
          : null,
    );
  }
}

List<MarketTerminal> defaultMarketTerminals() => const [
      MarketTerminal(
        id: 'term-c1',
        code: 'C1',
        name: 'Caisse 1 (Principale)',
        location: 'Comptoir Principal',
        role: 'POS',
        autoStartView: 'pos',
        networkMode: 'HYBRID',
      ),
      MarketTerminal(
        id: 'term-c2',
        code: 'C2',
        name: 'Caisse 2 (Encaissement)',
        location: 'Sortie Droite',
        role: 'POS',
        autoStartView: 'pos',
        networkMode: 'HYBRID',
      ),
      MarketTerminal(
        id: 'term-c3',
        code: 'C3',
        name: 'Poste Comptabilité',
        location: 'Bureau Finance / Direction',
        role: 'ACCOUNTING',
        autoStartView: 'backoffice_accounting',
        allowSimultaneousCheckout: false,
        networkMode: 'CLOUD_SYNC',
      ),
      MarketTerminal(
        id: 'term-c4',
        code: 'C4',
        name: 'Poste Back-Office & Réception',
        location: 'Dépôt / Réception Marchandises',
        role: 'BACKOFFICE',
        autoStartView: 'backoffice_stock',
        allowSimultaneousCheckout: false,
        networkMode: 'CLOUD_SYNC',
      ),
      MarketTerminal(
        id: 'term-tab1',
        code: 'TAB1',
        name: 'Tablette Mobile 1 (Encaissement)',
        location: 'Rayons / File d’attente (Wi-Fi)',
        role: 'TABLET_POS',
        autoStartView: 'pos',
        allowSimultaneousCheckout: true,
        networkMode: 'HYBRID',
      ),
      MarketTerminal(
        id: 'term-brn1',
        code: 'BRN1',
        name: 'Borne Self-Checkout 1',
        location: 'Zone Scan & Go Client',
        role: 'SELF_CHECKOUT',
        autoStartView: 'kiosk',
        allowSimultaneousCheckout: true,
        networkMode: 'HYBRID',
      ),
      MarketTerminal(
        id: 'term-prx1',
        code: 'PRX1',
        name: 'Afficheur de Prix Rayon 1',
        location: 'Allée Centrale (Mural)',
        role: 'PRICE_CHECKER',
        autoStartView: 'pricechecker',
        allowSimultaneousCheckout: false,
        networkMode: 'LAN_LOCAL',
      ),
    ];

// ═════════════════════════════════════════════════════════════════════════════
// M4 — SUPERMARKET PROMOTIONS (2+1, % OFF, FIXED PRICE) & SCAN INVENTORY
// ═════════════════════════════════════════════════════════════════════════════

/// Supermarket Promotion Engine rule (2+1 / Buy X Get Y, % Off Article/Rayon, Fixed Promo Price).
class MarketPromotion {
  final String id;
  final String name;
  final String type; // 'BUY_X_GET_Y' | 'PERCENT_OFF' | 'FIXED_PRICE'
  final String targetScope; // 'ARTICLE' | 'RAYON'
  final String targetId; // article.id or rayon.id
  final int buyQty; // e.g. 2 for 2+1
  final int freeQty; // e.g. 1 for 2+1
  final double discountPercent; // e.g. 15%
  final double fixedUnitPriceMru; // e.g. 20 MRU
  final DateTime? startDate;
  final DateTime? endDate;
  final bool active;
  final bool includePackagings; // true = s'applique aussi aux cartons/packs

  const MarketPromotion({
    required this.id,
    required this.name,
    required this.type,
    required this.targetScope,
    required this.targetId,
    this.buyQty = 2,
    this.freeQty = 1,
    this.discountPercent = 0.0,
    this.fixedUnitPriceMru = 0.0,
    this.startDate,
    this.endDate,
    this.active = true,
    this.includePackagings = false,
  });

  bool isActiveNow([DateTime? now]) {
    if (!active) return false;
    final t = now ?? DateTime.now();
    if (startDate != null &&
        t.isBefore(DateTime(startDate!.year, startDate!.month, startDate!.day, 0, 0, 0))) {
      return false;
    }
    if (endDate != null &&
        t.isAfter(DateTime(endDate!.year, endDate!.month, endDate!.day, 23, 59, 59))) {
      return false;
    }
    return true;
  }

  bool matchesArticle(MarketArticle art) {
    if (targetScope == 'ARTICLE') return art.id == targetId;
    if (targetScope == 'RAYON') return art.rayonId == targetId;
    return false;
  }

  /// Computes the MRU discount for a cart line under this promotion.
  double computeLineDiscountMru({
    required MarketArticle article,
    required double qty,
    required double unitPriceMru,
    bool isPackaging = false,
    double packMultiplier = 1.0,
    DateTime? now,
  }) {
    if (!isActiveNow(now) || !matchesArticle(article) || !article.allowDiscount) {
      return 0.0;
    }
    if (isPackaging && !includePackagings) {
      return 0.0;
    }
    if (qty <= 0 || unitPriceMru <= 0) return 0.0;
    switch (type) {
      case 'BUY_X_GET_Y':
        final group = buyQty + freeQty;
        if (buyQty <= 0 || freeQty <= 0 || group <= 0) return 0.0;
        final freeUnits = (qty.floor() ~/ group) * freeQty;
        return freeUnits * unitPriceMru;
      case 'PERCENT_OFF':
        final pct = discountPercent.clamp(0.0, 100.0);
        return (qty * unitPriceMru) * (pct / 100.0);
      case 'FIXED_PRICE':
        final effectiveFixed = isPackaging && packMultiplier > 1.0
            ? fixedUnitPriceMru * packMultiplier
            : fixedUnitPriceMru;
        if (effectiveFixed > 0 && effectiveFixed < unitPriceMru) {
          return (unitPriceMru - effectiveFixed) * qty;
        }
        return 0.0;
      default:
        return 0.0;
    }
  }

  String get shortRuleBadge {
    return switch (type) {
      'BUY_X_GET_Y' => '$buyQty+$freeQty OFFERT',
      'PERCENT_OFF' => '-${discountPercent.toStringAsFixed(0)}%',
      'FIXED_PRICE' => '${fixedUnitPriceMru.toStringAsFixed(0)} MRU',
      _ => type,
    };
  }

  MarketPromotion copyWith({
    String? name,
    String? type,
    String? targetScope,
    String? targetId,
    int? buyQty,
    int? freeQty,
    double? discountPercent,
    double? fixedUnitPriceMru,
    DateTime? startDate,
    DateTime? endDate,
    bool? active,
    bool? includePackagings,
  }) =>
      MarketPromotion(
        id: id,
        name: name ?? this.name,
        type: type ?? this.type,
        targetScope: targetScope ?? this.targetScope,
        targetId: targetId ?? this.targetId,
        buyQty: buyQty ?? this.buyQty,
        freeQty: freeQty ?? this.freeQty,
        discountPercent: discountPercent ?? this.discountPercent,
        fixedUnitPriceMru: fixedUnitPriceMru ?? this.fixedUnitPriceMru,
        startDate: startDate ?? this.startDate,
        endDate: endDate ?? this.endDate,
        active: active ?? this.active,
        includePackagings: includePackagings ?? this.includePackagings,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'targetScope': targetScope,
        'targetId': targetId,
        'buyQty': buyQty,
        'freeQty': freeQty,
        'discountPercent': discountPercent,
        'fixedUnitPriceMru': fixedUnitPriceMru,
        'startDate': startDate?.toIso8601String(),
        'endDate': endDate?.toIso8601String(),
        'active': active,
        'includePackagings': includePackagings,
      };

  factory MarketPromotion.fromJson(Map<String, dynamic> j) => MarketPromotion(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        type: '${j['type'] ?? 'PERCENT_OFF'}',
        targetScope: '${j['targetScope'] ?? 'ARTICLE'}',
        targetId: '${j['targetId'] ?? ''}',
        buyQty: ((j['buyQty'] ?? 2) as num).toInt(),
        freeQty: ((j['freeQty'] ?? 1) as num).toInt(),
        discountPercent: ((j['discountPercent'] ?? 0) as num).toDouble(),
        fixedUnitPriceMru: ((j['fixedUnitPriceMru'] ?? 0) as num).toDouble(),
        startDate: j['startDate'] != null
            ? DateTime.tryParse('${j['startDate']}')
            : null,
        endDate:
            j['endDate'] != null ? DateTime.tryParse('${j['endDate']}') : null,
        active: j['active'] != false,
        includePackagings: j['includePackagings'] == true,
      );
}

/// Line inside a Market Cycle Count / Shrinkage Inventory session.
class MarketInventoryCountLine {
  final String articleId;
  final String sku;
  final String articleName;
  final double expectedQtyBase;
  final double countedQtyBase;
  final double unitCostMru;
  final String reason; // 'INVENTAIRE' | 'CASSE' | 'PERIME' | 'VOL_DEMARQUE'

  const MarketInventoryCountLine({
    required this.articleId,
    required this.sku,
    required this.articleName,
    required this.expectedQtyBase,
    required this.countedQtyBase,
    required this.unitCostMru,
    this.reason = 'INVENTAIRE',
  });

  double get varianceQty => countedQtyBase - expectedQtyBase;
  double get varianceValueMru => varianceQty * unitCostMru;

  Map<String, dynamic> toJson() => {
        'articleId': articleId,
        'sku': sku,
        'articleName': articleName,
        'expectedQtyBase': expectedQtyBase,
        'countedQtyBase': countedQtyBase,
        'unitCostMru': unitCostMru,
        'reason': reason,
      };

  factory MarketInventoryCountLine.fromJson(Map<String, dynamic> j) =>
      MarketInventoryCountLine(
        articleId: '${j['articleId'] ?? ''}',
        sku: '${j['sku'] ?? ''}',
        articleName: '${j['articleName'] ?? ''}',
        expectedQtyBase: ((j['expectedQtyBase'] ?? 0) as num).toDouble(),
        countedQtyBase: ((j['countedQtyBase'] ?? 0) as num).toDouble(),
        unitCostMru: ((j['unitCostMru'] ?? 0) as num).toDouble(),
        reason: '${j['reason'] ?? 'INVENTAIRE'}',
      );
}

/// Validated Inventory / Shrinkage Session (INV-1001... or BPP-0001... for Bon de Passage en Perte).
class MarketInventorySession {
  final String id;
  final String note;
  final String staffName;
  final DateTime countedAt;
  final List<MarketInventoryCountLine> lines;
  final String sourceDepot;
  final String destDepot; // 'CASSE ET AVARIES' for loss vouchers

  const MarketInventorySession({
    required this.id,
    this.note = '',
    this.staffName = '',
    required this.countedAt,
    required this.lines,
    this.sourceDepot = 'CENTRAL',
    this.destDepot = '',
  });

  bool get isLossVoucher =>
      id.toUpperCase().startsWith('BPP-') ||
      destDepot.toUpperCase().contains('CASSE');

  double get totalVarianceValueMru =>
      lines.fold<double>(0.0, (s, l) => s + l.varianceValueMru);

  double get totalShrinkageMru => lines
      .where((l) => l.varianceValueMru < 0)
      .fold<double>(0.0, (s, l) => s + l.varianceValueMru.abs());

  double get totalLostQtyBase => lines
      .where((l) => l.varianceQty < 0)
      .fold<double>(0.0, (s, l) => s + l.varianceQty.abs());

  Map<String, dynamic> toJson() => {
        'id': id,
        'note': note,
        'staffName': staffName,
        'countedAt': countedAt.toIso8601String(),
        'lines': lines.map((l) => l.toJson()).toList(),
        'sourceDepot': sourceDepot,
        'destDepot': destDepot,
      };

  factory MarketInventorySession.fromJson(Map<String, dynamic> j) =>
      MarketInventorySession(
        id: '${j['id'] ?? ''}',
        note: '${j['note'] ?? ''}',
        staffName: '${j['staffName'] ?? ''}',
        countedAt:
            DateTime.tryParse('${j['countedAt'] ?? ''}') ?? DateTime.now(),
        lines: ((j['lines'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => MarketInventoryCountLine.fromJson(
                Map<String, dynamic>.from(m)))
            .toList(),
        sourceDepot: '${j['sourceDepot'] ?? 'CENTRAL'}',
        destDepot: '${j['destDepot'] ?? ''}',
      );
}

// ═════════════════════════════════════════════════════════════════════════════
// OPTION STOCK RÉSERVÉ : FACTURES / BL B2B & RESTO OUVERTS (EN ATTENTE)
// ═════════════════════════════════════════════════════════════════════════════

class MarketDraftOrderLine {
  final String articleId;
  final String sku;
  final String articleName;
  final String baseUnit;
  final double qtyBase;
  final double unitPriceMru;

  const MarketDraftOrderLine({
    required this.articleId,
    required this.sku,
    required this.articleName,
    this.baseUnit = 'pcs',
    required this.qtyBase,
    required this.unitPriceMru,
  });

  double get lineTotalMru => qtyBase * unitPriceMru;

  Map<String, dynamic> toJson() => {
        'articleId': articleId,
        'sku': sku,
        'articleName': articleName,
        'baseUnit': baseUnit,
        'qtyBase': qtyBase,
        'unitPriceMru': unitPriceMru,
      };

  factory MarketDraftOrderLine.fromJson(Map<String, dynamic> j) =>
      MarketDraftOrderLine(
        articleId: '${j['articleId'] ?? ''}',
        sku: '${j['sku'] ?? ''}',
        articleName: '${j['articleName'] ?? ''}',
        baseUnit: '${j['baseUnit'] ?? 'pcs'}',
        qtyBase: ((j['qtyBase'] ?? 0) as num).toDouble(),
        unitPriceMru: ((j['unitPriceMru'] ?? 0) as num).toDouble(),
      );
}

class MarketDraftOrder {
  final String id;
  final String docNumber; // ex: 'BL-1001'
  final String customerId; // ID réel du client (KarniCustomer 411)
  final String customerName;
  final String customerPhone;
  final String status; // 'OPEN' | 'VALIDATED' | 'CANCELLED'
  final String paymentMode; // 'CREDIT_411' | 'Espèces' | 'Bankily' | 'Virement'
  final String note;
  final String staffName;
  final DateTime createdAt;
  final DateTime? closedAt;
  final List<MarketDraftOrderLine> lines;

  const MarketDraftOrder({
    required this.id,
    required this.docNumber,
    this.customerId = '',
    required this.customerName,
    this.customerPhone = '',
    this.status = 'OPEN',
    this.paymentMode = 'CREDIT_411',
    this.note = '',
    this.staffName = '',
    required this.createdAt,
    this.closedAt,
    required this.lines,
  });

  bool get isOpen => status == 'OPEN';
  bool get isValidated => status == 'VALIDATED';

  double get totalMru => lines.fold<double>(0.0, (s, l) => s + l.lineTotalMru);

  MarketDraftOrder copyWith({
    String? docNumber,
    String? status,
    String? paymentMode,
    DateTime? closedAt,
    String? note,
    List<MarketDraftOrderLine>? lines,
  }) =>
      MarketDraftOrder(
        id: id,
        docNumber: docNumber ?? this.docNumber,
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        status: status ?? this.status,
        paymentMode: paymentMode ?? this.paymentMode,
        note: note ?? this.note,
        staffName: staffName,
        createdAt: createdAt,
        closedAt: closedAt ?? this.closedAt,
        lines: lines ?? this.lines,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'docNumber': docNumber,
        'customerId': customerId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'status': status,
        'paymentMode': paymentMode,
        'note': note,
        'staffName': staffName,
        'createdAt': createdAt.toIso8601String(),
        'closedAt': closedAt?.toIso8601String(),
        'lines': lines.map((l) => l.toJson()).toList(),
      };

  factory MarketDraftOrder.fromJson(Map<String, dynamic> j) => MarketDraftOrder(
        id: '${j['id'] ?? ''}',
        docNumber: '${j['docNumber'] ?? ''}',
        customerId: '${j['customerId'] ?? ''}',
        customerName: '${j['customerName'] ?? ''}',
        customerPhone: '${j['customerPhone'] ?? ''}',
        status: '${j['status'] ?? 'OPEN'}',
        paymentMode: '${j['paymentMode'] ?? 'CREDIT_411'}',
        note: '${j['note'] ?? ''}',
        staffName: '${j['staffName'] ?? ''}',
        createdAt: DateTime.tryParse('${j['createdAt'] ?? ''}') ?? DateTime.now(),
        closedAt:
            j['closedAt'] != null ? DateTime.tryParse('${j['closedAt']}') : null,
        lines: ((j['lines'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) =>
                MarketDraftOrderLine.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
      );
}

/// Self-Checkout Kiosk Ticket (Borne Libre-Service Market: BRN-1001...) recalled at Caisse Market.
class MarketKioskTicketLine {
  final String articleId;
  final String articleName;
  final String? packagingBarcode;
  final double qty;
  final double unitPriceMru;

  const MarketKioskTicketLine({
    required this.articleId,
    required this.articleName,
    this.packagingBarcode,
    required this.qty,
    required this.unitPriceMru,
  });

  double get lineTotalMru => qty * unitPriceMru;

  Map<String, dynamic> toJson() => {
        'articleId': articleId,
        'articleName': articleName,
        'packagingBarcode': packagingBarcode,
        'qty': qty,
        'unitPriceMru': unitPriceMru,
      };

  factory MarketKioskTicketLine.fromJson(Map<String, dynamic> j) =>
      MarketKioskTicketLine(
        articleId: '${j['articleId'] ?? ''}',
        articleName: '${j['articleName'] ?? ''}',
        packagingBarcode: j['packagingBarcode'] == null
            ? null
            : '${j['packagingBarcode']}',
        qty: ((j['qty'] ?? 1) as num).toDouble(),
        unitPriceMru: ((j['unitPriceMru'] ?? 0) as num).toDouble(),
      );
}

class MarketKioskTicket {
  final String id; // ex: BRN-1001 ou ATT-1
  final DateTime createdAt;
  final List<MarketKioskTicketLine> lines;
  final double discountPercent;

  const MarketKioskTicket({
    required this.id,
    required this.createdAt,
    required this.lines,
    this.discountPercent = 0.0,
  });

  double get totalMru =>
      lines.fold<double>(0.0, (s, l) => s + l.lineTotalMru) *
      (1.0 - (discountPercent.clamp(0.0, 100.0) / 100.0));

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'lines': lines.map((l) => l.toJson()).toList(),
        'discountPercent': discountPercent,
      };

  factory MarketKioskTicket.fromJson(Map<String, dynamic> j) =>
      MarketKioskTicket(
        id: '${j['id'] ?? ''}',
        createdAt:
            DateTime.tryParse('${j['createdAt'] ?? ''}') ?? DateTime.now(),
        lines: ((j['lines'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) =>
                MarketKioskTicketLine.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        discountPercent: ((j['discountPercent'] ?? 0) as num).toDouble(),
      );
}

/// Anti-fraud Cancellation / Void / Customer Refund Audit Log for Full·Tek Market.
class MarketVoidLog {
  final String id;
  final String type; // 'LINE_VOID' | 'TICKET_VOID' | 'SALE_REFUND'
  final String refDoc;
  final String description;
  final double amountMru;
  final String reason;
  final String staffName;
  final DateTime createdAt;

  const MarketVoidLog({
    required this.id,
    required this.type,
    required this.refDoc,
    required this.description,
    required this.amountMru,
    required this.reason,
    required this.staffName,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'refDoc': refDoc,
        'description': description,
        'amountMru': amountMru,
        'reason': reason,
        'staffName': staffName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory MarketVoidLog.fromJson(Map<String, dynamic> j) => MarketVoidLog(
        id: '${j['id'] ?? ''}',
        type: '${j['type'] ?? 'LINE_VOID'}',
        refDoc: '${j['refDoc'] ?? ''}',
        description: '${j['description'] ?? ''}',
        amountMru: ((j['amountMru'] ?? 0) as num).toDouble(),
        reason: '${j['reason'] ?? ''}',
        staffName: '${j['staffName'] ?? ''}',
        createdAt:
            DateTime.tryParse('${j['createdAt'] ?? ''}') ?? DateTime.now(),
      );
}

/// Configuration d'une Balance Poids-Prix Réseau (Dibal 500/M-500/D-900/CS-1100,
/// Rongta RLS1000, Aclas LS2) pilotée en direct TCP/IP ou DWS HTTP via le Bridge Local Full·Tek.
class MarketNetworkScale {
  final String id;
  final String name;
  final String brand; // DIBAL | RONGTA | ACLAS
  final String model;
  final String ip;
  final int rxPort; // Dibal default: 3000
  final int txPort; // Dibal default: 3001
  final String protocol; // TCP_RAW | DWS_HTTP
  final String scaleGroup; // '00' (Maître)
  final String eanPrefix; // '22'
  final String rayonId; // 'ALL' | rayonId
  final bool enabled;
  final DateTime? lastSyncAt;
  final String lastSyncStatus; // '' | 'OK' | 'ERROR'
  final String lastSyncMessage;
  final int lastSyncCount;

  const MarketNetworkScale({
    required this.id,
    required this.name,
    this.brand = 'DIBAL',
    this.model = 'Dibal M-500 / D-900',
    required this.ip,
    this.rxPort = 3000,
    this.txPort = 3001,
    this.protocol = 'TCP_RAW',
    this.scaleGroup = '00',
    this.eanPrefix = '22',
    this.rayonId = 'ALL',
    this.enabled = true,
    this.lastSyncAt,
    this.lastSyncStatus = '',
    this.lastSyncMessage = '',
    this.lastSyncCount = 0,
  });

  MarketNetworkScale copyWith({
    String? name,
    String? brand,
    String? model,
    String? ip,
    int? rxPort,
    int? txPort,
    String? protocol,
    String? scaleGroup,
    String? eanPrefix,
    String? rayonId,
    bool? enabled,
    DateTime? lastSyncAt,
    String? lastSyncStatus,
    String? lastSyncMessage,
    int? lastSyncCount,
  }) =>
      MarketNetworkScale(
        id: id,
        name: name ?? this.name,
        brand: brand ?? this.brand,
        model: model ?? this.model,
        ip: ip ?? this.ip,
        rxPort: rxPort ?? this.rxPort,
        txPort: txPort ?? this.txPort,
        protocol: protocol ?? this.protocol,
        scaleGroup: scaleGroup ?? this.scaleGroup,
        eanPrefix: eanPrefix ?? this.eanPrefix,
        rayonId: rayonId ?? this.rayonId,
        enabled: enabled ?? this.enabled,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        lastSyncStatus: lastSyncStatus ?? this.lastSyncStatus,
        lastSyncMessage: lastSyncMessage ?? this.lastSyncMessage,
        lastSyncCount: lastSyncCount ?? this.lastSyncCount,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'brand': brand,
        'model': model,
        'ip': ip,
        'rxPort': rxPort,
        'txPort': txPort,
        'protocol': protocol,
        'scaleGroup': scaleGroup,
        'eanPrefix': eanPrefix,
        'rayonId': rayonId,
        'enabled': enabled,
        'lastSyncAt': lastSyncAt?.toIso8601String(),
        'lastSyncStatus': lastSyncStatus,
        'lastSyncMessage': lastSyncMessage,
        'lastSyncCount': lastSyncCount,
      };

  factory MarketNetworkScale.fromJson(Map<String, dynamic> j) =>
      MarketNetworkScale(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? 'Balance Dibal'}',
        brand: '${j['brand'] ?? 'DIBAL'}',
        model: '${j['model'] ?? 'Dibal M-500 / D-900'}',
        ip: '${j['ip'] ?? '192.168.1.50'}',
        rxPort: ((j['rxPort'] ?? 3000) as num).toInt(),
        txPort: ((j['txPort'] ?? 3001) as num).toInt(),
        protocol: '${j['protocol'] ?? 'TCP_RAW'}',
        scaleGroup: '${j['scaleGroup'] ?? '00'}',
        eanPrefix: '${j['eanPrefix'] ?? '22'}',
        rayonId: '${j['rayonId'] ?? 'ALL'}',
        enabled: j['enabled'] != false,
        lastSyncAt: j['lastSyncAt'] != null
            ? DateTime.tryParse('${j['lastSyncAt']}')
            : null,
        lastSyncStatus: '${j['lastSyncStatus'] ?? ''}',
        lastSyncMessage: '${j['lastSyncMessage'] ?? ''}',
        lastSyncCount: ((j['lastSyncCount'] ?? 0) as num).toInt(),
      );
}

// ═════════════════════════════════════════════════════════════════════════════
// M7 — STOCK DIAGNOSTIC & AUDITED DRY-RUN REPAIR
// ═════════════════════════════════════════════════════════════════════════════

class MarketStockDiscrepancy {
  final String articleId;
  final String sku;
  final String barcode;
  final String articleName;
  final String unit;
  final bool isWeighed;
  final double currentStock;
  final double anchorOrOpeningStock;
  final double netMovementsDelta;
  final double expectedStock;
  final int movementCount;
  final List<String> duplicateMovementIds;
  final String probableCause;

  const MarketStockDiscrepancy({
    required this.articleId,
    required this.sku,
    required this.barcode,
    required this.articleName,
    required this.unit,
    required this.isWeighed,
    required this.currentStock,
    required this.anchorOrOpeningStock,
    required this.netMovementsDelta,
    required this.expectedStock,
    required this.movementCount,
    this.duplicateMovementIds = const [],
    required this.probableCause,
  });

  double get diff => currentStock - expectedStock;
}

class MarketStockRepairItemAudit {
  final String articleId;
  final String sku;
  final String barcode;
  final String articleName;
  final String unit;
  final double stockBefore;
  final double stockAfter;
  final String cause;

  const MarketStockRepairItemAudit({
    required this.articleId,
    required this.sku,
    required this.barcode,
    required this.articleName,
    required this.unit,
    required this.stockBefore,
    required this.stockAfter,
    required this.cause,
  });

  double get deltaApplied => stockAfter - stockBefore;

  Map<String, dynamic> toJson() => {
        'articleId': articleId,
        'sku': sku,
        'barcode': barcode,
        'articleName': articleName,
        'unit': unit,
        'stockBefore': stockBefore,
        'stockAfter': stockAfter,
        'cause': cause,
      };

  factory MarketStockRepairItemAudit.fromJson(Map<String, dynamic> j) =>
      MarketStockRepairItemAudit(
        articleId: '${j['articleId'] ?? ''}',
        sku: '${j['sku'] ?? ''}',
        barcode: '${j['barcode'] ?? ''}',
        articleName: '${j['articleName'] ?? ''}',
        unit: '${j['unit'] ?? 'pcs'}',
        stockBefore: ((j['stockBefore'] ?? 0) as num).toDouble(),
        stockAfter: ((j['stockAfter'] ?? 0) as num).toDouble(),
        cause: '${j['cause'] ?? ''}',
      );
}

class MarketStockRepairAudit {
  final String repairUid;
  final String actor;
  final String reason;
  final DateTime createdAt;
  final List<MarketStockRepairItemAudit> items;

  const MarketStockRepairAudit({
    required this.repairUid,
    required this.actor,
    required this.reason,
    required this.createdAt,
    required this.items,
  });

  Map<String, dynamic> toJson() => {
        'repairUid': repairUid,
        'actor': actor,
        'reason': reason,
        'createdAt': createdAt.toIso8601String(),
        'affectedCount': items.length,
        'items': items.map((e) => e.toJson()).toList(),
      };

  factory MarketStockRepairAudit.fromJson(Map<String, dynamic> j) =>
      MarketStockRepairAudit(
        repairUid: '${j['repairUid'] ?? ''}',
        actor: '${j['actor'] ?? 'Gérant'}',
        reason: '${j['reason'] ?? ''}',
        createdAt: DateTime.tryParse('${j['createdAt'] ?? ''}') ??
            DateTime.now(),
        items: (j['items'] is List)
            ? (j['items'] as List)
                .whereType<Map>()
                .map((e) => MarketStockRepairItemAudit.fromJson(
                    Map<String, dynamic>.from(e)))
                .toList()
            : const [],
      );
}
