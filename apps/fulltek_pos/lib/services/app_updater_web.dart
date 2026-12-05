import 'dart:js_interop';

@JS('window.__ftAppUpdater')
external _FtAppUpdater? get _ftUpdater;

extension type _FtAppUpdater._(JSObject _) implements JSObject {
  external JSPromise<JSString> checkAndUpdate();
}

/// Vérifie la connexion Internet, met à jour le Service Worker & le cache PWA
/// puis recharge l'application sur la dernière version en ligne.
/// Retourne 'updating' | 'offline' | 'unsupported'.
Future<String> checkAndApplyAppUpdate() async {
  try {
    final u = _ftUpdater;
    if (u == null) return 'unsupported';
    final res = await u.checkAndUpdate().toDart;
    return res.toDart;
  } catch (_) {
    return 'offline';
  }
}
