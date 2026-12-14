// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:typed_data';

Future<String?> platformPickLogoImageDataUrl({int maxBytes = 600000}) async {
  final completer = Completer<String?>();
  final input = html.FileUploadInputElement()
    ..accept = 'image/png,image/jpeg,image/webp,image/*'
    ..multiple = false;

  input.onChange.listen((_) {
    final files = input.files;
    if (files == null || files.isEmpty) {
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    final file = files.first;
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) {
      final rawUrl = reader.result;
      if (rawUrl is! String || rawUrl.isEmpty) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      // Auto-resize & compress via Canvas (max 420x420 JPEG) so even 5MB PC/phone photos
      // become lightweight (~15-35 KB) data URLs that work 100% offline & never break!
      final img = html.ImageElement();
      img.onLoad.listen((_) {
        try {
          final w = img.naturalWidth;
          final h = img.naturalHeight;
          if (w <= 0 || h <= 0) {
            if (!completer.isCompleted) completer.complete(rawUrl);
            return;
          }
          const maxDim = 420;
          final scale = math.min(1.0, maxDim / math.max(w, h));
          final targetW = math.max(1, (w * scale).round());
          final targetH = math.max(1, (h * scale).round());
          final canvas = html.CanvasElement(width: targetW, height: targetH);
          final ctx = canvas.context2D;
          ctx.drawImageScaled(img, 0, 0, targetW, targetH);
          final compressed = canvas.toDataUrl('image/jpeg', 0.78);
          if (!completer.isCompleted) {
            completer.complete(
              compressed.length < rawUrl.length ? compressed : rawUrl,
            );
          }
        } catch (_) {
          if (!completer.isCompleted) {
            completer.complete(file.size > maxBytes ? '__TOO_LARGE__' : rawUrl);
          }
        }
      });
      img.onError.listen((_) {
        if (!completer.isCompleted) {
          completer.complete(file.size > maxBytes ? '__TOO_LARGE__' : rawUrl);
        }
      });
      img.src = rawUrl;
    });
    reader.onError.listen((_) {
      if (!completer.isCompleted) completer.complete(null);
    });
    reader.readAsDataUrl(file);
  });

  input.click();
  return completer.future;
}

/// Smart decoder for Excel CSV/TSV files: supports UTF-8 (with/without BOM),
/// UTF-16 LE/BE (Excel "Texte Unicode"), and Windows-1256 (Arabic ANSI).
String _decodeCsvBytes(Uint8List bytes) {
  if (bytes.isEmpty) return '';
  // UTF-8 BOM
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  // UTF-16 LE BOM (FF FE)
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    final codes = <int>[];
    for (int i = 2; i + 1 < bytes.length; i += 2) {
      codes.add(bytes[i] | (bytes[i + 1] << 8));
    }
    return String.fromCharCodes(codes);
  }
  // UTF-16 BE BOM (FE FF)
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    final codes = <int>[];
    for (int i = 2; i + 1 < bytes.length; i += 2) {
      codes.add((bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(codes);
  }
  // Strict UTF-8 first
  try {
    return utf8.decode(bytes, allowMalformed: false);
  } catch (_) {}

  // Fallback: Windows-1256 (Arabic ANSI saved by Excel)
  const cp1256 = <int>[
    0x20AC, 0x067E, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0679, 0x2039, 0x0152, 0x0686, 0x0698, 0x0688,
    0x06AF, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x06A9, 0x2122, 0x0691, 0x203A, 0x0153, 0x200C, 0x200D, 0x06BA,
    0x00A0, 0x060C, 0x00A2, 0x00A3, 0x00A4, 0x00A5, 0x00A6, 0x00A7,
    0x00A8, 0x00A9, 0x06BE, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x00AF,
    0x00B0, 0x00B1, 0x00B2, 0x00B3, 0x00B4, 0x00B5, 0x00B6, 0x00B7,
    0x00B8, 0x00B9, 0x061B, 0x00BB, 0x00BC, 0x00BD, 0x00BE, 0x061F,
    0x06C1, 0x0621, 0x0622, 0x0623, 0x0624, 0x0625, 0x0626, 0x0627,
    0x0628, 0x0629, 0x062A, 0x062B, 0x062C, 0x062D, 0x062E, 0x062F,
    0x0630, 0x0631, 0x0632, 0x0633, 0x0634, 0x0635, 0x0636, 0x00D7,
    0x0637, 0x0638, 0x0639, 0x063A, 0x0640, 0x0641, 0x0642, 0x0643,
    0x00E0, 0x0644, 0x00E2, 0x0645, 0x0646, 0x0647, 0x0648, 0x00E7,
    0x00E8, 0x00E9, 0x00EA, 0x00EB, 0x0649, 0x064A, 0x00EE, 0x00EF,
    0x064B, 0x064C, 0x064D, 0x064E, 0x00F4, 0x064F, 0x0650, 0x00F7,
    0x0651, 0x00F9, 0x0652, 0x00FB, 0x00FC, 0x200E, 0x200F, 0x06D2,
  ];
  final sb = StringBuffer();
  for (final b in bytes) {
    if (b < 0x80) {
      sb.writeCharCode(b);
    } else {
      sb.writeCharCode(cp1256[b - 0x80]);
    }
  }
  return sb.toString();
}

Future<String?> platformPickCsvTextFile() async {
  final completer = Completer<String?>();
  final input = html.FileUploadInputElement()
    ..accept = '.csv,.tsv,.txt,text/csv,text/tab-separated-values,text/plain'
    ..multiple = false;

  input.onChange.listen((_) {
    final files = input.files;
    if (files == null || files.isEmpty) {
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) {
      final res = reader.result;
      if (!completer.isCompleted) {
        if (res is ByteBuffer) {
          completer.complete(_decodeCsvBytes(res.asUint8List()));
        } else if (res is Uint8List) {
          completer.complete(_decodeCsvBytes(res));
        } else if (res is String) {
          completer.complete(res);
        } else {
          completer.complete(null);
        }
      }
    });
    reader.onError.listen((_) {
      if (!completer.isCompleted) completer.complete(null);
    });
    reader.readAsArrayBuffer(files.first);
  });

  input.click();
  return completer.future;
}
