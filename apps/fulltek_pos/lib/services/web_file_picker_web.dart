// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:math' as math;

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

Future<String?> platformPickCsvTextFile() async {
  final completer = Completer<String?>();
  final input = html.FileUploadInputElement()
    ..accept = '.csv,.txt,text/csv,text/plain'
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
        completer.complete(res is String ? res : null);
      }
    });
    reader.onError.listen((_) {
      if (!completer.isCompleted) completer.complete(null);
    });
    reader.readAsText(files.first, 'UTF-8');
  });

  input.click();
  return completer.future;
}
