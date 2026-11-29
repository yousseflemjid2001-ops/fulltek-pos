import 'dart:js_interop';

@JS('window.__ftFullscreen')
external _FtFullscreen? get _ftFs;

@JS('document')
external _Doc get _document;

extension type _FtFullscreen._(JSObject _) implements JSObject {
  external bool isSupported();
  external bool isActive();
  external String toggle();
}

extension type _Doc._(JSObject _) implements JSObject {
  external JSObject? get fullscreenElement;
  external _Elem? get documentElement;
  external JSPromise<JSAny?>? exitFullscreen();
}

extension type _Elem._(JSObject _) implements JSObject {
  external JSPromise<JSAny?>? requestFullscreen();
}

bool isFullscreenSupported() {
  try {
    final helper = _ftFs;
    if (helper != null) return helper.isSupported();
    return _document.documentElement != null;
  } catch (_) {
    return false;
  }
}

bool isFullscreenActive() {
  try {
    final helper = _ftFs;
    if (helper != null) return helper.isActive();
    return _document.fullscreenElement != null;
  } catch (_) {
    return false;
  }
}

/// Calls the browser Fullscreen API synchronously in the current user-gesture
/// turn, then resolves with the resulting fullscreen state.
Future<bool> toggleFullscreen() {
  try {
    final helper = _ftFs;
    if (helper != null) {
      // Execute synchronously BEFORE returning a Future to preserve browser user activation!
      final status = helper.toggle();
      return Future<bool>.delayed(const Duration(milliseconds: 140), () {
        if (status == 'exiting') return isFullscreenActive();
        return isFullscreenActive();
      });
    }
    if (isFullscreenActive()) {
      final p = _document.exitFullscreen();
      if (p != null) {
        return p.toDart.then((_) => isFullscreenActive()).catchError((_) => isFullscreenActive());
      }
      return Future<bool>.value(false);
    } else {
      final p = _document.documentElement?.requestFullscreen();
      if (p != null) {
        return p.toDart.then((_) => isFullscreenActive()).catchError((_) => isFullscreenActive());
      }
      return Future<bool>.value(isFullscreenActive());
    }
  } catch (_) {
    return Future<bool>.value(isFullscreenActive());
  }
}
