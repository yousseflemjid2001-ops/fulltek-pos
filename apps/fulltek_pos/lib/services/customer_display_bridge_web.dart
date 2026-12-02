// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:convert';
import 'dart:html' as html;

const _cfdStorageKey = 'fulltek_cfd_live_state_v1';
html.BroadcastChannel? _cfdChannel;

html.BroadcastChannel? _ensureChannel() {
  try {
    _cfdChannel ??= html.BroadcastChannel('fulltek_cfd_v1');
    return _cfdChannel;
  } catch (_) {
    return null;
  }
}

void platformOpenCustomerDisplayWindow() {
  try {
    final origin = html.window.location.origin;
    final url = '$origin/customer-display.html';
    html.window.open(
      url,
      'fulltek_customer_display',
      'width=1024,height=640,menubar=no,toolbar=no,location=no,status=no',
    );
  } catch (_) {}
}

void platformPublishCustomerDisplayState(Map<String, dynamic> payload) {
  try {
    final encoded = jsonEncode(payload);
    html.window.localStorage[_cfdStorageKey] = encoded;
    _ensureChannel()?.postMessage(payload);
  } catch (_) {}
}
