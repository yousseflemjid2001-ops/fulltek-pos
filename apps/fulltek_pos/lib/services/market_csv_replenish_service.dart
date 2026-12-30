import '../models/market_models.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';

/// Pure-Dart service for Full·Tek Market M5:
/// 1. Mass Catalog Export / Import CSV (Excel FR/EN compatible with UTF-8 BOM & ; or , auto-detect)
/// 2. Automatic Min/Max Replenishment Engine & Printable A4 Supplier Purchase Order (BC)
class MarketCsvReplenishService {
  static const String csvHeader =
      'SKU;NOM_FR;NOM_AR;EAN13;PLU;TYPE;UNITE;FAMILLE;RAYON;MARQUE;PRIX_ACHAT_HT;PMP_HT;TVA_PCT;PRIX_DETAIL_TTC;PRIX_DEMI_GROS;PRIX_GROS;STOCK_ACTUEL;STOCK_MIN;STOCK_MAX;ALLEE';

  static const String familiesCsvHeader =
      'CODE;NOM_FR;NOM_AR;TVA_PCT;MARGE_CIBLE_PCT;RAYON';

  static String _esc(String s) {
    final clean = s.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();
    if (clean.contains(';') || clean.contains('"')) {
      return '"${clean.replaceAll('"', '""')}"';
    }
    return clean;
  }

