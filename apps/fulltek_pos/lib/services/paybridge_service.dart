import 'dart:convert';
import '../state/pos_store.dart';
import 'http_bridge.dart';

class PayBridgeWalletRule {
  final bool enabled;
  final String accountType; // PHONE | MERCHANT_CODE
  final String channel; // PUSH | SMS | BOTH
  final String label;

  const PayBridgeWalletRule({
    this.enabled = true,
    this.accountType = 'PHONE',
    this.channel = 'BOTH',
    this.label = '',
  });

  factory PayBridgeWalletRule.fromJson(Map<String, dynamic> j, String fallbackLabel) {
    return PayBridgeWalletRule(
      enabled: j['enabled'] != false,
      accountType: (j['accountType'] ?? 'PHONE').toString().toUpperCase(),
      channel: (j['channel'] ?? 'BOTH').toString().toUpperCase(),
      label: (j['label'] ?? fallbackLabel).toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'accountType': accountType,
        'channel': channel,
        'label': label,
      };

  PayBridgeWalletRule copyWith({
    bool? enabled,
    String? accountType,
    String? channel,
    String? label,
  }) {
    return PayBridgeWalletRule(
      enabled: enabled ?? this.enabled,
      accountType: accountType ?? this.accountType,
      channel: channel ?? this.channel,
      label: label ?? this.label,
    );
  }
}

class PayBridgeConfig {
  final String bridgeKey;
  final bool enabled;
  final bool autoValidate;
  final Map<String, PayBridgeWalletRule> wallets;

  const PayBridgeConfig({
    required this.bridgeKey,
    required this.enabled,
    required this.autoValidate,
    required this.wallets,
  });

  factory PayBridgeConfig.fromJson(Map<String, dynamic> j) {
    final rawWallets = (j['wallets'] is Map) ? (j['wallets'] as Map) : const {};
    final map = <String, PayBridgeWalletRule>{};
    for (final code in const ['BANKILY', 'BIMBANK', 'SEDAD', 'MASRIVI', 'CLICK']) {
      final entry = rawWallets[code];
      map[code] = entry is Map
          ? PayBridgeWalletRule.fromJson(Map<String, dynamic>.from(entry), code)
          : PayBridgeWalletRule(label: code);
    }
    return PayBridgeConfig(
      bridgeKey: (j['bridgeKey'] ?? '').toString(),
      enabled: j['enabled'] != false,
      autoValidate: j['autoValidate'] == true,
      wallets: map,
    );
  }
}

class PayBridgeEvent {
  final String id;
  final String wallet;
  final String source; // PUSH | SMS
  final double amountMru;
  final String senderName;
  final String senderPhone;
  final String txRef;
  final String status; // UNCLAIMED | CLAIMED
  final String claimedTicket;
  final String receivedAt;

  const PayBridgeEvent({
    required this.id,
    required this.wallet,
    required this.source,
    required this.amountMru,
    required this.senderName,
    required this.senderPhone,
    required this.txRef,
    required this.status,
    required this.claimedTicket,
    required this.receivedAt,
  });

  factory PayBridgeEvent.fromJson(Map<String, dynamic> j) {
    return PayBridgeEvent(
      id: (j['id'] ?? '').toString(),
      wallet: (j['wallet'] ?? '').toString().toUpperCase(),
      source: (j['source'] ?? 'PUSH').toString().toUpperCase(),
      amountMru: (j['amountMru'] as num?)?.toDouble() ?? 0.0,
      senderName: (j['senderName'] ?? '').toString(),
      senderPhone: (j['senderPhone'] ?? '').toString(),
      txRef: (j['txRef'] ?? '').toString(),
      status: (j['status'] ?? 'UNCLAIMED').toString().toUpperCase(),
      claimedTicket: (j['claimedTicket'] ?? '').toString(),
      receivedAt: (j['receivedAt'] ?? '').toString(),
    );
  }
}

class PayBridgeLiveResult {
  final PayBridgeEvent? exactMatch;
  final List<PayBridgeEvent> events;

  const PayBridgeLiveResult({
    this.exactMatch,
    this.events = const [],
  });
}

class PayBridgeService {
  static Map<String, String> _headers(PosStore store) => {
        'Content-Type': 'application/json',
        if ((store.cloudJwtToken ?? '').isNotEmpty)
          'Authorization': 'Bearer ${store.cloudJwtToken}',
      };

  static bool canCall(PosStore store) =>
      (store.cloudJwtToken ?? '').trim().isNotEmpty;

  static Future<PayBridgeConfig?> fetchConfig(PosStore store) async {
    if (!canCall(store)) return null;
    try {
      final res = await httpBridgeRequest(
        'GET',
        '${store.apiBaseUrl}/api/pos/paybridge/config',
        headers: _headers(store),
        timeoutMs: 6000,
      );
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      if (data is Map && data['config'] is Map) {
        return PayBridgeConfig.fromJson(Map<String, dynamic>.from(data['config']));
      }
    } catch (_) {}
    return null;
  }

