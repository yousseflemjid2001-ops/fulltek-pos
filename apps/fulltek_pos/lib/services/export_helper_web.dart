// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

bool platformDownloadBinaryFile(
  String filename,
  Uint8List bytes, {
  String mimeType = 'image/png',
}) {
  try {
    final blob = html.Blob([bytes], mimeType);
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    html.Url.revokeObjectUrl(url);
    return true;
  } catch (_) {
    return false;
  }
}

List<List<String>> _parseCsvRows(String raw) {
  final cleaned = raw.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = cleaned.split('\n');
  // Detect delimiter (; vs ,) across the first non-empty lines
  int semiCount = 0;
  int commaCount = 0;
  int inspected = 0;
  for (final l in lines) {
    if (l.trim().isEmpty) continue;
    bool inQ = false;
    for (int i = 0; i < l.length; i++) {
      final ch = l[i];
      if (ch == '"') {
        inQ = !inQ;
      } else if (!inQ) {
        if (ch == ';') semiCount++;
        if (ch == ',') commaCount++;
      }
    }
    inspected++;
    if (inspected >= 8) break;
  }
  final delim = semiCount >= commaCount ? ';' : ',';

  final rows = <List<String>>[];
  for (final line in lines) {
    if (line.trim().isEmpty) {
      rows.add(const <String>[]);
      continue;
    }
    final cells = <String>[];
    final buf = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == delim) {
          cells.add(buf.toString().trim());
          buf.clear();
        } else {
          buf.write(ch);
        }
      }
    }
    cells.add(buf.toString().trim());
    rows.add(cells);
  }
  // Trim trailing blank rows
  while (rows.isNotEmpty && rows.last.isEmpty) {
    rows.removeLast();
  }
  return rows;
}

bool _isNumericLikeCell(String v) {
  final s = v.trim();
  if (s.isEmpty) return false;
  final stripped = s
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('MRU', '')
      .replaceAll('UM', '')
      .replaceAll('%', '')
      .replaceAll(',', '.');
  if (stripped.isEmpty) return false;
  return double.tryParse(stripped) != null;
}

