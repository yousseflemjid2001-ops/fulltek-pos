final Map<String, String> _memStore = {};
final Map<String, String> _sessionMemStore = {};

String? readLocalValue(String key) => _memStore[key];

void writeLocalValue(String key, String value) {
  _memStore[key] = value;
}

void removeLocalValue(String key) {
  _memStore.remove(key);
}

String? readSessionValue(String key) => _sessionMemStore[key];

void writeSessionValue(String key, String value) {
  _sessionMemStore[key] = value;
}

Future<String?> readLargeValueAsync(String key) async => _memStore[key];

Future<void> writeLargeValueAsync(String key, String value) async {
  _memStore[key] = value;
}

Future<void> removeLargeValueAsync(String key) async {
  _memStore.remove(key);
}
