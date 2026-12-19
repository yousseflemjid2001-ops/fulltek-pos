import '../models/market_models.dart';

/// Pure-Dart service for Full·Tek Market M3:
/// 1. Standards-compliant ISO/IEC 15420 EAN-13 SVG barcode generator (scannable by laser/2D scanners)
/// 2. Printable Shelf / Gondola Labels (A4 21-up 70×38mm, Thermal 58×40mm, A4 Promo)
/// 3. Scale PLU Export CSV/TXT for Dibal (DFS), Rongta (RLS1000/1100), and Aclas (LS2/LS2X)
class MarketLabelScaleService {
  // ISO/IEC 15420 EAN-13 encoding tables
  static const List<String> _lCodes = [
    '0001101',
    '0011001',
    '0010011',
    '0111101',
    '0100011',
    '0110001',
    '0101111',
    '0111011',
    '0110111',
    '0001011',
  ];

  static const List<String> _gCodes = [
    '0100111',
    '0110011',
    '0011011',
    '0100001',
    '0011101',
    '0111001',
    '0000101',
    '0010001',
    '0001001',
    '0010111',
  ];

  static const List<String> _rCodes = [
    '1110010',
    '1100110',
    '1101100',
    '1000010',
    '1011100',
    '1001110',
    '1010000',
    '1000100',
    '1001000',
    '1110100',
  ];

  static const List<String> _firstDigitParity = [
    'LLLLLL',
    'LLGLGG',
    'LLGGLG',
    'LLGGGL',
    'LGLLGG',
    'LGGLLG',
    'LGGGLL',
    'LGLGLG',
    'LGLGGL',
    'LGGLGL',
  ];

  /// Computes the standard EAN-13 check digit for a 12-digit string.
  static int computeEan13CheckDigit(String digits12) {
    final clean = digits12.replaceAll(RegExp(r'\D'), '').padLeft(12, '0');
    int sum = 0;
    for (int i = 0; i < 12; i++) {
      final d = int.parse(clean[i]);
      sum += (i % 2 == 0) ? d : d * 3;
    }
    return (10 - (sum % 10)) % 10;
  }