  static Future<PayBridgeConfig?> saveConfig(
    PosStore store, {
    bool? enabled,
    bool? autoValidate,
    bool regenerateKey = false,
    Map<String, PayBridgeWalletRule>? wallets,
  }) async {
    if (!canCall(store)) return null;
    try {
      final res = await httpBridgeRequest(
        'POST',
        '${store.apiBaseUrl}/api/pos/paybridge/config',
        headers: _headers(store),
        body: jsonEncode({
          if (enabled != null) 'enabled': enabled,
          if (autoValidate != null) 'autoValidate': autoValidate,
          if (regenerateKey) 'regenerateKey': true,
          if (wallets != null)
            'wallets': {
              for (final e in wallets.entries) e.key: e.value.toJson(),
            },
        }),
        timeoutMs: 6000,
      );
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      if (data is Map && data['config'] is Map) {
        return PayBridgeConfig.fromJson(Map<String, dynamic>.from(data['config']));
      }
    } catch (_) {}
    return null;
  }

  static Future<PayBridgeLiveResult> fetchLive(
    PosStore store, {
    String wallet = '',
    double amountMru = 0,
    int sinceSec = 300,
  }) async {
    if (!canCall(store)) return const PayBridgeLiveResult();
    try {
      final qp = <String, String>{
        'sinceSec': '$sinceSec',
        if (wallet.trim().isNotEmpty) 'wallet': wallet.trim().toUpperCase(),
        if (amountMru > 0) 'amount': amountMru.toStringAsFixed(2),
      };
      final uri = Uri.parse('${store.apiBaseUrl}/api/pos/paybridge/live')
          .replace(queryParameters: qp);
      final res = await httpBridgeRequest(
        'GET',
        uri.toString(),
        headers: _headers(store),
        timeoutMs: 5000,
      );
      if (res.statusCode != 200) return const PayBridgeLiveResult();
      final data = jsonDecode(res.body);
      if (data is! Map) return const PayBridgeLiveResult();
      final list = (data['events'] is List)
          ? (data['events'] as List)
              .whereType<Map>()
              .map((m) => PayBridgeEvent.fromJson(Map<String, dynamic>.from(m)))
              .toList()
          : <PayBridgeEvent>[];
      final match = data['exactMatch'] is Map
          ? PayBridgeEvent.fromJson(Map<String, dynamic>.from(data['exactMatch']))
          : null;
      return PayBridgeLiveResult(exactMatch: match, events: list);
    } catch (_) {
      return const PayBridgeLiveResult();
    }
  }

  static Future<bool> claimEvent(
    PosStore store, {
    required String eventId,
    required String ticketNumber,
    required String claimedBy,
  }) async {
    if (!canCall(store)) return false;
    try {
      final res = await httpBridgeRequest(
        'POST',
        '${store.apiBaseUrl}/api/pos/paybridge/claim',
        headers: _headers(store),
        body: jsonEncode({
          'eventId': eventId,
          'ticketNumber': ticketNumber,
          'claimedBy': claimedBy,
        }),
        timeoutMs: 6000,
      );
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<PayBridgeEvent?> simulate(
    PosStore store, {
    required String wallet,
    required double amountMru,
    String lang = 'fr',
    String source = 'PUSH',
  }) async {
    if (!canCall(store)) return null;
    try {
      final res = await httpBridgeRequest(
        'POST',
        '${store.apiBaseUrl}/api/pos/paybridge/simulate',
        headers: _headers(store),
        body: jsonEncode({
          'wallet': wallet,
          'amountMru': amountMru,
          'lang': lang,
          'source': source,
        }),
        timeoutMs: 6000,
      );
      if (res.statusCode != 201 && res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      if (data is Map && data['event'] is Map) {
        return PayBridgeEvent.fromJson(Map<String, dynamic>.from(data['event']));
      }
    } catch (_) {}
    return null;
  }
}

/// Bus léger partagé entre le bandeau flottant PayBridge et les boutons rapides
/// de la caisse : dès qu'on clique sur Bankily / Bimbank / Masrivi / Sedad,
/// le paiement correspondant est réclamé et la notification disparaît aussitôt.
class PayBridgeLiveBus {
  static final List<PayBridgeEvent> _unclaimed = [];
  static final Set<String> _dismissedIds = {};
  static final List<void Function()> _listeners = [];

  static List<PayBridgeEvent> get unclaimed => _unclaimed
      .where((e) => e.status == 'UNCLAIMED' && !_dismissedIds.contains(e.id))
      .toList();

  static void addListener(void Function() cb) {
    if (!_listeners.contains(cb)) _listeners.add(cb);
  }

  static void removeListener(void Function() cb) {
    _listeners.remove(cb);
  }

  static void _notify() {
    for (final cb in List<void Function()>.from(_listeners)) {
      try {
        cb();
      } catch (_) {}
    }
  }

  static void updateEvents(List<PayBridgeEvent> events) {
    _unclaimed
      ..clear()
      ..addAll(events.where((e) => e.status == 'UNCLAIMED'));
    _notify();
  }

  static void dismissLocal(String eventId) {
    _dismissedIds.add(eventId);
    _unclaimed.removeWhere((e) => e.id == eventId);
    _notify();
  }

  static String normalizeWallet(String raw) {
    final c = raw.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (c.contains('BIM')) return 'BIMBANK';
    if (c.contains('BANKILY') || c.contains('BPAY')) return 'BANKILY';
    if (c.contains('SEDAD')) return 'SEDAD';
    if (c.contains('MASRIVI')) return 'MASRIVI';
    if (c.contains('CLICK')) return 'CLICK';
    return c;
  }

  static PayBridgeEvent? findMatching({
    required String wallet,
    required double amountMru,
  }) {
    final w = normalizeWallet(wallet);
    for (final e in unclaimed) {
      if (normalizeWallet(e.wallet) == w &&
          (e.amountMru - amountMru).abs() <= 0.51) {
        return e;
      }
    }
    return null;
  }
}
