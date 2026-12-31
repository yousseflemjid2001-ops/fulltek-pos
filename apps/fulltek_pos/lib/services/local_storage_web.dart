// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:indexed_db' as idb;

const String _idbName = 'fulltek_pos_large_cache_v1';
const String _idbStore = 'kv';
Future<idb.Database?>? _idbFuture;

Future<idb.Database?> _openIdb() {
  return _idbFuture ??= () async {
    try {
      final factory = html.window.indexedDB;
      if (factory == null) return null;
      return await factory.open(
        _idbName,
        version: 1,
        onUpgradeNeeded: (idb.VersionChangeEvent e) {
          final db = (e.target as idb.OpenDBRequest).result as idb.Database;
          if (!(db.objectStoreNames?.contains(_idbStore) ?? false)) {
            db.createObjectStore(_idbStore);
          }
        },
      );
    } catch (_) {
      return null;
    }
  }();
}

Future<String?> readLargeValueAsync(String key) async {
  try {
    final db = await _openIdb();
    if (db == null) return null;
    final txn = db.transaction(_idbStore, 'readonly');
    final store = txn.objectStore(_idbStore);
    final res = await store.getObject(key);
    await txn.completed;
    return res is String ? res : null;
  } catch (_) {
    return null;
  }
}

Future<void> writeLargeValueAsync(String key, String value) async {
  try {
    final db = await _openIdb();
    if (db == null) return;
    final txn = db.transaction(_idbStore, 'readwrite');
    final store = txn.objectStore(_idbStore);
    await store.put(value, key);
    await txn.completed;
  } catch (_) {}
}

Future<void> removeLargeValueAsync(String key) async {
  try {
    final db = await _openIdb();
    if (db == null) return;
    final txn = db.transaction(_idbStore, 'readwrite');
    final store = txn.objectStore(_idbStore);
    await store.delete(key);
    await txn.completed;
  } catch (_) {}
}

String? readLocalValue(String key) {
  try {
    return html.window.localStorage[key];
  } catch (_) {
    return null;
  }
}

void writeLocalValue(String key, String value) {
  try {
    html.window.localStorage[key] = value;
  } catch (_) {}
}

void removeLocalValue(String key) {
  try {
    html.window.localStorage.remove(key);
  } catch (_) {}
}

String? readSessionValue(String key) {
  try {
    return html.window.sessionStorage[key];
  } catch (_) {
    return null;
  }
}

void writeSessionValue(String key, String value) {
  try {
    html.window.sessionStorage[key] = value;
  } catch (_) {}
}
