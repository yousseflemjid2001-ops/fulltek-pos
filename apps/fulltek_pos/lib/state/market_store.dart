import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/market_models.dart';
import '../services/local_storage.dart';

/// Dedicated Full·Tek Market MDM Store (Étape 1: Taxonomy/Brands/VAT + Étape 2: Product Master Data).
class MarketStore extends ChangeNotifier {
  String _tenantKey = 'default';

  final List<MarketTaxonomyNode> taxonomy = [];
  final List<MarketBrand> brands = [];
  final List<MarketArticle> articles = [];

  MarketStore() {
    _seedDefaults();
  }

  String get _storageKey => 'fulltek_market_mdm_v1_$_tenantKey';

  void bindTenant(String tenantCode) {
    final clean = tenantCode.trim().isEmpty ? 'default' : tenantCode.trim();
    if (_tenantKey == clean && taxonomy.isNotEmpty) return;
    _tenantKey = clean;
    _load();
  }

  void _seedDefaults() {
    taxonomy
      ..clear()
      ..addAll(defaultMarketTaxonomy());
    brands
      ..clear()
      ..addAll(defaultMarketBrands());
    articles
      ..clear()
      ..addAll(defaultMarketArticles());
  }

  void _load() {
    _seedDefaults();
    try {
      final raw = localStorageRead(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) {
          final tList = m['taxonomy'];
          if (tList is List && tList.isNotEmpty) {
            taxonomy
              ..clear()
              ..addAll(tList
                  .whereType<Map>()
                  .map((e) =>
                      MarketTaxonomyNode.fromJson(Map<String, dynamic>.from(e))));
          }
          final bList = m['brands'];
          if (bList is List && bList.isNotEmpty) {
            brands
              ..clear()
              ..addAll(bList
                  .whereType<Map>()
                  .map((e) => MarketBrand.fromJson(Map<String, dynamic>.from(e))));
          }
          final aList = m['articles'];
          if (aList is List && aList.isNotEmpty) {
            articles
              ..clear()
              ..addAll(aList
                  .whereType<Map>()
                  .map((e) =>
                      MarketArticle.fromJson(Map<String, dynamic>.from(e))));
          }
        }
      }
    } catch (_) {
      // keep defaults if localStorage unavailable or corrupted
    }
    notifyListeners();
  }

  void _save() {
    try {
      localStorageWrite(
        _storageKey,
        jsonEncode({
          'taxonomy': taxonomy.map((e) => e.toJson()).toList(),
          'brands': brands.map((e) => e.toJson()).toList(),
          'articles': articles.map((e) => e.toJson()).toList(),
        }),
      );
    } catch (_) {}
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

  MarketTaxonomyNode upsertTaxonomyNode({
    String? existingId,
    required String nameFr,
    String nameAr = '',
    required int level,
    String? parentId,
    String colorHex = '#0EA5E9',
    double defaultVatPercent = 0.0,
    double targetMarginPercent = 15.0,
  }) {
    final cleanFr = nameFr.trim();
    if (existingId != null) {
      final idx = taxonomy.indexWhere((t) => t.id == existingId);
      if (idx != -1) {
        final updated = taxonomy[idx].copyWith(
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
        _save();
        notifyListeners();
        return updated;
      }
    }
    final prefix = level == 1 ? 'RAY' : (level == 2 ? 'FAM' : 'SF');
    final seq = taxonomy.where((t) => t.level == level).length + 1;
    final created = MarketTaxonomyNode(
      id: '${prefix.toLowerCase()}-${DateTime.now().millisecondsSinceEpoch}-$seq',
      code: '$prefix-${seq.toString().padLeft(2, '0')}',
      nameFr: cleanFr,
      nameAr: nameAr.trim(),
      level: level.clamp(1, 3),
      parentId: (parentId != null && parentId.isNotEmpty) ? parentId : null,
      colorHex: colorHex,
      defaultVatPercent: defaultVatPercent.clamp(0.0, 50.0),
      targetMarginPercent: targetMarginPercent.clamp(0.0, 95.0),
    );
    taxonomy.add(created);
    _save();
    notifyListeners();
    return created;
  }

  void deleteTaxonomyNode(String id) {
    final childIds = taxonomy
        .where((t) => t.parentId == id)
        .map((t) => t.id)
        .toSet();
    final grandChildIds = taxonomy
        .where((t) => childIds.contains(t.parentId))
        .map((t) => t.id)
        .toSet();
    final toRemove = {id, ...childIds, ...grandChildIds};
    taxonomy.removeWhere((t) => toRemove.contains(t.id));
    _save();
    notifyListeners();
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
        _save();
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
    _save();
    notifyListeners();
    return created;
  }

  void deleteBrand(String id) {
    brands.removeWhere((b) => b.id == id);
    _save();
    notifyListeners();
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
    return 'ART-${(maxSeq + 1).toString().padLeft(5, '0')}';
  }

  MarketArticle upsertArticle(MarketArticle article) {
    final idx = articles.indexWhere((a) => a.id == article.id);
    if (idx != -1) {
      articles[idx] = article;
    } else {
      articles.insert(0, article);
    }
    _save();
    notifyListeners();
    return article;
  }

  void deleteArticle(String id) {
    articles.removeWhere((a) => a.id == id);
    _save();
    notifyListeners();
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
  MarketArticle? findByPlu(String rawPlu) {
    final clean = rawPlu.trim().replaceFirst(RegExp(r'^0+'), '');
    if (clean.isEmpty) return null;
    for (final art in articles) {
      final artPlu = art.pluCode.trim().replaceFirst(RegExp(r'^0+'), '');
      if (artPlu.isNotEmpty && artPlu == clean) return art;
    }
    return null;
  }

  /// Universal Supermarket Scanner Decoder:
  /// 1. Quantity multiplier prefix: `5*6130001000012` or `5x6130001000012`
  /// 2. Weighing scale EAN-13 barcodes (`20`–`25` weight in grams, `26`–`29` price in MRU)
  ///    Format: PP (2) + PLU (5) + VALUE (5) + CHECK (1)
  /// 3. Standard EAN-13, alias barcodes, & Multi-UoM Pack/Carton barcodes
  /// 4. Direct PLU code (4-5 digits) or SKU fallback
  ({
    MarketArticle article,
    MarketPackagingUnit? packaging,
    double qty,
    double? overrideUnitPriceMru,
    bool fromScaleBarcode,
  })? decodeAndResolveScan(String rawInput) {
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

    // 2. Check Weighing Scale EAN-13 barcode (13 digits starting with 20..29)
    if (RegExp(r'^2[0-9]\d{11}$').hasMatch(input)) {
      final prefix = int.parse(input.substring(0, 2));
      final plu5 = input.substring(2, 7);
      final plu4 = input.substring(2, 6);
      final val5 = int.tryParse(input.substring(7, 12)) ?? 0;
      final art = findByPlu(plu5) ?? findByPlu(plu4);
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
    return null;
  }

  /// Deducts base-unit stock for a completed Market sale (respects Multi-UoM conversionFactor).
  void deductStockForLines(
      List<({String articleId, double baseUnitsQty})> lines) {
    bool changed = false;
    for (final line in lines) {
      final idx = articles.indexWhere((a) => a.id == line.articleId);
      if (idx == -1) continue;
      final art = articles[idx];
      if (!art.trackStock) continue;
      articles[idx] = art.copyWith(
        currentStockBaseUnit:
            (art.currentStockBaseUnit - line.baseUnitsQty).clamp(0.0, 1e9),
      );
      changed = true;
    }
    if (changed) {
      _save();
      notifyListeners();
    }
  }

  int get weighedArticlesCount => articles.where((a) => a.isWeighed).length;
  int get perishableArticlesCount =>
      articles.where((a) => a.isPerishable).length;
  int get lowStockArticlesCount => articles.where((a) => a.isLowStock).length;
  int get sellingAtLossCount =>
      articles.where((a) => a.isSellingAtLoss).length;
}
