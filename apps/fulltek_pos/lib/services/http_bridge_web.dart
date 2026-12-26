// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;

class HttpBridgeResponse {
  final int statusCode;
  final String body;
  const HttpBridgeResponse(this.statusCode, this.body);
}

Future<HttpBridgeResponse> httpBridgeRequest(
  String method,
  String url, {
  Map<String, String>? headers,
  String? body,
  int? timeoutMs,
}) {
  final completer = Completer<HttpBridgeResponse>();
  final req = html.HttpRequest();
  req.open(method, url);
  // Timeout court obligatoire pour éviter de saturer le navigateur sur connexion mobile faible
  final isFastLocal = (url.contains('127.0.0.1') || url.contains('localhost')) &&
      !url.contains('/lan/proxy') &&
      !url.contains('/scale/') &&
      !url.contains('/print');
  req.timeout = timeoutMs ?? (isFastLocal ? 2500 : 10000);
  headers?.forEach((k, v) => req.setRequestHeader(k, v));
  req.onLoadEnd.listen((_) {
    if (!completer.isCompleted) {
      completer.complete(
        HttpBridgeResponse(req.status ?? 0, req.responseText ?? ''),
      );
    }
  });
  req.onTimeout.listen((_) {
    if (!completer.isCompleted) {
      completer.completeError(
        TimeoutException('Timeout (${req.timeout}ms) calling $url'),
      );
    }
  });
  req.onError.listen((_) {
    if (!completer.isCompleted) {
      completer.completeError(Exception('Network error calling $url'));
    }
  });
  req.send(body);
  return completer.future;
}
