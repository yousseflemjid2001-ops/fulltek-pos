import 'dart:convert';
import 'dart:io';

bool get _isFlutterTest => Platform.environment['FLUTTER_TEST'] == 'true';

final Map<String, String> _cache = {};
final Map<String, String> _sessionCache = {};
bool _loaded = false;

File _dbFile() {
  final appData = Platform.environment['APPDATA'] ??
      Platform.environment['HOME'] ??
      Directory.current.path;
  final dir = Directory('$appData${Platform.pathSeparator}FullTekResto');
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
  }
  return File('${dir.path}${Platform.pathSeparator}fulltek_local_db.json');
}

void _ensureLoaded() {
  if (_loaded) return;
  _loaded = true;
  if (_isFlutterTest) return;
  try {
    final file = _dbFile();
    if (!file.existsSync()) return;
    final raw = file.readAsStringSync();
    if (raw.trim().isEmpty) return;
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      for (final entry in decoded.entries) {
        if (entry.value != null) {
          _cache['${entry.key}'] = '${entry.value}';
        }
      }
    }
  } catch (_) {}
}

void _flushToDisk() {
  if (_isFlutterTest) return;
  try {
    final file = _dbFile();
    final tmp = File('${file.path}.tmp');
    tmp.writeAsStringSync(jsonEncode(_cache), flush: true);
    if (file.existsSync()) {
      file.deleteSync();
    }
    tmp.renameSync(file.path);
  } catch (_) {}
}

String? readLocalValue(String key) {
  _ensureLoaded();
  return _cache[key];
}

void writeLocalValue(String key, String value) {
  _ensureLoaded();
  _cache[key] = value;
  _flushToDisk();
}

void removeLocalValue(String key) {
  _ensureLoaded();
  _cache.remove(key);
  _flushToDisk();
}

String? readSessionValue(String key) => _sessionCache[key];

void writeSessionValue(String key, String value) {
  _sessionCache[key] = value;
}

Future<String?> readLargeValueAsync(String key) async => readLocalValue(key);

Future<void> writeLargeValueAsync(String key, String value) async =>
    writeLocalValue(key, value);

Future<void> removeLargeValueAsync(String key) async => removeLocalValue(key);
