import 'dart:convert';
import 'http_bridge.dart';

const String kSharedDocApiBase = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://api.full-tek.com',
);

/// Removes 4-byte surrogate-pair emojis (e.g. 📦, 📅) that WhatsApp Desktop on
/// Windows corrupts into replacement diamonds () when passed via wa.me URLs,
/// while preserving French/Arabic characters, punctuation, bullets & URLs.
String sanitizeWhatsAppText(String input) {
  final sb = StringBuffer();
  for (int i = 0; i < input.length; i++) {
    final unit = input.codeUnitAt(i);
    if (unit >= 0xD800 && unit <= 0xDFFF) {
      continue;
    }
    if (unit == 0xFE0F || unit == 0x200D) {
      continue;
    }
    sb.writeCharCode(unit);
  }
  return sb
      .toString()
      .replaceAll(RegExp(r'^[ \t]+', multiLine: true), '')
      .replaceAll(RegExp(r'  +'), ' ')
      .trim();
}

String buildWhatsAppUrl(String message, {String? phone}) {
  final cleanMsg = sanitizeWhatsAppText(message);
  final cleanPhone = (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  final encoded = Uri.encodeComponent(cleanMsg);
  if (cleanPhone.isNotEmpty) {
    return 'https://wa.me/$cleanPhone?text=$encoded';
  }
  return 'https://wa.me/?text=$encoded';
}

/// Uploads an A4 HTML/PDF report or Excel/CSV file to Full-Tek Cloud API and
/// returns a direct public link (`https://api.full-tek.com/d/{token}`) that can
/// be sent immediately inside a WhatsApp message.
Future<String?> uploadSharedDoc({
  required String kind, // 'pdf_html' | 'csv'
  required String title,
  required String filename,
  required String content,
  String tenantCode = '',
}) async {
  try {
    final base = kSharedDocApiBase.replaceAll(RegExp(r'/+$'), '');
    final resp = await httpBridgeRequest(
      'POST',
      '$base/api/shared-docs',
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'kind': kind,
        'title': title,
        'filename': filename,
        'content': content,
        'tenantCode': tenantCode,
      }),
    );
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map && decoded['url'] is String) {
        return decoded['url'] as String;
      }
    }
  } catch (_) {}
  return null;
}
