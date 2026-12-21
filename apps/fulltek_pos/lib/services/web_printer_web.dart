// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:convert';
import 'dart:html' as html;
import 'document_barcode_helper.dart';

bool platformPrint80mm(
  String title,
  String receiptText, {
  String? logoDataUrl,
  String logoPosition = 'center',
  bool isKitchenTicket = false,
  bool includeBarcodeQr = true,
  bool showBarcode = true,
  bool showQr = true,
}) {
  try {
    final escapedTitle = const HtmlEscape().convert(title);
    final escapedBody = const HtmlEscape().convert(receiptText);
    final hasLogo = !isKitchenTicket &&
        logoDataUrl != null &&
        logoDataUrl.trim().startsWith('data:image/');
    final alignCss = logoPosition == 'left'
        ? 'left'
        : (logoPosition == 'right' ? 'right' : 'center');
    final logoBlock = hasLogo
        ? '<div class="logo-wrap" style="text-align:$alignCss;"><img src="$logoDataUrl" alt="Logo" /></div>'
        : '';
    final fontSizeCss = isKitchenTicket ? '12.5px' : '11.5px';
    final fontWeightCss = isKitchenTicket ? '800' : '700';
    final lineHeightCss = isKitchenTicket ? '1.14' : '1.12';
    // Auto Code-128B + QR Code compact sur chaque ticket 80mm (paramétrable séparément ON/OFF)
    final effBar = !isKitchenTicket && includeBarcodeQr && showBarcode;
    final effQr = !isKitchenTicket && includeBarcodeQr && showQr;
    String barcodeBlock = '';
    if (effBar || effQr) {
      final m = RegExp(
        r'(?:[A-Z]{1,6}\d*-\d+|#\d+)',
        caseSensitive: false,
      ).firstMatch('$title\n$receiptText');
      final rawCode = m?.group(0) ??
          RegExp(r'\b\d{4,10}\b').firstMatch('$title\n$receiptText')?.group(0) ??
          'FT-TICKET';
      final docCode = rawCode.replaceAll('#', 'T-').toUpperCase();
      String barHtml = '';
      if (effBar) {
        final barSvg = DocumentBarcodeHelper.code128Svg(
          docCode,
          heightPx: 26,
          moduleWidth: 1.05,
        );
        final barDataUri =
            'data:image/svg+xml;base64,${base64Encode(utf8.encode(barSvg))}';
        barHtml =
            '<div class="bar-box"><img src="$barDataUri" alt="Barcode $docCode" style="max-width:48mm;height:auto;"/></div>';
      }
      String qrHtml = '';
      if (effQr) {
        final qrSvg = DocumentBarcodeHelper.documentQrBadgeSvg(
          'FULLTEK|TICKET|$docCode',
          sizePx: 66,
        );
        final qrDataUri =
            'data:image/svg+xml;base64,${base64Encode(utf8.encode(qrSvg))}';
        qrHtml =
            '<div class="qr-box"><img src="$qrDataUri" alt="QR $docCode" width="66" height="66" style="width:18mm;height:18mm;image-rendering:pixelated;"/></div>';
      }
      barcodeBlock = '<div class="qr-bar-wrap">$barHtml$qrHtml</div>';
    }
    final docHtml = '''
<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<title>$escapedTitle</title>
<style>
  @page { size: 80mm auto; margin: 0.5mm; }
  body {
    font-family: Consolas, 'Courier New', Courier, monospace;
    font-size: $fontSizeCss;
    font-weight: $fontWeightCss;
    line-height: $lineHeightCss;
    letter-spacing: -0.25px;
    width: 74mm;
    margin: 0 auto;
    padding: 0;
    color: #000;
    background: #fff;
    -webkit-print-color-adjust: exact;
  }
  .logo-wrap {
    margin: 0 0 6px 0;
  }
  .logo-wrap img {
    max-width: 54mm;
    max-height: 22mm;
    object-fit: contain;
    filter: grayscale(100%) contrast(125%);
  }
  pre {
    font-family: inherit;
    font-size: inherit;
    font-weight: inherit;
    white-space: pre-wrap;
    word-break: break-word;
    margin: 0;
  }
  .qr-bar-wrap {
    margin-top: 5px;
    padding-top: 4px;
    border-top: 1px dashed #000;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 6px;
  }
  .bar-box {
    flex: 1;
    text-align: left;
  }
  .qr-box {
    flex-shrink: 0;
  }
  @media print {
    .no-print { display: none; }
  }
</style>
</head>
<body onload="setTimeout(function(){ window.focus(); window.print(); }, 180);">
  $logoBlock
  <pre>$escapedBody</pre>
  $barcodeBlock
</body>
</html>
''';
    final blob = html.Blob([docHtml], 'text/html');
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.window.open(url, '_blank', 'width=360,height=640');
    return true;
  } catch (_) {
    return false;
  }
}