  /// Normalizes any numeric barcode into a valid 13-digit EAN-13 string (with valid checksum).
  static String normalizeToEan13(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 13) {
      final expected = computeEan13CheckDigit(digits.substring(0, 12));
      return '${digits.substring(0, 12)}$expected';
    }
    if (digits.length == 12) {
      return '$digits${computeEan13CheckDigit(digits)}';
    }
    final body = digits.length > 12
        ? digits.substring(0, 12)
        : '29${digits.padLeft(10, '0')}';
    return '$body${computeEan13CheckDigit(body)}';
  }

  /// Returns the 95-module binary pattern for a 13-digit EAN-13 barcode.
  static String encodeEan13Bits(String rawCode) {
    final ean = normalizeToEan13(rawCode);
    final first = int.parse(ean[0]);
    final parity = _firstDigitParity[first];
    final buf = StringBuffer('101'); // Start guard
    for (int i = 1; i <= 6; i++) {
      final d = int.parse(ean[i]);
      buf.write(parity[i - 1] == 'L' ? _lCodes[d] : _gCodes[d]);
    }
    buf.write('01010'); // Center guard
    for (int i = 7; i <= 12; i++) {
      final d = int.parse(ean[i]);
      buf.write(_rCodes[d]);
    }
    buf.write('101'); // End guard
    return buf.toString(); // Always 95 modules
  }

  /// Generates a crisp, scanner-ready inline SVG for an EAN-13 barcode.
  static String buildEan13Svg(
    String rawCode, {
    double width = 170,
    double height = 52,
  }) {
    final ean = normalizeToEan13(rawCode);
    final bits = encodeEan13Bits(ean);
    const quietLeft = 9;
    const totalModules = 95 + quietLeft + 7; // 111
    final moduleW = width / totalModules;
    final barH = height - 13;
    final guardH = height - 8;

    final rects = StringBuffer();
    for (int i = 0; i < bits.length; i++) {
      if (bits[i] == '1') {
        final isGuard =
            i < 3 || (i >= 45 && i < 50) || i >= 92;
        final x = ((quietLeft + i) * moduleW).toStringAsFixed(2);
        final w = (moduleW + 0.05).toStringAsFixed(2);
        final h = (isGuard ? guardH : barH).toStringAsFixed(1);
        rects.write('<rect x="$x" y="1" width="$w" height="$h" fill="#000"/>');
      }
    }

    final yTxt = (height - 1.5).toStringAsFixed(1);
    final x0 = (1.5 * moduleW).toStringAsFixed(1);
    final xLeft = ((quietLeft + 24) * moduleW).toStringAsFixed(1);
    final xRight = ((quietLeft + 71) * moduleW).toStringAsFixed(1);

    return '<svg xmlns="http://www.w3.org/2000/svg" width="${width.toStringAsFixed(0)}" height="${height.toStringAsFixed(0)}" viewBox="0 0 ${width.toStringAsFixed(0)} ${height.toStringAsFixed(0)}">'
        '<rect width="100%" height="100%" fill="#fff"/>'
        '$rects'
        '<text x="$x0" y="$yTxt" font-family="monospace" font-size="10.5" font-weight="700" fill="#000">${ean[0]}</text>'
        '<text x="$xLeft" y="$yTxt" text-anchor="middle" font-family="monospace" font-size="10.5" font-weight="700" fill="#000">${ean.substring(1, 7)}</text>'
        '<text x="$xRight" y="$yTxt" text-anchor="middle" font-family="monospace" font-size="10.5" font-weight="700" fill="#000">${ean.substring(7, 13)}</text>'
        '</svg>';
  }

  /// Formats a PLU code cleanly for display & export without leading zeros (e.g. '00001' -> '1').
  static String formatPluNumber(String rawPlu, {int fallbackIndex = 1}) {
    final digits = rawPlu.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return fallbackIndex.toString();
    final parsed = int.tryParse(digits);
    return parsed != null && parsed > 0 ? parsed.toString() : fallbackIndex.toString();
  }

  /// Generates a valid 13-digit weighing scale barcode (Dibal/Rongta/Aclas):
  /// Format: PP (2 digits, e.g. 22) + PLU (5 digits) + GRAMS (5 digits) + CHECK (1 digit)
  static String generateSampleScaleBarcode({
    required String pluCode,
    required double weightKg,
    int prefix = 22,
  }) {
    final p = prefix.clamp(20, 29).toString().padLeft(2, '0');
    final cleanPlu =
        pluCode.replaceAll(RegExp(r'\D'), '').padLeft(5, '0');
    final plu5 = cleanPlu.length > 5
        ? cleanPlu.substring(cleanPlu.length - 5)
        : cleanPlu;
    final grams = (weightKg * 1000).round().clamp(1, 99999);
    final val5 = grams.toString().padLeft(5, '0');
    final body12 = '$p$plu5$val5';
    final check = computeEan13CheckDigit(body12);
    return '$body12$check';
  }

  static String _escHtml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _escCsv(String s) {
    final clean = s.replaceAll('\n', ' ').replaceAll('\r', ' ').trim();
    if (clean.contains(',') || clean.contains(';') || clean.contains('"')) {
      return '"${clean.replaceAll('"', '""')}"';
    }
    return clean;
  }

  /// Generates a complete printable HTML sheet of Gondola / Thermal / Promo / Internal Barcode Labels.
  /// [format]:
  /// - 'A4_GONDOLA'     : Planche A4 Gondoles Standard (3×8 = 24 étiquettes 70×37mm)
  /// - 'A4_PROMO'       : Planche A4 Promo Prix Barré (Jaune/Rouge)
  /// - 'A4_STICKERS_40' : Planche A4 Autocollants Code-Barres (4×10 = 40 étiquettes)
  /// - 'THERMAL_40X30'  : Thermique Autocollant 40×30mm
  /// - 'THERMAL_50X30'  : Thermique Autocollant 50×30mm
  /// - 'THERMAL_58X40'  : Thermique 58×40mm
  /// - 'THERMAL_60X40'  : Thermique 60×40mm
  static String buildShelfLabelsHtml({
    required List<
            ({MarketArticle article, int copies, double? promoPriceMru})>
        items,
    required String format,
    required String storeName,
    String Function(MarketArticle)? rayonResolver,
    DateTime? Function(MarketArticle)? expiryResolver,
    String? Function(MarketArticle)? promoEndDateResolver,
    bool showPrice = true,
    bool showDlc = true,
    bool includePackagings = false,
  }) {
    final isThermal40 = format == 'THERMAL_40X30';
    final isThermal50 = format == 'THERMAL_50X30';
    final isThermal58 = format == 'THERMAL_58X40';
    final isThermal60 = format == 'THERMAL_60X40';
    final isThermal = isThermal40 || isThermal50 || isThermal58 || isThermal60;
    final isSticker40 = format == 'A4_STICKERS_40';
    final isCompactSticker = isThermal40 || isThermal50 || isSticker40;
    final isPromo = format == 'A4_PROMO';
    final now = DateTime.now();
    final printDateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    final cards = StringBuffer();

    String fmtDlc(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

    void writeCard({
      required String nameFr,
      required String nameAr,
      required String sku,
      required String aisle,
      required String rayon,
      required String unitLabel,
      required double vatPct,
      required String pluCode,
      required String rawCode,
      required double regularPrice,
      required double? promoPrice,
      required String? promoEndStr,
      required DateTime? dlc,
      required int copies,
      String packBadge = '',
    }) {
      final svgW = isThermal40
          ? 122.0
          : (isThermal50 || isSticker40 ? 142.0 : (isThermal ? 158.0 : 168.0));
      final svgH = isThermal40
          ? 34.0
          : (isThermal50 || isSticker40 ? 38.0 : (isThermal ? 42.0 : 44.0));
      final svg = buildEan13Svg(rawCode, width: svgW, height: svgH);
      final hasPromo = isPromo &&
          promoPrice != null &&
          promoPrice > 0 &&
          promoPrice < regularPrice;
      final displayPrice = hasPromo ? promoPrice : regularPrice;
      final pctOff = hasPromo && regularPrice > 0
          ? (((regularPrice - displayPrice) / regularPrice) * 100).round()
          : 0;
      final savedMru = hasPromo ? (regularPrice - displayPrice) : 0.0;
      final dlcStr = (showDlc && dlc != null) ? 'DLC: ${fmtDlc(dlc)}' : '';

      for (int c = 0; c < copies.clamp(1, 200); c++) {
        if (isCompactSticker) {
          cards.write('''
<div class="lbl sticker">
  <div class="top-row">
    <span class="store">${_escHtml(storeName)}</span>
    ${packBadge.isNotEmpty ? '<span class="pk-tag">${_escHtml(packBadge)}</span>' : '<span class="sku">${_escHtml(sku)}</span>'}
  </div>
  <div class="name">${_escHtml(nameFr)}${nameAr.trim().isNotEmpty ? ' · <span dir="rtl">${_escHtml(nameAr)}</span>' : ''}</div>
  <div class="bc">$svg</div>
  <div class="st-foot">
    <span>${dlcStr.isNotEmpty ? _escHtml(dlcStr) : _escHtml(unitLabel)}</span>
    ${showPrice ? '<span class="st-price">${displayPrice.toStringAsFixed(0)} MRU</span>' : '<span>${_escHtml(sku)}</span>'}
  </div>
</div>
''');
        } else {
          cards.write('''
<div class="lbl ${isPromo ? 'promo' : ''}">
  <div class="top-row ${isPromo ? 'promo-bar' : ''}">
    <span class="store">${isPromo ? '🔥 OFFRE PROMO' : _escHtml(storeName)}</span>
    <span class="sku">${isPromo && (promoEndStr ?? '').isNotEmpty ? 'JUSQU’AU ${_escHtml(promoEndStr!)}' : _escHtml(printDateStr)}</span>
  </div>
  <div class="name">${_escHtml(nameFr)}${packBadge.isNotEmpty ? ' <span class="pk-tag">${_escHtml(packBadge)}</span>' : ''}</div>
  ${nameAr.trim().isNotEmpty ? '<div class="name-ar" dir="rtl">${_escHtml(nameAr)}</div>' : ''}
  <div class="mid-row">
    <div class="meta">
      ${rayon.isNotEmpty ? '<div class="rayon">${_escHtml(rayon)}</div>' : ''}
      <div class="unit">${_escHtml(sku)} · ${_escHtml(unitLabel)}${aisle.isNotEmpty ? ' · ${_escHtml(aisle)}' : ''}</div>
      ${dlcStr.isNotEmpty ? '<div class="dlc">${_escHtml(dlcStr)}</div>' : (pluCode.isNotEmpty ? '<div class="plu">PLU Balance : ${_escHtml(pluCode)}</div>' : '<div class="unit">TVA ${vatPct.toStringAsFixed(0)}%</div>')}
    </div>
    ${showPrice ? '''
    <div class="price-box">
      ${hasPromo ? '<div class="old-price">${regularPrice.toStringAsFixed(0)} MRU <span class="badge">-$pctOff%</span></div><div class="saved">-${savedMru.toStringAsFixed(0)} MRU</div>' : (isPromo ? '<div class="badge">PROMO</div>' : '')}
      <div class="price">${displayPrice.toStringAsFixed(0)} <span>MRU</span></div>
    </div>''' : ''}
  </div>
  <div class="bc">$svg</div>
</div>
''');
        }
      }
    }

    for (final entry in items) {
      final a = entry.article;
      final copies = entry.copies.clamp(1, 200);
      final rawCode = a.primaryBarcode.trim().isNotEmpty
          ? a.primaryBarcode.trim()
          : (a.pluCode.trim().isNotEmpty
              ? generateSampleScaleBarcode(pluCode: a.pluCode, weightKg: 1.0)
              : a.sku);
      final rayon = rayonResolver?.call(a) ?? '';
      final dlc = expiryResolver?.call(a) ?? a.defaultExpiryDate;
      final promoEnd = promoEndDateResolver?.call(a);

      writeCard(
        nameFr: a.nameFr,
        nameAr: a.nameAr,
        sku: a.sku,
        aisle: a.aisleLocation,
        rayon: rayon,
        unitLabel: 'Unité : ${a.baseUnit}',
        vatPct: a.vatPercent,
        pluCode: a.pluCode,
        rawCode: rawCode,
        regularPrice: a.retailPriceMru,
        promoPrice: entry.promoPriceMru,
        promoEndStr: promoEnd,
        dlc: dlc,
        copies: copies,
      );

      if (includePackagings && a.packagings.isNotEmpty) {
        for (final pk in a.packagings) {
          final pkCode = pk.barcode.trim().isNotEmpty ? pk.barcode.trim() : rawCode;
          writeCard(
            nameFr: '${a.nameFr} (${pk.label})',
            nameAr: pk.labelAr.trim().isNotEmpty ? pk.labelAr : a.nameAr,
            sku: a.sku,
            aisle: a.aisleLocation,
            rayon: rayon,
            unitLabel: '×${pk.conversionFactor.toStringAsFixed(0)} ${a.baseUnit}',
            vatPct: a.vatPercent,
            pluCode: '',
            rawCode: pkCode,
            regularPrice: pk.sellingPriceMru,
            promoPrice: null,
            promoEndStr: null,
            dlc: dlc,
            copies: 1,
            packBadge: 'CARTON ×${pk.conversionFactor.toStringAsFixed(0)}',
          );
        }
      }
    }

    final pageCss = isThermal40
        ? '''
@page { size: 40mm 30mm; margin: 0.8mm; }
body { margin: 0; padding: 0; font-family: Arial, sans-serif; }
.grid { display: block; }
.lbl.sticker { width: 38mm; height: 28mm; box-sizing: border-box; border: 0.3mm solid #111; border-radius: 1.5mm; padding: 1mm 1.5mm; page-break-after: always; display: flex; flex-direction: column; justify-content: space-between; overflow: hidden; }
.name { font-size: 7pt; font-weight: 800; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; text-align: center; }
.st-foot { display: flex; justify-content: space-between; align-items: center; font-size: 6.5pt; font-weight: 700; border-top: 0.2mm dashed #64748b; padding-top: 0.5mm; }
.st-price { font-size: 8.5pt; font-weight: 900; color: #000; }
'''
        : isThermal50
            ? '''
@page { size: 50mm 30mm; margin: 0.8mm; }
body { margin: 0; padding: 0; font-family: Arial, sans-serif; }
.grid { display: block; }
.lbl.sticker { width: 48mm; height: 28mm; box-sizing: border-box; border: 0.35mm solid #111; border-radius: 1.5mm; padding: 1mm 1.8mm; page-break-after: always; display: flex; flex-direction: column; justify-content: space-between; overflow: hidden; }
.name { font-size: 7.8pt; font-weight: 800; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; text-align: center; }
.st-foot { display: flex; justify-content: space-between; align-items: center; font-size: 7pt; font-weight: 700; border-top: 0.25mm dashed #64748b; padding-top: 0.6mm; }
.st-price { font-size: 9.5pt; font-weight: 900; color: #000; }
'''
            : (isThermal58 || isThermal60)
                ? '''
@page { size: ${isThermal60 ? '60mm' : '58mm'} 40mm; margin: 1mm; }
body { margin: 0; padding: 0; font-family: Arial, sans-serif; }
.grid { display: block; }
.lbl { width: ${isThermal60 ? '57mm' : '55mm'}; height: 37mm; box-sizing: border-box; border: 0.4mm solid #111; border-radius: 2mm; padding: 1.5mm 2mm; page-break-after: always; display: flex; flex-direction: column; justify-content: space-between; overflow: hidden; }
.name { font-size: 9pt; font-weight: 800; line-height: 1.1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.name-ar { font-size: 8pt; color: #333; line-height: 1.05; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.price { font-size: 16pt; font-weight: 900; color: #000; }
.price span { font-size: 8pt; font-weight: 700; }
'''
                : isSticker40
                    ? '''
@page { size: A4 portrait; margin: 6mm; }
body { margin: 0; padding: 0; font-family: Arial, Helvetica, sans-serif; background: #fff; color: #0f172a; }
.grid { display: grid; grid-template-columns: repeat(4, 1fr); gap: 2.5mm; }
.lbl.sticker { box-sizing: border-box; border: 0.8px solid #94a3b8; border-radius: 4px; padding: 3px 5px; height: 26mm; display: flex; flex-direction: column; justify-content: space-between; break-inside: avoid; overflow: hidden; }
.name { font-size: 7.5pt; font-weight: 800; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; text-align: center; }
.st-foot { display: flex; justify-content: space-between; align-items: center; font-size: 6.8pt; font-weight: 700; border-top: 1px dashed #cbd5e1; padding-top: 2px; }
.st-price { font-size: 8.8pt; font-weight: 900; color: #059669; }
'''
                    : '''
@page { size: A4 portrait; margin: 7mm; }
body { margin: 0; padding: 0; font-family: Arial, Helvetica, sans-serif; background: #fff; color: #0f172a; }
.grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 3.5mm; }
.lbl { box-sizing: border-box; border: 1.5px solid #0f172a; border-radius: 5px; padding: 5px 7px; height: 37mm; display: flex; flex-direction: column; justify-content: space-between; break-inside: avoid; overflow: hidden; }
.lbl.promo { border: 2px solid #dc2626; background: #fef9c3; }
.name { font-size: 9.8pt; font-weight: 900; line-height: 1.12; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.name-ar { font-size: 8.8pt; color: #334155; line-height: 1.08; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.price { font-size: 18pt; font-weight: 900; color: #0f172a; line-height: 1; }
.lbl.promo .price { color: #dc2626; }
.price span { font-size: 8.5pt; font-weight: 800; }
''';

    return '''
<style>
$pageCss
.top-row { display: flex; justify-content: space-between; font-size: 6.8pt; color: #475569; font-weight: 800; }
.top-row.promo-bar { background: #dc2626; color: #fff; margin: -5px -7px 2px -7px; padding: 2.5px 7px; font-size: 7.2pt; }
.pk-tag { background: #0ea5e9; color: #fff; font-size: 6.2pt; font-weight: 900; padding: 1px 4px; border-radius: 3px; }
.mid-row { display: flex; justify-content: space-between; align-items: flex-end; gap: 4px; }
.meta { font-size: 6.8pt; color: #475569; line-height: 1.2; }
.plu { font-weight: 800; color: #0369a1; }
.dlc { font-weight: 800; color: #b45309; }
.price-box { text-align: right; }
.old-price { font-size: 8pt; text-decoration: line-through; color: #64748b; font-weight: 700; }
.saved { font-size: 6.8pt; font-weight: 900; color: #dc2626; }
.badge { display: inline-block; background: #dc2626; color: #fff; font-size: 7pt; font-weight: 900; padding: 1px 4px; border-radius: 3px; text-decoration: none; }
.bc { text-align: center; line-height: 0; }
</style>
<div class="grid">$cards</div>
''';
  }

  /// Exports weighed / PLU articles into native CSV ready for:
  /// - 'DIBAL'  : Dibal DFS / D-900 / M-500 / G-300 / Mistral / Wind (semicolon CSV)
  /// - 'RONGTA' : Rongta RLS1000 / RLS1100 (comma CSV)
  /// - 'ACLAS'  : Aclas LS2 / LS2X / TM-A (comma CSV)
  static String exportScalePluCsv({
    required List<MarketArticle> articles,
    required String scaleBrand,
    int barcodePrefix = 22,
  }) {
    final prefix = barcodePrefix.clamp(20, 29);
    final weighed = articles
        .where((a) => a.isWeighed || a.pluCode.trim().isNotEmpty)
        .toList();
    final buf = StringBuffer();

    switch (scaleBrand.toUpperCase()) {
      case 'RONGTA':
        buf.writeln(
            'Hotkey,Name,LFCode,Code,BarcodeType,UnitPrice,WeightUnit,DeptNo,Tare,ShelfTime');
        for (int i = 0; i < weighed.length; i++) {
          final a = weighed[i];
          final plu = formatPluNumber(a.pluCode, fallbackIndex: i + 1);
          final weightUnit = a.isWeighed ? 4 : 0; // 4=kg, 0=pcs in Rongta RLS
          final name = a.shortTicketLabel.trim().isNotEmpty
              ? a.shortTicketLabel.trim()
              : a.nameFr.trim();
          buf.writeln(
              '${i + 1},${_escCsv(name)},$plu,$plu,$prefix,${a.retailPriceMru.toStringAsFixed(2)},$weightUnit,1,0,${a.expiryAlertDays}');
        }
        break;

      case 'ACLAS':
        buf.writeln(
            'PLU,ItemCode,Name,UnitPrice,Unit,Flag,ExpiryDays,LabelFormat');
        for (int i = 0; i < weighed.length; i++) {
          final a = weighed[i];
          final plu = formatPluNumber(a.pluCode, fallbackIndex: i + 1);
          final unit = a.isWeighed ? 'kg' : 'pcs';
          final name = a.shortTicketLabel.trim().isNotEmpty
              ? a.shortTicketLabel.trim()
              : a.nameFr.trim();
          buf.writeln(
              '$plu,${_escCsv(a.sku)},${_escCsv(name)},${a.retailPriceMru.toStringAsFixed(2)},$unit,$prefix,${a.expiryAlertDays},1');
        }
        break;

      case 'SUPREMA':
        // Suprema / Divon ScaleSetup (export.csv format)
        buf.writeln(
            'PLU;CODE;DESIGNATION;PRIX;UNITE;PREFIXE;DLC_JOURS');
        for (int i = 0; i < weighed.length; i++) {
          final a = weighed[i];
          final plu = formatPluNumber(a.pluCode, fallbackIndex: i + 1);
          final unit = a.isWeighed ? 'KG' : 'U';
          final name = a.shortTicketLabel.trim().isNotEmpty
              ? a.shortTicketLabel.trim()
              : a.nameFr.trim();
          buf.writeln(
              '$plu;${_escCsv(a.sku)};${_escCsv(name)};${a.retailPriceMru.toStringAsFixed(2)};$unit;$prefix;${a.expiryAlertDays}');
        }
        break;

      case 'DIBAL':
      default:
        buf.writeln(
            'PLU;EAN_PREFIX;NAME;PRICE_MRU;UNIT_TYPE;TARE_G;EXPIRY_DAYS;SKU');
        for (int i = 0; i < weighed.length; i++) {
          final a = weighed[i];
          final plu = formatPluNumber(a.pluCode, fallbackIndex: i + 1);
          final unitType = a.isWeighed ? 0 : 1; // 0=Weighed(kg), 1=Unit(pcs)
          final name = a.shortTicketLabel.trim().isNotEmpty
              ? a.shortTicketLabel.trim()
              : a.nameFr.trim();
          buf.writeln(
              '$plu;$prefix;${_escCsv(name)};${a.retailPriceMru.toStringAsFixed(2)};$unitType;0;${a.expiryAlertDays};${_escCsv(a.sku)}');
        }
        break;
    }
    return buf.toString();
  }
}