  /// Exports the entire Market catalog to an Excel-compatible UTF-8 BOM semicolon CSV.
  static String exportCatalogCsv(MarketStore mkt) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(csvHeader);
    for (final a in mkt.articles) {
      final famille = mkt.nodeById(a.familleId)?.nameFr ?? '';
      final rayon = mkt.nodeById(a.rayonId)?.nameFr ?? '';
      final brand = mkt.brandById(a.brandId)?.name ?? '';
      buf.writeln([
        _esc(a.sku),
        _esc(a.nameFr),
        _esc(a.nameAr),
        _esc(a.primaryBarcode),
        _esc(a.pluCode),
        _esc(a.articleType),
        _esc(a.baseUnit),
        _esc(famille),
        _esc(rayon),
        _esc(brand),
        a.purchasePriceHtMru.toStringAsFixed(2),
        a.pmpCostMru.toStringAsFixed(2),
        a.vatPercent.toStringAsFixed(0),
        a.retailPriceMru.toStringAsFixed(2),
        a.semiWholesalePriceMru.toStringAsFixed(2),
        a.wholesalePriceMru.toStringAsFixed(2),
        a.currentStockBaseUnit.toStringAsFixed(2),
        a.minStockAlert.toStringAsFixed(2),
        a.maxStockTarget.toStringAsFixed(2),
        _esc(a.aisleLocation),
      ].join(';'));
    }
    return buf.toString();
  }

  /// Generates a ready-to-fill Excel CSV template with 2 sample lines.
  static String buildImportTemplateCsv() {
    return '\uFEFF$csvHeader\n'
        'ART-000100;Huile Végétale 5L;زيت نباتي 5 لتر;6130009000100;;STANDARD;pcs;Huiles & Épicerie;Épicerie Salée;Tijirit;310;310;0;360;350;340;40;10;60;Allée 1 · A\n'
        'ART-000101;Bananes Fraîches;موز طازج;;0109;WEIGHED;kg;Fruits & Légumes;Produits Frais;;90;90;0;130;0;0;25;5;40;Zone Frais\n';
  }

  /// Exports all Market Families (level 2) to an Excel-compatible UTF-8 BOM semicolon CSV.
  static String exportFamiliesCsv(MarketStore mkt) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(familiesCsvHeader);
    final fams = mkt.taxonomy.where((t) => t.level == 2).toList();
    for (final f in fams) {
      final parentRayon = mkt.nodeById(f.parentId)?.nameFr ?? '';
      buf.writeln([
        _esc(f.code),
        _esc(f.nameFr),
        _esc(f.nameAr),
        f.defaultVatPercent.toStringAsFixed(0),
        f.targetMarginPercent.toStringAsFixed(1),
        _esc(parentRayon),
      ].join(';'));
    }
    return buf.toString();
  }

  /// Generates a ready-to-fill Excel CSV template for Families.
  static String buildFamiliesTemplateCsv() {
    return '\uFEFF$familiesCsvHeader\n'
        'FAM-001;Produits Laitiers;منتجات الألبان;0;18;Frais\n'
        'FAM-002;Boissons & Eaux;مشروبات ومياه;16;22;\n'
        'FAM-003;Épicerie Salée;بقالة مالحة;0;15;\n';
  }

  /// Mass-imports Families (level 2) from CSV text (Excel `;` or `,`), upserting by CODE or NOM_FR.
  static ({int created, int updated, int skipped, List<String> errors})
      importFamiliesCsv(MarketStore mkt, String rawCsv) {
    final cleaned = rawCsv.replaceFirst('\uFEFF', '').trim();
    if (cleaned.isEmpty) {
      return (created: 0, updated: 0, skipped: 0, errors: ['Fichier CSV vide.']);
    }
    final lines = cleaned
        .split(RegExp(r'\r?\n'))
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: ['Aucune famille trouvée sous l’en-tête.']
      );
    }
    final headerLine = lines.first;
    final tabCount = '\t'.allMatches(headerLine).length;
    final semiCount = ';'.allMatches(headerLine).length;
    final commaCount = ','.allMatches(headerLine).length;
    final sep = (tabCount >= semiCount && tabCount >= commaCount && tabCount > 0)
        ? '\t'
        : (semiCount >= commaCount ? ';' : ',');
    final headers = _parseCsvLine(headerLine, sep)
        .map((h) => h.toUpperCase().trim())
        .toList();

    int col(List<String> aliases) {
      for (final a in aliases) {
        final idx = headers.indexOf(a);
        if (idx != -1) return idx;
      }
      return -1;
    }

    final cCode = col(['CODE', 'REF', 'ID']);
    final cNameFr = col(['NOM_FR', 'NOM', 'FAMILLE', 'DESIGNATION', 'NAME']);
    final cNameAr = col(['NOM_AR', 'NAME_AR']);
    final cVat = col(['TVA_PCT', 'TVA', 'VAT']);
    final cMargin = col(['MARGE_CIBLE_PCT', 'MARGE', 'MARGIN']);
    final cRayon = col(['RAYON', 'PARENT', 'DEPARTEMENT']);

    if (cNameFr == -1) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: [
          'Colonne obligatoire NOM_FR (ou NOM / FAMILLE) introuvable dans l’en-tête.'
        ]
      );
    }

    String cell(List<String> row, int idx) =>
        (idx >= 0 && idx < row.length) ? row[idx].trim() : '';

    int created = 0;
    int updated = 0;
    int skipped = 0;
    final errors = <String>[];

    for (int i = 1; i < lines.length; i++) {
      final row = _parseCsvLine(lines[i], sep);
      final nameFr = cell(row, cNameFr);
      if (nameFr.isEmpty) {
        skipped++;
        continue;
      }
      final codeRaw = cell(row, cCode);
      final nameAr = cell(row, cNameAr);
      final vat = _parseNum(cell(row, cVat), 0);
      final margin = _parseNum(cell(row, cMargin), 15);

      String? rayonId;
      final rayonName = cell(row, cRayon);
      if (rayonName.isNotEmpty) {
        final existingR = mkt.rayons
            .where((r) => r.nameFr.toLowerCase() == rayonName.toLowerCase())
            .firstOrNull;
        if (existingR != null) {
          rayonId = existingR.id;
        } else {
          rayonId = mkt
              .upsertTaxonomyNode(nameFr: rayonName, level: 1, parentId: null)
              .id;
        }
      }

      final existingF = mkt.taxonomy
          .where((t) =>
              t.level == 2 &&
              ((codeRaw.isNotEmpty &&
                      t.code.toLowerCase() == codeRaw.toLowerCase()) ||
                  t.nameFr.toLowerCase() == nameFr.toLowerCase()))
          .firstOrNull;

      mkt.upsertTaxonomyNode(
        existingId: existingF?.id,
        code: codeRaw.isNotEmpty ? codeRaw : existingF?.code,
        nameFr: nameFr,
        nameAr: nameAr.isNotEmpty ? nameAr : (existingF?.nameAr ?? ''),
        level: 2,
        parentId: rayonId ?? existingF?.parentId,
        defaultVatPercent: vat,
        targetMarginPercent: margin,
      );
      if (existingF != null) {
        updated++;
      } else {
        created++;
      }
    }

    if (created > 0 || updated > 0) {
      mkt.flushImmediateCloudSync();
    }
    return (created: created, updated: updated, skipped: skipped, errors: errors);
  }

  /// Parses a single CSV line handling quoted fields and either `;` or `,`.
  static List<String> _parseCsvLine(String line, String sep) {
    final out = <String>[];
    final cur = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          cur.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == sep && !inQuotes) {
        out.add(cur.toString().trim());
        cur.clear();
      } else {
        cur.write(ch);
      }
    }
    out.add(cur.toString().trim());
    return out;
  }

  static double _parseNum(String raw, [double fallback = 0.0]) {
    final clean = raw.replaceAll(' ', '').replaceAll(',', '.');
    return double.tryParse(clean) ?? fallback;
  }

  /// Mass-imports articles from CSV text (Excel `;` or standard `,`), upserting by SKU or EAN-13.
  static ({int created, int updated, int skipped, List<String> errors})
      importCatalogCsv(MarketStore mkt, String rawCsv) {
    final cleaned = rawCsv.replaceFirst('\uFEFF', '').trim();
    if (cleaned.isEmpty) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: ['Fichier CSV vide.']
      );
    }
    final lines = cleaned
        .split(RegExp(r'\r?\n'))
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: ['Aucune ligne article trouvée sous l’en-tête.']
      );
    }

    final headerLine = lines.first;
    final tabCount = '\t'.allMatches(headerLine).length;
    final semiCount = ';'.allMatches(headerLine).length;
    final commaCount = ','.allMatches(headerLine).length;
    final sep = (tabCount >= semiCount && tabCount >= commaCount && tabCount > 0)
        ? '\t'
        : (semiCount >= commaCount ? ';' : ',');
    final headers = _parseCsvLine(headerLine, sep)
        .map((h) => h.toUpperCase().trim())
        .toList();

    int col(List<String> aliases) {
      for (final a in aliases) {
        final idx = headers.indexOf(a);
        if (idx != -1) return idx;
      }
      return -1;
    }

    final cSku = col(['SKU', 'CODE', 'REF']);
    final cNameFr = col(['NOM_FR', 'NOM', 'DESIGNATION', 'NAME']);
    final cNameAr = col(['NOM_AR', 'NAME_AR']);
    final cEan = col(['EAN13', 'EAN', 'CODE_BARRE', 'BARCODE']);
    final cPlu = col(['PLU', 'PLU_CODE']);
    final cType = col(['TYPE', 'ARTICLE_TYPE']);
    final cUnit = col(['UNITE', 'UNIT', 'BASE_UNIT']);
    final cFamille = col(['FAMILLE', 'FAMILY', 'CATEGORIE', 'CATEGORY']);
    final cRayon = col(['RAYON', 'DEPARTEMENT']);
    final cBrand = col(['MARQUE', 'BRAND']);
    final cBuy = col(['PRIX_ACHAT_HT', 'ACHAT', 'COST']);
    final cPmp = col(['PMP_HT', 'PMP']);
    final cVat = col(['TVA_PCT', 'TVA', 'VAT']);
    final cRetail = col(['PRIX_DETAIL_TTC', 'PRIX_VENTE', 'PRIX', 'PRICE']);
    final cSemi = col(['PRIX_DEMI_GROS', 'DEMI_GROS']);
    final cWhole = col(['PRIX_GROS', 'GROS']);
    final cStock = col(['STOCK_ACTUEL', 'STOCK']);
    final cMin = col(['STOCK_MIN', 'MIN']);
    final cMax = col(['STOCK_MAX', 'MAX']);
    final cAisle = col(['ALLEE', 'EMPLACEMENT', 'AISLE']);

    if (cNameFr == -1) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: ['Colonne obligatoire NOM_FR (ou NOM) introuvable dans l’en-tête.']
      );
    }

    String cell(List<String> row, int idx) =>
        (idx >= 0 && idx < row.length) ? row[idx].trim() : '';

    int created = 0;
    int updated = 0;
    int skipped = 0;
    final errors = <String>[];

    // Pre-index existing taxonomies, brands, SKUs, EANs for O(1) lookups (supports 20,000+ rows smoothly)
    final rayonByName = <String, String>{
      for (final r in mkt.rayons) r.nameFr.toLowerCase(): r.id,
    };
    final familleByName = <String, MarketTaxonomyNode>{
      for (final t in mkt.taxonomy.where((t) => t.level == 2))
        t.nameFr.toLowerCase(): t,
    };
    final brandByName = <String, String>{
      for (final b in mkt.brands) b.name.toLowerCase(): b.id,
    };
    final articleBySku = <String, MarketArticle>{
      for (final a in mkt.articles)
        if (a.sku.isNotEmpty) a.sku.toLowerCase(): a,
    };
    final articleByEan = <String, MarketArticle>{
      for (final a in mkt.articles)
        if (a.primaryBarcode.trim().isNotEmpty) a.primaryBarcode.trim(): a,
    };

    int maxSkuSeq = mkt.articles.length;
    final skuNumRe = RegExp(r'(\d+)$');
    for (final a in mkt.articles) {
      final m = skuNumRe.firstMatch(a.sku);
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxSkuSeq) maxSkuSeq = n;
      }
    }

    final batchToUpsert = <MarketArticle>[];
    final nowMicros = DateTime.now().microsecondsSinceEpoch;

    for (int i = 1; i < lines.length; i++) {
      final row = _parseCsvLine(lines[i], sep);
      final nameFr = cell(row, cNameFr);
      if (nameFr.isEmpty) {
        skipped++;
        continue;
      }
      final skuRaw = cell(row, cSku);
      final ean = cell(row, cEan);
      final retail = _parseNum(cell(row, cRetail), 0);
      if (retail <= 0) {
        if (errors.length < 30) {
          errors.add('Ligne ${i + 1} ($nameFr) : prix de vente manquant ou <= 0.');
        }
        skipped++;
        continue;
      }

      // Resolve or create Rayon (O(1))
      String? rayonId;
      final rayonName = cell(row, cRayon);
      if (rayonName.isNotEmpty) {
        final rKey = rayonName.toLowerCase();
        rayonId = rayonByName[rKey];
        if (rayonId == null) {
          rayonId = mkt
              .upsertTaxonomyNode(nameFr: rayonName, level: 1, parentId: null)
              .id;
          rayonByName[rKey] = rayonId;
        }
      }

      // Resolve or create Famille level 2 (O(1))
      String? familleId;
      final familleName = cell(row, cFamille);
      if (familleName.isNotEmpty) {
        final fKey = familleName.toLowerCase();
        final existingF = familleByName[fKey];
        if (existingF != null) {
          familleId = existingF.id;
          rayonId ??= existingF.parentId;
        } else {
          final createdF = mkt.upsertTaxonomyNode(
              nameFr: familleName, level: 2, parentId: rayonId);
          familleId = createdF.id;
          familleByName[fKey] = createdF;
        }
      }

      // Resolve or create Brand (O(1))
      String? brandId;
      final brandName = cell(row, cBrand);
      if (brandName.isNotEmpty) {
        final bKey = brandName.toLowerCase();
        brandId = brandByName[bKey];
        if (brandId == null) {
          brandId = mkt.upsertBrand(name: brandName).id;
          brandByName[bKey] = brandId;
        }
      }

      // Match existing article by SKU or EAN-13 (O(1))
      MarketArticle? existing;
      if (skuRaw.isNotEmpty) {
        existing = articleBySku[skuRaw.toLowerCase()];
      }
      if (existing == null && ean.isNotEmpty) {
        existing = articleByEan[ean];
      }

      final buyHt = _parseNum(cell(row, cBuy), existing?.purchasePriceHtMru ?? 0);
      final pmpHt = _parseNum(cell(row, cPmp), buyHt);
      final vat = _parseNum(cell(row, cVat), existing?.vatPercent ?? 0);
      final semi =
          _parseNum(cell(row, cSemi), existing?.semiWholesalePriceMru ?? 0);
      final whole =
          _parseNum(cell(row, cWhole), existing?.wholesalePriceMru ?? 0);
      final stock =
          _parseNum(cell(row, cStock), existing?.currentStockBaseUnit ?? 0);
      final minSt = _parseNum(cell(row, cMin), existing?.minStockAlert ?? 5);
      final maxSt = _parseNum(cell(row, cMax), existing?.maxStockTarget ?? 50);
      final typeRaw = cell(row, cType).toUpperCase();
      final artType = (typeRaw == 'WEIGHED' || typeRaw == 'SERVICE')
          ? typeRaw
          : (existing?.articleType ?? 'STANDARD');
      final unit = cell(row, cUnit).isNotEmpty
          ? cell(row, cUnit)
          : (artType == 'WEIGHED' ? 'kg' : (existing?.baseUnit ?? 'pcs'));

      if (existing != null) {
        final updatedArt = existing.copyWith(
          nameFr: nameFr,
          nameAr: cell(row, cNameAr).isNotEmpty
              ? cell(row, cNameAr)
              : existing.nameAr,
          primaryBarcode: ean.isNotEmpty ? ean : existing.primaryBarcode,
          pluCode: cell(row, cPlu).isNotEmpty
              ? cell(row, cPlu)
              : existing.pluCode,
          articleType: artType,
          baseUnit: unit,
          rayonId: rayonId ?? existing.rayonId,
          familleId: familleId ?? existing.familleId,
          brandId: brandId ?? existing.brandId,
          purchasePriceHtMru: buyHt,
          pmpCostMru: pmpHt > 0 ? pmpHt : buyHt,
          vatPercent: vat,
          retailPriceMru: retail,
          semiWholesalePriceMru: semi,
          wholesalePriceMru: whole,
          currentStockBaseUnit: stock,
          minStockAlert: minSt,
          maxStockTarget: maxSt,
          aisleLocation: cell(row, cAisle).isNotEmpty
              ? cell(row, cAisle)
              : existing.aisleLocation,
        );
        batchToUpsert.add(updatedArt);
        articleBySku[updatedArt.sku.toLowerCase()] = updatedArt;
        if (updatedArt.primaryBarcode.trim().isNotEmpty) {
          articleByEan[updatedArt.primaryBarcode.trim()] = updatedArt;
        }
        updated++;
      } else {
        String newSku;
        if (skuRaw.isNotEmpty) {
          newSku = skuRaw;
        } else {
          maxSkuSeq++;
          newSku = 'ART-${maxSkuSeq.toString().padLeft(6, '0')}';
        }
        final createdArt = MarketArticle(
          id: 'mkt-csv-$nowMicros-$i',
          sku: newSku,
          nameFr: nameFr,
          nameAr: cell(row, cNameAr),
          shortTicketLabel:
              nameFr.length > 22 ? nameFr.substring(0, 22) : nameFr,
          rayonId: rayonId,
          familleId: familleId,
          brandId: brandId,
          articleType: artType,
          primaryBarcode: ean,
          pluCode: cell(row, cPlu),
          baseUnit: unit,
          purchasePriceHtMru: buyHt,
          pmpCostMru: pmpHt > 0 ? pmpHt : buyHt,
          vatPercent: vat,
          retailPriceMru: retail,
          semiWholesalePriceMru: semi,
          wholesalePriceMru: whole,
          currentStockBaseUnit: stock,
          minStockAlert: minSt,
          maxStockTarget: maxSt,
          aisleLocation: cell(row, cAisle),
        );
        batchToUpsert.add(createdArt);
        articleBySku[createdArt.sku.toLowerCase()] = createdArt;
        if (createdArt.primaryBarcode.trim().isNotEmpty) {
          articleByEan[createdArt.primaryBarcode.trim()] = createdArt;
        }
        created++;
      }
    }

    if (batchToUpsert.isNotEmpty) {
      mkt.bulkUpsertArticles(batchToUpsert);
    }
    return (
      created: created,
      updated: updated,
      skipped: skipped,
      errors: errors,
    );
  }

  /// Computes Min/Max automatic replenishment suggestions sorted by urgency.
  static List<
      ({
        MarketArticle article,
        double suggestedQtyBase,
        double estimatedCostHtMru,
        String supplierName,
        String urgency, // 'RUPTURE' | 'CRITIQUE' | 'REASSORT'
      })> computeReplenishmentSuggestions(
    MarketStore mkt, {
    bool includeBelowMax = false,
  }) {
    final list = <({
      MarketArticle article,
      double suggestedQtyBase,
      double estimatedCostHtMru,
      String supplierName,
      String urgency,
    })>[];

    for (final a in mkt.articles) {
      if (!a.trackStock || a.status == 'BLOCKED') continue;
      final isRupture = a.currentStockBaseUnit <= 0.001;
      final isLow = a.currentStockBaseUnit <= a.minStockAlert;
      final target = a.maxStockTarget > a.minStockAlert
          ? a.maxStockTarget
          : (a.minStockAlert * 3).clamp(10.0, 10000.0);
      final isBelowMax = a.currentStockBaseUnit < target - 0.5;

      if (!isLow && !(includeBelowMax && isBelowMax)) continue;

      final needed = (target - a.currentStockBaseUnit).ceilToDouble();
      final qty = needed < 1 ? 1.0 : needed;
      final cost = qty * a.effectiveCostMru;
      final sup = a.suppliers.isNotEmpty &&
              a.suppliers.first.supplierName.trim().isNotEmpty
          ? a.suppliers.first.supplierName.trim()
          : 'Fournisseur Principal';
      final urgency =
          isRupture ? 'RUPTURE' : (isLow ? 'CRITIQUE' : 'REASSORT');

      list.add((
        article: a,
        suggestedQtyBase: qty,
        estimatedCostHtMru: cost,
        supplierName: sup,
        urgency: urgency,
      ));
    }

    int rank(String u) => u == 'RUPTURE' ? 0 : (u == 'CRITIQUE' ? 1 : 2);
    list.sort((a, b) {
      final r = rank(a.urgency).compareTo(rank(b.urgency));
      if (r != 0) return r;
      return b.estimatedCostHtMru.compareTo(a.estimatedCostHtMru);
    });
    return list;
  }

  static String _escHtml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// Generates a clean A4 Supplier Purchase Order (Bon de Commande Fournisseur BC).
  static String buildPurchaseOrderHtml({
    required String poNumber,
    required String storeName,
    required String supplierName,
    required List<({MarketArticle article, double qtyBase})> lines,
  }) {
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    double totalHt = 0;
    final rows = StringBuffer();
    for (int i = 0; i < lines.length; i++) {
      final a = lines[i].article;
      final q = lines[i].qtyBase;
      final unitCost = a.effectiveCostMru;
      final lineTotal = q * unitCost;
      totalHt += lineTotal;
      rows.write('''
<tr>
  <td>${i + 1}</td>
  <td><b>${_escHtml(a.sku)}</b><br><small>${_escHtml(a.primaryBarcode)}</small></td>
  <td>${_escHtml(a.nameFr)}</td>
  <td style="text-align:center">${q.toStringAsFixed(q % 1 == 0 ? 0 : 1)} ${_escHtml(a.baseUnit)}</td>
  <td style="text-align:right">${unitCost.toStringAsFixed(1)} MRU</td>
  <td style="text-align:right"><b>${lineTotal.toStringAsFixed(0)} MRU</b></td>
</tr>
''');
    }

    return '''
<style>
  body { font-family: Arial, sans-serif; color: #0f172a; padding: 18px; }
  .hdr { display:flex; justify-content:space-between; border-bottom:3px solid #10b981; padding-bottom:10px; margin-bottom:16px; }
  h1 { margin:0; font-size:20px; color:#0f172a; }
  table { width:100%; border-collapse:collapse; font-size:12px; }
  th { background:#f1f5f9; text-align:left; padding:8px; border-bottom:2px solid #cbd5e1; }
  td { padding:7px 8px; border-bottom:1px solid #e2e8f0; }
  .tot { margin-top:16px; text-align:right; font-size:16px; font-weight:900; color:#059669; }
</style>
<div class="hdr">
  <div>
    <h1>BON DE COMMANDE FOURNISSEUR · ${_escHtml(poNumber)}</h1>
    <div>Émetteur : <b>${_escHtml(storeName)}</b> · Date : $dateStr</div>
  </div>
  <div style="text-align:right">
    <div>Fournisseur : <b>${_escHtml(supplierName)}</b></div>
    <div>Généré par Réassort Auto Min/Max · Full·Tek Market</div>
  </div>
</div>
<table>
  <thead>
    <tr>
      <th>#</th><th>SKU / EAN</th><th>Désignation</th><th style="text-align:center">Qté Commandée</th><th style="text-align:right">Coût Est. HT</th><th style="text-align:right">Total HT</th>
    </tr>
  </thead>
  <tbody>$rows</tbody>
</table>
<div class="tot">Total Estimé HT : ${totalHt.toStringAsFixed(0)} MRU</div>
''';
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // IMPORT / EXPORT CLIENTS (411 + SOLDES) & FOURNISSEURS (401) EXCEL CSV
  // ═══════════════════════════════════════════════════════════════════════════

  static const String clientsCsvHeader =
      'COMPTE_411;NOM_CLIENT;TELEPHONE;TYPE_COMPTE;SOLDE_DU_MRU;SOLDE_PREPAYE_MRU;PLAFOND_CREDIT_MRU;DELAI_JOURS;CARTE_VIP';

  static String exportClientsCsv(PosStore store) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(clientsCsvHeader);
    for (final c in store.karniCustomers) {
      buf.writeln([
        _esc(c.accountRef),
        _esc(c.name),
        _esc(c.phone),
        _esc(c.accountType),
        c.balanceDueMru.toStringAsFixed(0),
        c.prepaidBalanceMru.toStringAsFixed(0),
        c.creditLimitMru.toStringAsFixed(0),
        '${c.paymentTermDays}',
        _esc(c.cardCode),
      ].join(';'));
    }
    return buf.toString();
  }

  static String buildClientsTemplateCsv() =>
      '\uFEFF$clientsCsvHeader\n'
      '411001;Mohamed Ould Ahmed;36112233;POSTPAID;12500;0;50000;30;VIP-1001\n'
      '411002;Mariem Mint Sidi;46223344;PREPAID;0;25000;0;0;\n';

  static ({int created, int updated, int skipped, List<String> errors})
      importClientsCsv(PosStore store, String rawCsv) {
    final cleaned = rawCsv.replaceFirst('\uFEFF', '').trim();
    if (cleaned.isEmpty) {
      return (created: 0, updated: 0, skipped: 0, errors: ['CSV Clients vide.']);
    }
    final lines = cleaned
        .split(RegExp(r'\r?\n'))
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: ['Aucune ligne client trouvée sous l’en-tête.']
      );
    }
    final sep = ';'.allMatches(lines.first).length >=
            ','.allMatches(lines.first).length
        ? ';'
        : ',';
    final headers = _parseCsvLine(lines.first, sep)
        .map((h) => h.toUpperCase().trim())
        .toList();
    int col(List<String> aliases) {
      for (final a in aliases) {
        final i = headers.indexOf(a);
        if (i != -1) return i;
      }
      return -1;
    }

    final cRef = col(['COMPTE_411', 'COMPTE', 'REF', 'CODE']);
    final cName = col(['NOM_CLIENT', 'NOM', 'CLIENT', 'NAME']);
    final cPhone = col(['TELEPHONE', 'TEL', 'PHONE']);
    final cType = col(['TYPE_COMPTE', 'TYPE']);
    final cDue = col(['SOLDE_DU_MRU', 'SOLDE_DU', 'SOLDE', 'CREDIT']);
    final cPrepaid = col(['SOLDE_PREPAYE_MRU', 'PREPAYE', 'AVANCE']);
    final cLimit = col(['PLAFOND_CREDIT_MRU', 'PLAFOND', 'LIMIT']);
    final cDays = col(['DELAI_JOURS', 'DELAI']);
    final cVip = col(['CARTE_VIP', 'VIP', 'CARD']);

    if (cName == -1) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: ['Colonne obligatoire NOM_CLIENT (ou NOM) introuvable.']
      );
    }

    String cell(List<String> r, int idx) =>
        (idx >= 0 && idx < r.length) ? r[idx].trim() : '';

    int created = 0, updated = 0, skipped = 0;
    for (int i = 1; i < lines.length; i++) {
      final r = _parseCsvLine(lines[i], sep);
      final name = cell(r, cName);
      if (name.isEmpty) {
        skipped++;
        continue;
      }
      final res = store.upsertImportedKarniCustomer(
        name: name,
        phone: cell(r, cPhone),
        accountRef: cell(r, cRef),
        cardCode: cell(r, cVip),
        accountType: cell(r, cType).isNotEmpty ? cell(r, cType) : 'POSTPAID',
        balanceDueMru: _parseNum(cell(r, cDue), 0),
        prepaidBalanceMru: _parseNum(cell(r, cPrepaid), 0),
        creditLimitMru: _parseNum(cell(r, cLimit), 50000),
        paymentTermDays: _parseNum(cell(r, cDays), 30).round(),
      );
      if (res.created) {
        created++;
      } else {
        updated++;
      }
    }
    return (created: created, updated: updated, skipped: skipped, errors: []);
  }

  static const String suppliersCsvHeader =
      'NOM_FOURNISSEUR;TELEPHONE;CATEGORIE;NIF;ADRESSE;NOTES_SOLDE_401';

  static String exportSuppliersCsv(PosStore store) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(suppliersCsvHeader);
    for (final s in store.restoSuppliers) {
      buf.writeln([
        _esc(s.name),
        _esc(s.phone),
        _esc(s.category),
        _esc(s.nif),
        _esc(s.address),
        _esc(s.notes),
      ].join(';'));
    }
    return buf.toString();
  }

  static String buildSuppliersTemplateCsv() =>
      '\uFEFF$suppliersCsvHeader\n'
      'MauriGrossiste Import;45250011;Boissons & Épicerie;NIF-0019283;Tevragh Zeina Nouakchott;Solde initial 401: 85000 MRU\n'
      'Top Lait Distribution;45259988;Produits Laitiers;NIF-0044112;Zone Industrielle;Livraison 48h\n';

  static ({int created, int updated, int skipped, List<String> errors})
      importSuppliersCsv(PosStore store, String rawCsv) {
    final cleaned = rawCsv.replaceFirst('\uFEFF', '').trim();
    if (cleaned.isEmpty) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: ['CSV Fournisseurs vide.']
      );
    }
    final lines = cleaned
        .split(RegExp(r'\r?\n'))
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: ['Aucune ligne fournisseur trouvée sous l’en-tête.']
      );
    }
    final sep = ';'.allMatches(lines.first).length >=
            ','.allMatches(lines.first).length
        ? ';'
        : ',';
    final headers = _parseCsvLine(lines.first, sep)
        .map((h) => h.toUpperCase().trim())
        .toList();
    int col(List<String> aliases) {
      for (final a in aliases) {
        final i = headers.indexOf(a);
        if (i != -1) return i;
      }
      return -1;
    }

    final cName = col(['NOM_FOURNISSEUR', 'NOM', 'FOURNISSEUR', 'NAME']);
    final cPhone = col(['TELEPHONE', 'TEL', 'PHONE']);
    final cCat = col(['CATEGORIE', 'CATEGORY', 'RAYON']);
    final cNif = col(['NIF', 'RC', 'TAX_ID']);
    final cAddr = col(['ADRESSE', 'ADDRESS']);
    final cNotes = col(['NOTES_SOLDE_401', 'NOTES', 'SOLDE', 'OBSERVATION']);

    if (cName == -1) {
      return (
        created: 0,
        updated: 0,
        skipped: 0,
        errors: ['Colonne obligatoire NOM_FOURNISSEUR (ou NOM) introuvable.']
      );
    }

    String cell(List<String> r, int idx) =>
        (idx >= 0 && idx < r.length) ? r[idx].trim() : '';

    int created = 0, updated = 0, skipped = 0;
    for (int i = 1; i < lines.length; i++) {
      final r = _parseCsvLine(lines[i], sep);
      final name = cell(r, cName);
      if (name.isEmpty) {
        skipped++;
        continue;
      }
      final res = store.upsertImportedSupplier(
        name: name,
        phone: cell(r, cPhone),
        category: cell(r, cCat),
        nif: cell(r, cNif),
        address: cell(r, cAddr),
        notes: cell(r, cNotes),
      );
      if (res.created) {
        created++;
      } else {
        updated++;
      }
    }
    return (created: created, updated: updated, skipped: skipped, errors: []);
  }
}
