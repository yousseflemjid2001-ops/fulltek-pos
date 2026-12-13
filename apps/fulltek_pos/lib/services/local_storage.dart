import 'local_storage_stub.dart'
    if (dart.library.html) 'local_storage_web.dart'
    if (dart.library.io) 'local_storage_io.dart';

String? localStorageRead(String key) => readLocalValue(key);
void localStorageWrite(String key, String value) => writeLocalValue(key, value);
void localStorageRemove(String key) => removeLocalValue(key);
String? sessionStorageRead(String key) => readSessionValue(key);
void sessionStorageWrite(String key, String value) =>
    writeSessionValue(key, value);
