import '../widgets/qr_code_widget.dart';

/// Pure-Dart offline SVG generator for **Code-128B** (100% scannable by USB/BT barcode guns)
/// and deterministic compact **Document QR/Matrix SVG** for all Full·Tek documents
/// (Tickets 80mm, BL, Factures, Devis, Bons de Perte, Reçus de Paiement).
class DocumentBarcodeHelper {
  /// Code-128B bar patterns (11 modules each, values 0..105 + Stop 106 = 13 modules).
  static const List<String> _code128Patterns = [
    '11011001100', '11001101100', '11001100110', '10010011000', '10010001100',
    '10001001100', '10011001000', '10011000100', '10001100100', '11001001000',
    '11001000100', '11000100100', '10110011100', '10011011100', '10011001110',
    '10111001100', '10011101100', '10011100110', '11001110010', '11001011100',
    '11001001110', '11011100100', '11001110100', '11101101110', '11101001100',
    '11100101100', '11100100110', '11101100100', '11100110100', '11100110010',
    '11011011000', '11011000110', '11000110110', '10100011000', '10001011000',
    '10001000110', '10110001000', '10001101000', '10001100010', '11010001000',
    '11000101000', '11000100010', '10110111000', '10110001110', '10001101110',
    '10111011000', '10111000110', '10001110110', '11101110110', '11010001110',
    '11000101110', '11011101000', '11011100010', '11011101110', '11101011000',
    '11101000110', '11100010110', '11101101000', '11101100010', '11100011010',
    '11101111010', '11001000010', '11110001010', '10100110000', '10100001100',
    '10010110000', '10010000110', '10000101100', '10000100110', '10110010000',
    '10110000100', '10011010000', '10011000010', '10000110100', '10000110010',
    '11000010010', '11001010000', '11110111010', '11000010100', '10001111010',
    '10100111100', '10010111100', '10010011110', '10111100100', '10011110100',
    '10011110010', '11110100100', '11110010100', '11110010010', '11011011110',
    '11011110110', '11110110110', '10101111000', '10100011110', '10001011110',
    '10111101000', '10111100010', '11110101000', '11110100010', '10111011110',
    '10111101110', '11101011110', '11110101110', '11010000100', '11010010000',
    '11010011100', '1100011101011',
  ];

  /// Generates a 100% standard scannable **Code-128B** inline SVG for [rawValue].
  static String code128Svg(
    String rawValue, {
    double heightPx = 38,
    double moduleWidth = 1.4,
    bool showLabel = true,
  }) {
    final clean = rawValue
        .trim()
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '')
        .toUpperCase();
    if (clean.isEmpty) return '';

    final codes = <int>[104]; // Start Code B
    int checksum = 104;
    for (int i = 0; i < clean.length; i++) {
      final v = (clean.codeUnitAt(i) - 32).clamp(0, 94);
      codes.add(v);
      checksum += v * (i + 1);
    }
    codes.add(checksum % 103);
    codes.add(106); // Stop

    final bits = StringBuffer('0000000000'); // Quiet zone left (10 modules)
    for (final c in codes) {
      bits.write(_code128Patterns[c]);
    }
    bits.write('0000000000'); // Quiet zone right

    final bitStr = bits.toString();
    final totalW = bitStr.length * moduleWidth;
    final rects = StringBuffer();
    int i = 0;
    while (i < bitStr.length) {
      if (bitStr[i] == '1') {
        int start = i;
        while (i < bitStr.length && bitStr[i] == '1') {
          i++;
        }
        final x = (start * moduleWidth).toStringAsFixed(2);
        final w = ((i - start) * moduleWidth).toStringAsFixed(2);
        rects.write('<rect x="$x" y="0" width="$w" height="$heightPx" fill="#0f172a"/>');
      } else {
        i++;
      }
    }

    final totalH = showLabel ? heightPx + 14 : heightPx;
    return '''<svg xmlns="http://www.w3.org/2000/svg" width="${totalW.toStringAsFixed(0)}" height="${totalH.toStringAsFixed(0)}" viewBox="0 0 ${totalW.toStringAsFixed(1)} ${totalH.toStringAsFixed(1)}" style="max-width:100%;height:auto;display:block;">
<rect width="100%" height="100%" fill="#ffffff"/>
$rects
${showLabel ? '<text x="${(totalW / 2).toStringAsFixed(1)}" y="${(heightPx + 11).toStringAsFixed(1)}" text-anchor="middle" font-family="Consolas,monospace" font-size="10.5" font-weight="700" fill="#0f172a">$clean</text>' : ''}
</svg>''';
  }

  /// Generates a real ISO/IEC 18004 scannable QR Code SVG (100% offline, zero network call).
  static String documentQrBadgeSvg(String payload, {int sizePx = 88}) {
    final cleanPayload = payload.trim().isEmpty ? 'FULLTEK-TICKET' : payload.trim();
    try {
      return QrCodeEncoder.encode(cleanPayload).toSvg(
        pixelSize: sizePx,
        quietZone: 2,
      );
    } catch (_) {
      return QrCodeEncoder.encode('FULLTEK').toSvg(
        pixelSize: sizePx,
        quietZone: 2,
      );
    }
  }

  /// Global flags synced with MarketStore so stores can hide Barcode and/or QR on A4 Factures / BL / Devis / Reçus.
  static bool globalShowBarcodeOnDocs = true;
  static bool globalShowQrOnDocs = true;

  /// Complete scannable header/footer strip (Code-128B + QR badge) for A4 documents (BL, Factures, Devis, BPP).
  /// Respects [globalShowBarcodeOnDocs] & [globalShowQrOnDocs] (returns empty string when both are disabled).
  static String buildA4DocumentBarcodeStrip({
    required String docNumber,
    required String docType,
    required String storeName,
    double? totalMru,
    bool? showBarcode,
    bool? showQr,
  }) {
    final useBarcode = showBarcode ?? globalShowBarcodeOnDocs;
    final useQr = showQr ?? globalShowQrOnDocs;
    if (!useBarcode && !useQr) return '';

    final cleanNo = docNumber.trim().toUpperCase();
    final qrPayload =
        'FULLTEK|$docType|$cleanNo|$storeName|${totalMru != null ? totalMru.toStringAsFixed(0) : ''}';
    final bar = useBarcode
        ? code128Svg(cleanNo, heightPx: 34, moduleWidth: 1.35)
        : '';
    final qr = useQr ? documentQrBadgeSvg(qrPayload, sizePx: 54) : '';
    return '''
<div style="display:flex;justify-content:space-between;align-items:center;gap:12px;margin-top:14px;padding:8px 12px;background:#f8fafc;border:1px solid #cbd5e1;border-radius:8px;">
  <div style="display:flex;align-items:center;gap:10px;">
    $qr
    <div>
      <div style="font-size:10.5px;font-weight:800;color:#475569;text-transform:uppercase;letter-spacing:0.4px;">Identification Document · Réf. N°</div>
      <div style="font-size:13px;font-weight:900;color:#0f172a;">$cleanNo</div>
      <div style="font-size:10px;color:#64748b;">Référence unique vérifiable en caisse / back-office</div>
    </div>
  </div>
  ${useBarcode ? '<div>$bar</div>' : ''}
</div>''';
  }
}
