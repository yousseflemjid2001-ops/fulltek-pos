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
        : '200${digits.padLeft(9, '0')}';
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

  /// Generates a complete printable HTML sheet of Gondola / Thermal / Promo Shelf Labels.
  /// [format]: 'A4_GONDOLA' | 'THERMAL_58X40' | 'A4_PROMO'
  static String buildShelfLabelsHtml({
    required List<
            ({MarketArticle article, int copies, double? promoPriceMru})>
        items,
    required String format,
    required String storeName,
    String Function(MarketArticle)? rayonResolver,
  }) {
    final isThermal = format == 'THERMAL_58X40';
    final isPromo = format == 'A4_PROMO';
    final cards = StringBuffer();

    for (final entry in items) {
      final a = entry.article;
      final copies = entry.copies.clamp(1, 100);
      final rawCode = a.primaryBarcode.trim().isNotEmpty
          ? a.primaryBarcode.trim()
          : (a.pluCode.trim().isNotEmpty
              ? generateSampleScaleBarcode(pluCode: a.pluCode, weightKg: 1.0)
              : a.sku);
      final svg = buildEan13Svg(
        rawCode,
        width: isThermal ? 155 : 168,
        height: isThermal ? 42 : 46,
      );
      final rayon = rayonResolver?.call(a) ?? '';
      final hasPromo = isPromo &&
          entry.promoPriceMru != null &&
          entry.promoPriceMru! > 0 &&
          entry.promoPriceMru! < a.retailPriceMru;
      final displayPrice = hasPromo ? entry.promoPriceMru! : a.retailPriceMru;
      final pctOff = hasPromo && a.retailPriceMru > 0
          ? (((a.retailPriceMru - displayPrice) / a.retailPriceMru) * 100)
              .round()
          : 0;

      for (int c = 0; c < copies; c++) {
        cards.write('''
<div class="lbl ${isPromo ? 'promo' : ''}">
  <div class="top-row">
    <span class="store">${_escHtml(storeName)}</span>
    <span class="sku">${_escHtml(a.sku)}${a.aisleLocation.isNotEmpty ? ' · ${_escHtml(a.aisleLocation)}' : ''}</span>
  </div>
  <div class="name">${_escHtml(a.nameFr)}</div>
  ${a.nameAr.trim().isNotEmpty ? '<div class="name-ar" dir="rtl">${_escHtml(a.nameAr)}</div>' : ''}
  <div class="mid-row">
    <div class="meta">
      ${rayon.isNotEmpty ? '<div class="rayon">${_escHtml(rayon)}</div>' : ''}
      <div class="unit">Unité : ${_escHtml(a.baseUnit)} · TVA ${a.vatPercent.toStringAsFixed(0)}%</div>
      ${a.pluCode.isNotEmpty ? '<div class="plu">PLU Balance : ${_escHtml(a.pluCode)}</div>' : ''}
    </div>
    <div class="price-box">
      ${hasPromo ? '<div class="old-price">${a.retailPriceMru.toStringAsFixed(0)} MRU <span class="badge">-$pctOff%</span></div>' : (isPromo ? '<div class="badge">PROMO</div>' : '')}
      <div class="price">${displayPrice.toStringAsFixed(0)} <span>MRU</span></div>
    </div>
  </div>
  <div class="bc">$svg</div>
</div>
''');
      }
    }

    final pageCss = isThermal
        ? '''
@page { size: 58mm 40mm; margin: 1mm; }
body { margin: 0; padding: 0; font-family: Arial, sans-serif; }
.grid { display: block; }
.lbl { width: 55mm; height: 37mm; box-sizing: border-box; border: 0.4mm solid #111; border-radius: 2mm; padding: 1.5mm 2mm; page-break-after: always; display: flex; flex-direction: column; justify-content: space-between; overflow: hidden; }
.name { font-size: 9pt; font-weight: 800; line-height: 1.1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.name-ar { font-size: 8pt; color: #333; line-height: 1.05; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.price { font-size: 16pt; font-weight: 900; color: #000; }
.price span { font-size: 8pt; font-weight: 700; }
'''
        : '''
@page { size: A4 portrait; margin: 8mm; }
body { margin: 0; padding: 0; font-family: Arial, Helvetica, sans-serif; background: #fff; color: #0f172a; }
.grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 4mm; }
.lbl { box-sizing: border-box; border: 1px solid #cbd5e1; border-top: 3px solid #10b981; border-radius: 6px; padding: 6px 8px; height: 39mm; display: flex; flex-direction: column; justify-content: space-between; break-inside: avoid; }
.lbl.promo { border: 2px solid #dc2626; border-top: 6px solid #dc2626; background: #fef9c3; }
.name { font-size: 10.5pt; font-weight: 800; line-height: 1.15; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.name-ar { font-size: 9pt; color: #334155; line-height: 1.1; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.price { font-size: 19pt; font-weight: 900; color: #0f172a; line-height: 1; }
.lbl.promo .price { color: #dc2626; }
.price span { font-size: 9pt; font-weight: 800; }
''';

    return '''
<style>
$pageCss
.top-row { display: flex; justify-content: space-between; font-size: 7pt; color: #475569; font-weight: 700; }
.mid-row { display: flex; justify-content: space-between; align-items: flex-end; gap: 4px; }
.meta { font-size: 7pt; color: #475569; line-height: 1.25; }
.plu { font-weight: 800; color: #0369a1; }
.price-box { text-align: right; }
.old-price { font-size: 8.5pt; text-decoration: line-through; color: #64748b; font-weight: 700; }
.badge { display: inline-block; background: #dc2626; color: #fff; font-size: 7.5pt; font-weight: 900; padding: 1px 4px; border-radius: 3px; text-decoration: none; }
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
          final plu = a.pluCode.trim().isNotEmpty
              ? a.pluCode.trim().padLeft(5, '0')
              : (100 + i + 1).toString().padLeft(5, '0');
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
          final plu = a.pluCode.trim().isNotEmpty
              ? a.pluCode.trim().padLeft(5, '0')
              : (100 + i + 1).toString().padLeft(5, '0');
          final unit = a.isWeighed ? 'kg' : 'pcs';
          final name = a.shortTicketLabel.trim().isNotEmpty
              ? a.shortTicketLabel.trim()
              : a.nameFr.trim();
          buf.writeln(
              '$plu,${_escCsv(a.sku)},${_escCsv(name)},${a.retailPriceMru.toStringAsFixed(2)},$unit,$prefix,${a.expiryAlertDays},1');
        }
        break;

      case 'DIBAL':
      default:
        buf.writeln(
            'PLU;EAN_PREFIX;NAME;PRICE_MRU;UNIT_TYPE;TARE_G;EXPIRY_DAYS;SKU');
        for (int i = 0; i < weighed.length; i++) {
          final a = weighed[i];
          final plu = a.pluCode.trim().isNotEmpty
              ? a.pluCode.trim().padLeft(5, '0')
              : (100 + i + 1).toString().padLeft(5, '0');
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