String _formatExcelReportTitle(String filename) {
  var base = filename.replaceAll(RegExp(r'\.[^.]+$'), '');
  base = base.replaceAll('_', ' ').replaceAll('-', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (base.isEmpty) return 'Rapport Full·Tek ERP';
  return base[0].toUpperCase() + base.substring(1);
}

String _buildStyledExcelHtml(String filename, String csvContent) {
  const esc = HtmlEscape();
  final rows = _parseCsvRows(csvContent);
  int maxCols = 1;
  for (final r in rows) {
    if (r.length > maxCols) maxCols = r.length;
  }

  // Auto-calculate column widths (px) from max content length
  final colMaxChars = List<int>.filled(maxCols, 10);
  for (final r in rows) {
    if (r.length < 2) continue;
    for (int c = 0; c < r.length && c < maxCols; c++) {
      final len = r[c].length;
      if (len > colMaxChars[c]) colMaxChars[c] = len;
    }
  }
  final colGroup = StringBuffer('<colgroup>');
  for (int c = 0; c < maxCols; c++) {
    final w = (colMaxChars[c] * 8 + 26).clamp(85, 340);
    colGroup.write('<col style="width:${w}px;" />');
  }
  colGroup.write('</colgroup>');

  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp =
      '${two(now.day)}/${two(now.month)}/${now.year} à ${two(now.hour)}:${two(now.minute)}';
  final title = _formatExcelReportTitle(filename);

  final body = StringBuffer();
  // Banner title row
  body.writeln(
      '<tr><td colspan="$maxCols" class="ft-banner">${esc.convert(title)}</td></tr>');
  body.writeln(
      '<tr><td colspan="$maxCols" class="ft-sub">Full·Tek ERP · Export Excel Officiel · Généré le $stamp</td></tr>');

  bool expectHeader = true;
  int dataRowIdx = 0;
  final totalPrefixes = RegExp(
    r'^(total|sous[\s-]?total|solde|net\b|cumul|bilan|résultat|resultat|grand total)',
    caseSensitive: false,
  );

  for (int i = 0; i < rows.length; i++) {
    final r = rows[i];
    if (r.isEmpty) {
      body.writeln('<tr><td colspan="$maxCols" class="ft-spacer"></td></tr>');
      expectHeader = true;
      dataRowIdx = 0;
      continue;
    }

    // Single-column section title or metadata banner
    if (r.length == 1 && maxCols > 1) {
      body.writeln(
          '<tr><td colspan="$maxCols" class="ft-section">${esc.convert(r.first)}</td></tr>');
      expectHeader = true;
      dataRowIdx = 0;
      continue;
    }

    final firstCell = r.firstWhere((c) => c.trim().isNotEmpty, orElse: () => '');
    final isTotal = !expectHeader && totalPrefixes.hasMatch(firstCell.trim());

    if (expectHeader) {
      body.write('<tr class="ft-th-row">');
      for (int c = 0; c < maxCols; c++) {
        final val = c < r.length ? r[c] : '';
        body.write('<th class="ft-th">${esc.convert(val)}</th>');
      }
      body.writeln('</tr>');
      expectHeader = false;
      dataRowIdx = 0;
      continue;
    }

    final rowClass = isTotal
        ? 'ft-total'
        : (dataRowIdx.isOdd ? 'ft-zebra' : 'ft-row');
    body.write('<tr class="$rowClass">');
    for (int c = 0; c < maxCols; c++) {
      final val = c < r.length ? r[c] : '';
      final isNum = _isNumericLikeCell(val);
      final isNeg = isNum && val.trim().startsWith('-');
      final tdClass = isTotal
          ? (isNum ? 'ft-td-total-num' : 'ft-td-total')
          : (isNeg
              ? 'ft-td-neg'
              : (isNum ? 'ft-td-num' : 'ft-td'));
      body.write('<td class="$tdClass">${esc.convert(val)}</td>');
    }
    body.writeln('</tr>');
    dataRowIdx++;
  }

  return '''
<html xmlns:o="urn:schemas-microsoft-com:office:office"
      xmlns:x="urn:schemas-microsoft-com:office:excel"
      xmlns="http://www.w3.org/TR/REC-html40">
<head>
<meta charset="utf-8" />
<meta http-equiv="Content-Type" content="text/html; charset=utf-8" />
<!--[if gte mso 9]><xml>
<x:ExcelWorkbook><x:ExcelWorksheets><x:ExcelWorksheet>
<x:Name>FullTek Export</x:Name>
<x:WorksheetOptions><x:DisplayGridlines/><x:FreezePanes/><x:FrozenNoSplit/><x:SplitHorizontal>3</x:SplitHorizontal><x:TopRowBottomPane>3</x:TopRowBottomPane></x:WorksheetOptions>
</x:ExcelWorksheet></x:ExcelWorksheets></x:ExcelWorkbook>
</xml><![endif]-->
<style>
  @page { mso-page-orientation: landscape; margin: 0.4in; }
  body { font-family: 'Segoe UI', Calibri, Arial, sans-serif; font-size: 10pt; color: #0F172A; }
  table { border-collapse: collapse; width: 100%; }
  .ft-banner {
    background-color: #0F172A; color: #FFFFFF; font-size: 14pt; font-weight: 700;
    padding: 12px 14px; text-align: left; border: 1px solid #0F172A;
  }
  .ft-sub {
    background-color: #1E293B; color: #94A3B8; font-size: 9pt; font-weight: 500;
    padding: 6px 14px; text-align: left; border-bottom: 3px solid #10B981;
  }
  .ft-spacer { height: 10px; border: none; background-color: #FFFFFF; }
  .ft-section {
    background-color: #E2E8F0; color: #0F172A; font-size: 10.5pt; font-weight: 700;
    padding: 8px 12px; border: 1px solid #CBD5E1; text-align: left;
  }
  .ft-th {
    background-color: #0F766E; color: #FFFFFF; font-size: 10pt; font-weight: 700;
    padding: 8px 10px; border: 1px solid #115E59; text-align: left; white-space: nowrap;
  }
  .ft-row td { background-color: #FFFFFF; }
  .ft-zebra td { background-color: #F8FAFC; }
  .ft-td {
    padding: 6px 10px; border: 1px solid #CBD5E1; color: #0F172A;
    text-align: left; vertical-align: middle; mso-number-format: "\\@";
  }
  .ft-td-num {
    padding: 6px 10px; border: 1px solid #CBD5E1; color: #0F172A;
    text-align: right; vertical-align: middle; font-weight: 600;
  }
  .ft-td-neg {
    padding: 6px 10px; border: 1px solid #CBD5E1; color: #B91C1C;
    text-align: right; vertical-align: middle; font-weight: 700;
  }
  .ft-total td { background-color: #ECFDF5; }
  .ft-td-total {
    padding: 8px 10px; border: 1px solid #6EE7B7; border-top: 2px solid #059669;
    color: #065F46; font-weight: 700; text-align: left;
  }
  .ft-td-total-num {
    padding: 8px 10px; border: 1px solid #6EE7B7; border-top: 2px solid #059669;
    color: #065F46; font-weight: 800; text-align: right;
  }
</style>
</head>
<body>
<table>
$colGroup
${body.toString()}
</table>
</body>
</html>
''';
}

bool platformDownloadTextFile(
  String filename,
  String content, {
  String mimeType = 'text/csv;charset=utf-8',
}) {
  try {
    final lower = filename.toLowerCase();
    final isImportTemplate = lower.contains('modele') ||
        lower.contains('template') ||
        lower.contains('import');
    final upgradeToStyledExcel =
        lower.endsWith('.csv') && !isImportTemplate && content.trim().isNotEmpty;

    final outFilename = upgradeToStyledExcel
        ? '${filename.substring(0, filename.length - 4)}.xls'
        : filename;
    final outMime = upgradeToStyledExcel
        ? 'application/vnd.ms-excel;charset=utf-8'
        : mimeType;
    final outContent = upgradeToStyledExcel
        ? '\uFEFF${_buildStyledExcelHtml(filename, content)}'
        : '\uFEFF$content';

    final blob = html.Blob([outContent], outMime);
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', outFilename)
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    html.Url.revokeObjectUrl(url);
    return true;
  } catch (_) {
    return false;
  }
}

bool platformPrintReportA4Html(String title, String bodyHtml) {
  try {
    final escapedTitle = const HtmlEscape().convert(title);
    final docHtml = '''
<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8" />
<title>$escapedTitle</title>
<style>
  @page { size: A4 portrait; margin: 12mm; }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    font-family: 'Segoe UI', Arial, sans-serif;
    color: #0f172a;
    background: #ffffff;
    font-size: 12px;
    line-height: 1.4;
  }
  .toolbar {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 10px 18px;
    background: #0f172a;
    color: #ffffff;
    margin-bottom: 14px;
  }
  .toolbar button {
    background: #10b981;
    color: #052e16;
    border: none;
    border-radius: 8px;
    padding: 8px 16px;
    font-weight: 800;
    cursor: pointer;
  }
  .page { max-width: 190mm; margin: 0 auto; padding: 0 6mm 12mm; }
  .header {
    display: flex;
    justify-content: space-between;
    border-bottom: 2px solid #0f172a;
    padding-bottom: 10px;
    margin-bottom: 14px;
  }
  .header h1 { margin: 0 0 4px; font-size: 18px; color: #0f172a; }
  .meta { font-size: 11px; color: #475569; }
  h2 {
    margin: 16px 0 6px;
    font-size: 13.5px;
    color: #0f172a;
    background: #f1f5f9;
    padding: 6px 10px;
    border-left: 4px solid #10b981;
  }
  table { width: 100%; border-collapse: collapse; margin-bottom: 10px; }
  th, td { border: 1px solid #cbd5e1; padding: 5px 8px; text-align: left; }
  th { background: #f8fafc; font-weight: 800; font-size: 11px; }
  td.num, th.num { text-align: right; font-variant-numeric: tabular-nums; }
  .total-row td { font-weight: 900; background: #ecfdf5; }
  @media print {
    .toolbar { display: none !important; }
    .page { padding: 0; }
  }
</style>
</head>
<body onload="setTimeout(() => { window.focus(); window.print(); }, 250);">
  <div class="toolbar">
    <div><b>$escapedTitle</b> · Rapport A4 / PDF</div>
    <button onclick="window.print()">🖨️ Imprimer / Enregistrer PDF</button>
  </div>
  <div class="page">$bodyHtml</div>
</body>
</html>
''';
    final blob = html.Blob([docHtml], 'text/html');
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.window.open(url, '_blank');
    return true;
  } catch (_) {
    return false;
  }
}

bool platformOpenExternalUrl(String url) {
  try {
    if (url.trim().isEmpty) return false;
    html.window.open(url.trim(), '_blank');
    return true;
  } catch (_) {
    return false;
  }
}

Future<String?> platformRequestCurrentGpsMapsUrl() async {
  try {
    html.Geoposition? bestPos;
    double bestAcc = 999999;
    final completer = Completer<html.Geoposition?>();
    StreamSubscription<html.Geoposition>? sub;

    sub = html.window.navigator.geolocation
        .watchPosition(
          enableHighAccuracy: true,
          timeout: const Duration(seconds: 12),
          maximumAge: Duration.zero,
        )
        .listen(
      (pos) {
        final acc = (pos.coords?.accuracy ?? 9999).toDouble();
        if (bestPos == null || acc <= bestAcc) {
          bestPos = pos;
          bestAcc = acc;
        }
        if (acc <= 18 && !completer.isCompleted) {
          completer.complete(bestPos);
        }
      },
      onError: (_) {
        if (!completer.isCompleted) completer.complete(bestPos);
      },
    );

    Future.delayed(const Duration(milliseconds: 3500), () {
      if (!completer.isCompleted) completer.complete(bestPos);
    });

    final pos = await completer.future;
    await sub.cancel();
    final coords = pos?.coords;
    final lat = coords?.latitude;
    final lng = coords?.longitude;
    if (lat == null || lng == null) return null;
    return 'https://maps.google.com/?q=${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
  } catch (_) {
    return null;
  }
}

Future<String?> platformPickTextFile({String accept = '.csv,.txt'}) async {
  try {
    final completer = Completer<String?>();
    final input = html.FileUploadInputElement()..accept = accept;
    input.onChange.listen((_) {
      final file = (input.files != null && input.files!.isNotEmpty)
          ? input.files!.first
          : null;
      if (file == null) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      final reader = html.FileReader();
      reader.onLoadEnd.listen((_) {
        if (!completer.isCompleted) {
          completer.complete(reader.result?.toString());
        }
      });
      reader.onError.listen((_) {
        if (!completer.isCompleted) completer.complete(null);
      });
      reader.readAsText(file, 'utf-8');
    });
    input.click();
    return await completer.future.timeout(
      const Duration(minutes: 2),
      onTimeout: () => null,
    );
  } catch (_) {
    return null;
  }
}
