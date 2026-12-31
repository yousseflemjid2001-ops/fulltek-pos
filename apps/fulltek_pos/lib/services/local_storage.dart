import 'local_storage_stub.dart'
    if (dart.library.html) 'local_storage_web.dart'
    if (dart.library.io) 'local_storage_io.dart';

String? localStorageRead(String key) => readLocalValue(key);
void localStorageWrite(String key, String value) => writeLocalValue(key, value);
void localStorageRemove(String key) => removeLocalValue(key);
String? sessionStorageRead(String key) => readSessionValue(key);
void sessionStorageWrite(String key, String value) =>
    writeSessionValue(key, value);

/// Stockage disque asynchrone grande capacité (IndexedDB 500 Mo+ sur Web,
/// fichier JSON local sur Desktop) pour persister 15 000 à 150 000+ articles 100 % hors-ligne.
Future<String?> localLargeReadAsync(String key) => readLargeValueAsync(key);
Future<void> localLargeWriteAsync(String key, String value) =>
    writeLargeValueAsync(key, value);
Future<void> localLargeRemoveAsync(String key) => removeLargeValueAsync(key);
