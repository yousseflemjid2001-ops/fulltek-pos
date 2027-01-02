import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../l10n/pos_i18n.dart';
import '../models/backoffice_models.dart';
import '../models/market_models.dart';
import '../models/pos_models.dart';
import '../services/catalog_mapper.dart';
import '../services/customer_display_bridge.dart';
import '../services/depot_pos_link_service.dart';
import '../services/http_bridge.dart';
import '../services/local_storage.dart';
import '../services/menu_ai_design.dart';
import '../services/receipt_formatter.dart';
import '../services/web_printer.dart';
import 'market_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/qr_code_widget.dart';

typedef HttpBridgeFn = Future<HttpBridgeResponse> Function(
  String method,
  String url, {
  Map<String, String>? headers,
  String? body,
});

/// Version visible dans la barre d'en-tête (alignée sur ft-offline-sw.js CACHE_NAME).
const String kFullTekWebVersion = 'v277';

class PosStore extends ChangeNotifier {
  final HttpBridgeFn _httpRequest;
  final MarketStore market = MarketStore();

  FullTekThemeId _themeId = FullTekThemeId.emeraldNight;
  String _lang = 'fr';
  StaffMember? _currentStaff;

  String apiBaseUrl = const String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api.full-tek.com',
  );
  String? cloudJwtToken;
  bool isSyncing = false;
  String? lastSyncMessage;

  bool lanConnected = true;
  bool cloudConnected = false;
  String catalogSource = 'offline_demo'; // offline_demo | cloud_api
  bool isLoadingCatalog = false;
  DateTime? lastCatalogSyncAt;

  OfflineLicenseInfo license = OfflineLicenseInfo(
    tenantName: 'Full·Tek Resto',
    code12: '',
    expiresAt: DateTime.now().add(const Duration(days: 30)),
    ed25519Verified: false,
  );
  List<PosProfile> profiles = [];
  List<StaffMember> staff = [];
  List<MenuCategory> categories = [];
  List<MenuItem> menuItems = [];
  List<DiningZone> zones = [];
  List<DiningTable> tables = [];
  List<VipReservation> reservations = [];
  List<KarniCustomer> karniCustomers = [];
  List<PrivilegeCardCustomer> privilegeCards = [
    const PrivilegeCardCustomer(
      id: 'VIP-1',
      cardCode: 'VIP-1001',
      name: 'Client Privilège Or',
      phone: '+222 46 00 11 22',
      tier: 'Or',
      discountPercent: 10.0,
      points: 120,
      totalSpentMru: 12000,
    ),
    const PrivilegeCardCustomer(
      id: 'VIP-2',
      cardCode: 'VIP-1002',
      name: 'Client Privilège Platine',
      phone: '+222 36 11 22 33',
      tier: 'Platine',
      discountPercent: 15.0,
      points: 250,
      totalSpentMru: 25000,
    ),
  ];
  List<DeliveryZone> deliveryZones = [];
  bool deliveryFeeEnabled = true;
  bool xzShowByFamily = false;
  bool xzShowByArticle = false;
  bool xzShowByCustomer = false;
  int businessDayCutoffHour = 5; // 5h00 du matin par défaut (ventes entre 00h et 05h rattachées à la journée de la veille)
  bool blockZWhenOpenTables = true; // Interdit la clôture Z s'il reste des tables ou commandes en cours
  bool autoLocalBackupOnZ = true; // Sauvegarde locale automatique (.fulltek.json) sur le PC lors de chaque clôture Z
  double uiZoom = 1.0;
  List<Ingredient> ingredients = [];
  List<RecipeBomLine> recipesBom = [];
  Map<String, Map<String, dynamic>> recipeTechSheets = {};
  List<Map<String, dynamic>> subRecipes = [];
  String stockValuationMode = 'PMP'; // 'PMP' | 'LAST_PURCHASE'
  Map<String, double> lastPurchasePriceByIngId = {};

  // Direct ESC/POS Print Bridge (zero preview, USB / Network RJ45+Wi-Fi / DB9 / Bluetooth)
  String printBridgeUrl = 'http://127.0.0.1:19100';
  bool silentDirectPrintEnabled = true;
  bool showReduceFullscreenButton = true;
  bool kdsScreensEnabled = true;
  bool customerCallScreenEnabled = true;
  String ticketLanguageMode = 'BILINGUAL'; // FR | AR | BILINGUAL
  bool receiptTicketOff = false; // Admin-only eco-paper mode: skips CAISSE customer receipt (prep slips still print)
  /// Per-wallet merchant QR image (base64 data URL) & account number for 2nd-screen Customer Display (CFD).
  /// Key = uppercase wallet code (BANKILY, MASRIVI, SEDAD, BIMBANK, CLICK, or custom wallet name).
  Map<String, Map<String, String>> walletMerchantQr = {};
  /// Multi-Postes: terminal-specific display name & hidden families/articles (local to this PC, never deletes global catalog).
  String posTerminalName = 'Poste 1 · Caisse Principale';
  Set<String> hiddenCategoryIdsOnTerminal = {};
  Set<String> hiddenMenuItemIdsOnTerminal = {};
  bool printBridgeConnected = false;
  String? printBridgeVersion;

  // LAN Relay (Multi-Caisses / Tablettes / KDS sans Internet sur le Wi-Fi local)
  bool lanRelayEnabled = true;
  String lanRelayUrl = 'http://127.0.0.1:19100';
  bool lanRelayConnected = false;
  List<String> lanRelayHostIps = [];
  bool lanRelayPosWebAvailable = false;
  int _lanRelayRev = -1;
  DateTime? lanRelayLastSyncAt;
  String? lanRelayLastError;

  // Journal distribué des Mises à zéro (Purge Epoch) — Online (Cloud) + Offline (LAN)
  List<Map<String, dynamic>> _purgeEvents = [];
  final Set<String> _appliedPurgeIds = <String>{};

  String get _scopedPurgeEventsKey {
    final tc = tenantCode.trim();
    return tc.isNotEmpty
        ? 'fulltek_purge_events_v1_$tc'
        : 'fulltek_purge_events_v1';
  }

  String get _scopedAppliedPurgesKey {
    final tc = tenantCode.trim();
    return tc.isNotEmpty
        ? 'fulltek_applied_purges_v1_$tc'
        : 'fulltek_applied_purges_v1';
  }

  void _restorePurgeEvents() {
    if (!_enablePersistence) return;
    try {
      final rawEv = localStorageRead(_scopedPurgeEventsKey);
      if (rawEv != null && rawEv.trim().isNotEmpty) {
        final list = jsonDecode(rawEv);
        if (list is List) {
          _purgeEvents = list
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .take(30)
              .toList();
        }
      }
      final rawAck = localStorageRead(_scopedAppliedPurgesKey);
      if (rawAck != null && rawAck.trim().isNotEmpty) {
        final list = jsonDecode(rawAck);
        if (list is List) {
          _appliedPurgeIds
            ..clear()
            ..addAll(list.map((e) => '$e').where((s) => s.isNotEmpty));
        }
      }
    } catch (_) {}
  }

  void _savePurgeEvents() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _scopedPurgeEventsKey,
        jsonEncode(_purgeEvents.take(30).toList()),
      );
      localStorageWrite(
        _scopedAppliedPurgesKey,
        jsonEncode(_appliedPurgeIds.toList()),
      );
    } catch (_) {}
  }

  /// Rejoue sur le Cloud une Mise à zéro effectuée hors-ligne dès le retour d'Internet.
  Future<void> _flushPendingCloudPurges() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    bool changed = false;
    for (int i = 0; i < _purgeEvents.length; i++) {
      final ev = _purgeEvents[i];
      if (ev['cloudSynced'] == true) continue;
      if ('${ev['byDeviceId'] ?? ''}' != lanDeviceId) continue;
      final opts = ev['options'] is Map
          ? Map<String, dynamic>.from(ev['options'] as Map)
          : <String, dynamic>{};
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/backoffice/purge',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'purgeId': '${ev['id'] ?? ''}',
            'atMs': ev['atMs'] ?? DateTime.now().millisecondsSinceEpoch,
            'byDeviceId': lanDeviceId,
            'byTerminal': '${ev['byTerminal'] ?? posTerminalName}',
            ...opts,
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          _purgeEvents[i] = {...ev, 'cloudSynced': true};
          changed = true;
        }
      } catch (_) {}
    }
    if (changed) _savePurgeEvents();
  }
  String lanDeviceId =
      'DEV-${DateTime.now().millisecondsSinceEpoch % 100000}-${math.Random().nextInt(0xFFFF).toRadixString(16).padLeft(4, '0')}';
  final Set<String> _lanClosedOrderIds = {};
  Timer? _lanPollTimer;
  Timer? _livePushDebounceTimer;
  bool _lanSyncInFlight = false;
  int _lanConsecutiveFailures = 0;

  // ── Single-Session Anti-Concurrent Login Lock (Multi-PC & Multi-Tab) ──
  String? _sessionDeviceIdCache;
  Timer? _sessionHeartbeatTimer;
  Timer? _marketCloudPushDebounce;
  Timer? _lanLedgerPushDebounce;
  bool _marketCloudSyncInFlight = false;
  String? _activeSessionKey;
  String? sessionLockNotice;
  bool lastLoginWasSessionConflict = false;

  String get sessionDeviceId {
    if (_sessionDeviceIdCache != null && _sessionDeviceIdCache!.isNotEmpty) {
      return _sessionDeviceIdCache!;
    }
    final saved = sessionStorageRead('ft_pos_tab_device_id');
    if (saved != null && saved.trim().isNotEmpty) {
      _sessionDeviceIdCache = saved.trim();
      return _sessionDeviceIdCache!;
    }
    final gen =
        '$lanDeviceId-T${DateTime.now().millisecondsSinceEpoch % 100000}-${math.Random().nextInt(0xFFFF).toRadixString(16).padLeft(4, '0')}';
    _sessionDeviceIdCache = gen;
    sessionStorageWrite('ft_pos_tab_device_id', gen);
    return gen;
  }

  String _staffSessionKey(StaffMember member) {
    if (member.role == PosRole.owner) return 'staff:owner';
    final cleanName = member.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    final cleanPin = member.pinCode.trim();
    return 'staff:${cleanName}_$cleanPin';
  }

  String get _localSessionLockKey =>
      'ft_active_sessions_${tenantCode.trim().toUpperCase()}';

  Map<String, dynamic> _readLocalSessionMap() {
    try {
      final raw = localStorageRead(_localSessionLockKey);
      if (raw == null || raw.trim().isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return {};
  }

  void _writeLocalSessionMap(Map<String, dynamic> map) {
    try {
      localStorageWrite(_localSessionLockKey, jsonEncode(map));
    } catch (_) {}
  }

  String? _checkOrClaimLocalTabLock(
    String sessionKey, {
    required String staffName,
    bool force = false,
  }) {
    if (!_enablePersistence) return null;
    const ttlMs = 150 * 1000;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final map = _readLocalSessionMap();
    map.removeWhere((_, v) {
      if (v is! Map) return true;
      final last = (v['lastSeenMs'] as num?)?.toInt() ?? 0;
      return (nowMs - last) > ttlMs;
    });
    final existing = map[sessionKey];
    if (!force && existing is Map) {
      final otherDev = '${existing['deviceId'] ?? ''}'.trim();
      if (otherDev.isNotEmpty && otherDev != sessionDeviceId) {
        final otherTerm = '${existing['terminalName'] ?? 'un autre onglet/poste'}'.trim();
        return 'Cet utilisateur ($staffName) est déjà en cours d\'utilisation sur un autre onglet ou poste ($otherTerm). Fermez l\'autre session d\'abord.';
      }
    }
    map[sessionKey] = {
      'deviceId': sessionDeviceId,
      'terminalName': posTerminalName,
      'staffName': staffName,
      'lastSeenMs': nowMs,
    };
    _writeLocalSessionMap(map);
    return null;
  }

  void _releaseLocalTabLock({String? sessionKey}) {
    if (!_enablePersistence) return;
    final map = _readLocalSessionMap();
    if (sessionKey == null || sessionKey == '*') {
      map.removeWhere((_, v) =>
          v is Map && '${v['deviceId'] ?? ''}'.trim() == sessionDeviceId);
    } else {
      final existing = map[sessionKey];
      if (existing is Map &&
          '${existing['deviceId'] ?? ''}'.trim() == sessionDeviceId) {
        map.remove(sessionKey);
      }
    }
    _writeLocalSessionMap(map);
  }

  Future<String?> claimStaffSession(
    StaffMember member, {
    bool force = false,
  }) async {
    lastLoginWasSessionConflict = false;
    final key = _staffSessionKey(member);

    // 1. Instant local cross-tab check (works even offline on same PC)
    final localErr = _checkOrClaimLocalTabLock(
      key,
      staffName: member.name,
      force: force,
    );
    if (localErr != null) {
      lastLoginWasSessionConflict = true;
      return localErr;
    }

    // 2. Cloud API cross-PC lock check
    final jwt = cloudJwtToken;
    if (jwt != null && jwt.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/session/claim',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $jwt',
          },
          body: jsonEncode({
            'sessionKey': key,
            'staffName': member.name,
            'staffRole': member.role.name.toUpperCase(),
            'deviceId': sessionDeviceId,
            'terminalName': posTerminalName,
            'force': force,
          }),
        );
        if (res.statusCode == 409) {
          _releaseLocalTabLock(sessionKey: key);
          lastLoginWasSessionConflict = true;
          try {
            final d = jsonDecode(res.body) as Map<String, dynamic>;
            final msg = '${d['message'] ?? ''}'.trim();
            if (msg.isNotEmpty) return msg;
          } catch (_) {}
          return 'Cet utilisateur (${member.name}) est déjà en cours d\'utilisation sur un autre poste. Déconnectez l\'autre poste d\'abord.';
        }
      } catch (_) {
        // Offline-first resilience: do not block cashier if internet is down
      }
    }

    _activeSessionKey = key;
    sessionLockNotice = null;
    _startSessionHeartbeat();
    return null;
  }

  void _startSessionHeartbeat() {
    _sessionHeartbeatTimer?.cancel();
    if (!_enablePersistence) return;
    _sessionHeartbeatTimer = Timer.periodic(
      const Duration(seconds: 40),
      (_) => _sendSessionHeartbeat(),
    );
  }

  Future<void> _sendSessionHeartbeat() async {
    final key = _activeSessionKey;
    final staffNow = _currentStaff;
    if (key == null || key.isEmpty || staffNow == null) return;

    // 1. Check & refresh local cross-tab lock
    final map = _readLocalSessionMap();
    final existing = map[key];
    if (existing is Map) {
      final ownerDev = '${existing['deviceId'] ?? ''}'.trim();
      if (ownerDev.isNotEmpty && ownerDev != sessionDeviceId) {
        final otherTerm = '${existing['terminalName'] ?? 'un autre onglet'}';
        _handleSessionTakenOver(
          'Votre session a été reprise sur un autre poste ($otherTerm). Ce poste a été verrouillé pour protéger votre caisse X/Z.',
        );
        return;
      }
    }
    map[key] = {
      'deviceId': sessionDeviceId,
      'terminalName': posTerminalName,
      'staffName': staffNow.name,
      'lastSeenMs': DateTime.now().millisecondsSinceEpoch,
    };
    _writeLocalSessionMap(map);

    // 2. Cloud API cross-PC heartbeat
    final jwt = cloudJwtToken;
    if (jwt == null || jwt.isEmpty || accountOffline) return;
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/session/heartbeat',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $jwt',
        },
        body: jsonEncode({
          'sessionKey': key,
          'deviceId': sessionDeviceId,
          'terminalName': posTerminalName,
        }),
      );
      if (res.statusCode == 409) {
        String msg =
            'Votre session a été reprise sur un autre poste. Ce poste a été verrouillé pour protéger votre caisse X/Z.';
        try {
          final d = jsonDecode(res.body) as Map<String, dynamic>;
          final m = '${d['message'] ?? ''}'.trim();
          if (m.isNotEmpty) msg = m;
        } catch (_) {}
        _handleSessionTakenOver(msg);
      }
    } catch (_) {}
  }

  void _handleSessionTakenOver(String notice) {
    _sessionHeartbeatTimer?.cancel();
    _activeSessionKey = null;
    _currentStaff = null;
    sessionLockNotice = notice;
    notifyListeners();
  }

  void releaseCurrentSession({bool releaseAllForDevice = false}) {
    _sessionHeartbeatTimer?.cancel();
    final key = releaseAllForDevice ? '*' : (_activeSessionKey ?? '*');
    _activeSessionKey = null;
    _releaseLocalTabLock(sessionKey: key);

    final jwt = cloudJwtToken;
    if (jwt != null && jwt.isNotEmpty && !accountOffline) {
      Future.microtask(() async {
        try {
          await _httpRequest(
            'POST',
            '$apiBaseUrl/api/pos/session/release',
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $jwt',
            },
            body: jsonEncode({
              'sessionKey': key,
              'deviceId': sessionDeviceId,
            }),
          );
        } catch (_) {}
      });
    }
  }

  int _marketCloudFailures = 0;
  int _lastMarketSyncLatencyMs = 0;
  bool _marketCloudDirty = false;
  bool _marketCloudVerifiedOnce = false;
  bool _marketFetchInFlight = false;
  int _lastSeenMarketRev = -1;
  int _marketPollTick = 0;

  Duration _adaptiveMarketSyncDelay({bool immediate = false}) {
    if (_marketCloudFailures >= 3) return const Duration(seconds: 15);
    if (_marketCloudFailures >= 1) return const Duration(seconds: 8);
    if (_lastMarketSyncLatencyMs > 2500) return const Duration(seconds: 5);
    return immediate
        ? const Duration(milliseconds: 350)
        : const Duration(milliseconds: 1200);
  }

  void _scheduleLanLedgerPush({bool immediate = false}) {
    if (!_enablePersistence) return;
    if (!lanRelayEnabled || _cleanLanRelayBase.isEmpty) return;
    _lanLedgerPushDebounce?.cancel();
    _lanLedgerPushDebounce = Timer(
      immediate
          ? const Duration(milliseconds: 120)
          : const Duration(milliseconds: 650),
      () => pushLanRelayState(),
    );
  }

  void _scheduleMarketCloudPush({bool immediate = false}) {
    if (!_enablePersistence) return;
    if (tenantModule != 'market' &&
        !Uri.base.host.toLowerCase().contains('market.')) {
      return;
    }
    _marketCloudDirty = true;
    // Toujours synchroniser en direct sur le Réseau Local (Wi-Fi / LAN 19100) même sans Internet !
    _scheduleLanLedgerPush(immediate: immediate);
    final jwt = cloudJwtToken;
    if (jwt == null || jwt.isEmpty || accountOffline) return;
    _marketCloudPushDebounce?.cancel();
    _marketCloudPushDebounce = Timer(
      _adaptiveMarketSyncDelay(immediate: immediate),
      () => pushMarketCloudState(),
    );
  }

  bool _marketCloudSyncPending = false;
  int _lastCloudChunkedCatalogTs = -1;
  String? lastMarketCloudError;

  Future<bool> pushMarketCloudState({
    void Function(int sentArticles, int totalArticles, int chunkIndex, int totalChunks)?
        onChunkProgress,
    bool waitIfInFlight = false,
  }) async {
    final jwt = cloudJwtToken;
    if (jwt == null || jwt.isEmpty) {
      lastMarketCloudError = 'Non connecté au Cloud (JWT absent).';
      return false;
    }
    if (tenantCode.trim().isNotEmpty) {
      market.bindTenant(tenantCode);
    }
    if (_marketCloudSyncInFlight) {
      if (waitIfInFlight) {
        for (int w = 0; w < 60 && _marketCloudSyncInFlight; w++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }
      if (_marketCloudSyncInFlight) {
        _marketCloudSyncPending = true;
        return false;
      }
    }
    _marketCloudPushDebounce?.cancel();
    _marketCloudSyncInFlight = true;
    lastMarketCloudError = null;
    final sw = Stopwatch()..start();
    try {
      // Laisser la frame UI se terminer avant l'encodage JSON pour éviter tout freeze
      await Future<void>.delayed(Duration.zero);

      final isLargeCatalog = market.articles.length > 800;
      final chunkSyncedArticleIds = <String>[];
      if (isLargeCatalog &&
          (market.dirtyCloudArticleIds.isNotEmpty ||
              market.catalogUpdatedAtMs != _lastCloudChunkedCatalogTs)) {
        // Delta Upload intelligent + Staging SQLite Atomique :
        // - 1 article modifié -> 1 requête (~600 octets en 40ms)
        // - 15 000 articles -> 15 lots de 1 000 articles (~350 Ko/lot) avec 3 tentatives auto par lot
        final dirtySet = Set<String>.from(market.dirtyCloudArticleIds);
        final artsToSend = dirtySet.isNotEmpty
            ? market.articles.where((a) => dirtySet.contains(a.id)).toList()
            : List<MarketArticle>.from(market.articles);
        if (artsToSend.isNotEmpty) {
          const chunkSize = 1000;
          final totalArts = artsToSend.length;
          final totalChunks = (totalArts / chunkSize).ceil();
          final uploadId =
              'up_${sessionDeviceId}_${DateTime.now().millisecondsSinceEpoch}';
          bool allChunksOk = true;
          for (int ci = 0; ci < totalChunks; ci++) {
            final start = ci * chunkSize;
            final end = (start + chunkSize).clamp(0, totalArts);
            onChunkProgress?.call(start, totalArts, ci + 1, totalChunks);
            final chunkArts = artsToSend
                .sublist(start, end)
                .map((e) => e.toJson())
                .toList();
            final chunkBody = jsonEncode({
              'uploadId': uploadId,
              'deviceId': sessionDeviceId,
              'terminalName': posTerminalName,
              'chunkIndex': ci,
              'totalChunks': totalChunks,
              'replaceAll': false,
              'catalogUpdatedAtMs': market.catalogUpdatedAtMs,
              'deletedArticleIds': market.deletedArticleIds.toList(),
              if (ci == 0)
                'taxonomy': market.taxonomy.map((e) => e.toJson()).toList(),
              if (ci == 0)
                'brands': market.brands.map((e) => e.toJson()).toList(),
              if (ci == 0)
                'promotions': market.promotions.map((e) => e.toJson()).toList(),
              'articles': chunkArts,
            });
            HttpBridgeResponse? cRes;
            for (int attempt = 0; attempt < 3; attempt++) {
              cRes = await _httpRequest(
                'POST',
                '$apiBaseUrl/api/pos/market/articles/chunk',
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $jwt',
                },
                body: chunkBody,
              );
              if (cRes.statusCode >= 200 && cRes.statusCode < 300) break;
              await Future<void>.delayed(
                  Duration(milliseconds: 500 * (attempt + 1)));
            }
            if (cRes == null || cRes.statusCode < 200 || cRes.statusCode >= 300) {
              allChunksOk = false;
              lastMarketCloudError =
                  'Échec envoi lot ${ci + 1}/$totalChunks (HTTP ${cRes?.statusCode ?? 0})';
              break;
            }
            onChunkProgress?.call(end, totalArts, ci + 1, totalChunks);
            if (ci == totalChunks - 1) {
              try {
                final cd = jsonDecode(cRes.body);
                if (cd is Map && cd['rev'] is num) {
                  final r = (cd['rev'] as num).toInt();
                  if (r > 0) _lastSeenMarketRev = r;
                }
              } catch (_) {}
            }
            if (totalChunks > 1) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
            }
          }
          if (allChunksOk) {
            if (dirtySet.isNotEmpty && dirtySet.length <= 2000) {
              chunkSyncedArticleIds.addAll(dirtySet);
            }
            market.dirtyCloudArticleIds.removeAll(dirtySet);
            _lastCloudChunkedCatalogTs = market.catalogUpdatedAtMs;
          } else {
            _marketCloudDirty = true;
            _marketCloudFailures = (_marketCloudFailures + 1).clamp(0, 6);
            return false;
          }
        } else {
          _lastCloudChunkedCatalogTs = market.catalogUpdatedAtMs;
        }
      }

      final snap = market.exportSnapshot();
      if (isLargeCatalog) {
        snap.remove('articles');
      }
      final encodedBody = jsonEncode({
        'deviceId': sessionDeviceId,
        'terminalName': posTerminalName,
        'appliedPurgeIds': _appliedPurgeIds.toList(),
        'compactResponse': isLargeCatalog,
        'omitArticles': isLargeCatalog,
        if (chunkSyncedArticleIds.isNotEmpty)
          'chunkSyncedArticleIds': chunkSyncedArticleIds,
        'payload': snap,
      });
      await Future<void>.delayed(Duration.zero);
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/market/state',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $jwt',
        },
        body: encodedBody,
      );
      sw.stop();
      _lastMarketSyncLatencyMs = sw.elapsedMilliseconds;
      final ok = res.statusCode >= 200 && res.statusCode < 300;
      if (ok) {
        if (accountOffline || !cloudConnected) {
          accountOffline = false;
          cloudConnected = true;
        }
        _marketCloudFailures = 0;
        _marketCloudDirty = false;
        try {
          final respData = jsonDecode(res.body);
          if (respData is Map) {
            final rev = (respData['rev'] as num?)?.toInt();
            if (rev != null && rev > 0) _lastSeenMarketRev = rev;
            final purgedNow = _ingestRemotePurgeEvents(
              respData['purgeEvents'] ??
                  (respData['payload'] is Map
                      ? (respData['payload'] as Map)['purgeEvents']
                      : null),
            );
            if (respData['payload'] is Map) {
              final pMap = Map<String, dynamic>.from(respData['payload'] as Map);
              if (respData['staleRejected'] == true || purgedNow) {
                market.importSnapshot(pMap, notify: true);
                notifyListeners();
              } else {
                final merged = market.mergeTransactionalLedgers(
                  pMap,
                  notify: true,
                  syncArticlesFromCloud: true,
                );
                if (merged) notifyListeners();
              }
            }
          }
        } catch (_) {}
      } else {
        _marketCloudDirty = true;
        _marketCloudFailures = (_marketCloudFailures + 1).clamp(0, 6);
      }
      return ok;
    } catch (_) {
      sw.stop();
      _lastMarketSyncLatencyMs = sw.elapsedMilliseconds;
      _marketCloudDirty = true;
      _marketCloudFailures = (_marketCloudFailures + 1).clamp(0, 6);
      return false;
    } finally {
      _marketCloudSyncInFlight = false;
      if (_marketCloudSyncPending) {
        _marketCloudSyncPending = false;
        _scheduleMarketCloudPush(immediate: false);
      }
    }
  }

  /// Sauvegarde sur le Cloud SQLite (table `tenant_repair_audits` + `audit_logs`)
  /// l'empreinte Avant / Après d'une réparation contrôlée de stock (idempotente par `repairUid`).
  Future<bool> pushCloudStockRepairAudit(MarketStockRepairAudit audit) async {
    final jwt = cloudJwtToken;
    if (jwt == null || jwt.isEmpty) return false;
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/market/repair-audits',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $jwt',
        },
        body: jsonEncode({
          'repairUid': audit.repairUid,
          'actor': audit.actor,
          'reason': audit.reason,
          'affectedCount': audit.items.length,
          'before': audit.items
              .map((e) => {
                    'articleId': e.articleId,
                    'sku': e.sku,
                    'barcode': e.barcode,
                    'articleName': e.articleName,
                    'unit': e.unit,
                    'stock': e.stockBefore,
                  })
              .toList(),
          'after': audit.items
              .map((e) => {
                    'articleId': e.articleId,
                    'sku': e.sku,
                    'barcode': e.barcode,
                    'articleName': e.articleName,
                    'unit': e.unit,
                    'stock': e.stockAfter,
                    'cause': e.cause,
                  })
              .toList(),
        }),
      );
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<void> fetchMarketCloudState({bool force = false}) async {
    final jwt = cloudJwtToken;
    if (jwt == null || jwt.isEmpty) return;
    if (_marketFetchInFlight || _marketCloudSyncInFlight) return;
    _marketFetchInFlight = true;
    if (tenantCode.trim().isNotEmpty) {
      market.bindTenant(tenantCode);
    }
    try {
      final canUseSinceRev = !force &&
          _marketCloudVerifiedOnce &&
          _lastSeenMarketRev > 0 &&
          !_marketCloudDirty;
      final urlStr = canUseSinceRev
          ? '$apiBaseUrl/api/pos/market/state?sinceRev=$_lastSeenMarketRev'
          : '$apiBaseUrl/api/pos/market/state';
      final res = await _httpRequest(
        'GET',
        urlStr,
        headers: {'Authorization': 'Bearer $jwt'},
      );
      if (res.statusCode < 200 || res.statusCode >= 300) return;
      if (accountOffline || !cloudConnected) {
        accountOffline = false;
        cloudConnected = true;
      }
      final d = jsonDecode(res.body);
      if (d is! Map) return;
      final rev = (d['rev'] as num?)?.toInt() ?? 0;
      if (d['notModified'] == true) {
        final purgedFast = _ingestRemotePurgeEvents(d['purgeEvents']);
        if (purgedFast) {
          _lastSeenMarketRev = -1;
          notifyListeners();
        }
        return;
      }
      if (!force &&
          _marketCloudVerifiedOnce &&
          rev > 0 &&
          rev == _lastSeenMarketRev &&
          !_marketCloudDirty) {
        return;
      }
      _marketCloudVerifiedOnce = true;
      if (d['hasData'] == true && d['payload'] is Map) {
        final cloudMap = Map<String, dynamic>.from(d['payload'] as Map);
        // Appliquer d'abord toute Mise à zéro Cloud AVANT de vérifier localHasUnsynced !
        final purgedFromCloud = _ingestRemotePurgeEvents(
          d['purgeEvents'] ?? cloudMap['purgeEvents'],
        );
        final cloudTs = (cloudMap['updatedAtMs'] as num?)?.toInt() ?? 0;
        final localTs = market.localUpdatedAtMs;
        if (rev > 0) _lastSeenMarketRev = rev;

        if (purgedFromCloud) {
          market.importSnapshot(cloudMap, notify: true);
          _lastCloudChunkedCatalogTs = market.catalogUpdatedAtMs;
          notifyListeners();
          return;
        }

        // Vérifier si le poste local possède des ventes/réceptions/mouvements/articles
        // créés hors-ligne qui ne sont pas encore dans le snapshot Cloud !
        Set<String> extractIds(dynamic rawList) {
          final out = <String>{};
          if (rawList is List) {
            for (final it in rawList) {
              if (it is Map && it['id'] != null) {
                final id = '${it['id']}'.trim();
                if (id.isNotEmpty) out.add(id);
              }
            }
          }
          return out;
        }

        final cloudSaleIds = extractIds(cloudMap['saleRecords']);
        final cloudReceiptIds = extractIds(cloudMap['receipts']);
        final cloudMoveIds = extractIds(cloudMap['movements']);
        final localHasUnsynced =
            market.dirtyCloudArticleIds.isNotEmpty ||
                market.saleRecords.any((s) => !cloudSaleIds.contains(s.id)) ||
                market.receipts.any((r) => !cloudReceiptIds.contains(r.id)) ||
                market.movements.any((m) => !cloudMoveIds.contains(m.id));

        // 1. Toujours fusionner les ventes/mouvements/BR des autres caisses (C1 ↔ C2 ↔ C3)
        //    même en cas de décalage d'horloge Windows entre postes !
        final mergedNew = market.mergeTransactionalLedgers(cloudMap, notify: true);
        // 2. Si ce poste a des opérations locales non encore présentes sur le Cloud
        //    (ex: vente faite hors-ligne avant reconnexion Wi-Fi), on pousse au Cloud !
        if (localHasUnsynced ||
            _marketCloudDirty ||
            (localTs > 0 && localTs > cloudTs)) {
          await pushMarketCloudState();
        } else {
          market.importSnapshot(cloudMap, notify: true);
          _lastCloudChunkedCatalogTs = market.catalogUpdatedAtMs;
        }
        // Toujours notifier PosStore pour rafraîchir immédiatement Trésorerie, Tableau de Bord & Aperçu Ventes !
        if (mergedNew || force) {
          notifyListeners();
        } else {
          notifyListeners();
        }
      } else if (market.hasLocalSavedData) {
        // First time syncing this Market tenant to Cloud: upload existing local articles/stock
        await pushMarketCloudState();
      }
    } catch (_) {
    } finally {
      _marketFetchInFlight = false;
    }
  }

  Future<void> _verifyRestoredSession() async {
    final staffNow = _currentStaff;
    if (staffNow == null) return;
    final err = await claimStaffSession(staffNow, force: false);
    if (err != null) {
      _currentStaff = null;
      sessionLockNotice = err;
      notifyListeners();
    }
  }

  String _nextUniqueOrderId() =>
      'ORD-$lanDeviceId-${++_ticketCounter}-${DateTime.now().millisecondsSinceEpoch % 10000}';

  String _nextUniqueKdsId({bool isVoid = false}) =>
      '${isVoid ? 'KDS-VOID' : 'KDS'}-$lanDeviceId-${_kdsCounter++}-${DateTime.now().millisecondsSinceEpoch % 10000}';

  void _scheduleLiveStatePush({
    bool immediate = false,
    List<String> newlyClosedOrderIds = const [],
  }) {
    if (immediate || newlyClosedOrderIds.isNotEmpty) {
      _livePushDebounceTimer?.cancel();
      if (lanRelayEnabled) {
        Future.microtask(
          () => pushLanRelayState(newlyClosedOrderIds: newlyClosedOrderIds),
        );
      }
      Future.microtask(
        () => pushCloudLiveState(newlyClosedOrderIds: newlyClosedOrderIds),
      );
      return;
    }
    _livePushDebounceTimer?.cancel();
    _livePushDebounceTimer = Timer(const Duration(milliseconds: 600), () {
      if (lanRelayEnabled) {
        pushLanRelayState();
      }
      pushCloudLiveState();
    });
  }

  // 🔔 Notifications Super-Admin vers Propriétaire (Caisse & Back-Office)
  List<Map<String, dynamic>> ownerNotifications = [];
  final Set<String> _readNotificationIds = {};
  bool _fetchingNotifications = false;
  List<Map<String, dynamic>> discoveredUsbPrinters = [];
  List<Map<String, dynamic>> discoveredSerialPorts = [];
  List<Map<String, dynamic>> discoveredBluetoothPrinters = [];
  Map<String, Map<String, dynamic>> stationPrinters = {
    'CAISSE': {
      'label': 'Imprimante Caisse (Ticket Client)',
      'enabled': false,
      'type': 'usb', // usb | network | serial | bluetooth
      'target': '',
      'port': 9100,
      'paperWidth': 80,
      'autoCut': true,
      'openDrawer': true,
      'buzzer': false,
      'copies': 1,
    },
    'KITCHEN': {
      'label': 'Imprimante Cuisine (Plats chauds)',
      'enabled': false,
      'type': 'network',
      'target': '',
      'port': 9100,
      'paperWidth': 80,
      'autoCut': true,
      'openDrawer': false,
      'buzzer': true,
      'copies': 1,
    },
    'GRILL': {
      'label': 'Imprimante Grill / Four',
      'enabled': false,
      'type': 'network',
      'target': '',
      'port': 9100,
      'paperWidth': 80,
      'autoCut': true,
      'openDrawer': false,
      'buzzer': true,
      'copies': 1,
    },
    'BAR': {
      'label': 'Imprimante Bar / Café / Boissons',
      'enabled': false,
      'type': 'network',
      'target': '',
      'port': 9100,
      'paperWidth': 80,
      'autoCut': true,
      'openDrawer': false,
      'buzzer': false,
      'copies': 1,
    },
    'KIOSK': {
      'label': 'Imprimante Borne Client (Kiosk)',
      'enabled': false,
      'type': 'usb',
      'target': '',
      'port': 9100,
      'paperWidth': 80,
      'autoCut': true,
      'openDrawer': false,
      'buzzer': false,
      'copies': 1,
    },
  };

  // Back-Office ERP state (persisted to Cloud API SQLite + PostgreSQL)
  List<RestoSupplier> restoSuppliers = [];
  List<RestoPurchase> restoPurchases = [];
  List<RestoExpense> restoExpenses = [];
  List<RestoB2bInvoice> restoInvoices = [];
  bool isLoadingBackOffice = false;

  double freeDeliveryAboveMru = DeliveryZone.freeDeliveryAboveMru;
  ServiceMode _serviceMode = ServiceMode.dineIn;
  DeliveryZone? _selectedDeliveryZone;
  int _takeawayCounter = 43;

  final Map<String, PosOrder> _openOrdersById = {};
  final List<PosOrder> _completedOrders = [];
  final List<PosOrder> _trainingOrders = [];
  final Map<String, double> _orderFoodCostById = {};
  final List<ReturnRemakeCompRecord> _remakeRecords = [];
  final List<CashClosingZ> _closingsZ = [];
  final List<SyncQueueItem> _syncQueue = [];
  final List<KdsTicket> _kdsTickets = [];

  bool _trainingMode = false;
  double _todayRemakeWasteMru = 0.0;
  DateTime? _lastZClosedAt;
  String? lastCheckoutError;
  final bool _enablePersistence;

  String? _activeOrderId;
  int _ticketCounter = 1042;
  int _lineCounter = 1;
  int _syncCounter = 1;
  int _kdsCounter = 1;

  static const bool kOfflineOnlyMode =
      bool.fromEnvironment('OFFLINE_ONLY', defaultValue: false);

  PosStore({HttpBridgeFn? httpRequest, bool? enablePersistence})
      : _httpRequest = httpRequest ?? httpBridgeRequest,
        _enablePersistence = enablePersistence ?? (kIsWeb || kOfflineOnlyMode) {
    market.onLocalChange = _scheduleMarketCloudPush;
    market.onImmediateCloudChange = () => _scheduleMarketCloudPush(immediate: true);
    _initSystemProfiles();
    deliveryZones = List<DeliveryZone>.from(DeliveryZone.nouakchottPresets);
    if (_enablePersistence) {
      // Production mode: never seed fake demo restaurant data; start clean
      // and load strictly from Cloud API (PostgreSQL/SQLite) or local DB.
      _resetTenantOperationalState();
      _restoreFromStorage();
      _restorePurgeEvents();
      _restoreOfflineCatalogCache();
      _restorePrinterConfigDedicated();
      _restoreLanRelayConfigDedicated();
      _restoreThirdPartySettlements();
      _restoreKarniCustomers();
      _restoreRestoSuppliers();
      _restoreTreasuryMovements();
      _restorePayrollEmployees();
      _restorePayrollTransactions();
      _restoreDeliveryDrivers();
      _restoreAccountingCapitalAndSettings();
      _startCloudAutoSyncTimer();
      if (cloudJwtToken != null &&
          cloudJwtToken!.isNotEmpty &&
          !accountOffline) {
        Future.microtask(_fetchErpFinancialStateFromCloud);
        if (tenantModule == 'market' ||
            Uri.base.host.toLowerCase().contains('market.')) {
          if (tenantCode.trim().isNotEmpty) {
            market.bindTenant(tenantCode);
          }
          Future.microtask(fetchMarketCloudState);
        }
      }
      Future.microtask(restorePrinterConfigFromBridge);
      if (kOfflineOnlyMode && !accountLoggedIn) {
        _seedMauritanianRestaurantData();
        accountLoggedIn = true;
        accountOffline = true;
        tenantCode = 'LOCAL-POS';
        tenantName = 'Mon Restaurant (Mode Local)';
        _saveToStorage();
      }
    } else {
      // Unit-test mode: keep deterministic seed fixture when persistence is disabled.
      _seedMauritanianRestaurantData();
    }
  }

  void _initSystemProfiles() {
    profiles = [
      PosProfile(
        id: 'prof-master',
        name: 'Administrateur (Master)',
        baseRole: PosRole.owner,
        permissions: Set<PosPermission>.from(PosPermission.values),
        isMaster: true,
      ),
      PosProfile(
        id: 'prof-supervisor',
        name: 'Superviseur / Gérant',
        baseRole: PosRole.manager,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.manager] ?? const {}),
      ),
      PosProfile(
        id: 'prof-cashier-z',
        name: 'Caissier (+ Impression Z)',
        baseRole: PosRole.cashier,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.cashier] ?? const {}),
      ),
      PosProfile(
        id: 'prof-cashier',
        name: 'Caissier (Sans Z)',
        baseRole: PosRole.cashier,
        permissions: {
          PosPermission.openTable,
          PosPermission.serveTable,
          PosPermission.editCovers,
          PosPermission.openRegister,
          PosPermission.takeOrders,
          PosPermission.checkout,
          PosPermission.splitBill,
          PosPermission.manageReservations,
          PosPermission.manageKarni,
        },
      ),
      PosProfile(
        id: 'prof-waiter',
        name: 'Serveur (Table / Salle)',
        baseRole: PosRole.waiter,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.waiter] ?? const {}),
      ),
      PosProfile(
        id: 'prof-bo-accountant',
        name: 'Back-Office · Comptable',
        baseRole: PosRole.accountant,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.accountant] ?? const {}),
      ),
      PosProfile(
        id: 'prof-bo-stock',
        name: 'Back-Office · Achats & Stock',
        baseRole: PosRole.stockKeeper,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.stockKeeper] ?? const {}),
      ),
    ];
  }

  static const _storageKey = 'fulltek_pos_state_v1';
  static const _printersStorageKey = 'fulltek_printers_cfg_v1';

  String _encodePrinterConfigPayload() {
    return jsonEncode({
      'printBridgeUrl': printBridgeUrl,
      'silentDirectPrintEnabled': silentDirectPrintEnabled,
      'showReduceFullscreenButton': showReduceFullscreenButton,
      'kdsScreensEnabled': kdsScreensEnabled,
      'customerCallScreenEnabled': customerCallScreenEnabled,
      'ticketLanguageMode': ticketLanguageMode,
      'receiptTicketOff': receiptTicketOff,
      'walletMerchantQr': walletMerchantQr,
      'posTerminalName': posTerminalName,
      'hiddenCategoryIdsOnTerminal': hiddenCategoryIdsOnTerminal.toList(),
      'hiddenMenuItemIdsOnTerminal': hiddenMenuItemIdsOnTerminal.toList(),
      'stationPrinters': stationPrinters,
    });
  }

  void _savePrinterConfigDedicated() {
    try {
      final payload = _encodePrinterConfigPayload();
      localStorageWrite(_printersStorageKey, payload);
      // Also persist directly on the Windows PC disk via Print Bridge so changing
      // Chrome profile / browser / clearing cache NEVER resets printers!
      if (_enablePersistence) {
        final base = printBridgeUrl.replaceAll(RegExp(r'/+$'), '');
        _httpRequest(
          'POST',
          '$base/config',
          headers: const {'Content-Type': 'application/json'},
          body: payload,
        ).catchError((_) => const HttpBridgeResponse(0, ''));
      }
    } catch (_) {}
  }

  bool _applyPrinterConfigMap(Map map, {bool onlyIfMissingOrDisabled = false}) {
    bool changed = false;
    if (!onlyIfMissingOrDisabled) {
      if (map['printBridgeUrl'] is String &&
          (map['printBridgeUrl'] as String).trim().isNotEmpty) {
        printBridgeUrl = (map['printBridgeUrl'] as String).trim();
        changed = true;
      }
      if (map['silentDirectPrintEnabled'] is bool) {
        silentDirectPrintEnabled = map['silentDirectPrintEnabled'] as bool;
        changed = true;
      }
      if (map['showReduceFullscreenButton'] is bool) {
        showReduceFullscreenButton = map['showReduceFullscreenButton'] as bool;
        changed = true;
      }
      if (map['kdsScreensEnabled'] is bool) {
        kdsScreensEnabled = map['kdsScreensEnabled'] as bool;
        changed = true;
      }
      if (map['customerCallScreenEnabled'] is bool) {
        customerCallScreenEnabled = map['customerCallScreenEnabled'] as bool;
        changed = true;
      }
      if (map['ticketLanguageMode'] is String) {
        final lm = (map['ticketLanguageMode'] as String).trim().toUpperCase();
        if (lm == 'FR' || lm == 'AR' || lm == 'BILINGUAL') {
          ticketLanguageMode = lm;
          changed = true;
        }
      }
      if (map['receiptTicketOff'] is bool) {
        receiptTicketOff = map['receiptTicketOff'] as bool;
        changed = true;
      }
      final rawWalletsQr = map['walletMerchantQr'] as Map?;
      if (rawWalletsQr != null) {
        for (final entry in rawWalletsQr.entries) {
          final wk = '${entry.key}'.trim().toUpperCase();
          if (wk.isNotEmpty && entry.value is Map) {
            final vm = <String, String>{};
            (entry.value as Map).forEach((k, v) {
              vm['$k'] = '${v ?? ''}';
            });
            walletMerchantQr[wk] = vm;
            changed = true;
          }
        }
      }
      if (map['posTerminalName'] is String &&
          (map['posTerminalName'] as String).trim().isNotEmpty) {
        posTerminalName = (map['posTerminalName'] as String).trim();
        changed = true;
      }
      if (map['hiddenCategoryIdsOnTerminal'] is List) {
        hiddenCategoryIdsOnTerminal = (map['hiddenCategoryIdsOnTerminal'] as List)
            .map((e) => '$e')
            .toSet();
        changed = true;
      }
      if (map['hiddenMenuItemIdsOnTerminal'] is List) {
        hiddenMenuItemIdsOnTerminal = (map['hiddenMenuItemIdsOnTerminal'] as List)
            .map((e) => '$e')
            .toSet();
        changed = true;
      }
    }
    final rawPrinters = map['stationPrinters'] as Map?;
    if (rawPrinters != null) {
      final hasAnyEnabledInMemory =
          stationPrinters.values.any((c) => c['enabled'] == true);
      for (final entry in rawPrinters.entries) {
        final k = '${entry.key}'.toUpperCase();
        if (entry.value is Map) {
          final v = Map<String, dynamic>.from(entry.value as Map);
          final cur = stationPrinters[k];
          if (onlyIfMissingOrDisabled &&
              hasAnyEnabledInMemory &&
              cur != null &&
              cur['enabled'] == true) {
            continue;
          }
          if (onlyIfMissingOrDisabled &&
              v['enabled'] != true &&
              cur != null) {
            continue;
          }
          final base = cur ??
              {
                'label': '${v['label'] ?? 'Imprimante $k'}',
                'enabled': false,
                'type': 'network',
                'target': '',
                'port': 9100,
                'paperWidth': 80,
                'autoCut': true,
                'openDrawer': false,
                'buzzer': true,
                'copies': 1,
              };
          stationPrinters[k] = {...base, ...v};
          changed = true;
        }
      }
    }
    return changed;
  }

  void _restorePrinterConfigDedicated() {
    try {
      final raw = localStorageRead(_printersStorageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final map = jsonDecode(raw);
      if (map is! Map) return;
      _applyPrinterConfigMap(map);
    } catch (_) {}
  }

  /// Restores printer settings saved permanently on the Windows PC disk
  /// (`%LOCALAPPDATA%\FullTekPrintBridge\printers-config.json`), so switching
  /// Chrome profiles, clearing cache, or opening Edge never disables printers.
  Future<bool> restorePrinterConfigFromBridge() async {
    try {
      final base = printBridgeUrl.replaceAll(RegExp(r'/+$'), '');
      final res = await _httpRequest('GET', '$base/config');
      if (res.statusCode < 200 || res.statusCode >= 300) return false;
      final map = jsonDecode(res.body);
      if (map is! Map || map['empty'] == true) return false;
      final hasAnyEnabledLocal =
          stationPrinters.values.any((c) => c['enabled'] == true);
      final changed = _applyPrinterConfigMap(
        map,
        onlyIfMissingOrDisabled: hasAnyEnabledLocal,
      );
      if (changed) {
        localStorageWrite(_printersStorageKey, _encodePrinterConfigPayload());
        notifyListeners();
      }
      return changed;
    } catch (_) {
      return false;
    }
  }

  bool _cfdShowingWalletQr = false;
  String _lastCfdCartSignature = '';

  @override
  void notifyListeners() {
    if (_enablePersistence) {
      _saveToStorage();
      if (!_cfdShowingWalletQr) {
        final ord = activeOrder;
        final sig = ord == null
            ? 'empty'
            : '${ord.id}:${ord.netTotal.toStringAsFixed(2)}:${ord.items.map((l) => '${l.lineId}=${l.quantity}@${l.lineTotal.toStringAsFixed(0)}').join(',')}';
        if (sig != _lastCfdCartSignature) {
          _lastCfdCartSignature = sig;
          broadcastCustomerDisplayCart();
        }
      }
    }
    super.notifyListeners();
  }

  Map<String, dynamic> _buildStorageSnapshotMap() {
    return {
      'backupVersion': 1,
      'backupExportedAt': DateTime.now().toIso8601String(),
      'themeId': _themeId.name,
      'lang': _lang,
      'accountLoggedIn': accountLoggedIn,
      'accountOffline': accountOffline,
      'tenantCode': tenantCode,
      'tenantModule': tenantModule,
      'tenantName': tenantName,
      'storeNameAr': storeNameAr,
      'storeAddress': storeAddress,
      'storePhone': storePhone,
      'storeNif': storeNif,
      'storeRc': storeRc,
      'receiptFooter': receiptFooter,
      'receiptLogoDataUrl': receiptLogoDataUrl,
      'receiptLogoPosition': receiptLogoPosition,
      'deliveryFeeEnabled': deliveryFeeEnabled,
      'freeDeliveryAboveMru': freeDeliveryAboveMru,
      'xzShowByFamily': xzShowByFamily,
      'xzShowByArticle': xzShowByArticle,
      'xzShowByCustomer': xzShowByCustomer,
      'businessDayCutoffHour': businessDayCutoffHour,
      'blockZWhenOpenTables': blockZWhenOpenTables,
      'autoLocalBackupOnZ': autoLocalBackupOnZ,
      'showReduceFullscreenButton': showReduceFullscreenButton,
      'kdsScreensEnabled': kdsScreensEnabled,
      'customerCallScreenEnabled': customerCallScreenEnabled,
      'uiZoom': uiZoom,
      'registerName': registerName,
      'registerHandlesDineIn': registerHandlesDineIn,
      'registerHandlesTakeaway': registerHandlesTakeaway,
      'registerHandlesDelivery': registerHandlesDelivery,
      'registerIsKioskMode': registerIsKioskMode,
      'registerHandlesKioskCheckout': registerHandlesKioskCheckout,
      'deliveryZones': deliveryZones.map((z) => z.toJson()).toList(),
      'driverSettlements': driverSettlements.take(300).toList(),
      'driverPaymentModes': driverPaymentModes,
      'cloudJwtToken': cloudJwtToken,
      'enabledThemeCodes': enabledThemeCodes,
      'enabledPayMethods': enabledPayMethods,
      'customWallets': customWallets,
      'walletCustomConfigured': walletCustomConfigured,
      'kitchenComments': kitchenComments,
      'barComments': barComments,
      'tablePositions': {
        for (final t in tables)
          if (t.x > 0 || t.y > 0) t.id: {'x': t.x, 'y': t.y},
      },
      'ticketCounter': _ticketCounter,
      'syncCounter': _syncCounter,
      'printReceiptAfterNote': printReceiptAfterNote,
      'tvaEnabled': tvaEnabled,
      'tvaRatePercent': tvaRatePercent,
      'lastZClosedAt': _lastZClosedAt?.toIso8601String(),
      'closedOrderIdsInZ': _closedOrderIdsInZ.toList(),
      'closedRemakeIdsInZ': _closedRemakeIdsInZ.toList(),
      'closingsZ': _closingsZ.map((z) => z.toSyncJson()).toList(),
      'remakeRecords': _remakeRecords
          .map((r) => {
                'id': r.id,
                'type': r.type,
                'orderTicket': r.orderTicket,
                'itemName': r.itemName,
                'quantity': r.quantity,
                'amountMru': r.amountMru,
                'reason': r.reason,
                'staffName': r.staffName,
                'approvedBy': r.approvedBy,
                'createdAt': r.createdAt.toIso8601String(),
              })
          .toList(),
      'licenseExpiresAt': license.expiresAt.toIso8601String(),
      'licenseVerified': license.ed25519Verified,
      'licenseCode': license.code12,
      'syncQueue': _syncQueue
          .map((q) => {
                'id': q.id,
                'entityType': q.entityType,
                'summary': q.summary,
                'payload': q.payload,
                'status': q.status,
                'createdAt': q.createdAt.toIso8601String(),
                'syncedAt': q.syncedAt?.toIso8601String(),
              })
          .toList(),
      'karniBalances': {
        for (final c in karniCustomers) c.id: c.balanceDueMru,
      },
      'ingredientStocks': {
        for (final i in ingredients) i.id: i.currentStock,
      },
      'profiles': profiles.map((p) => p.toJson()).toList(),
      'staff': staff.map((s) => s.toJson()).toList(),
      'auditEvents': auditEvents
          .take(500)
          .map((e) => {
                'timestamp': e.timestamp.toIso8601String(),
                'action': e.action,
                'staffName': e.staffName,
                'ticketNumber': e.ticketNumber,
                'comment': e.comment,
              })
          .toList(),
      'invoicedTicketsByOrderId': invoicedTicketsByOrderId,
      'privilegeCards': privilegeCards.map((c) => c.toJson()).toList(),
      'recipeTechSheets': recipeTechSheets,
      'subRecipes': subRecipes,
      'stockValuationMode': stockValuationMode,
      'lastPurchasePriceByIngId': lastPurchasePriceByIngId,
      'printBridgeUrl': printBridgeUrl,
      'silentDirectPrintEnabled': silentDirectPrintEnabled,
      'lanRelayEnabled': lanRelayEnabled,
      'lanRelayUrl': lanRelayUrl,
      'lanDeviceId': lanDeviceId,
      'erpFinancialDirty': _erpFinancialDirty,
      'payrollEmployees': payrollEmployees.map((e) => e.toJson()).toList(),
      'payrollTransactions':
          payrollTransactions.take(600).map((t) => t.toJson()).toList(),
      'treasuryMovements':
          treasuryMovements.take(500).map((m) => m.toJson()).toList(),
      'thirdPartySettlements':
          thirdPartySettlements.take(400).map((s) => s.toJson()).toList(),
      'deliveryDrivers': deliveryDrivers.map((d) => d.toJson()).toList(),
      'stationPrinters': stationPrinters,
      'onlinePaymentProofsByKey': {
        for (final e in onlinePaymentProofsByKey.entries.take(250))
          e.key: {
            'method': e.value.method,
            'ref': e.value.ref,
            'receiptDataUrl': _compactImgUrl(e.value.receiptDataUrl),
            'paidMru': e.value.paidMru,
            'unlocked': e.value.unlocked,
          },
      },
    };
  }

  void _saveToStorage() {
    try {
      _saveFloorPlanDedicated();
    } catch (_) {}
    try {
      final data = _buildStorageSnapshotMap();
      localStorageWrite(_storageKey, jsonEncode(data));
    } catch (_) {}
  }

  /// Exports the entire local POS state (Settings, Staff, Sales, Z Closings, Karni, Stock, Privilege Cards, SyncQueue)
  /// as a pretty-printed JSON string for local PC / USB backup.
  String exportFullLocalBackupJson() {
    final snapshot = _buildStorageSnapshotMap();
    return const JsonEncoder.withIndent('  ').convert(snapshot);
  }

  /// Restores a local backup JSON file (`.fulltek.json`) into this POS instance (even offline on a new PC).
  /// Returns null on success, or an error message if the JSON is invalid.
  String? importFullLocalBackupJson(String rawJson) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) return 'Fichier de sauvegarde vide.';
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) {
        return 'Format JSON invalide (objet attendu).';
      }
      final map = Map<String, dynamic>.from(decoded);
      if (!map.containsKey('tenantCode') && !map.containsKey('syncQueue')) {
        return 'Ce fichier ne correspond pas à une sauvegarde Full-Tek POS.';
      }
      localStorageWrite(_storageKey, jsonEncode(map));
      _restoreFromStorageMap(map, triggerCloudFetch: false);
      logAuditEvent(
        action: 'RESTAURATION SAUVEGARDE',
        comment:
            'Sauvegarde locale restaurée (${_completedOrders.length} ventes, ${_closingsZ.length} clôtures Z)',
      );
      notifyListeners();
      return null;
    } catch (e) {
      return 'Erreur de lecture du fichier JSON : $e';
    }
  }

  /// 1-click full Cloud recovery when setting up a replacement / new PC with Internet.
  Future<String> syncAllForNewPcFromCloud() async {
    await fetchCloudCatalog();
    await fetchBackOfficeData();
    await fetchIncomingQrActivity();
    if (pendingSyncCount > 0) {
      await syncPendingToCloud();
    }
    notifyListeners();
    final openCnt =
        _openOrdersById.values.where((o) => o.items.isNotEmpty).length;
    return '✅ Récupération Cloud terminée : ${menuItems.length} articles, ${tables.length} tables, ${_completedOrders.length} ventes historiques, $openCnt commande(s) en cours.';
  }

  void _restoreFromStorage() {
    try {
      final raw = localStorageRead(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return;
      _restoreFromStorageMap(map, triggerCloudFetch: true);
    } catch (_) {}
  }

  void _restoreFromStorageMap(
    Map<String, dynamic> map, {
    bool triggerCloudFetch = true,
  }) {
    try {
      final tName = map['themeId'] as String?;
      if (tName != null) {
        final found = FullTekThemeId.values.where((e) => e.name == tName);
        if (found.isNotEmpty) _themeId = found.first;
      }
      final savedLang = map['lang'] as String?;
      if (savedLang != null && ['fr', 'ar', 'en'].contains(savedLang)) {
        _lang = savedLang;
      }
      if (map['accountLoggedIn'] == true) {
        accountLoggedIn = true;
        accountOffline = map['accountOffline'] == true;
        tenantCode = '${map['tenantCode'] ?? tenantCode}';
        tenantModule = '${map['tenantModule'] ?? tenantModule}';
        tenantName = '${map['tenantName'] ?? tenantName}';
        if (tenantModule == 'hotel' ||
            Uri.base.host.toLowerCase().contains('hotel.') ||
            tenantModule == 'market' ||
            Uri.base.host.toLowerCase().contains('market.')) {
          if (staff.isNotEmpty && _currentStaff == null) {
            _currentStaff = staff.firstWhere(
              (s) => s.role == PosRole.owner,
              orElse: () => staff.first,
            );
            Future.microtask(() => _verifyRestoredSession());
          }
          if (tenantModule == 'market' ||
              Uri.base.host.toLowerCase().contains('market.')) {
            market.bindTenant(tenantCode);
          }
        }
        storeNameAr = '${map['storeNameAr'] ?? storeNameAr}';
        storeAddress = '${map['storeAddress'] ?? storeAddress}';
        storePhone = '${map['storePhone'] ?? storePhone}';
        storeNif = '${map['storeNif'] ?? storeNif}';
        storeRc = '${map['storeRc'] ?? storeRc}';
        receiptFooter = '${map['receiptFooter'] ?? receiptFooter}';
        receiptLogoDataUrl = '${map['receiptLogoDataUrl'] ?? ''}';
        final rawLogoPos = '${map['receiptLogoPosition'] ?? 'center'}';
        if (rawLogoPos == 'left' ||
            rawLogoPos == 'right' ||
            rawLogoPos == 'center') {
          receiptLogoPosition = rawLogoPos;
        }
        if (map['deliveryFeeEnabled'] is bool) {
          deliveryFeeEnabled = map['deliveryFeeEnabled'] == true;
        }
        if (map['xzShowByFamily'] is bool) {
          xzShowByFamily = map['xzShowByFamily'] == true;
        }
        if (map['xzShowByArticle'] is bool) {
          xzShowByArticle = map['xzShowByArticle'] == true;
        }
        if (map['xzShowByCustomer'] is bool) {
          xzShowByCustomer = map['xzShowByCustomer'] == true;
        }
        if (map['businessDayCutoffHour'] is num) {
          businessDayCutoffHour =
              (map['businessDayCutoffHour'] as num).toInt().clamp(0, 10);
        }
        if (map['blockZWhenOpenTables'] is bool) {
          blockZWhenOpenTables = map['blockZWhenOpenTables'] == true;
        }
        if (map['autoLocalBackupOnZ'] is bool) {
          autoLocalBackupOnZ = map['autoLocalBackupOnZ'] == true;
        if (map['showReduceFullscreenButton'] is bool) {
          showReduceFullscreenButton =
              map['showReduceFullscreenButton'] == true;
        }
        if (map['kdsScreensEnabled'] is bool) {
          kdsScreensEnabled = map['kdsScreensEnabled'] == true;
        }
        if (map['customerCallScreenEnabled'] is bool) {
          customerCallScreenEnabled =
              map['customerCallScreenEnabled'] == true;
        }
        }
        if (map['uiZoom'] is num) {
          uiZoom = (map['uiZoom'] as num).toDouble().clamp(0.80, 1.30);
        }
        if (map['registerName'] is String &&
            '${map['registerName']}'.trim().isNotEmpty) {
          registerName = '${map['registerName']}'.trim();
        }
        if (map['registerHandlesDineIn'] is bool) {
          registerHandlesDineIn = map['registerHandlesDineIn'] == true;
        }
        if (map['registerHandlesTakeaway'] is bool) {
          registerHandlesTakeaway = map['registerHandlesTakeaway'] == true;
        }
        if (map['registerHandlesDelivery'] is bool) {
          registerHandlesDelivery = map['registerHandlesDelivery'] == true;
        }
        if (map['registerIsKioskMode'] is bool) {
          registerIsKioskMode = map['registerIsKioskMode'] == true;
        }
        if (map['registerHandlesKioskCheckout'] is bool) {
          registerHandlesKioskCheckout =
              map['registerHandlesKioskCheckout'] == true;
        }
        if (!registerHandlesDineIn &&
            !registerHandlesTakeaway &&
            !registerHandlesDelivery) {
          registerHandlesDineIn = true;
          registerHandlesTakeaway = true;
          registerHandlesDelivery = true;
        }
        if (map['freeDeliveryAboveMru'] is num) {
          freeDeliveryAboveMru = (map['freeDeliveryAboveMru'] as num).toDouble();
        }
        if (map['deliveryZones'] is List) {
          final loadedZones = (map['deliveryZones'] as List)
              .whereType<Map>()
              .map((m) => DeliveryZone.fromJson(Map<String, dynamic>.from(m)))
              .where((z) => z.nameFr.trim().isNotEmpty)
              .toList();
          if (loadedZones.isNotEmpty) {
            deliveryZones = loadedZones;
            _selectedDeliveryZone = deliveryZones.first;
          }
        }
        if (map['driverSettlements'] is List) {
          driverSettlements
            ..clear()
            ..addAll((map['driverSettlements'] as List)
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m)));
        }
        if (map['driverPaymentModes'] is Map) {
          driverPaymentModes
            ..clear()
            ..addAll((map['driverPaymentModes'] as Map)
                .map((k, v) => MapEntry('$k', '$v')));
        }
        cloudJwtToken = map['cloudJwtToken'] as String?;
        if (cloudJwtToken != null &&
            cloudJwtToken!.isNotEmpty &&
            !accountOffline) {
          cloudConnected = true;
        }
        if (tenantCode != 'FT-1041') {
          _resetTenantOperationalState();
        }
        final savedProfiles = map['profiles'] as List?;
        if (savedProfiles != null && savedProfiles.isNotEmpty) {
          profiles = savedProfiles
              .whereType<Map>()
              .map((m) => PosProfile.fromJson(m.cast<String, dynamic>()))
              .where((p) => p.id.isNotEmpty)
              .toList();
        }
        final savedStaff = map['staff'] as List?;
        if (savedStaff != null && savedStaff.isNotEmpty) {
          staff = savedStaff
              .whereType<Map>()
              .map((m) => StaffMember.fromJson(m.cast<String, dynamic>()))
              .where((s) => s.id.isNotEmpty)
              .toList();
        }
        if (accountLoggedIn && staff.isEmpty) {
          _ensureOwnerStaffPresent();
        }
        final themes = map['enabledThemeCodes'] as List?;
        if (themes != null && themes.isNotEmpty) {
          enabledThemeCodes = themes.map((e) => '$e').toList();
        }
        final pays = map['enabledPayMethods'] as List?;
        if (pays != null && pays.isNotEmpty) {
          enabledPayMethods = pays.map((e) => '$e').toList();
        }
        final savedCustomWallets = map['customWallets'] as List?;
        if (savedCustomWallets != null) {
          customWallets = savedCustomWallets
              .map((e) => '$e'.trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
        if (map['walletCustomConfigured'] is bool) {
          walletCustomConfigured = map['walletCustomConfigured'] as bool;
        }
      }
      final savedCustomTop = map['customWallets'] as List?;
      if (savedCustomTop != null && customWallets.isEmpty) {
        customWallets = savedCustomTop
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      if (map['walletCustomConfigured'] is bool) {
        walletCustomConfigured = map['walletCustomConfigured'] as bool;
      }
      final savedKitchenComments = map['kitchenComments'] as List?;
      if (savedKitchenComments != null && savedKitchenComments.isNotEmpty) {
        kitchenComments = savedKitchenComments
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      } else {
        final savedQuickComments = map['quickComments'] as List?;
        if (savedQuickComments != null && savedQuickComments.isNotEmpty) {
          kitchenComments = savedQuickComments
              .map((e) => '$e'.trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      }
      final savedBarComments = map['barComments'] as List?;
      if (savedBarComments != null && savedBarComments.isNotEmpty) {
        barComments = savedBarComments
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      final savedTablePos = map['tablePositions'] as Map?;
      if (savedTablePos != null) {
        _savedTablePositions.clear();
        for (final entry in savedTablePos.entries) {
          final v = entry.value;
          if (v is Map) {
            final px = ((v['x'] ?? 0) as num).toDouble();
            final py = ((v['y'] ?? 0) as num).toDouble();
            if (px > 0 || py > 0) {
              _savedTablePositions['${entry.key}'] = (px, py);
            }
          }
        }
      }
      final zAt = map['lastZClosedAt'] as String?;
      if (zAt != null) _lastZClosedAt = DateTime.tryParse(zAt);
      final savedClosedOrd = map['closedOrderIdsInZ'];
      if (savedClosedOrd is List) {
        _closedOrderIdsInZ
          ..clear()
          ..addAll(savedClosedOrd.map((e) => '$e'));
      }
      final savedClosedRem = map['closedRemakeIdsInZ'];
      if (savedClosedRem is List) {
        _closedRemakeIdsInZ
          ..clear()
          ..addAll(savedClosedRem.map((e) => '$e'));
      }
      if (map['ticketCounter'] is int) {
        _ticketCounter = map['ticketCounter'] as int;
      }
      if (map['syncCounter'] is int) {
        _syncCounter = map['syncCounter'] as int;
      }
      if (map['printReceiptAfterNote'] is bool) {
        printReceiptAfterNote = map['printReceiptAfterNote'] as bool;
      }
      if (map['tvaEnabled'] is bool) {
        tvaEnabled = map['tvaEnabled'] as bool;
      }
      if (map['tvaRatePercent'] is num) {
        final rate = (map['tvaRatePercent'] as num).toDouble();
        if (rate >= 0 && rate <= 50) tvaRatePercent = rate;
      }
      final savedZ = map['closingsZ'] as List?;
      if (savedZ != null) {
        _closingsZ.clear();
        for (final rawZ in savedZ.whereType<Map>()) {
          final zm = rawZ.cast<String, dynamic>();
          final rawOtherCnt = zm['other_wallets_counted'] as Map?;
          final rawOtherExp = zm['other_wallets_expected'] as Map?;
          _closingsZ.add(
            CashClosingZ(
              id: '${zm['id'] ?? 'Z'}',
              closedAt:
                  DateTime.tryParse('${zm['closed_at'] ?? ''}') ?? DateTime.now(),
              cashierName: '${zm['cashier_name'] ?? 'Caissier'}',
              countedCashMru: ((zm['counted_cash_mru'] ?? 0) as num).toDouble(),
              expectedCashMru:
                  ((zm['expected_cash_mru'] ?? 0) as num).toDouble(),
              countedBankilyMru:
                  ((zm['counted_bankily_mru'] ?? 0) as num).toDouble(),
              expectedBankilyMru:
                  ((zm['expected_bankily_mru'] ?? 0) as num).toDouble(),
              countedMasriviMru:
                  ((zm['counted_masrivi_mru'] ?? 0) as num).toDouble(),
              expectedMasriviMru:
                  ((zm['expected_masrivi_mru'] ?? 0) as num).toDouble(),
              countedSedadMru:
                  ((zm['counted_sedad_mru'] ?? 0) as num).toDouble(),
              expectedSedadMru:
                  ((zm['expected_sedad_mru'] ?? 0) as num).toDouble(),
              countedBimbankMru:
                  ((zm['counted_bimbank_mru'] ?? 0) as num).toDouble(),
              expectedBimbankMru:
                  ((zm['expected_bimbank_mru'] ?? 0) as num).toDouble(),
              countedClickMru:
                  ((zm['counted_click_mru'] ?? 0) as num).toDouble(),
              expectedClickMru:
                  ((zm['expected_click_mru'] ?? 0) as num).toDouble(),
              otherWalletsCounted: rawOtherCnt == null
                  ? const {}
                  : {
                      for (final e in rawOtherCnt.entries)
                        '${e.key}': ((e.value ?? 0) as num).toDouble(),
                    },
              otherWalletsExpected: rawOtherExp == null
                  ? const {}
                  : {
                      for (final e in rawOtherExp.entries)
                        '${e.key}': ((e.value ?? 0) as num).toDouble(),
                    },
              karniIssuedMru:
                  ((zm['karni_issued_mru'] ?? 0) as num).toDouble(),
              ordersCount: ((zm['orders_count'] ?? 0) as num).toInt(),
              remakesCount: ((zm['remakes_count'] ?? 0) as num).toInt(),
              frozenReceipt80mm:
                  '${zm['frozen_receipt_80mm'] ?? zm['frozenReceipt80mm'] ?? ''}',
            ),
          );
        }
      }
      final savedRemakes = map['remakeRecords'] as List?;
      if (savedRemakes != null) {
        _remakeRecords.clear();
        for (final rawR in savedRemakes.whereType<Map>()) {
          final rm = rawR.cast<String, dynamic>();
          _remakeRecords.add(
            ReturnRemakeCompRecord(
              id: '${rm['id'] ?? 'RRC'}',
              type: '${rm['type'] ?? 'remake'}',
              orderTicket: '${rm['orderTicket'] ?? ''}',
              itemName: '${rm['itemName'] ?? ''}',
              quantity: ((rm['quantity'] ?? 1) as num).toInt(),
              amountMru: ((rm['amountMru'] ?? 0) as num).toDouble(),
              reason: '${rm['reason'] ?? ''}',
              staffName: '${rm['staffName'] ?? 'Staff'}',
              approvedBy: '${rm['approvedBy'] ?? 'Gérant'}',
              createdAt:
                  DateTime.tryParse('${rm['createdAt'] ?? ''}') ?? DateTime.now(),
            ),
          );
        }
      }

      final licExp = map['licenseExpiresAt'] as String?;
      if (licExp != null) {
        final exp = DateTime.tryParse(licExp);
        if (exp != null) {
          license = OfflineLicenseInfo(
            tenantName: tenantName,
            code12: '${map['licenseCode'] ?? license.code12}',
            expiresAt: exp,
            ed25519Verified: map['licenseVerified'] == true,
          );
        }
      }

      final qList = map['syncQueue'] as List?;
      if (qList != null) {
        _syncQueue.clear();
        for (final item in qList.whereType<Map>()) {
          final m = item.cast<String, dynamic>();
          final sq = SyncQueueItem(
            id: '${m['id'] ?? 'SYNC'}',
            entityType: '${m['entityType'] ?? 'order'}',
            summary: '${m['summary'] ?? ''}',
            payload: (m['payload'] as Map?)?.cast<String, dynamic>() ?? {},
            status: '${m['status'] ?? 'pending'}',
            createdAt:
                DateTime.tryParse('${m['createdAt'] ?? ''}') ?? DateTime.now(),
            syncedAt: m['syncedAt'] != null
                ? DateTime.tryParse('${m['syncedAt']}')
                : null,
          );
          _syncQueue.add(sq);
          // Reconstruct completedOrders from persisted order sync items so Z-Closing
          // and Sales Journal retain all paid tickets across F5 page reloads.
          if (sq.entityType == 'order' && sq.payload.isNotEmpty) {
            final parsedOrd = _parseOrderFromPayload(
              sq.payload,
              fallbackId: sq.id,
              fallbackCreatedAt: sq.createdAt,
            );
            if (!_completedOrders.any((o) =>
                o.id == parsedOrd.id ||
                o.ticketNumber == parsedOrd.ticketNumber)) {
              _completedOrders.add(parsedOrd);
            }
          }
        }
      }

      final rawAudit = map['auditEvents'] as List?;
      if (rawAudit != null) {
        auditEvents.clear();
        for (final item in rawAudit.whereType<Map>()) {
          final m = item.cast<String, dynamic>();
          final ts = DateTime.tryParse('${m['timestamp'] ?? ''}')?.toLocal();
          if (ts == null) continue;
          auditEvents.add((
            timestamp: ts,
            action: '${m['action'] ?? 'VENTE'}',
            staffName: '${m['staffName'] ?? 'Caisse'}',
            ticketNumber: '${m['ticketNumber'] ?? ''}',
            comment: '${m['comment'] ?? ''}',
          ));
        }
      }
      final rawInvoiced = map['invoicedTicketsByOrderId'] as Map?;
      if (rawInvoiced != null) {
        for (final entry in rawInvoiced.entries) {
          invoicedTicketsByOrderId['${entry.key}'] = '${entry.value}';
        }
      }
      final rawPriv = map['privilegeCards'] as List?;
      if (rawPriv != null && rawPriv.isNotEmpty) {
        privilegeCards = rawPriv
            .whereType<Map>()
            .map((m) =>
                PrivilegeCardCustomer.fromJson(m.cast<String, dynamic>()))
            .toList();
      }
      final rawTechSheets = map['recipeTechSheets'] as Map?;
      if (rawTechSheets != null) {
        recipeTechSheets.clear();
        for (final e in rawTechSheets.entries) {
          if (e.value is Map) {
            recipeTechSheets['${e.key}'] =
                Map<String, dynamic>.from(e.value as Map);
          }
        }
      }
      final rawSubRecipes = map['subRecipes'] as List?;
      if (rawSubRecipes != null) {
        subRecipes = rawSubRecipes
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
      if (map['stockValuationMode'] == 'LAST_PURCHASE' ||
          map['stockValuationMode'] == 'PMP') {
        stockValuationMode = '${map['stockValuationMode']}';
      }
      final rawLpp = map['lastPurchasePriceByIngId'] as Map?;
      if (rawLpp != null) {
        lastPurchasePriceByIngId.clear();
        for (final e in rawLpp.entries) {
          if (e.value is num) {
            lastPurchasePriceByIngId['${e.key}'] = (e.value as num).toDouble();
          }
        }
      }
      if (map['printBridgeUrl'] is String &&
          (map['printBridgeUrl'] as String).trim().isNotEmpty) {
        printBridgeUrl = (map['printBridgeUrl'] as String).trim();
      }
      if (map['silentDirectPrintEnabled'] is bool) {
        silentDirectPrintEnabled = map['silentDirectPrintEnabled'] as bool;
      }
      if (map['lanDeviceId'] is String &&
          (map['lanDeviceId'] as String).trim().isNotEmpty) {
        lanDeviceId = (map['lanDeviceId'] as String).trim();
      }
      // Ne JAMAIS laisser un ancien snapshot écraser la configuration Relais LAN dédiée de ce poste,
      // tout en migrant une IP manuelle déjà saisie (ex: 192.168.1.120) si la clé v2 n'existe pas encore.
      _restoreLanRelayConfigDedicated(
        fallbackSnapshotUrl:
            map['lanRelayUrl'] is String ? map['lanRelayUrl'] as String : null,
      );
      if (map['erpFinancialDirty'] is bool) {
        _erpFinancialDirty = map['erpFinancialDirty'] as bool;
      }
      if (map['payrollEmployees'] is List ||
          map['payrollTransactions'] is List ||
          map['treasuryMovements'] is List ||
          map['thirdPartySettlements'] is List ||
          map['deliveryDrivers'] is List) {
        _applyErpFinancialStateMap(map, persistLocal: false, notify: false);
      }
      final rawPrinters = map['stationPrinters'] as Map?;
      if (rawPrinters != null) {
        for (final entry in rawPrinters.entries) {
          final k = '${entry.key}';
          if (entry.value is Map) {
            final base = stationPrinters[k] ??
                <String, dynamic>{
                  'label': k,
                  'enabled': false,
                  'type': 'network',
                  'target': '',
                  'port': 9100,
                  'paperWidth': 80,
                  'autoCut': true,
                  'openDrawer': false,
                  'buzzer': true,
                  'copies': 1,
                  'isCustom': true,
                };
            stationPrinters[k] = {
              ...base,
              ...Map<String, dynamic>.from(entry.value as Map),
            };
          }
        }
      }
      final rawProofs = map['onlinePaymentProofsByKey'] as Map?;
      if (rawProofs != null) {
        for (final entry in rawProofs.entries) {
          final v = entry.value;
          if (v is Map) {
            onlinePaymentProofsByKey['${entry.key}'] = (
              method: '${v['method'] ?? 'En ligne'}',
              ref: '${v['ref'] ?? ''}',
              receiptDataUrl: '${v['receiptDataUrl'] ?? ''}',
              paidMru: ((v['paidMru'] ?? 0) as num).toDouble(),
              unlocked: v['unlocked'] == true,
            );
          }
        }
      }

      final kb = map['karniBalances'] as Map?;
      if (kb != null) {
        for (int i = 0; i < karniCustomers.length; i++) {
          final c = karniCustomers[i];
          if (kb.containsKey(c.id) && kb[c.id] is num) {
            karniCustomers[i] = c.copyWith(
              balanceDueMru: (kb[c.id] as num).toDouble(),
            );
          }
        }
      }

      final isMap = map['ingredientStocks'] as Map?;
      if (isMap != null) {
        for (int i = 0; i < ingredients.length; i++) {
          final ing = ingredients[i];
          if (isMap.containsKey(ing.id) && isMap[ing.id] is num) {
            ingredients[i] = ing.copyWith(
              currentStock: (isMap[ing.id] as num).toDouble(),
            );
          }
        }
      }

      // Immediately refresh live catalog/staff/categories/zones/tables/stock
      // from Cloud API after restoring a logged-in session on page reload (F5).
      if (triggerCloudFetch &&
          accountLoggedIn &&
          !accountOffline &&
          cloudJwtToken != null &&
          cloudJwtToken!.isNotEmpty) {
        Future.microtask(() => fetchCloudCatalog());
      }
    } catch (_) {}
  }

  FullTekThemeId get themeId => _themeId;
  FullTekThemeSpec get themeSpec => FullTekThemes.all[_themeId]!;
  String get lang => _lang;
  PosI18n get i18n => PosI18n(_lang);
  StaffMember? get currentStaff => _currentStaff;

  ServiceMode get serviceMode => _serviceMode;
  DeliveryZone? get selectedDeliveryZone => _selectedDeliveryZone;
  bool get trainingMode => _trainingMode;

  String terminalCodeOfOrder(PosOrder o) {
    final tk = o.ticketNumber.trim().toUpperCase();
    if (tk.contains('-')) {
      final prefix = tk.split('-').first.trim();
      if (prefix == 'FAC' || prefix == 'BL' || prefix == 'BO') {
        return 'BACK-OFFICE';
      }
      if (prefix.isNotEmpty) return prefix;
    }
    final staff = (o.cashierName ?? o.staffName).trim().toUpperCase();
    final m = RegExp(r'\b(C\d+)\b').firstMatch(staff);
    if (m != null) return m.group(1)!;
    return 'C1';
  }

  /// Source de vérité unifiée multi-caisses (C1 + C2 + C3 + Back-Office) :
  /// En mode Market, fusionne par identifiant de transaction (`msl-<microseconds>`)
  /// les tickets de toutes les caisses (`market.saleRecords`) avec `_completedOrders`
  /// (pour conserver le détail Mixte / Client / Vendeur), sans jamais masquer deux ventes
  /// ayant accidentellement partagé un numéro de ticket, ni perdre les portefeuilles (Bankily, Sedad, Masrivi, Bimbank).
  List<PosOrder> _buildUnifiedCompletedOrders() {
    final isMarket = tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    if (!isMarket || market.saleRecords.isEmpty) {
      return List.unmodifiable(_completedOrders);
    }

    final realLocal =
        _completedOrders.where((o) => !o.isTraining).toList(growable: false);

    String srBatchKey(MarketSaleLineRecord r) {
      final parts = r.id.trim().split('-');
      if (parts.length >= 3 && parts[0] == 'msl') {
        return 'msl-${parts[1]}';
      }
      final soldSec = r.soldAt.millisecondsSinceEpoch ~/ 2000;
      return '${r.ticketNumber.trim().toUpperCase()}|$soldSec|${r.paymentMethod}|${r.terminalCode}';
    }

    final batches = <String, List<MarketSaleLineRecord>>{};
    for (final r in market.saleRecords) {
      if (r.ticketNumber.trim().isEmpty) continue;
      batches.putIfAbsent(srBatchKey(r), () => <MarketSaleLineRecord>[]).add(r);
    }

    final matchedOrderIds = <String>{};
    final allSrTickets = <String>{};
    final result = <PosOrder>[];

    for (final entry in batches.entries) {
      final lines = entry.value;
      if (lines.isEmpty) continue;
      final first = lines.first;
      final tkUpper = first.ticketNumber.trim().toUpperCase();
      allSrTickets.add(tkUpper);
      final ticketTotal =
          lines.fold<double>(0.0, (s, r) => s + r.lineTotalTtcMru);

      PosOrder? matched;
      for (final o in realLocal) {
        if (matchedOrderIds.contains(o.id)) continue;
        if (o.ticketNumber.trim().split('#').first.toUpperCase() != tkUpper &&
            o.ticketNumber.trim().toUpperCase() != tkUpper) {
          continue;
        }
        final oTime = o.paidAt ?? o.createdAt;
        if ((o.netTotal - ticketTotal).abs() <= 1.5 &&
            oTime.difference(first.soldAt).inSeconds.abs() <= 180) {
          matched = o;
          matchedOrderIds.add(o.id);
          break;
        }
      }

      if (matched != null) {
        result.add(matched);
        continue;
      }

      final orderItems = <OrderItem>[];
      final ticketDiscount =
          lines.fold<double>(0.0, (s, r) => s + r.lineDiscountMru);
      for (int i = 0; i < lines.length; i++) {
        final r = lines[i];
        final qtyLabel = r.qtySold % 1 == 0
            ? r.qtySold.toInt().toString()
            : r.qtySold.toStringAsFixed(2);
        orderItems.add(
          OrderItem(
            lineId: 'mkt-sr-${r.id}-$i',
            item: MenuItem(
              id: r.articleId,
              categoryId: r.rayonId ?? 'cat-market',
              sku: r.sku,
              nameFr: '$qtyLabel × ${r.articleName}',
              nameAr: r.articleName,
              nameEn: r.articleName,
              priceMru: r.lineTotalTtcMru + r.lineDiscountMru,
              kitchenStation: 'MARKET',
              available: true,
              icon: '🛒',
            ),
            quantity: 1,
          ),
        );
      }

      final termLabel = first.terminalCode.trim().isNotEmpty
          ? 'Caisse ${first.terminalCode.trim().toUpperCase()}'
          : 'Caisse Market';
      final parsedPayments =
          PaymentMethod.parseEntries(first.paymentMethod, ticketTotal);

      result.add(
        PosOrder(
          id: 'mkt-syn-${entry.key}',
          ticketNumber: first.ticketNumber,
          staffName: termLabel,
          cashierName: termLabel,
          items: orderItems,
          payments: parsedPayments,
          discountAmountFixedMru: ticketDiscount,
          status: 'paid',
          createdAt: first.soldAt,
          paidAt: first.soldAt,
          serviceMode: ServiceMode.takeaway,
        ),
      );
    }

    for (final o in _completedOrders) {
      if (o.isTraining) continue;
      if (matchedOrderIds.contains(o.id)) continue;
      final tk = o.ticketNumber.trim().split('#').first.toUpperCase();
      final prefix = tk.contains('-') ? tk.split('-').first : '';
      final isBo = prefix == 'FAC' || prefix == 'BL' || prefix == 'BO';
      if (!isBo && allSrTickets.contains(tk)) {
        continue;
      }
      result.add(o);
    }

    result.sort((a, b) =>
        (b.paidAt ?? b.createdAt).compareTo(a.paidAt ?? a.createdAt));
    return List.unmodifiable(result);
  }

  List<PosOrder> get completedOrders => _buildUnifiedCompletedOrders();
  List<PosOrder> get trainingOrders => List.unmodifiable(_trainingOrders);
  List<ReturnRemakeCompRecord> get remakeRecords =>
      List.unmodifiable(_remakeRecords);
  List<CashClosingZ> get closingsZ => List.unmodifiable(_closingsZ);
  List<SyncQueueItem> get syncQueue => List.unmodifiable(_syncQueue);
  List<KdsTicket> get kdsTickets => List.unmodifiable(_kdsTickets);
  int get pendingSyncCount =>
      _syncQueue.where((q) => q.status == 'pending').length +
      (_erpFinancialDirty ? 1 : 0);

  List<MenuItem> get outOfStockItems =>
      menuItems.where((m) => !m.available).toList(growable: false);

  List<Ingredient> get lowStockIngredients =>
      ingredients.where((i) => i.isLowStock).toList(growable: false);

  List<KdsTicket> activeKdsTickets([
    KdsStationFilter filter = KdsStationFilter.all,
  ]) =>
      _kdsTickets
          .where((t) => t.hasPendingForStation(filter))
          .toList(growable: false);

  double get kdsAveragePrepMinutes {
    final readyTickets = _kdsTickets
        .where((t) => t.status == 'ready' && t.readyAt != null)
        .toList();
    if (readyTickets.isEmpty) return 0.0;
    final totalMin = readyTickets.fold<int>(
      0,
      (sum, t) => sum + t.readyAt!.difference(t.sentAt).inMinutes.abs(),
    );
    return totalMin / readyTickets.length;
  }

  PosOrder? get activeOrder =>
      _activeOrderId == null ? null : _openOrdersById[_activeOrderId];

  PosOrder? orderForTable(String tableId) {
    final idx = tables.indexWhere((t) => t.id == tableId);
    if (idx == -1) return null;
    final table = tables[idx];
    if (table.activeOrderId != null &&
        _openOrdersById.containsKey(table.activeOrderId)) {
      return _openOrdersById[table.activeOrderId];
    }
    for (final o in _openOrdersById.values) {
      if (o.tableId == table.id ||
          (o.tableCode != null &&
              o.tableCode!.trim().toLowerCase() ==
                  table.code.trim().toLowerCase())) {
        return o;
      }
    }
    return null;
  }

  void setTheme(FullTekThemeId id) {
    if (_themeId == id) return;
    _themeId = id;
    notifyListeners();
  }

  void setLanguage(String code) {
    if (!['fr', 'ar', 'en'].contains(code) || _lang == code) return;
    _lang = code;
    notifyListeners();
  }

  // --- Restaurant account session (SaaS tenant login from landing page) ---
  bool accountLoggedIn = false;
  String tenantName = Uri.base.host.toLowerCase().contains('market.')
      ? 'Full·Tek Market'
      : (Uri.base.host.toLowerCase().contains('hotel.')
          ? 'Full·Tek Hotel'
          : 'Full·Tek Resto');
  String tenantCode = 'DEMO';
  String tenantModule = 'resto';
  String storeNameAr = '';
  String storeAddress = 'Tevragh Zeina, Nouakchott';
  String storePhone = '+222 45 25 11 00';
  String storeNif = '';
  String storeRc = '';
  String receiptFooter = 'Merci de votre visite ! شكراً لزيارتكم';
  String receiptLogoDataUrl = '';
  String receiptLogoPosition = 'center'; // 'left' | 'center' | 'right'

  void setReceiptLogo(String? dataUrl, {String? position}) {
    if (dataUrl != null) {
      receiptLogoDataUrl = dataUrl.trim();
      qrLogoDataUrl = receiptLogoDataUrl;
      unawaited(saveQrMenuSettings(logoDataUrl: receiptLogoDataUrl));
    }
    if (position != null &&
        (position == 'left' || position == 'center' || position == 'right')) {
      receiptLogoPosition = position;
    }
    notifyListeners();
  }

  void clearReceiptLogo() {
    receiptLogoDataUrl = '';
    qrLogoDataUrl = '';
    unawaited(saveQrMenuSettings(logoDataUrl: ''));
    notifyListeners();
  }

  void setXzReportSettings({
    bool? byFamily,
    bool? byArticle,
    bool? byCustomer,
    int? cutoffHour,
    bool? blockWhenOpenTables,
  }) {
    if (byFamily != null) xzShowByFamily = byFamily;
    if (byArticle != null) xzShowByArticle = byArticle;
    if (byCustomer != null) xzShowByCustomer = byCustomer;
    if (cutoffHour != null) {
      businessDayCutoffHour = cutoffHour.clamp(0, 10);
    }
    if (blockWhenOpenTables != null) {
      blockZWhenOpenTables = blockWhenOpenTables;
    }
    notifyListeners();
  }

  /// Retourne la date commerciale (Business Day) d'un horodatage [dt] en tenant compte
  /// de l'heure de clôture de journée [businessDayCutoffHour] (ex. 05h00 du matin :
  /// une vente le 27/11 à 02h30 du matin appartient à la journée commerciale du 26/11).
  DateTime businessDateOf(DateTime dt) {
    final local = dt.toLocal();
    final shifted = businessDayCutoffHour > 0
        ? local.subtract(Duration(hours: businessDayCutoffHour))
        : local;
    return DateTime(shifted.year, shifted.month, shifted.day);
  }

  DateTime get currentBusinessDate => businessDateOf(DateTime.now());

  /// Début exact de la journée commerciale en cours (ex: Aujourd'hui 05:00).
  DateTime get currentBusinessDayStart {
    final bd = currentBusinessDate;
    return DateTime(bd.year, bd.month, bd.day, businessDayCutoffHour);
  }

  /// Borne inférieure stricte pour le Rapport X et la Clôture Z en cours :
  /// exclut systématiquement les écritures des journées précédentes ET celles déjà clôturées par un Z aujourd'hui.
  DateTime get _effectiveXzCutoff {
    final dayStart = currentBusinessDayStart;
    if (_lastZClosedAt != null && _lastZClosedAt!.toLocal().isAfter(dayStart)) {
      return _lastZClosedAt!.toLocal();
    }
    return dayStart;
  }

  bool isInBusinessPeriod(DateTime dt, DateTime fromDate, DateTime toDate) {
    final bDate = businessDateOf(dt);
    final start = DateTime(fromDate.year, fromDate.month, fromDate.day);
    final end = DateTime(toDate.year, toDate.month, toDate.day);
    return !bDate.isBefore(start) && !bDate.isAfter(end);
  }

  /// Purge / annule toutes les tables et commandes en cours avec autorisation Administrateur / Gérant
  /// afin de débloquer la Clôture Z de fin de journée.
  String? purgeOpenTablesForClosingZ({
    required String reason,
    String? managerPin,
  }) {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      return 'Veuillez saisir un motif de purge des tables ouvertes.';
    }
    String? approver;
    if (canCurrent(PosPermission.voidOrComp) ||
        _currentStaff?.role == PosRole.owner) {
      approver = _currentStaff?.name ?? 'Administrateur';
    } else if (managerPin != null && managerPin.trim().isNotEmpty) {
      final mgr = verifyManagerPin(managerPin.trim());
      if (mgr == null) return 'Code PIN Administrateur / Gérant invalide.';
      approver = mgr.name;
    } else {
      return 'Code PIN Administrateur / Gérant requis pour purger les tables ouvertes.';
    }

    final openList = List<PosOrder>.from(waitingOrders);
    final now = DateTime.now();
    for (final ord in openList) {
      for (final line in ord.items) {
        if (!ord.isTraining) {
          final rec = ReturnRemakeCompRecord(
            id: 'VOID-Z-${now.millisecondsSinceEpoch}-${line.lineId}',
            type: 'void_kitchen',
            orderTicket: ord.ticketNumber,
            itemName: line.item.nameFr,
            quantity: line.quantity,
            amountMru: line.lineTotal,
            reason: 'Purge Clôture Z : $cleanReason',
            staffName: _currentStaff?.name ?? ord.staffName,
            approvedBy: approver,
            createdAt: now,
          );
          _remakeRecords.insert(0, rec);
        }
      }
      logAuditEvent(
        action: 'ANNULATION',
        ticketNumber: ord.ticketNumber,
        comment:
            'Purge avant Clôture Z (${ord.tableCode != null ? 'Table ${ord.tableCode}' : ord.serviceMode.name}) · ${ord.netTotal.toStringAsFixed(0)} MRU · Motif: $cleanReason (Validé: $approver)',
      );
    }

    _openOrdersById.clear();
    _kdsTickets.clear();
    tables = tables
        .map((t) => t.copyWith(
              status: TableStatus.free,
              guests: 0,
              clearOrder: true,
              clearOccupied: true,
              clearServer: true,
              waitAlert: false,
              arbounMru: 0,
            ))
        .toList();
    startCounterOrder();
    notifyListeners();
    return null;
  }

  void setUiZoom(double nextZoom) {
    final clamped = (nextZoom.clamp(0.80, 1.30) * 100).round() / 100.0;
    if ((clamped - uiZoom).abs() < 0.001) return;
    uiZoom = clamped;
    notifyListeners();
  }
  List<String> enabledThemeCodes = const ['01', '04', '06', '07', '11'];
  List<String> enabledPayMethods = const [
    'Cash',
    ...MauritanianWallets.official16,
    'Karni',
  ];
  List<String> customWallets = [];
  bool walletCustomConfigured = false;
  final Map<String, (double, double)> _savedTablePositions = {};
  List<String> kitchenComments = [
    'Sans piment',
    'Peu épicé',
    'Bien pimenté',
    'Sans oignon',
    'Sans sel',
    'Bien cuit',
    'À point',
    'Sauce à part',
    'Très chaud',
    'Client pressé',
    'Servir ensemble',
  ];
  List<String> barComments = [
    'Sans sucre',
    'Peu sucré',
    'Bien sucré',
    'Sans glaçons',
    'Beaucoup de glaçons',
    'Lait chaud',
    'Lait froid',
    'Lait à part',
    'Très chaud',
    'Tiède',
    'Sans mousse',
    'Gobelet à emporter',
  ];
  List<String> get quickComments => [...kitchenComments, ...barComments];
  bool accountOffline = false;

  void addQuickComment(String raw, {bool isBar = false}) {
    final clean = raw.trim();
    if (clean.isEmpty) return;
    final list = isBar ? barComments : kitchenComments;
    if (list.any((c) => c.toLowerCase() == clean.toLowerCase())) {
      return;
    }
    if (isBar) {
      barComments = [...barComments, clean];
    } else {
      kitchenComments = [...kitchenComments, clean];
    }
    notifyListeners();
  }

  void removeQuickComment(String raw, {bool? isBar}) {
    final target = raw.trim().toLowerCase();
    if (isBar == true) {
      barComments =
          barComments.where((c) => c.toLowerCase() != target).toList();
    } else if (isBar == false) {
      kitchenComments =
          kitchenComments.where((c) => c.toLowerCase() != target).toList();
    } else {
      kitchenComments =
          kitchenComments.where((c) => c.toLowerCase() != target).toList();
      barComments =
          barComments.where((c) => c.toLowerCase() != target).toList();
    }
    notifyListeners();
  }

  /// Helper: returns true when a menu item belongs to Café / Bar / Drinks.
  bool isBarMenuItem(MenuItem item) {
    final st = item.kitchenStation.trim().toUpperCase();
    if (st == 'BAR' || st == 'CAFE' || st == 'CAFÉ' || st == 'DRINKS') {
      return true;
    }
    final name = '${item.nameFr} ${item.nameEn}'.toLowerCase();
    return name.contains('café') ||
        name.contains('cafe') ||
        name.contains('thé') ||
        name.contains('ataya') ||
        name.contains('jus') ||
        name.contains('milkshake') ||
        name.contains('smoothie') ||
        name.contains('cocktail') ||
        name.contains('eau') ||
        name.contains('soda') ||
        name.contains('boisson') ||
        name.contains('zrig') ||
        name.contains('bissap') ||
        name.contains('bouye') ||
        name.contains('espresso') ||
        name.contains('cappuccino') ||
        name.contains('latte');
  }

  /// Updates the (x, y) normalized floor plan position (0.0..1.0) of a dining table
  /// and persists it locally and to Cloud API (`PATCH /api/pos/tables/:id`).
  Future<void> updateTablePosition(
    String tableId,
    double x,
    double y, {
    bool syncCloud = true,
  }) async {
    final idx = tables.indexWhere((t) => t.id == tableId);
    if (idx == -1) return;
    final clampedX = x.clamp(0.02, 0.88);
    final clampedY = y.clamp(0.02, 0.86);
    final cur = tables[idx];
    tables[idx] = cur.copyWith(x: clampedX, y: clampedY);
    _savedTablePositions[cur.id] = (clampedX, clampedY);
    notifyListeners();

    if (syncCloud &&
        cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline) {
      try {
        await _httpRequest(
          'PATCH',
          '$apiBaseUrl/api/pos/tables/${Uri.encodeComponent(cur.id)}',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'x': double.parse(clampedX.toStringAsFixed(4)),
            'y': double.parse(clampedY.toStringAsFixed(4)),
          }),
        );
      } catch (_) {}
    }
  }

  void setActiveOrderComment(String? comment) {
    final order = activeOrder;
    if (order == null) return;
    final clean = (comment ?? '').trim();
    _openOrdersById[order.id] = order.copyWith(
      orderComment: clean.isEmpty ? null : clean,
      clearOrderComment: clean.isEmpty,
    );
    notifyListeners();
  }

  static bool _isLegacyDefaultPayList(List<String> list) {
    final norm = list
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toSet();
    const legacy = {
      'cash',
      'bankily',
      'masrivi',
      'sedad',
      'bimbank',
      'click',
      'karni',
    };
    return norm.length <= legacy.length && legacy.containsAll(norm);
  }

  void _applyCloudPayMethods(List<String> cloudPays) {
    if (cloudPays.isEmpty) return;
    // Extract any custom non-preset wallets saved on the tenant profile
    final presetLower = {
      'cash',
      'karni',
      'masrivi',
      'bimbank',
      for (final w in MauritanianWallets.official16) w.toLowerCase(),
    };
    for (final w in cloudPays) {
      final clean = w.trim();
      if (clean.isNotEmpty &&
          !presetLower.contains(clean.toLowerCase()) &&
          !customWallets.any((c) => c.toLowerCase() == clean.toLowerCase())) {
        customWallets = [...customWallets, clean];
      }
    }
    if (!walletCustomConfigured && _isLegacyDefaultPayList(cloudPays)) {
      enabledPayMethods = [
        'Cash',
        ...MauritanianWallets.official16,
        ...customWallets,
        'Karni',
      ];
      return;
    }
    enabledPayMethods = cloudPays;
  }

  List<String> get allAvailableWallets {
    final seen = <String>{};
    final out = <String>[];
    for (final w in [...MauritanianWallets.official16, ...customWallets]) {
      final c = MauritanianWallets.canonicalName(w);
      if (c.isNotEmpty && seen.add(c.toLowerCase())) {
        out.add(c);
      }
    }
    return out;
  }

  bool isWalletEnabled(String walletName) {
    final target = MauritanianWallets.canonicalName(walletName).toLowerCase();
    return enabledPayMethods.any(
      (m) => MauritanianWallets.canonicalName(m).toLowerCase() == target,
    );
  }

  List<String> get activeWallets =>
      allAvailableWallets.where(isWalletEnabled).toList(growable: false);

  Future<void> _syncPayMethodsToCloud() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    try {
      await _httpRequest(
        'PATCH',
        '$apiBaseUrl/api/pos/tenant-profile',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $cloudJwtToken',
        },
        body: jsonEncode({
          'name': tenantName,
          'address': storeAddress,
          'phone': storePhone,
          'nif': storeNif,
          'rc': storeRc,
          'payMethods': enabledPayMethods,
        }),
      );
    } catch (_) {}
  }

  Future<void> toggleWalletEnabled(String walletName, bool enabled) async {
    final canon = MauritanianWallets.canonicalName(walletName);
    if (canon.isEmpty) return;
    walletCustomConfigured = true;
    final next = <String>[];
    for (final m in enabledPayMethods) {
      if (MauritanianWallets.canonicalName(m).toLowerCase() !=
          canon.toLowerCase()) {
        next.add(m);
      }
    }
    if (enabled) {
      final karniIdx =
          next.indexWhere((m) => m.trim().toLowerCase() == 'karni');
      if (karniIdx != -1) {
        next.insert(karniIdx, canon);
      } else {
        next.add(canon);
      }
    }
    if (!next.any((m) => m.trim().toLowerCase() == 'cash')) {
      next.insert(0, 'Cash');
    }
    enabledPayMethods = next;
    notifyListeners();
    await _syncPayMethodsToCloud();
  }

  Future<void> setAllWalletsEnabled(bool enabled) async {
    walletCustomConfigured = true;
    final keepCash =
        enabledPayMethods.any((m) => m.trim().toLowerCase() == 'cash') || true;
    final keepKarni =
        enabledPayMethods.any((m) => m.trim().toLowerCase() == 'karni');
    enabledPayMethods = [
      if (keepCash) 'Cash',
      if (enabled) ...allAvailableWallets else 'Bankily',
      if (keepKarni) 'Karni',
    ];
    notifyListeners();
    await _syncPayMethodsToCloud();
  }

  Future<String?> addCustomWallet(String rawName) async {
    final clean = rawName.trim();
    if (clean.isEmpty) return 'Nom du portefeuille requis.';
    if (clean.toLowerCase() == 'cash' || clean.toLowerCase() == 'karni') {
      return 'Ce mode existe déjà.';
    }
    if (allAvailableWallets
        .any((w) => w.toLowerCase() == clean.toLowerCase())) {
      await toggleWalletEnabled(clean, true);
      return null;
    }
    customWallets = [...customWallets, clean];
    await toggleWalletEnabled(clean, true);
    return null;
  }

  Future<String?> removeCustomWallet(String rawName) async {
    final clean = rawName.trim();
    if (MauritanianWallets.official16
        .any((w) => w.toLowerCase() == clean.toLowerCase())) {
      return 'Les 16 portefeuilles mauritaniens officiels ne se suppriment pas (désactivez-les simplement).';
    }
    final used = [..._completedOrders, ..._openOrdersById.values].any(
      (o) => o.payments
          .any((p) => p.displayLabel.toLowerCase() == clean.toLowerCase()),
    );
    if (used) {
      return 'Suppression impossible : le portefeuille « $clean » a déjà des encaissements enregistrés. Désactivez-le à la place.';
    }
    customWallets = customWallets
        .where((w) => w.toLowerCase() != clean.toLowerCase())
        .toList();
    await toggleWalletEnabled(clean, false);
    return null;
  }

  List<FullTekThemeSpec> get availableThemes => FullTekThemes.all.values
      .where((s) => enabledThemeCodes.contains(s.code))
      .toList();

  void _ensureOwnerStaffPresent({String? ownerPin, String? managerName}) {
    final hasOwner = staff.any((s) => s.isActive && s.role == PosRole.owner);
    if (hasOwner) {
      if (ownerPin != null && ownerPin.trim().length >= 4) {
        _applyOwnerPin(ownerPin.trim());
      }
      return;
    }
    final display = (managerName ?? '').trim().isNotEmpty
        ? managerName!.trim()
        : (tenantName.trim().isNotEmpty ? '$tenantName (Master)' : 'Administrateur');
    final pin = (ownerPin ?? '').trim().length >= 4 ? ownerPin!.trim() : '4242';
    staff = [
      StaffMember(
        id: 'owner-${tenantCode.toLowerCase()}',
        name: display,
        role: PosRole.owner,
        pinCode: pin,
        profileId: 'PROF-OWNER',
        isActive: true,
      ),
      ...staff,
    ];
  }

  void _applyOwnerPin(String ownerPin) {
    if (!staff.any((s) => s.role == PosRole.owner)) {
      _ensureOwnerStaffPresent(ownerPin: ownerPin);
      return;
    }
    staff = [
      for (final s in staff)
        s.role == PosRole.owner
            ? s.copyWith(pinCode: ownerPin)
            : s,
    ];
  }

  /// Logs into the restaurant SaaS account (cloud-api `/api/auth/login`),
  /// then fetches the tenant's POS catalog (`GET /api/pos/catalog`).
  /// Falls back to the cached demo account when the cloud is unreachable
  /// (Offline-First). Returns null on success, or an error message.
  void _resetTenantOperationalState() {
    _openOrdersById.clear();
    _completedOrders.clear();
    _kdsTickets.clear();
    _syncQueue.clear();
    _closingsZ.clear();
    _orderFoodCostById.clear();
    _todayRemakeWasteMru = 0.0;
    _lastZClosedAt = null;
    _activeOrderId = null;
    _currentStaff = null;
    _trainingMode = false;
    categories = [];
    menuItems = [];
    ingredients = [];
    recipesBom = [];
    reservations = [];
    karniCustomers = [];
    restoSuppliers = [];
    restoPurchases = [];
    restoExpenses = [];
    restoInvoices = [];
    // NOTE: NEVER call _saveRestoSuppliers() / _saveBackOfficeLedgers() here!
    // _resetTenantOperationalState() is called during _restoreFromStorageMap() BEFORE
    // _restoreRestoSuppliers()/_restoreBackOfficeLedgers(), so saving empty lists here
    // would wipe localStorage and erase all B2B invoices/purchases/expenses when offline!
    thirdPartySettlements.clear();
    treasuryMovements.clear();
    payrollEmployees.clear();
    payrollTransactions.clear();
    deliveryDrivers.clear();
    capitalSocialMru = 0;
    capitalSocialUpdatedAt = null;
    fixedAssets.clear();
    customAssetCategories.clear();
    tables = tables
        .map((t) => DiningTable(
              id: t.id,
              zoneId: t.zoneId,
              code: t.code,
              capacity: t.capacity,
              shape: t.shape,
              status: TableStatus.free,
            ))
        .toList();
  }

  /// Renews an expired Cloud JWT (HTTP 401) in-place WITHOUT clearing any local
  /// orders or Offline-First SyncQueue, then immediately pushes pending operations.
  Future<String?> refreshCloudSession(String username, String password) async {
    final u = username.trim();
    if (u.isEmpty || password.isEmpty) {
      return 'Identifiant et mot de passe requis.';
    }
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/auth/login',
        headers: _securityHeaders(withAuth: false),
        body: jsonEncode({
          'username': u,
          'password': password,
          'deviceId': sessionDeviceId,
          'hwid': localBridgeHwid,
          'macAddress': localBridgeMac,
          'deviceName': localBridgeMachineName.isNotEmpty
              ? localBridgeMachineName
              : posTerminalName,
          'platform': localBridgeHwid.isNotEmpty ? 'Windows PC (Bridge)' : 'Web / Mobile',
        }),
      );
      if (res.statusCode == 401) {
        return 'Identifiant ou mot de passe incorrect.';
      }
      if (res.statusCode == 403) {
        try {
          final d = jsonDecode(res.body) as Map<String, dynamic>;
          final msg = '${d['error'] ?? ''}'.trim();
          if (msg.isNotEmpty) return '🔒 $msg';
        } catch (_) {}
        return '🔒 Accès refusé : appareil non autorisé par le propriétaire.';
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return 'Erreur serveur (HTTP ${res.statusCode}).';
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final token = data['token'] as String?;
      if (token == null || token.isEmpty) {
        return 'Jeton de session invalide.';
      }
      cloudJwtToken = token;
      accountOffline = false;
      cloudConnected = true;
      accountLoggedIn = true;
      lastSyncMessage = '✅ Session Cloud renouvelée (90 jours) — synchronisation en cours...';
      _saveToStorage();
      notifyListeners();
      await syncPendingToCloud();
      await fetchMarketCloudState(force: true);
      await fetchBackOfficeData();
      return null;
    } catch (_) {
      return 'Serveur Cloud injoignable.';
    }
  }

  Future<String?> loginAccount(
    String username,
    String password, {
    bool force = false,
  }) async {
    final u = username.trim();
    lastLoginWasSessionConflict = false;
    if (u.isEmpty || password.isEmpty) {
      return 'Identifiant et mot de passe requis';
    }
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/auth/login',
        headers: _securityHeaders(withAuth: false),
        body: jsonEncode({
          'username': u,
          'password': password,
          'deviceId': sessionDeviceId,
          'hwid': localBridgeHwid,
          'macAddress': localBridgeMac,
          'deviceName': localBridgeMachineName.isNotEmpty
              ? localBridgeMachineName
              : posTerminalName,
          'terminalName': posTerminalName,
          'platform': localBridgeHwid.isNotEmpty ? 'Windows PC (Bridge)' : 'Web / Mobile',
          'force': force,
        }),
      );
      if (res.statusCode == 401) {
        return 'Identifiant ou mot de passe incorrect';
      }
      if (res.statusCode == 403) {
        try {
          final d = jsonDecode(res.body) as Map<String, dynamic>;
          final msg = '${d['error'] ?? ''}'.trim();
          if (msg.isNotEmpty) return '🔒 $msg';
        } catch (_) {}
        return '🔒 Accès refusé : appareil non autorisé par le propriétaire.';
      }
      if (res.statusCode == 409) {
        lastLoginWasSessionConflict = true;
        try {
          final d = jsonDecode(res.body) as Map<String, dynamic>;
          final msg = '${d['message'] ?? ''}'.trim();
          if (msg.isNotEmpty) return msg;
        } catch (_) {}
        return 'Ce compte est déjà en cours d\'utilisation sur un autre poste. Déconnectez l\'autre poste d\'abord.';
      }
      if (res.statusCode == 502 ||
          res.statusCode == 503 ||
          res.statusCode == 504 ||
          res.statusCode == 0) {
        return _loginAccountOfflineFallback(u, password);
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return 'Erreur serveur (HTTP ${res.statusCode})';
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final tenant = (data['tenant'] as Map).cast<String, dynamic>();
      final mod = '${tenant['module'] ?? 'resto'}'.trim().toLowerCase();
      final isHotelHost = Uri.base.host.toLowerCase().contains('hotel.');
      final isMarketHost = Uri.base.host.toLowerCase().contains('market.');
      if (isMarketHost && mod != 'market') {
        return 'Ce compte est un espace "$mod" — connectez-vous avec un compte Full·Tek Market créé dans Admin.';
      }
      if (isHotelHost && mod != 'hotel') {
        return 'Ce compte est un espace "$mod" — connectez-vous avec un compte Full·Tek Hotel.';
      }
      if (!isHotelHost && !isMarketHost && mod != 'resto') {
        return mod == 'market'
            ? 'Ce compte est un espace Supermarché — connectez-vous sur https://market.full-tek.com'
            : (mod == 'hotel'
                ? 'Ce compte est un espace Hôtel — connectez-vous sur https://hotel.full-tek.com'
                : 'Ce compte est un espace "$mod" — ouvrez Full·Tek Resto avec un compte compatible.');
      }
      if (tenant['status'] == 'expired') {
        return 'Abonnement expiré — contactez M. Taha (+222 42 74 42 42).';
      }
      final previousCode = tenantCode;
      cloudJwtToken = data['token'] as String?;
      tenantModule = mod;
      tenantName = (tenant['name'] as String?) ?? tenantName;
      tenantCode = (tenant['tenantId'] as String?) ?? tenantCode;
      storeAddress = '${tenant['address'] ?? tenant['city'] ?? ''}'.trim();
      storePhone = '${tenant['phone'] ?? ''}'.trim();
      storeNif = '${tenant['nif'] ?? ''}'.trim();
      storeRc = '${tenant['rc'] ?? ''}'.trim();
      if (previousCode != tenantCode || tenantCode != 'FT-1041') {
        _resetTenantOperationalState();
        final mgrName = '${tenant['manager'] ?? ''}'.trim();
        final masterDisplay =
            mgrName.isNotEmpty ? mgrName : '$tenantName (Master)';
        final pinStr = '${tenant['ownerPin'] ?? '4242'}'.trim();
        staff = [
          for (final s in staff)
            s.role == PosRole.owner ? s.copyWith(name: masterDisplay) : s,
        ];
        _ensureOwnerStaffPresent(
          ownerPin: pinStr,
          managerName: masterDisplay,
        );
      }
      final themes =
          (tenant['enabledThemes'] as List?)?.map((e) => '$e').toList();
      if (themes != null && themes.isNotEmpty) enabledThemeCodes = themes;
      final pays = (tenant['payMethods'] as List?)?.map((e) => '$e').toList();
      if (pays != null && pays.isNotEmpty) _applyCloudPayMethods(pays);
      final days = tenant['daysLeft'];
      if (days is int) {
        license = OfflineLicenseInfo(
          tenantName: tenantName,
          code12: license.code12,
          expiresAt: DateTime.now().add(Duration(days: days)),
          ed25519Verified: true,
        );
      }
      final pin = tenant['ownerPin'];
      if (pin is String && pin.length == 4) _applyOwnerPin(pin);
      final lang = tenant['defaultLang'];
      if (lang is String && ['fr', 'ar', 'en'].contains(lang)) _lang = lang;
      accountOffline = false;
      cloudConnected = true;
      accountLoggedIn = true;
      if (mod == 'hotel' || isHotelHost || mod == 'market' || isMarketHost) {
        if (staff.isEmpty) {
          _ensureOwnerStaffPresent(
            ownerPin: '${tenant['ownerPin'] ?? '4242'}',
            managerName: tenantName,
          );
        }
        final autoOwner = staff.firstWhere(
          (s) => s.role == PosRole.owner,
          orElse: () => staff.first,
        );
        if (mod == 'market' || isMarketHost) {
          market.bindTenant(tenantCode);
        }
        final conflictErr = await claimStaffSession(autoOwner, force: force);
        if (conflictErr != null) {
          _currentStaff = null;
          sessionLockNotice = conflictErr;
        } else {
          _currentStaff = autoOwner;
          sessionLockNotice = null;
        }
      }
      if (!enabledThemeCodes.contains(themeSpec.code)) {
        _themeId = FullTekThemes.fromCode(enabledThemeCodes.first);
      }
      _restoreKarniCustomers();
      _restoreRestoSuppliers();
      _restoreTreasuryMovements();
      _restorePayrollEmployees();
      _restorePayrollTransactions();
      _restoreDeliveryDrivers();
      _restoreAccountingCapitalAndSettings();
      await fetchCloudCatalog();
      if (mod == 'market' || isMarketHost) {
        await fetchMarketCloudState();
      }
      notifyListeners();
      return null;
    } catch (_) {
      return _loginAccountOfflineFallback(u, password);
    }
  }

  String? _loginAccountOfflineFallback(String u, String password) {
    // 1. D'abord restaurer le vrai cache local du restaurant (Menu, Familles, Staff, Historique)
    _restoreOfflineCatalogCache();
    if (tenantName.trim().isEmpty || tenantName == 'DEMO') {
      tenantName = u;
    }
    if (u.toLowerCase() == 'karim') {
      tenantCode = 'FT-3056';
      storeAddress = 'TVZ · Tevragh Zeina';
      storePhone = '+222 36322225';
    }
    final cleanPass = password.trim();
    final pinCandidate =
        RegExp(r'^\d{4}$').hasMatch(cleanPass) ? cleanPass : '1234';
    if (staff.isEmpty) {
      _ensureOwnerStaffPresent(
        ownerPin: pinCandidate,
        managerName: '$u (Master)',
      );
    }
    // Ne jamais injecter les données démo (Ahmed Ould Salem / Aïcha / Mariem) en production Web
    if (!_enablePersistence && menuItems.isEmpty) {
      _seedMauritanianRestaurantData();
    }
    accountOffline = true;
    cloudConnected = false;
    accountLoggedIn = true;
    if (tenantModule == 'hotel' ||
        Uri.base.host.toLowerCase().contains('hotel.')) {
      tenantModule = 'hotel';
      if (staff.isNotEmpty) {
        _currentStaff = staff.firstWhere(
          (s) => s.role == PosRole.owner,
          orElse: () => staff.first,
        );
      }
    } else if (tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.')) {
      tenantModule = 'market';
      if (staff.isNotEmpty) {
        _currentStaff = staff.firstWhere(
          (s) => s.role == PosRole.owner,
          orElse: () => staff.first,
        );
      }
      market.bindTenant(tenantCode);
    }
    _saveToStorage();
    notifyListeners();
    return null;
  }

  /// Fetches the live POS catalog from `GET /api/pos/catalog` when online.
  /// Persists a compact quota-safe (<300 KB) offline cache of Menu, Categories,
  /// Stock, Tables, Staff & Sales History so 0-Internet restarts work 100%.
  static const _catalogCacheStorageKey = 'fulltek_offline_catalog_v2';

  String get _scopedCatalogCacheKey => tenantCode.trim().isNotEmpty
      ? '${_catalogCacheStorageKey}_${tenantCode.trim()}'
      : _catalogCacheStorageKey;

  String _compactImgUrl(String? raw) {
    final s = (raw ?? '').trim();
    if (s.startsWith('data:image') && s.length > 65536) return '';
    return s;
  }

  String get _scopedFloorPlanKey => tenantCode.trim().isNotEmpty
      ? 'fulltek_floor_plan_v1_${tenantCode.trim()}'
      : 'fulltek_floor_plan_v1';

  void _saveFloorPlanDedicated() {
    if (!_enablePersistence) return;
    if (zones.isEmpty && tables.isEmpty) return;
    try {
      final fp = <String, dynamic>{
        'v': 1,
        'tenantCode': tenantCode,
        'zones': zones
            .map((z) => {
                  'id': z.id,
                  'name_fr': z.nameFr,
                  'name_ar': z.nameAr,
                  'name_en': z.nameEn,
                  'is_vip': z.isVip,
                  'zone_type': z.zoneType,
                  'min_spend_mru': z.minSpendMru,
                })
            .toList(),
        'tables': tables
            .map((t) => {
                  'id': t.id,
                  'zoneId': t.zoneId,
                  'code': t.code,
                  'capacity': t.capacity,
                  'shape': t.shape.name,
                  'x': t.x,
                  'y': t.y,
                  'minSpendMru': t.minSpendMru,
                })
            .toList(),
      };
      final enc = jsonEncode(fp);
      localStorageWrite(_scopedFloorPlanKey, enc);
      if (_scopedFloorPlanKey != 'fulltek_floor_plan_v1') {
        localStorageWrite('fulltek_last_tenant_code', tenantCode.trim());
      }
    } catch (_) {}
  }

  void _restoreFloorPlanDedicated() {
    if (zones.isNotEmpty && tables.isNotEmpty) return;
    try {
      String? raw = localStorageRead(_scopedFloorPlanKey);
      if (raw == null || raw.trim().isEmpty) {
        final lastCode = (localStorageRead('fulltek_last_tenant_code') ?? '').trim();
        if (lastCode.isNotEmpty) {
          raw = localStorageRead('fulltek_floor_plan_v1_$lastCode');
        }
      }
      raw ??= localStorageRead('fulltek_floor_plan_v1');
      if (raw == null || raw.trim().isEmpty) return;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return;
      final rawZones = data['zones'];
      if (rawZones is List && rawZones.isNotEmpty && zones.isEmpty) {
        for (final rz in rawZones.whereType<Map>()) {
          final m = Map<String, dynamic>.from(rz);
          final zid = '${m['id'] ?? ''}'.trim();
          if (zid.isEmpty) continue;
          final nf = '${m['name_fr'] ?? m['nameFr'] ?? 'Salle'}';
          zones.add(DiningZone(
            id: zid,
            nameFr: nf,
            nameAr: '${m['name_ar'] ?? m['nameAr'] ?? nf}',
            nameEn: '${m['name_en'] ?? m['nameEn'] ?? nf}',
            isVip: m['is_vip'] == true || m['isVip'] == true,
            zoneType: '${m['zone_type'] ?? m['zoneType'] ?? 'STANDARD'}',
            minSpendMru: ((m['min_spend_mru'] ?? m['minSpendMru'] ?? 0) as num).toDouble(),
          ));
        }
      }
      final rawTables = data['tables'];
      if (rawTables is List && rawTables.isNotEmpty && tables.isEmpty) {
        final seen = <String>{};
        for (final rt in rawTables.whereType<Map>()) {
          final m = Map<String, dynamic>.from(rt);
          final tid = '${m['id'] ?? ''}'.trim();
          if (tid.isEmpty || seen.contains(tid)) continue;
          seen.add(tid);
          final zid = '${m['zoneId'] ?? m['zone_id'] ?? 'salle'}'.trim();
          tables.add(DiningTable(
            id: tid,
            zoneId: zid.isNotEmpty ? zid : 'salle',
            code: '${m['code'] ?? tid}',
            seats: ((m['capacity'] ?? m['seats'] ?? 4) as num).toInt(),
            shape: TableShape.fromString(m['shape']?.toString()),
            x: ((m['x'] ?? 0) as num).toDouble(),
            y: ((m['y'] ?? 0) as num).toDouble(),
            minSpendMru: ((m['minSpendMru'] ?? m['min_spend_mru'] ?? 0) as num).toDouble(),
          ));
        }
      }
      if (tables.isNotEmpty && zones.isEmpty) {
        final zid = tables.first.zoneId.trim().isNotEmpty ? tables.first.zoneId.trim() : 'salle';
        zones = [
          DiningZone(id: zid, nameFr: 'Salle Principale', nameAr: 'القاعة الرئيسية', nameEn: 'Main Hall'),
        ];
      }
    } catch (_) {}
  }

  void _saveOfflineCatalogCacheFromState() {
    if (!_enablePersistence) return;
    _saveFloorPlanDedicated();
    try {
      // Purge old v1 oversized cache keys if present so we stay well under 5 MB quota
      try {
        localStorageWrite('fulltek_offline_catalog_v1', '');
        if (tenantCode.trim().isNotEmpty) {
          localStorageWrite('fulltek_offline_catalog_v1_${tenantCode.trim()}', '');
        }
      } catch (_) {}

      final payload = <String, dynamic>{
        'v': 2,
        'tenantCode': tenantCode,
        'tenantName': tenantName,
        'savedAt': DateTime.now().toIso8601String(),
        'staff': staff.map((s) => s.toJson()).toList(),
        'categories': categories
            .map((c) => {
                  'id': c.id,
                  'name_fr': c.nameFr,
                  'name_ar': c.nameAr,
                  'name_en': c.nameEn,
                  'icon': c.icon,
                  'image_url': _compactImgUrl(c.imageUrl),
                })
            .toList(),
        'products': menuItems
            .map((m) => {
                  'id': m.id,
                  'sku': m.sku,
                  'category_id': m.categoryId,
                  'name_fr': m.nameFr,
                  'name_ar': m.nameAr,
                  'name_en': m.nameEn,
                  'price_mru': m.priceMru,
                  'kitchen_station': m.kitchenStation,
                  'image_url': _compactImgUrl(m.imageUrl),
                  'active': !m.isOutOfStock,
                })
            .toList(),
        'diningZones': zones
            .map((z) => {
                  'id': z.id,
                  'name_fr': z.nameFr,
                  'name_ar': z.nameAr,
                  'name_en': z.nameEn,
                  'is_vip': z.isVip,
                  'zone_type': z.zoneType,
                  'min_spend_mru': z.minSpendMru,
                  'tables': tables
                      .where((t) => t.zoneId == z.id)
                      .map((t) => {
                            'id': t.id,
                            'code': t.code,
                            'seats': t.capacity,
                            'capacity': t.capacity,
                            'shape': t.shape.name,
                            'x': t.x,
                            'y': t.y,
                            'min_spend_mru': t.minSpendMru,
                          })
                      .toList(),
                })
            .toList(),
        'flatTables': tables
            .map((t) => {
                  'id': t.id,
                  'zoneId': t.zoneId,
                  'code': t.code,
                  'capacity': t.capacity,
                  'shape': t.shape.name,
                  'x': t.x,
                  'y': t.y,
                  'minSpendMru': t.minSpendMru,
                })
            .toList(),
        'deliveryZones': deliveryZones.map((dz) => dz.toJson()).toList(),
        'ingredients': ingredients.map((i) => i.toJson()).toList(),
        'recipes': recipesBom
            .map((r) => {
                  'product_id': r.productId,
                  'product_sku': r.productSku,
                  'ingredient_id': r.ingredientId,
                  'ingredient_sku': r.ingredientSku,
                  'qty_per_unit': r.qtyPerUnit,
                })
            .toList(),
        'completedOrders': _completedOrders
            .take(120)
            .map(_serializeOrderForLan)
            .toList(),
      };
      final encoded = jsonEncode(payload);
      localStorageWrite(_scopedCatalogCacheKey, encoded);
      if (_scopedCatalogCacheKey != _catalogCacheStorageKey) {
        // Keep only a lightweight pointer key for logout/login offline recovery
        localStorageWrite('fulltek_last_tenant_code', tenantCode.trim());
      }
    } catch (_) {}
  }

  /// Hydrate le Menu, Familles, Stock/Ingrédients, Tables, Staff & Historique Ventes
  /// depuis le cache local compact afin que la caisse démarre à 100% même avec 0 Internet.
  bool _restoreOfflineCatalogCache() {
    _restoreFloorPlanDedicated();
    try {
      String? raw = localStorageRead(_scopedCatalogCacheKey);
      if (raw == null || raw.trim().isEmpty) {
        final lastCode = (localStorageRead('fulltek_last_tenant_code') ?? '').trim();
        if (lastCode.isNotEmpty) {
          raw = localStorageRead('${_catalogCacheStorageKey}_$lastCode');
        }
      }
      raw ??= localStorageRead(_catalogCacheStorageKey);
      if (raw == null || raw.trim().isEmpty) return false;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return false;

      if (data['tenantCode'] is String &&
          (data['tenantCode'] as String).trim().isNotEmpty &&
          (tenantCode.isEmpty || tenantCode == 'DEMO')) {
        tenantCode = (data['tenantCode'] as String).trim();
      }
      if (data['tenantName'] is String &&
          (data['tenantName'] as String).trim().isNotEmpty &&
          (tenantName.isEmpty || tenantName == 'DEMO')) {
        tenantName = (data['tenantName'] as String).trim();
      }

      final rawStaff = data['staff'];
      if (rawStaff is List && rawStaff.isNotEmpty && staff.isEmpty) {
        final restoredStaff = rawStaff
            .whereType<Map>()
            .map((m) => StaffMember.fromJson(Map<String, dynamic>.from(m)))
            .where((s) => s.id.isNotEmpty)
            .toList();
        if (restoredStaff.isNotEmpty) staff = restoredStaff;
      }

      final parsed = CatalogMapper.fromJson(data);
      if (parsed.categories.isNotEmpty && categories.isEmpty) {
        categories = List<MenuCategory>.from(parsed.categories);
      }
      if (parsed.menuItems.isNotEmpty && menuItems.isEmpty) {
        menuItems = List<MenuItem>.from(parsed.menuItems);
      }
      if (parsed.zones.isNotEmpty && zones.isEmpty) {
        zones = List<DiningZone>.from(parsed.zones);
      }
      if (parsed.tables.isNotEmpty && tables.isEmpty) {
        tables = List<DiningTable>.from(parsed.tables);
      }
      final rawFlatTables = data['flatTables'];
      if (rawFlatTables is List && rawFlatTables.isNotEmpty) {
        final existingTableIds = tables.map((t) => t.id).toSet();
        for (final rawT in rawFlatTables.whereType<Map>()) {
          final m = Map<String, dynamic>.from(rawT);
          final tid = '${m['id'] ?? ''}'.trim();
          if (tid.isEmpty || existingTableIds.contains(tid)) continue;
          final zid = '${m['zoneId'] ?? m['zone_id'] ?? 'salle'}'.trim();
          tables.add(
            DiningTable(
              id: tid,
              zoneId: zid.isNotEmpty ? zid : 'salle',
              code: '${m['code'] ?? tid}',
              seats: ((m['capacity'] ?? m['seats'] ?? 4) as num).toInt(),
              shape: TableShape.fromString(m['shape']?.toString()),
              x: ((m['x'] ?? 0) as num).toDouble(),
              y: ((m['y'] ?? 0) as num).toDouble(),
              minSpendMru: ((m['minSpendMru'] ?? 0) as num).toDouble(),
            ),
          );
          existingTableIds.add(tid);
        }
      }
      if (tables.isNotEmpty && zones.isEmpty) {
        final zid = tables.first.zoneId.trim().isNotEmpty
            ? tables.first.zoneId.trim()
            : 'salle';
        zones = [
          DiningZone(
            id: zid,
            nameFr: 'Salle Principale',
            nameAr: 'القاعة الرئيسية',
            nameEn: 'Main Hall',
          ),
        ];
      }
      if (parsed.deliveryZones.isNotEmpty) {
        deliveryZones = List<DeliveryZone>.from(parsed.deliveryZones);
        _selectedDeliveryZone ??= deliveryZones.first;
      }
      if (parsed.ingredients.isNotEmpty && ingredients.isEmpty) {
        ingredients = List<Ingredient>.from(parsed.ingredients);
      }
      if (parsed.recipesBom.isNotEmpty && recipesBom.isEmpty) {
        recipesBom = List<RecipeBomLine>.from(parsed.recipesBom);
      }

      // Restaurer l'historique des ventes hors-ligne
      final rawHist = data['completedOrders'];
      if (rawHist is List && rawHist.isNotEmpty) {
        final existingIds = _completedOrders.map((o) => o.id).toSet();
        final existingNums = _completedOrders.map((o) => o.ticketNumber).toSet();
        for (final item in rawHist.whereType<Map>()) {
          final ord = _deserializeOrderFromLan(Map<String, dynamic>.from(item));
          if (ord != null &&
              !existingIds.contains(ord.id) &&
              !existingNums.contains(ord.ticketNumber)) {
            _completedOrders.add(ord);
            existingIds.add(ord.id);
            existingNums.add(ord.ticketNumber);
          }
        }
        _dedupeAndPruneRefundedOrders();
        _completedOrders.sort((a, b) =>
            (b.paidAt ?? b.createdAt).compareTo(a.paidAt ?? a.createdAt));
      }

      if (menuItems.isNotEmpty) {
        catalogSource = 'offline_cache';
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> fetchCloudCatalog() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty) {
      cloudConnected = false;
      if (menuItems.isEmpty || tables.isEmpty || zones.isEmpty) {
        _restoreOfflineCatalogCache();
      }
      catalogSource = menuItems.isNotEmpty ? 'offline_cache' : 'offline_demo';
      if (!_enablePersistence && menuItems.isEmpty) {
        _seedMauritanianRestaurantData();
      }
      notifyListeners();
      return false;
    }

    isLoadingCatalog = true;
    notifyListeners();
    Future.microtask(fetchOwnerNotifications);
    Future.microtask(pullCloudLiveState);

    try {
      final res = await _httpRequest(
        'GET',
        '$apiBaseUrl/api/pos/catalog',
        headers: {
          'Authorization': 'Bearer $cloudJwtToken',
          'Accept': 'application/json',
        },
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        cloudConnected = false;
        catalogSource = 'offline_demo';
        if (!_enablePersistence && tenantCode == 'FT-1041' && menuItems.isEmpty) {
          _seedMauritanianRestaurantData();
        }
        return false;
      }

      final data = jsonDecode(res.body);
      if (data is! Map<String, dynamic>) {
        cloudConnected = false;
        catalogSource = 'offline_demo';
        return false;
      }

      final parsed = CatalogMapper.fromJson(data);

      if (parsed.tenantName != null && parsed.tenantName!.isNotEmpty) {
        tenantName = parsed.tenantName!;
      }
      if (parsed.tenantCode != null && parsed.tenantCode!.isNotEmpty) {
        tenantCode = parsed.tenantCode!;
      }
      if (parsed.enabledThemeCodes.isNotEmpty) {
        enabledThemeCodes = parsed.enabledThemeCodes;
        if (!enabledThemeCodes.contains(themeSpec.code)) {
          _themeId = FullTekThemes.fromCode(enabledThemeCodes.first);
        }
      }
      if (parsed.payMethods.isNotEmpty) {
        _applyCloudPayMethods(parsed.payMethods);
      }
      if (parsed.defaultLang != null &&
          ['fr', 'ar', 'en'].contains(parsed.defaultLang)) {
        _lang = parsed.defaultLang!;
      }
      if (parsed.ownerPin != null && parsed.ownerPin!.length == 4) {
        _applyOwnerPin(parsed.ownerPin!);
      }
      if (parsed.daysLeft != null) {
        license = OfflineLicenseInfo(
          tenantName: tenantName,
          code12: license.code12,
          expiresAt: DateTime.now().add(Duration(days: parsed.daysLeft!)),
          ed25519Verified: true,
        );
      }
      if (parsed.freeDeliveryAboveMru != null) {
        freeDeliveryAboveMru = parsed.freeDeliveryAboveMru!;
      }
      if (parsed.deliveryZones.isNotEmpty) {
        deliveryZones = List<DeliveryZone>.from(parsed.deliveryZones);
        if (_selectedDeliveryZone == null ||
            !deliveryZones.any((z) => z.id == _selectedDeliveryZone!.id)) {
          _selectedDeliveryZone = deliveryZones.first;
        }
      }
      if (parsed.categories.isNotEmpty) {
        categories = List<MenuCategory>.from(parsed.categories);
      } else if (tenantCode != 'FT-1041') {
        categories = [];
      }
      if (parsed.menuItems.isNotEmpty) {
        menuItems = List<MenuItem>.from(parsed.menuItems);
      } else if (tenantCode == 'FT-1041' && menuItems.isEmpty) {
        _seedMauritanianRestaurantData();
      } else if (tenantCode != 'FT-1041') {
        menuItems = [];
      }

      if (parsed.zones.isNotEmpty) {
        zones = List<DiningZone>.from(parsed.zones);
      }
      if (parsed.tables.isNotEmpty) {
        final prevByIdOrCode = <String, DiningTable>{
          for (final t in tables) ...{
            t.id: t,
            t.code.trim().toLowerCase(): t,
          }
        };
        tables = parsed.tables.map((rawT) {
          final savedPos = _savedTablePositions[rawT.id];
          final prev = prevByIdOrCode[rawT.id] ??
              prevByIdOrCode[rawT.code.trim().toLowerCase()];
          final double effX = rawT.x > 0
              ? rawT.x
              : (savedPos != null ? savedPos.$1 : (prev?.x ?? 0.0));
          final double effY = rawT.y > 0
              ? rawT.y
              : (savedPos != null ? savedPos.$2 : (prev?.y ?? 0.0));
          final t = (effX != rawT.x || effY != rawT.y)
              ? rawT.copyWith(x: effX, y: effY)
              : rawT;
          PosOrder? matchedOrder;
          if (prev?.activeOrderId != null &&
              _openOrdersById.containsKey(prev!.activeOrderId)) {
            matchedOrder = _openOrdersById[prev.activeOrderId];
          } else {
            for (final o in _openOrdersById.values) {
              if (o.tableId == t.id ||
                  (o.tableCode != null &&
                      o.tableCode!.trim().toLowerCase() ==
                          t.code.trim().toLowerCase())) {
                matchedOrder = o;
                break;
              }
            }
          }
          if (matchedOrder != null && matchedOrder.items.isNotEmpty) {
            _openOrdersById[matchedOrder.id] = matchedOrder.copyWith(
              tableId: t.id,
              tableCode: t.code,
            );
            return t.copyWith(
              status: prev?.status == TableStatus.free
                  ? TableStatus.occupied
                  : (prev?.status ?? TableStatus.occupied),
              guests: prev?.guests ?? t.guests,
              activeOrderId: matchedOrder.id,
              occupiedSince: prev?.occupiedSince ?? matchedOrder.createdAt,
              serverName: matchedOrder.serverName ?? prev?.serverName,
              arbounMru: prev?.arbounMru ?? matchedOrder.arbounDepositMru,
            );
          }
          // Never leave a table as "Occupée · 0 MRU" without an active order with items
          if (t.status == TableStatus.occupied ||
              t.status == TableStatus.billRequested) {
            return t.copyWith(
              status: TableStatus.free,
              clearOrder: true,
              clearOccupied: true,
              clearServer: true,
            );
          }
          return t;
        }).toList();
        reservations = List<VipReservation>.from(parsed.reservations);
      }
      final rawStaff = data['staff'];
      if (rawStaff is List && rawStaff.isNotEmpty) {
        final mappedStaff = <StaffMember>[];
        for (final item in rawStaff.whereType<Map>()) {
          final m = item.cast<String, dynamic>();
          final roleStr = '${m['role'] ?? 'CASHIER'}'.toUpperCase();
          final posRole = switch (roleStr) {
            'OWNER' => PosRole.owner,
            'MANAGER' => PosRole.manager,
            'WAITER' => PosRole.waiter,
            'KITCHEN' => PosRole.kitchen,
            _ => PosRole.cashier,
          };
          final profId = '${m['profileId'] ?? ''}'.trim();
          mappedStaff.add(StaffMember(
            id: '${m['id'] ?? ''}',
            name: '${m['name'] ?? m['username'] ?? 'Utilisateur'}',
            role: posRole,
            pinCode: '${m['pinCode'] ?? '1234'}',
            profileId: profId.isNotEmpty
                ? profId
                : (posRole == PosRole.owner
                    ? 'PROF-OWNER'
                    : posRole == PosRole.manager
                        ? 'PROF-MGR'
                        : posRole == PosRole.waiter
                            ? 'PROF-WAIT'
                            : 'PROF-CASH'),
            badgeUid: '${m['badgeUid'] ?? ''}',
            isActive: m['isActive'] != false,
          ));
        }
        if (mappedStaff.isNotEmpty) {
          staff = mappedStaff;
        }
      }
      if (staff.isEmpty) {
        _ensureOwnerStaffPresent(ownerPin: parsed.ownerPin);
      }
      if (parsed.ingredients.isNotEmpty) {
        ingredients = List<Ingredient>.from(parsed.ingredients);
      }
      if (parsed.recipesBom.isNotEmpty) {
        recipesBom = List<RecipeBomLine>.from(parsed.recipesBom);
      }
      _mergeCloudKarniCustomers(parsed.karniCustomers);
      _mergeCloudOrdersAndRemakes(data);
      _saveOfflineCatalogCacheFromState();

      cloudConnected = true;
      accountOffline = false;
      catalogSource = 'cloud_api';
      lastCatalogSyncAt = DateTime.now();
      Future.microtask(() => fetchBackOfficeData());
      if (pendingSyncCount > 0) {
        Future.microtask(() => syncPendingToCloud());
      }
      return parsed.menuItems.isNotEmpty;
    } catch (_) {
      cloudConnected = false;
      if (menuItems.isEmpty || tables.isEmpty || zones.isEmpty) {
        _restoreOfflineCatalogCache();
      }
      catalogSource = menuItems.isNotEmpty ? 'offline_cache' : 'offline_demo';
      if (!_enablePersistence && tenantCode == 'FT-1041' && menuItems.isEmpty) {
        _seedMauritanianRestaurantData();
      }
      return false;
    } finally {
      isLoadingCatalog = false;
      notifyListeners();
    }
  }

  /// Enters instant interactive Full·Tek Hotel demo workspace (no password/PIN needed)
  /// so hotel owners can preview Rack, Folios, Room Charge POS, Housekeeping & Night Audit.
  void enterHotelDemoWorkspace() {
    if (staff.isEmpty) {
      _seedMauritanianRestaurantData();
    }
    accountLoggedIn = true;
    accountOffline = true;
    cloudConnected = false;
    tenantName = 'Hôtel Full·Tek Palace (Démo)';
    tenantCode = 'HOTEL_DEMO';
    tenantModule = 'hotel';
    final owner = staff.firstWhere(
      (s) => s.role == PosRole.owner,
      orElse: () => staff.first,
    );
    _currentStaff = owner;
    if (_activeOrderId == null) {
      startCounterOrder();
    }
    notifyListeners();
  }

  /// Instant offline demo entry for `market.full-tek.com` (Full·Tek Market).
  void enterMarketDemoWorkspace() {
    if (staff.isEmpty) {
      _seedMauritanianRestaurantData();
    }
    accountLoggedIn = true;
    accountOffline = true;
    cloudConnected = false;
    tenantName = 'Supermarché Full·Tek (Démo)';
    tenantCode = 'MARKET_DEMO';
    tenantModule = 'market';
    final owner = staff.firstWhere(
      (s) => s.role == PosRole.owner,
      orElse: () => staff.first,
    );
    _currentStaff = owner;
    market.bindTenant(tenantCode);
    notifyListeners();
  }

  void logoutAccount() {
    releaseCurrentSession(releaseAllForDevice: true);
    sessionLockNotice = null;
    accountLoggedIn = false;
    cloudJwtToken = null;
    cloudConnected = false;
    catalogSource = 'offline_demo';
    _resetTenantOperationalState();
    if (!_enablePersistence) {
      _seedMauritanianRestaurantData();
    }
    if (_enablePersistence) {
      try {
        localStorageWrite(_storageKey, '');
      } catch (_) {}
    }
    super.notifyListeners();
  }

  Future<String?> loginWithPinAsync(String pin, {bool force = false}) async {
    final idx = staff.indexWhere((s) => s.isActive && s.pinCode == pin.trim());
    if (idx == -1) return i18n.t('pin_invalid');
    final member = staff[idx];
    final conflictErr = await claimStaffSession(member, force: force);
    if (conflictErr != null) {
      return conflictErr;
    }
    _currentStaff = member;
    sessionLockNotice = null;
    if (_activeOrderId == null) {
      startCounterOrder();
    }
    if (cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline &&
        catalogSource != 'cloud_api' &&
        !isLoadingCatalog) {
      Future.microtask(() => fetchCloudCatalog());
    }
    notifyListeners();
    return null;
  }

  Future<String?> loginWithBadgeAsync(
    String badgeUid, {
    bool force = false,
  }) async {
    final clean = badgeUid.trim().toLowerCase();
    if (clean.isEmpty) return 'Badge magnétique non reconnu ou inactif.';
    final idx = staff.indexWhere(
      (s) => s.isActive && s.badgeUid.trim().toLowerCase() == clean,
    );
    if (idx == -1) return 'Badge magnétique non reconnu ou inactif.';
    final member = staff[idx];
    final conflictErr = await claimStaffSession(member, force: force);
    if (conflictErr != null) {
      return conflictErr;
    }
    _currentStaff = member;
    sessionLockNotice = null;
    if (_activeOrderId == null) {
      startCounterOrder();
    }
    if (cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline &&
        catalogSource != 'cloud_api' &&
        !isLoadingCatalog) {
      Future.microtask(() => fetchCloudCatalog());
    }
    notifyListeners();
    return null;
  }

  bool loginWithPin(String pin) {
    final idx = staff.indexWhere((s) => s.isActive && s.pinCode == pin.trim());
    if (idx == -1) return false;
    _currentStaff = staff[idx];
    if (_activeOrderId == null) {
      startCounterOrder();
    }
    if (cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline &&
        catalogSource != 'cloud_api' &&
        !isLoadingCatalog) {
      Future.microtask(() => fetchCloudCatalog());
    }
    notifyListeners();
    return true;
  }

  bool loginWithBadge(String badgeUid) {
    final clean = badgeUid.trim().toLowerCase();
    if (clean.isEmpty) return false;
    final idx = staff.indexWhere(
      (s) => s.isActive && s.badgeUid.trim().toLowerCase() == clean,
    );
    if (idx == -1) return false;
    _currentStaff = staff[idx];
    if (_activeOrderId == null) {
      startCounterOrder();
    }
    if (cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline &&
        catalogSource != 'cloud_api' &&
        !isLoadingCatalog) {
      Future.microtask(() => fetchCloudCatalog());
    }
    notifyListeners();
    return true;
  }

  void lockPos() {
    releaseCurrentSession();
    _currentStaff = null;
    notifyListeners();
  }

  PosProfile? profileForStaff(StaffMember member) {
    if (member.profileId == null || member.profileId!.isEmpty) return null;
    final found = profiles.where((p) => p.id == member.profileId);
    return found.isEmpty ? null : found.first;
  }

  StaffMember? _activeBackOfficeOperator;

  void setActiveBackOfficeOperator(StaffMember? op) {
    _activeBackOfficeOperator = op;
  }

  bool staffCan(StaffMember member, PosPermission perm) {
    if (member.role == PosRole.owner) return true;
    final prof = profileForStaff(member);
    if (prof != null) return prof.can(perm);
    return member.can(perm);
  }

  StaffMember? verifyManagerPin(String pin) {
    final idx = staff.indexWhere(
      (s) =>
          s.isActive &&
          s.pinCode == pin.trim() &&
          staffCan(s, PosPermission.voidOrComp),
    );
    return idx == -1 ? null : staff[idx];
  }

  /// Verifies PIN for Back-Office access (Owner, Manager, Accountant, or any
  /// custom profile granted [PosPermission.accessBackOffice]).
  StaffMember? verifyBackOfficePin(String pin) {
    final idx = staff.indexWhere(
      (s) =>
          s.isActive &&
          s.pinCode == pin.trim() &&
          (s.role == PosRole.owner ||
              staffCan(s, PosPermission.accessBackOffice)),
    );
    return idx == -1 ? null : staff[idx];
  }

  bool canCurrent(PosPermission perm) {
    final op = _activeBackOfficeOperator ?? _currentStaff;
    return op != null && staffCan(op, perm);
  }

  // --- Profils RBAC granulaires & Gestion Utilisateurs / Badges ---

  String? saveProfile({
    String? existingId,
    required String name,
    required PosRole baseRole,
    required Set<PosPermission> permissions,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Nom du profil requis.';
    if (existingId != null) {
      final idx = profiles.indexWhere((p) => p.id == existingId);
      if (idx == -1) return 'Profil introuvable.';
      if (profiles[idx].isMaster) {
        return 'Le profil Master / Administrateur conserve tous les droits.';
      }
      profiles[idx] = profiles[idx].copyWith(
        name: trimmed,
        baseRole: baseRole,
        permissions: Set<PosPermission>.from(permissions),
      );
      notifyListeners();
      return null;
    }
    final newProf = PosProfile(
      id: 'prof-${DateTime.now().millisecondsSinceEpoch}',
      name: trimmed,
      baseRole: baseRole,
      permissions: Set<PosPermission>.from(permissions),
    );
    profiles.add(newProf);
    notifyListeners();
    return null;
  }

  String? deleteProfile(String id) {
    final idx = profiles.indexWhere((p) => p.id == id);
    if (idx == -1) return 'Profil introuvable.';
    if (profiles[idx].isMaster) return 'Impossible de supprimer le profil Master.';
    if (staff.any((s) => s.profileId == id)) {
      return 'Ce profil est assigné à au moins un utilisateur.';
    }
    profiles.removeAt(idx);
    notifyListeners();
    return null;
  }

  String? saveStaffMember({
    String? existingId,
    required String name,
    required String pinCode,
    required String profileId,
    String badgeUid = '',
    bool isActive = true,
  }) {
    final trimmedName = name.trim();
    final cleanPin = pinCode.trim();
    final cleanBadge = badgeUid.trim();
    if (trimmedName.isEmpty) return 'Nom utilisateur requis.';
    if (cleanPin.length < 4) return 'Mot de passe / PIN (4 caractères min.) requis.';
    final profIdx = profiles.indexWhere((p) => p.id == profileId);
    if (profIdx == -1) return 'Profil invalide.';
    final prof = profiles[profIdx];

    final duplicatePin = staff.any(
      (s) => s.id != existingId && s.pinCode == cleanPin,
    );
    if (duplicatePin) return 'Ce code PIN / mot de passe est déjà utilisé.';
    if (cleanBadge.isNotEmpty) {
      final duplicateBadge = staff.any(
        (s) =>
            s.id != existingId &&
            s.badgeUid.trim().toLowerCase() == cleanBadge.toLowerCase(),
      );
      if (duplicateBadge) return 'Ce badge magnétique est déjà assigné.';
    }

    if (existingId != null) {
      final idx = staff.indexWhere((s) => s.id == existingId);
      if (idx == -1) return 'Utilisateur introuvable.';
      staff[idx] = staff[idx].copyWith(
        name: trimmedName,
        role: prof.baseRole,
        pinCode: cleanPin,
        profileId: prof.id,
        badgeUid: cleanBadge,
        isActive: isActive,
      );
      if (_currentStaff?.id == existingId) {
        _currentStaff = staff[idx];
      }
      notifyListeners();
      _syncStaffToCloud(staff[idx], isNew: false);
      return null;
    }

    final createdStaff = StaffMember(
      id: 'ST-${DateTime.now().millisecondsSinceEpoch % 1000000}',
      name: trimmedName,
      role: prof.baseRole,
      pinCode: cleanPin,
      profileId: prof.id,
      badgeUid: cleanBadge,
      isActive: isActive,
    );
    staff.add(createdStaff);
    notifyListeners();
    _syncStaffToCloud(createdStaff, isNew: true);
    return null;
  }

  Future<void> _syncStaffToCloud(StaffMember member,
      {required bool isNew}) async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    final roleStr = member.role.name.toUpperCase();
    try {
      if (!isNew && RegExp(r'^\d+$').hasMatch(member.id)) {
        await _httpRequest(
          'PATCH',
          '$apiBaseUrl/api/pos/staff/${member.id}',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'name': member.name,
            'pinCode': member.pinCode,
            'role': roleStr,
            'profileId': member.profileId,
            'badgeUid': member.badgeUid,
            'isActive': member.isActive,
          }),
        );
      } else if (isNew) {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/staff',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'name': member.name,
            'pinCode': member.pinCode,
            'role': roleStr,
            'profileId': member.profileId,
            'badgeUid': member.badgeUid,
            'isActive': member.isActive,
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final map = jsonDecode(res.body) as Map<String, dynamic>;
          final s = map['staff'] as Map<String, dynamic>?;
          if (s != null && s['id'] != null) {
            final idx = staff.indexWhere((e) => e.id == member.id);
            if (idx >= 0) {
              final cur = staff[idx];
              staff[idx] = StaffMember(
                id: '${s['id']}',
                name: cur.name,
                role: cur.role,
                pinCode: cur.pinCode,
                profileId: cur.profileId,
                badgeUid: cur.badgeUid,
                isActive: cur.isActive,
              );
              notifyListeners();
            }
          }
        }
      }
    } catch (_) {}
  }

  void toggleStaffActive(String id, bool active) {
    final idx = staff.indexWhere((s) => s.id == id);
    if (idx == -1) return;
    if (staff[idx].role == PosRole.owner && !active) return;
    staff[idx] = staff[idx].copyWith(isActive: active);
    notifyListeners();
    _syncStaffToCloud(staff[idx], isNew: false);
  }

  Future<String?> updateRestaurantInfo({
    required String name,
    String nameAr = '',
    String address = '',
    String phone = '',
    String nif = '',
    String rc = '',
    String footer = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      final isMkt = tenantModule == 'market' ||
          Uri.base.host.toLowerCase().contains('market.');
      final isHtl = tenantModule == 'hotel' ||
          Uri.base.host.toLowerCase().contains('hotel.');
      return isMkt
          ? 'Nom du magasin requis.'
          : (isHtl ? 'Nom de l\'hôtel requis.' : 'Nom du restaurant requis.');
    }
    tenantName = cleanName;
    storeNameAr = nameAr.trim();
    storeAddress = address.trim();
    storePhone = phone.trim();
    storeNif = nif.trim();
    storeRc = rc.trim();
    if (footer.trim().isNotEmpty) {
      receiptFooter = footer.trim();
    }
    notifyListeners();

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        await _httpRequest(
          'PATCH',
          '$apiBaseUrl/api/pos/tenant-profile',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'name': tenantName,
            'address': storeAddress,
            'phone': storePhone,
            'nif': storeNif,
            'rc': storeRc,
          }),
        );
      } catch (_) {}
    }
    return null;
  }

  // --- Training Mode ---

  bool toggleTrainingMode({String? managerPin}) {
    final authorized = canCurrent(PosPermission.voidOrComp) ||
        (managerPin != null && verifyManagerPin(managerPin) != null);
    if (!authorized) return false;
    _trainingMode = !_trainingMode;
    final current = activeOrder;
    if (current != null) {
      if (current.items.isEmpty) {
        _openOrdersById[current.id] =
            current.copyWith(isTraining: _trainingMode);
      } else {
        startCounterOrder();
      }
    }
    notifyListeners();
    return true;
  }

  // --- Service Modes & Nouakchott Delivery ---

  double _computeDeliveryFee(
    ServiceMode mode,
    DeliveryZone? zone,
    double subtotal,
  ) {
    if (!deliveryFeeEnabled || mode != ServiceMode.delivery || zone == null) {
      return 0;
    }
    return zone.effectiveFeeFor(subtotal, freeAboveMru: freeDeliveryAboveMru);
  }

  // --- État Quotidien Livreurs & Règlement Fin de Journée ---
  final List<Map<String, dynamic>> driverSettlements = [];
  final Map<String, String> driverPaymentModes = {}; // key: driverId/name -> RESTAURANT_PAYS | CUSTOMER_PAYS

  void setDriverPaymentMode(String driverKey, String mode) {
    driverPaymentModes[driverKey.trim().toLowerCase()] = mode;
    notifyListeners();
  }

  String driverPaymentModeFor(String driverKey) =>
      driverPaymentModes[driverKey.trim().toLowerCase()] ?? 'RESTAURANT_PAYS';

  /// Décaissement global fin de journée pour un livreur :
  /// Enregistre automatiquement la dépense dans Comptabilité & Trésorerie (Espèces / Bankily / Sedad / etc.).
  Future<String?> settleDriverDailyAccount({
    required String driverName,
    required double amountMru,
    required String payMethod,
    required int ordersCount,
    required String dateIso,
    String notes = '',
  }) async {
    if (amountMru <= 0) return 'Montant invalide (> 0 MRU requis).';
    final err = await addRestoExpense(
      category: 'Livraison / Coursiers',
      label: 'Règlement Livreur $driverName ($ordersCount livr. · $dateIso)',
      amountMru: amountMru,
      includeTva: false,
      payMethod: payMethod,
      ref: 'LIV-$dateIso',
      notes: notes.trim().isEmpty
          ? 'État quotidien livreur réglé via $payMethod'
          : notes.trim(),
    );
    if (err != null) return err;
    driverSettlements.insert(0, {
      'id': 'set-${DateTime.now().millisecondsSinceEpoch}',
      'date': dateIso,
      'driverName': driverName.trim(),
      'amountMru': amountMru,
      'payMethod': payMethod,
      'ordersCount': ordersCount,
      'notes': notes.trim(),
      'paidAt': DateTime.now().toIso8601String(),
    });
    logAuditEvent(
      action: 'REGLEMENT_LIVREUR',
      comment:
          '$driverName · ${amountMru.toStringAsFixed(0)} MRU ($payMethod) · $ordersCount livr. ($dateIso)',
    );
    notifyListeners();
    return null;
  }

  void setDeliveryFeeEnabled(bool enabled) {
    if (deliveryFeeEnabled == enabled) return;
    deliveryFeeEnabled = enabled;
    final order = activeOrder;
    if (order != null && order.serviceMode == ServiceMode.delivery) {
      _openOrdersById[order.id] = _withRecomputedDelivery(order);
    }
    notifyListeners();
  }

  PosOrder _withRecomputedDelivery(PosOrder order) {
    final fee = _computeDeliveryFee(
      order.serviceMode,
      order.deliveryZone,
      order.subtotal,
    );
    if (fee == order.deliveryFeeMru) return order;
    return order.copyWith(deliveryFeeMru: fee);
  }

  void setServiceMode(ServiceMode mode) {
    _serviceMode = mode;
    if (mode == ServiceMode.delivery &&
        _selectedDeliveryZone == null &&
        deliveryZones.isNotEmpty) {
      _selectedDeliveryZone = deliveryZones.first;
    }
    final order = activeOrder;
    if (order != null) {
      final zone = mode == ServiceMode.delivery
          ? (order.deliveryZone ?? _selectedDeliveryZone)
          : null;
      final takeawayNo = mode == ServiceMode.takeaway
          ? (order.takeawayNumber ?? (++_takeawayCounter))
          : order.takeawayNumber;
      final fee = _computeDeliveryFee(mode, zone, order.subtotal);
      _openOrdersById[order.id] = order.copyWith(
        serviceMode: mode,
        deliveryZone: zone,
        clearDeliveryZone: mode != ServiceMode.delivery,
        deliveryFeeMru: fee,
        takeawayNumber: takeawayNo,
      );
    }
    notifyListeners();
  }

  /// Désélectionne et libère immédiatement une table sélectionnée tant que le panier est vide.
  void deselectEmptyActiveTable() {
    final order = activeOrder;
    if (order == null || order.items.isNotEmpty) return;
    if (order.tableId != null) {
      final tIdx = tables.indexWhere((t) => t.id == order.tableId);
      if (tIdx != -1) {
        tables[tIdx] = tables[tIdx].copyWith(
          status: TableStatus.free,
          guests: 0,
          clearOrder: true,
          clearOccupied: true,
        );
      }
    }
    _openOrdersById.remove(order.id);
    _activeOrderId = null;
    notifyListeners();
  }

  void setDeliveryZone(DeliveryZone? zone) {
    _selectedDeliveryZone = zone;
    final order = activeOrder;
    if (order != null && order.serviceMode == ServiceMode.delivery) {
      final fee = _computeDeliveryFee(
        order.serviceMode,
        zone,
        order.subtotal,
      );
      _openOrdersById[order.id] = order.copyWith(
        deliveryZone: zone,
        clearDeliveryZone: zone == null,
        deliveryFeeMru: fee,
      );
    }
    notifyListeners();
  }

  /// Creates or updates a delivery zone & its fee (MRU) according to restaurant location.
  DeliveryZone saveDeliveryZone({
    String? existingId,
    required String nameFr,
    String? nameAr,
    required double feeMru,
  }) {
    final cleanFr = nameFr.trim();
    final cleanAr = (nameAr != null && nameAr.trim().isNotEmpty)
        ? nameAr.trim()
        : cleanFr;
    final safeFee = feeMru < 0 ? 0.0 : feeMru;
    final id = (existingId != null && existingId.trim().isNotEmpty)
        ? existingId.trim()
        : 'zone-${DateTime.now().millisecondsSinceEpoch}';
    final updated = DeliveryZone(
      id: id,
      nameFr: cleanFr,
      nameAr: cleanAr,
      nameEn: cleanFr,
      feeMru: safeFee,
    );
    final idx = deliveryZones.indexWhere((z) => z.id == id);
    if (idx != -1) {
      deliveryZones[idx] = updated;
    } else {
      deliveryZones.add(updated);
    }
    if (_selectedDeliveryZone?.id == id || _selectedDeliveryZone == null) {
      _selectedDeliveryZone = updated;
    }
    final order = activeOrder;
    if (order != null &&
        order.serviceMode == ServiceMode.delivery &&
        order.deliveryZone?.id == id) {
      final fee = _computeDeliveryFee(order.serviceMode, updated, order.subtotal);
      _openOrdersById[order.id] = order.copyWith(
        deliveryZone: updated,
        deliveryFeeMru: fee,
      );
    }
    notifyListeners();
    return updated;
  }

  /// Removes a delivery zone (keeps at least 1 zone configured).
  bool deleteDeliveryZone(String id) {
    if (deliveryZones.length <= 1) return false;
    final before = deliveryZones.length;
    deliveryZones.removeWhere((z) => z.id == id);
    if (deliveryZones.length == before) return false;
    if (_selectedDeliveryZone?.id == id) {
      _selectedDeliveryZone = deliveryZones.first;
    }
    final order = activeOrder;
    if (order != null &&
        order.serviceMode == ServiceMode.delivery &&
        order.deliveryZone?.id == id) {
      final fallback = deliveryZones.first;
      final fee = _computeDeliveryFee(order.serviceMode, fallback, order.subtotal);
      _openOrdersById[order.id] = order.copyWith(
        deliveryZone: fallback,
        deliveryFeeMru: fee,
      );
    }
    notifyListeners();
    return true;
  }

  /// Updates the free-delivery threshold (0 = never free automatically).
  void setFreeDeliveryAboveMru(double thresholdMru) {
    freeDeliveryAboveMru = thresholdMru < 0 ? 0.0 : thresholdMru;
    final order = activeOrder;
    if (order != null && order.serviceMode == ServiceMode.delivery) {
      _openOrdersById[order.id] = _withRecomputedDelivery(order);
    }
    notifyListeners();
  }

  void setDeliveryInfo({
    String? customerName,
    String? customerPhone,
    String? deliveryAddress,
    String? deliveryDriverName,
    String? deliveryDriverPhone,
    bool clearDeliveryDriver = false,
    DeliveryZone? zone,
    double? customDeliveryFeeMru,
  }) {
    if (zone != null) {
      _selectedDeliveryZone = zone;
    }
    final order = activeOrder ?? startCounterOrder();
    final nextZone = zone ?? order.deliveryZone ?? _selectedDeliveryZone;
    final nextFee = !deliveryFeeEnabled
        ? 0.0
        : (customDeliveryFeeMru != null
            ? (customDeliveryFeeMru < 0 ? 0.0 : customDeliveryFeeMru)
            : _computeDeliveryFee(
                order.serviceMode, nextZone, order.subtotal));
    final updated = order.copyWith(
      customerName: customerName,
      customerPhone: customerPhone,
      deliveryAddress: deliveryAddress,
      deliveryDriverName: deliveryDriverName,
      deliveryDriverPhone: deliveryDriverPhone,
      clearDeliveryDriver: clearDeliveryDriver,
      deliveryZone: order.serviceMode == ServiceMode.delivery ? nextZone : null,
      deliveryFeeMru: nextFee,
    );
    _openOrdersById[order.id] = updated;
    if (updated.ticketNumber.startsWith('QR-') &&
        ((updated.deliveryDriverName ?? '').trim().isNotEmpty ||
            (updated.deliveryDriverPhone ?? '').trim().isNotEmpty)) {
      updateCloudQrOrderDriver(
        updated.ticketNumber,
        driverName: updated.deliveryDriverName ?? '',
        driverPhone: updated.deliveryDriverPhone ?? '',
      );
    }
    notifyListeners();
  }

  Future<void> updateCloudQrOrderDriver(
    String orderCode, {
    required String driverName,
    required String driverPhone,
  }) async {
    final code = orderCode.trim();
    if (!code.startsWith('QR-')) return;
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    try {
      await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/qr/orders/${Uri.encodeComponent(code)}/status',
        headers: {
          'Authorization': 'Bearer $cloudJwtToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'driverName': driverName,
          'driverPhone': driverPhone,
        }),
      );
    } catch (_) {}
  }

  // --- Orders & Floor Plan ---

  /// Releases any table that was opened without adding/sending any items,
  /// so tables never remain stuck in 'Occupée · 0 MRU'.
  void _cleanupEmptyTableDrafts({String? exceptTableId}) {
    final emptyIds = <String>[];
    for (final entry in _openOrdersById.entries) {
      final o = entry.value;
      if (o.tableId != null &&
          o.tableId != exceptTableId &&
          o.items.isEmpty &&
          o.arbounDepositMru <= 0) {
        emptyIds.add(entry.key);
        final tIdx = tables.indexWhere((t) => t.id == o.tableId);
        if (tIdx != -1 && tables[tIdx].status == TableStatus.occupied) {
          tables[tIdx] = tables[tIdx].copyWith(
            status: TableStatus.free,
            clearOrder: true,
            clearOccupied: true,
            clearServer: true,
          );
        }
      }
    }
    for (final id in emptyIds) {
      _openOrdersById.remove(id);
    }
  }

  PosOrder startCounterOrder() {
    _cleanupEmptyTableDrafts();
    final id = _nextUniqueOrderId();
    final takeawayNo =
        _serviceMode == ServiceMode.takeaway ? (++_takeawayCounter) : null;
    final zone = _serviceMode == ServiceMode.delivery
        ? (_selectedDeliveryZone ??
            (deliveryZones.isNotEmpty ? deliveryZones.first : null))
        : null;
    final order = PosOrder(
      id: id,
      ticketNumber: '${market.activeTerminal.code}-$_ticketCounter',
      staffName: _currentStaff?.name ?? 'Caisse',
      cashierName: _currentStaff?.name ?? 'Caisse',
      items: const [],
      createdAt: DateTime.now(),
      serviceMode: _serviceMode,
      deliveryZone: zone,
      deliveryFeeMru: 0,
      takeawayNumber: takeawayNo,
      isTraining: _trainingMode,
    );
    _openOrdersById[id] = order;
    _activeOrderId = id;
    notifyListeners();
    return order;
  }

  PosOrder openOrSelectTable(
    String tableId, {
    int? guests,
    double arbounMru = 0,
    String? serverName,
  }) {
    _cleanupEmptyTableDrafts(exceptTableId: tableId);
    final idx = tables.indexWhere((t) => t.id == tableId);
    if (idx == -1) return startCounterOrder();
    final table = tables[idx];

    final existingOrder = orderForTable(table.id);
    if (existingOrder != null) {
      _activeOrderId = existingOrder.id;
      _serviceMode = ServiceMode.dineIn;
      final effectiveServer = (serverName != null && serverName.trim().isNotEmpty)
          ? serverName.trim()
          : (existingOrder.serverName ?? table.serverName ?? _currentStaff?.name ?? 'Serveur');
      _openOrdersById[existingOrder.id] = existingOrder.copyWith(
        tableId: table.id,
        tableCode: table.code,
        serverName: effectiveServer,
      );
      final hasSentItems = existingOrder.items.any((i) => i.sentToKitchen);
      tables[idx] = table.copyWith(
        status: hasSentItems ? TableStatus.occupied : table.status,
        activeOrderId: existingOrder.id,
        serverName: effectiveServer,
      );
      notifyListeners();
      return _openOrdersById[_activeOrderId]!;
    }

    _serviceMode = ServiceMode.dineIn;
    final id = _nextUniqueOrderId();
    final effectiveArboun = arbounMru > 0 ? arbounMru : table.arbounMru;
    final staffLabel = (serverName != null && serverName.trim().isNotEmpty)
        ? serverName.trim()
        : (table.serverName ?? _currentStaff?.name ?? 'Serveur');
    final order = PosOrder(
      id: id,
      ticketNumber: '${market.activeTerminal.code}-$_ticketCounter',
      tableId: table.id,
      tableCode: table.code,
      staffName: staffLabel,
      serverName: staffLabel,
      items: const [],
      arbounDepositMru: effectiveArboun,
      createdAt: DateTime.now(),
      serviceMode: ServiceMode.dineIn,
      isTraining: _trainingMode,
    );
    _openOrdersById[id] = order;
    // Keep table FREE until order is sent to kitchen (or has seated reservation arboun)
    tables[idx] = table.copyWith(
      status: effectiveArboun > 0 ? TableStatus.occupied : TableStatus.free,
      guests: guests ?? (table.guests > 0 ? table.guests : table.capacity),
      activeOrderId: id,
      occupiedSince: effectiveArboun > 0 ? DateTime.now() : table.occupiedSince,
      serverName: staffLabel,
      arbounMru: effectiveArboun,
    );
    _activeOrderId = id;
    notifyListeners();
    return order;
  }

  bool transferTable(String fromTableId, String toTableId) {
    if (fromTableId == toTableId) return false;
    final fromIdx = tables.indexWhere((t) => t.id == fromTableId);
    final toIdx = tables.indexWhere((t) => t.id == toTableId);
    if (fromIdx == -1 || toIdx == -1) return false;

    final fromTable = tables[fromIdx];
    final toTable = tables[toIdx];
    final orderId = fromTable.activeOrderId;
    if (orderId == null || !_openOrdersById.containsKey(orderId)) return false;
    if (toTable.activeOrderId != null &&
        _openOrdersById.containsKey(toTable.activeOrderId)) {
      return false;
    }

    final order = _openOrdersById[orderId]!;
    _openOrdersById[orderId] = order.copyWith(
      tableId: toTable.id,
      tableCode: toTable.code,
    );

    tables[toIdx] = toTable.copyWith(
      status: fromTable.status == TableStatus.free
          ? TableStatus.occupied
          : fromTable.status,
      guests: fromTable.guests > 0 ? fromTable.guests : toTable.guests,
      activeOrderId: orderId,
      occupiedSince: fromTable.occupiedSince ?? DateTime.now(),
      serverName: fromTable.serverName ?? _currentStaff?.name,
      waitAlert: fromTable.waitAlert,
      arbounMru: fromTable.arbounMru,
    );
    tables[fromIdx] = fromTable.copyWith(
      status: TableStatus.free,
      guests: 0,
      clearOrder: true,
      clearOccupied: true,
      clearServer: true,
      waitAlert: false,
      arbounMru: 0,
    );
    _activeOrderId = orderId;
    notifyListeners();
    _scheduleLiveStatePush(immediate: true);
    return true;
  }

  bool mergeTables(String sourceTableId, String targetTableId) {
    if (sourceTableId == targetTableId) return false;
    final srcIdx = tables.indexWhere((t) => t.id == sourceTableId);
    final dstIdx = tables.indexWhere((t) => t.id == targetTableId);
    if (srcIdx == -1 || dstIdx == -1) return false;

    final srcTable = tables[srcIdx];
    final dstTable = tables[dstIdx];
    final srcOrderId = srcTable.activeOrderId;
    if (srcOrderId == null || !_openOrdersById.containsKey(srcOrderId)) {
      return false;
    }

    final dstOrderId = dstTable.activeOrderId;
    if (dstOrderId == null || !_openOrdersById.containsKey(dstOrderId)) {
      return transferTable(sourceTableId, targetTableId);
    }

    final srcOrder = _openOrdersById.remove(srcOrderId)!;
    final dstOrder = _openOrdersById[dstOrderId]!;
    final mergedItems = List<OrderItem>.from(dstOrder.items)
      ..addAll(srcOrder.items);
    _openOrdersById[dstOrderId] = dstOrder.copyWith(
      items: mergedItems,
      arbounDepositMru: dstOrder.arbounDepositMru + srcOrder.arbounDepositMru,
    );

    tables[dstIdx] = dstTable.copyWith(
      guests: dstTable.guests + srcTable.guests,
      arbounMru: dstTable.arbounMru + srcTable.arbounMru,
    );
    tables[srcIdx] = srcTable.copyWith(
      status: TableStatus.free,
      guests: 0,
      clearOrder: true,
      clearOccupied: true,
      clearServer: true,
      waitAlert: false,
      arbounMru: 0,
    );
    _activeOrderId = dstOrderId;
    notifyListeners();
    return true;
  }

  String _modifiersKey(List<SelectedModifier> mods) {
    if (mods.isEmpty) return '';
    final keys = mods.map((m) => '${m.groupId}:${m.optionId}').toList()..sort();
    return keys.join('|');
  }

  bool addItemToActiveOrder(
    MenuItem item, {
    String? note,
    List<SelectedModifier> selectedModifiers = const [],
    double? customPriceMru,
    bool? isTakeaway,
  }) {
    if (isActiveOrderLockedOnlinePaid) {
      lastVoidError =
          'Commande déjà réglée en ligne : cliquez sur « 🔓 Déverrouiller » dans le panier pour ajouter un supplément.';
      return false;
    }
    final live = menuItems.cast<MenuItem?>().firstWhere(
          (m) => m?.id == item.id,
          orElse: () => item,
        )!;
    if (live.isOutOfStock) return false;

    final order = activeOrder ?? startCounterOrder();
    final effectiveTakeaway =
        isTakeaway ?? (_serviceMode == ServiceMode.takeaway);
    final effectiveMode = effectiveTakeaway
        ? ServiceMode.takeaway
        : order.serviceMode;
    final isVipTable = order.tableId != null &&
        tables.any((t) =>
            t.id == order.tableId &&
            (t.zoneId.toLowerCase().contains('vip') ||
                t.zoneId.toLowerCase().contains('khaima') ||
                t.code.toLowerCase().contains('vip') ||
                t.code.toLowerCase().contains('kh')));
    final channelPrice = live.priceForChannel(effectiveMode, isVip: isVipTable);
    final resolvedPrice = customPriceMru ?? channelPrice;
    final effectiveItem = resolvedPrice != live.priceMru
        ? live.copyWith(priceMru: resolvedPrice)
        : live;
    final items = List<OrderItem>.from(order.items);
    final modKey = _modifiersKey(selectedModifiers);
    final existingIdx = (customPriceMru != null || live.manualPrice)
        ? -1
        : items.indexWhere(
            (l) =>
                l.item.id == live.id &&
                !l.sentToKitchen &&
                !l.isComp &&
                l.isTakeaway == effectiveTakeaway &&
                (l.kitchenNote ?? '') == (note ?? '') &&
                _modifiersKey(l.selectedModifiers) == modKey,
          );
    if (existingIdx != -1) {
      items[existingIdx] = items[existingIdx].copyWith(
        quantity: items[existingIdx].quantity + 1,
      );
    } else {
      items.add(
        OrderItem(
          lineId: 'LN-${_lineCounter++}',
          item: effectiveItem,
          quantity: 1,
          kitchenNote: note,
          isTakeaway: effectiveTakeaway,
          selectedModifiers: List<SelectedModifier>.unmodifiable(selectedModifiers),
        ),
      );
    }
    _openOrdersById[order.id] =
        _withRecomputedDelivery(order.copyWith(items: items));
    notifyListeners();
    _scheduleLiveStatePush();
    return true;
  }

  /// Toggles an individual order line between Sur place and À emporter,
  /// enabling mixed orders (e.g. dining at table + dessert to take away).
  void toggleLineTakeaway(String lineId) {
    final order = activeOrder;
    if (order == null) return;
    final items = List<OrderItem>.from(order.items);
    final idx = items.indexWhere((l) => l.lineId == lineId);
    if (idx == -1) return;
    items[idx] = items[idx].copyWith(isTakeaway: !items[idx].isTakeaway);
    _openOrdersById[order.id] =
        _withRecomputedDelivery(order.copyWith(items: items));
    notifyListeners();
  }

  bool updateLineQuantity(String lineId, int delta) {
    if (isActiveOrderLockedOnlinePaid) {
      lastVoidError =
          'Commande déjà réglée en ligne : cliquez sur « 🔓 Déverrouiller » dans le panier pour modifier les articles.';
      return false;
    }
    final order = activeOrder;
    if (order == null) return false;
    final items = List<OrderItem>.from(order.items);
    final idx = items.indexWhere((l) => l.lineId == lineId);
    if (idx == -1) return false;
    final currentLine = items[idx];

    // Anti-fraud protection: block silent decrement of lines already sent to kitchen
    if (delta < 0 && currentLine.sentToKitchen) {
      lastVoidError =
          'Article déjà envoyé en cuisine : annulation autorisée uniquement avec motif et validation gérant.';
      return false;
    }

    if (delta > 0) {
      final itemId = currentLine.item.id;
      final live = menuItems.cast<MenuItem?>().firstWhere(
            (m) => m?.id == itemId,
            orElse: () => currentLine.item,
          )!;
      if (!live.available) return false;
      // If adding more of a dish already sent to kitchen, add as a fresh unsent line
      // so the extra unit will be dispatched to the kitchen on the next send.
      if (currentLine.sentToKitchen) {
        return addItemToActiveOrder(
          currentLine.item,
          note: currentLine.kitchenNote,
          selectedModifiers: currentLine.selectedModifiers,
          isTakeaway: currentLine.isTakeaway,
        );
      }
    }

    final nextQty = currentLine.quantity + delta;
    if (nextQty <= 0) {
      items.removeAt(idx);
    } else {
      items[idx] = currentLine.copyWith(quantity: nextQty);
    }
    _openOrdersById[order.id] =
        _withRecomputedDelivery(order.copyWith(items: items));
    notifyListeners();
    _scheduleLiveStatePush();
    return true;
  }

  /// Directly sets the exact quantity of a cart line (e.g. via Bouton Quantité).
  /// Preserves anti-fraud protection for lines already sent to kitchen.
  bool setLineQuantity(String lineId, int newQty) {
    if (isActiveOrderLockedOnlinePaid) {
      lastVoidError =
          'Commande déjà réglée en ligne : cliquez sur « 🔓 Déverrouiller » dans le panier pour modifier la quantité.';
      return false;
    }
    final order = activeOrder;
    if (order == null) return false;
    final items = List<OrderItem>.from(order.items);
    final idx = items.indexWhere((l) => l.lineId == lineId);
    if (idx == -1) return false;
    final currentLine = items[idx];

    if (newQty == currentLine.quantity) return true;

    if (newQty <= 0) {
      if (currentLine.sentToKitchen) {
        lastVoidError =
            'Article déjà envoyé en cuisine : annulation autorisée uniquement avec motif et validation gérant.';
        return false;
      }
      items.removeAt(idx);
      _openOrdersById[order.id] =
          _withRecomputedDelivery(order.copyWith(items: items));
      notifyListeners();
      return true;
    }

    if (currentLine.sentToKitchen) {
      if (newQty < currentLine.quantity) {
        lastVoidError =
            'Article déjà envoyé en cuisine : annulation autorisée uniquement avec motif et validation gérant.';
        return false;
      }
      final extra = newQty - currentLine.quantity;
      final live = menuItems.cast<MenuItem?>().firstWhere(
            (m) => m?.id == currentLine.item.id,
            orElse: () => currentLine.item,
          )!;
      if (!live.available) return false;
      items.add(OrderItem(
        lineId: 'L-${_lineCounter++}',
        item: live,
        quantity: extra,
        kitchenNote: currentLine.kitchenNote,
        selectedModifiers: currentLine.selectedModifiers,
        isTakeaway: currentLine.isTakeaway,
        sentToKitchen: false,
      ));
      _openOrdersById[order.id] =
          _withRecomputedDelivery(order.copyWith(items: items));
      notifyListeners();
      return true;
    }

    final live = menuItems.cast<MenuItem?>().firstWhere(
          (m) => m?.id == currentLine.item.id,
          orElse: () => currentLine.item,
        )!;
    if (newQty > currentLine.quantity && !live.available) return false;

    items[idx] = currentLine.copyWith(quantity: newQty);
    _openOrdersById[order.id] =
        _withRecomputedDelivery(order.copyWith(items: items));
    notifyListeners();
    return true;
  }

  void updateLineNote(String lineId, String note) {
    final order = activeOrder;
    if (order == null) return;
    final items = List<OrderItem>.from(order.items);
    final idx = items.indexWhere((l) => l.lineId == lineId);
    if (idx == -1) return;
    items[idx] = items[idx].copyWith(kitchenNote: note.trim());
    _openOrdersById[order.id] = order.copyWith(items: items);
    notifyListeners();
  }

  bool applyOrderDiscount(double percent, {String? managerPin}) {
    final order = activeOrder;
    if (order == null) return false;
    final authorized = canCurrent(PosPermission.applyDiscount) ||
        canCurrent(PosPermission.checkout) ||
        (managerPin != null && verifyManagerPin(managerPin) != null);
    if (!authorized) return false;
    final clamped = percent.clamp(0.0, 50.0);
    _openOrdersById[order.id] = order.copyWith(
      discountPercent: clamped,
      discountAmountFixedMru: 0,
    );
    if (clamped > 0) {
      logAuditEvent(
        action: 'REMISE',
        ticketNumber: order.ticketNumber,
        comment: 'Remise globale -${clamped.toStringAsFixed(0)}%',
      );
    }
    notifyListeners();
    return true;
  }

  /// Applies a fixed MRU global discount on the entire ticket (clears percentage discount).
  bool applyOrderFixedDiscountMru(double amountMru, {String? managerPin}) {
    final order = activeOrder;
    if (order == null) return false;
    final authorized = canCurrent(PosPermission.applyDiscount) ||
        canCurrent(PosPermission.checkout) ||
        (managerPin != null && verifyManagerPin(managerPin) != null);
    if (!authorized) return false;
    final clamped = amountMru.clamp(0.0, order.subtotal);
    _openOrdersById[order.id] = order.copyWith(
      discountAmountFixedMru: clamped,
      discountPercent: 0,
    );
    if (clamped > 0) {
      logAuditEvent(
        action: 'REMISE',
        ticketNumber: order.ticketNumber,
        comment: 'Remise globale fixe -${clamped.toStringAsFixed(0)} MRU',
      );
    }
    notifyListeners();
    return true;
  }

  /// Applies a discount (by fixed MRU amount or by percentage) on a specific cart line item.
  bool applyLineDiscount({
    required String lineId,
    double? amountMru,
    double? percent,
    String? managerPin,
  }) {
    final order = activeOrder;
    if (order == null) return false;
    final authorized = canCurrent(PosPermission.applyDiscount) ||
        canCurrent(PosPermission.checkout) ||
        (managerPin != null && verifyManagerPin(managerPin) != null);
    if (!authorized) return false;
    final items = List<OrderItem>.from(order.items);
    final idx = items.indexWhere((l) => l.lineId == lineId);
    if (idx == -1) return false;
    final line = items[idx];
    final gross = line.grossLineTotal;
    final disc = amountMru != null
        ? amountMru.clamp(0.0, gross)
        : (gross * ((percent ?? 0.0).clamp(0.0, 100.0) / 100.0));
    items[idx] = line.copyWith(lineDiscountMru: disc);
    _openOrdersById[order.id] =
        _withRecomputedDelivery(order.copyWith(items: items));
    if (disc > 0) {
      logAuditEvent(
        action: 'REMISE',
        ticketNumber: order.ticketNumber,
        comment:
            'Remise article ${line.item.nameFr} : -${disc.toStringAsFixed(0)} MRU',
      );
    }
    notifyListeners();
    return true;
  }

  // --- Cartes Clients Privilège ---

  PrivilegeCardCustomer savePrivilegeCard({
    String? existingId,
    required String name,
    required String phone,
    String? cardCode,
    String tier = 'Or',
    double discountPercent = 10.0,
  }) {
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final code = (cardCode != null && cardCode.trim().isNotEmpty)
        ? cardCode.trim().toUpperCase()
        : 'VIP-${1001 + privilegeCards.length}';
    if (existingId != null) {
      final idx = privilegeCards.indexWhere((c) => c.id == existingId);
      if (idx != -1) {
        final updated = privilegeCards[idx].copyWith(
          name: cleanName,
          phone: cleanPhone,
          cardCode: code,
          tier: tier,
          discountPercent: discountPercent.clamp(0.0, 50.0),
        );
        privilegeCards[idx] = updated;
        notifyListeners();
        return updated;
      }
    }
    final created = PrivilegeCardCustomer(
      id: 'VIP-${DateTime.now().millisecondsSinceEpoch}',
      cardCode: code,
      name: cleanName,
      phone: cleanPhone,
      tier: tier,
      discountPercent: discountPercent.clamp(0.0, 50.0),
    );
    privilegeCards.insert(0, created);
    notifyListeners();
    return created;
  }

  void deletePrivilegeCard(String id) {
    privilegeCards.removeWhere((c) => c.id == id);
    notifyListeners();
  }

  bool applyPrivilegeCardToActiveOrder(PrivilegeCardCustomer? card) {
    final order = activeOrder ?? startCounterOrder();
    if (card == null) {
      _openOrdersById[order.id] = order.copyWith(
        clearPrivilegeCard: true,
        discountPercent: 0,
      );
      notifyListeners();
      return true;
    }
    _openOrdersById[order.id] = order.copyWith(
      customerName: card.name,
      customerPhone: card.phone,
      privilegeCardCode: card.cardCode,
      discountPercent: card.discountPercent.clamp(0.0, 100.0),
      discountAmountFixedMru: 0,
    );
    notifyListeners();
    return true;
  }

  /// Finds the linked Privilege Card (VIP discount %) for a Postpaid/Prepaid customer
  /// by cardCode (priority), phone, or normalized full name.
  PrivilegeCardCustomer? privilegeCardForCustomer(KarniCustomer customer) {
    final cCode = customer.cardCode.trim().toLowerCase();
    final cPhone = customer.phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final cName = customer.name.trim().toLowerCase();

    if (cCode.isNotEmpty) {
      for (final card in privilegeCards) {
        if (card.discountPercent > 0 &&
            card.cardCode.trim().toLowerCase() == cCode) {
          return card;
        }
      }
    }
    if (cPhone.isNotEmpty) {
      for (final card in privilegeCards) {
        final p = card.phone.replaceAll(RegExp(r'[^0-9+]'), '');
        if (card.discountPercent > 0 && p.isNotEmpty && p == cPhone) {
          return card;
        }
      }
    }
    if (cName.isNotEmpty) {
      for (final card in privilegeCards) {
        if (card.discountPercent > 0 &&
            card.name.trim().toLowerCase() == cName) {
          return card;
        }
      }
    }
    return null;
  }

  /// Automatically applies (or clears) the linked Privilege discount on the active order
  /// when a Postpaid/Prepaid customer account is selected at checkout.
  PrivilegeCardCustomer? autoApplyPrivilegeForCustomer(
      KarniCustomer? customer) {
    final order = activeOrder;
    if (order == null) return null;
    if (customer == null) return null;
    final card = privilegeCardForCustomer(customer);
    if (card != null && card.discountPercent > 0) {
      // Only overwrite if no higher manual discount is already set
      final curIsPrivilege = (order.privilegeCardCode ?? '').trim().isNotEmpty;
      if (order.discountAmount <= 0 ||
          curIsPrivilege ||
          card.discountPercent > order.discountPercent) {
        applyPrivilegeCardToActiveOrder(card);
      }
      return card;
    }
    // If previous discount came from a different customer's privilege card, clear it
    if ((order.privilegeCardCode ?? '').trim().isNotEmpty) {
      applyPrivilegeCardToActiveOrder(null);
    }
    return null;
  }

  /// Finds the linked Privilege Card (VIP discount %) for a Payroll Employee (421):
  /// 1. Direct `emp.privilegeDiscountPercent` configured on the employee's profile (priority),
  /// 2. Linked KarniCustomer (411),
  /// 3. Direct match in privilegeCards by accountRef/cardCode, phone, or normalized full name.
  PrivilegeCardCustomer? privilegeCardForEmployee(PayrollEmployee emp) {
    if (emp.privilegeDiscountPercent > 0) {
      return PrivilegeCardCustomer(
        id: 'emp-priv-${emp.id}',
        cardCode: emp.accountRef.isNotEmpty ? 'EMP-${emp.accountRef}' : 'EMP-${emp.id}',
        name: emp.name,
        phone: emp.phone,
        discountPercent: emp.privilegeDiscountPercent.clamp(0.0, 100.0),
      );
    }
    // 1. Check any linked KarniCustomer (411) first
    for (final c in karniCustomers) {
      if (c.linkedEmployeeId == emp.id) {
        final linkedCard = privilegeCardForCustomer(c);
        if (linkedCard != null) return linkedCard;
      }
    }
    // 2. Direct match in privilegeCards by accountRef, phone, or full name
    final eRef = emp.accountRef.trim().toLowerCase();
    final ePhone = emp.phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final eName = emp.name.trim().toLowerCase();

    if (eRef.isNotEmpty) {
      for (final card in privilegeCards) {
        if (card.discountPercent > 0 &&
            card.cardCode.trim().toLowerCase() == eRef) {
          return card;
        }
      }
    }
    if (ePhone.isNotEmpty) {
      for (final card in privilegeCards) {
        final p = card.phone.replaceAll(RegExp(r'[^0-9+]'), '');
        if (card.discountPercent > 0 && p.isNotEmpty && p == ePhone) {
          return card;
        }
      }
    }
    if (eName.isNotEmpty) {
      for (final card in privilegeCards) {
        if (card.discountPercent > 0 &&
            card.name.trim().toLowerCase() == eName) {
          return card;
        }
      }
    }
    return null;
  }

  /// Automatically applies (or clears) the linked Privilege discount on the active order
  /// when an Employee Account (421) is selected at checkout.
  PrivilegeCardCustomer? autoApplyPrivilegeForEmployee(PayrollEmployee? emp) {
    final order = activeOrder;
    if (order == null || emp == null) return null;
    final card = privilegeCardForEmployee(emp);
    if (card != null && card.discountPercent > 0) {
      final curIsPrivilege = (order.privilegeCardCode ?? '').trim().isNotEmpty;
      if (order.discountAmount <= 0 ||
          curIsPrivilege ||
          card.discountPercent > order.discountPercent) {
        applyPrivilegeCardToActiveOrder(card);
      }
      return card;
    }
    if ((order.privilegeCardCode ?? '').trim().isNotEmpty) {
      applyPrivilegeCardToActiveOrder(null);
    }
    return null;
  }

  /// Sets or changes the waiter/server managing the active order & its table.
  void setActiveOrderServer(String serverName) {
    final clean = serverName.trim();
    if (clean.isEmpty) return;
    final order = activeOrder;
    if (order == null) return;
    _openOrdersById[order.id] = order.copyWith(serverName: clean);
    if (order.tableId != null) {
      final tIdx = tables.indexWhere((t) => t.id == order.tableId);
      if (tIdx != -1) {
        tables[tIdx] = tables[tIdx].copyWith(serverName: clean);
      }
    }
    notifyListeners();
  }

  String? lastVoidError;

  /// Removes an UNSENT line completely from the active order.
  /// Lines already sent to kitchen are strictly blocked here and MUST go through
  /// [voidSentLineWithAuth] (reason + manager PIN + kitchen cancellation ticket + audit log).
  bool removeLineFromActiveOrder(String lineId) {
    if (isActiveOrderLockedOnlinePaid) {
      lastVoidError =
          'Commande déjà réglée en ligne : cliquez sur « 🔓 Déverrouiller » dans le panier pour modifier les articles.';
      return false;
    }
    final order = activeOrder;
    if (order == null) return false;
    final idx = order.items.indexWhere((l) => l.lineId == lineId);
    if (idx == -1) return false;
    if (order.items[idx].sentToKitchen) {
      lastVoidError =
          'Suppression bloquée : article déjà envoyé en cuisine. Utilisez l\'annulation contrôlée (motif + code gérant).';
      return false;
    }
    final items = order.items.where((l) => l.lineId != lineId).toList();
    _openOrdersById[order.id] =
        _withRecomputedDelivery(order.copyWith(items: items));
    if (items.isEmpty && order.tableId != null) {
      final tIdx = tables.indexWhere((t) => t.id == order.tableId);
      if (tIdx != -1) {
        tables[tIdx] = tables[tIdx].copyWith(
          status: TableStatus.free,
          clearOrder: true,
          clearOccupied: true,
          clearServer: true,
        );
      }
    }
    notifyListeners();
    return true;
  }

  /// Controlled post-kitchen cancellation (full line or partial quantity).
  /// Requires:
  /// 1. Mandatory non-empty [reason].
  /// 2. Authorization: current user has [PosPermission.voidOrComp] (Gérant/Propriétaire)
  ///    OR a valid [managerPin] verified via [verifyManagerPin].
  /// Effects:
  /// - Removes or decrements the line (frees table if order becomes empty).
  /// - Logs an immutable [ReturnRemakeCompRecord] (`void_kitchen`) in history + SyncQueue.
  /// - Creates a KDS cancellation ticket and returns the 80mm printable cancellation ticket text.
  String? voidSentLineWithAuth({
    required String lineId,
    int? cancelQty,
    required String reason,
    String? managerPin,
  }) {
    lastVoidError = null;
    final order = activeOrder;
    if (order == null) {
      lastVoidError = 'Aucune commande active.';
      return null;
    }
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      lastVoidError = 'Le motif d\'annulation est obligatoire.';
      return null;
    }

    String? approver;
    if (canCurrent(PosPermission.voidOrComp)) {
      approver = _currentStaff!.name;
    } else if (managerPin != null && managerPin.trim().isNotEmpty) {
      final mgr = verifyManagerPin(managerPin.trim());
      if (mgr == null) {
        lastVoidError = 'Code PIN gérant invalide.';
        return null;
      }
      approver = mgr.name;
    } else {
      lastVoidError =
          'Code PIN gérant requis pour annuler un article déjà envoyé en cuisine.';
      return null;
    }

    final items = List<OrderItem>.from(order.items);
    final idx = items.indexWhere((l) => l.lineId == lineId);
    if (idx == -1) {
      lastVoidError = 'Article introuvable dans la commande.';
      return null;
    }
    final line = items[idx];
    final qtyToCancel =
        (cancelQty == null || cancelQty <= 0 || cancelQty >= line.quantity)
            ? line.quantity
            : cancelQty;

    if (qtyToCancel >= line.quantity) {
      items.removeAt(idx);
    } else {
      items[idx] = line.copyWith(quantity: line.quantity - qtyToCancel);
    }

    _openOrdersById[order.id] =
        _withRecomputedDelivery(order.copyWith(items: items));

    if (items.isEmpty && order.tableId != null) {
      final tIdx = tables.indexWhere((t) => t.id == order.tableId);
      if (tIdx != -1) {
        tables[tIdx] = tables[tIdx].copyWith(
          status: TableStatus.free,
          clearOrder: true,
          clearOccupied: true,
          clearServer: true,
        );
      }
    }

    final requestedBy = _currentStaff?.name ?? order.staffName;
    final cancelTicketText = ReceiptFormatter.formatKitchenCancellationTicket(
      order: order,
      cancelledLine: line,
      cancelledQty: qtyToCancel,
      reason: cleanReason,
      requestedBy: requestedBy,
      approvedBy: approver,
    );

    // Push a cancellation notice onto KDS so the kitchen display sees it immediately
    _kdsTickets.insert(
      0,
      KdsTicket(
        id: _nextUniqueKdsId(isVoid: true),
        orderId: order.id,
        orderCode: '${order.ticketNumber} · ANNULATION',
        tableCode: order.tableCode,
        serviceMode: order.serviceMode,
        deliveryZoneName: order.deliveryZone?.nameFr,
        takeawayNumber: order.takeawayNumber,
        staffName: '$requestedBy (Validé: $approver)',
        isTraining: order.isTraining,
        sentAt: DateTime.now(),
        status: 'cancelled',
        items: [
          KdsTicketItem(
            lineId: '${line.lineId}-VOID',
            productId: line.item.id,
            sku: line.item.sku,
            nameFr: '❌ ANNULÉ: ${line.item.nameFr}',
            nameAr: '❌ ملغى: ${line.item.nameAr}',
            nameEn: '❌ VOID: ${line.item.nameEn}',
            quantity: qtyToCancel,
            kitchenStation: line.item.kitchenStation,
            selectedModifiers: line.selectedModifiers,
            kitchenNote: 'MOTIF: $cleanReason',
          ),
        ],
      ),
    );

    if (!order.isTraining) {
      final rec = ReturnRemakeCompRecord(
        id: 'VOID-${DateTime.now().millisecondsSinceEpoch}',
        type: 'void_kitchen',
        orderTicket: order.ticketNumber,
        itemName: line.item.nameFr,
        quantity: qtyToCancel,
        amountMru: line.unitPriceWithModifiers * qtyToCancel,
        reason: cleanReason,
        staffName: requestedBy,
        approvedBy: approver,
        createdAt: DateTime.now(),
      );
      _remakeRecords.insert(0, rec);
      _enqueueSync(
        entityType: 'remake',
        summary:
            'ANNULATION CUISINE · ${qtyToCancel}x ${line.item.nameFr} ($cleanReason)',
        payload: {
          'id': rec.id,
          'type': 'VOID_KITCHEN',
          'ticket': rec.orderTicket,
          'item': rec.itemName,
          'sku': line.item.sku,
          'qty': qtyToCancel,
          'amount_mru': rec.amountMru,
          'reason': cleanReason,
          'staff_name': requestedBy,
          'approved_by': approver,
        },
      );
    }

    notifyListeners();
    _scheduleLiveStatePush(immediate: true);
    return cancelTicketText;
  }

  /// Abandons the entire active order in 1 action ("Abandonner toute la commande").
  /// - If NO lines were sent to kitchen yet: clears the order immediately, frees any table,
  ///   and returns an empty string `''` (success without kitchen cancellation ticket).
  /// - If ANY line was already sent to kitchen: requires [reason] + manager auth/PIN,
  ///   logs every sent line in history/SyncQueue, frees the table, and returns the
  ///   combined 80mm kitchen cancellation ticket text.
  /// Returns `null` if blocked/unauthorized (see [lastVoidError]).
  String? abandonActiveOrder({
    String? reason,
    String? managerPin,
  }) {
    lastVoidError = null;
    final order = activeOrder;
    if (order == null || order.items.isEmpty) return '';

    final sentLines = order.items.where((i) => i.sentToKitchen).toList();
    if (sentLines.isEmpty) {
      // Pure draft order (nothing sent to kitchen): clear immediately
      _openOrdersById.remove(order.id);
      _notePrintedOrderIds.remove(order.id);
      if (order.tableId != null) {
        final tIdx = tables.indexWhere((t) => t.id == order.tableId);
        if (tIdx != -1) {
          tables[tIdx] = tables[tIdx].copyWith(
            status: TableStatus.free,
            guests: 0,
            clearOrder: true,
            clearOccupied: true,
            clearServer: true,
            waitAlert: false,
            arbounMru: 0,
          );
        }
      }
      startCounterOrder();
      _scheduleLiveStatePush(immediate: true, newlyClosedOrderIds: [order.id]);
      return '';
    }

    // Has items already sent to kitchen -> enforce reason + manager authorization
    final cleanReason = (reason ?? '').trim();
    if (cleanReason.isEmpty) {
      lastVoidError =
          'Motif d\'annulation obligatoire (des plats ont déjà été envoyés en cuisine).';
      return null;
    }
    String? approver;
    if (canCurrent(PosPermission.voidOrComp)) {
      approver = _currentStaff!.name;
    } else if (managerPin != null && managerPin.trim().isNotEmpty) {
      final mgr = verifyManagerPin(managerPin.trim());
      if (mgr == null) {
        lastVoidError = 'Code PIN gérant invalide.';
        return null;
      }
      approver = mgr.name;
    } else {
      lastVoidError =
          'Code PIN gérant requis pour abandonner une commande déjà envoyée en cuisine.';
      return null;
    }

    final tickets = <String>[];
    final requestedBy = _currentStaff?.name ?? order.staffName;
    for (final line in sentLines) {
      tickets.add(
        ReceiptFormatter.formatKitchenCancellationTicket(
          order: order,
          cancelledLine: line,
          cancelledQty: line.quantity,
          reason: cleanReason,
          requestedBy: requestedBy,
          approvedBy: approver,
        ),
      );
      if (!order.isTraining) {
        final rec = ReturnRemakeCompRecord(
          id: 'VOID-${DateTime.now().millisecondsSinceEpoch}-${line.lineId}',
          type: 'void_kitchen',
          orderTicket: order.ticketNumber,
          itemName: line.item.nameFr,
          quantity: line.quantity,
          amountMru: line.unitPriceWithModifiers * line.quantity,
          reason: 'ABANDON COMMANDE: $cleanReason',
          staffName: requestedBy,
          approvedBy: approver,
          createdAt: DateTime.now(),
        );
        _remakeRecords.insert(0, rec);
        _enqueueSync(
          entityType: 'remake',
          summary:
              'ABANDON COMMANDE · ${line.quantity}x ${line.item.nameFr} ($cleanReason)',
          payload: {
            'id': rec.id,
            'type': 'VOID_KITCHEN',
            'ticket': rec.orderTicket,
            'item': rec.itemName,
            'sku': line.item.sku,
            'qty': line.quantity,
            'amount_mru': rec.amountMru,
            'reason': rec.reason,
            'staff_name': requestedBy,
            'approved_by': approver,
          },
        );
      }
    }

    _openOrdersById.remove(order.id);
    _notePrintedOrderIds.remove(order.id);
    if (order.tableId != null) {
      final tIdx = tables.indexWhere((t) => t.id == order.tableId);
      if (tIdx != -1) {
        tables[tIdx] = tables[tIdx].copyWith(
          status: TableStatus.free,
          guests: 0,
          clearOrder: true,
          clearOccupied: true,
          clearServer: true,
          waitAlert: false,
          arbounMru: 0,
        );
      }
      // Mark any seated VIP reservation on this table as completed so it disappears from active list
      for (var i = 0; i < reservations.length; i++) {
        if (reservations[i].tableId == order.tableId &&
            reservations[i].status == 'seated') {
          reservations[i] = reservations[i].copyWith(status: 'completed');
        }
      }
    }
    startCounterOrder();
    _scheduleLiveStatePush(immediate: true, newlyClosedOrderIds: [order.id]);
    return tickets.join('\n');
  }

  /// All open orders that are waiting (sent to kitchen or attached to an occupied table)
  /// and belong to a channel handled by this register.
  List<PosOrder> get waitingOrders {
    final completedNums = _completedOrders
        .map((c) => c.ticketNumber.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet();
    return _openOrdersById.values
        .where((o) =>
            o.items.isNotEmpty &&
            !o.id.startsWith('MKT-') &&
            !completedNums.contains(o.ticketNumber.trim().toUpperCase()) &&
            registerAllowsServiceMode(o.serviceMode) &&
            (o.status == 'waiting_kitchen' ||
                o.status == 'ready' ||
                o.tableId != null ||
                o.items.any((i) => i.sentToKitchen)))
        .toList();
  }

  /// Resumes a waiting or table order into the register as the active order.
  void resumeWaitingOrder(String orderId) {
    final order = _openOrdersById[orderId];
    if (order == null) return;
    _activeOrderId = order.id;
    _serviceMode = order.serviceMode;
    notifyListeners();
  }

  /// Attaches the current active order (e.g. a draft Sur place cart) to [tableId]
  /// before sending to kitchen so the order is linked to that table.
  bool assignTableToActiveOrder(String tableId) {
    final order = activeOrder;
    if (order == null) return false;
    final tIdx = tables.indexWhere((t) => t.id == tableId);
    if (tIdx == -1) return false;
    final tbl = tables[tIdx];
    final existingOrderId = tbl.activeOrderId;
    if (existingOrderId != null &&
        existingOrderId != order.id &&
        _openOrdersById.containsKey(existingOrderId)) {
      // Merge draft items into existing table order
      final existing = _openOrdersById[existingOrderId]!;
      final merged = List<OrderItem>.from(existing.items)..addAll(order.items);
      _openOrdersById[existingOrderId] =
          _withRecomputedDelivery(existing.copyWith(items: merged));
      _openOrdersById.remove(order.id);
      _activeOrderId = existingOrderId;
    } else {
      _openOrdersById[order.id] = order.copyWith(
        tableId: tbl.id,
        tableCode: tbl.code,
        serviceMode: ServiceMode.dineIn,
      );
      tables[tIdx] = tbl.copyWith(
        activeOrderId: order.id,
        serverName: order.serverName ?? tbl.serverName ?? _currentStaff?.name,
      );
    }
    _serviceMode = ServiceMode.dineIn;
    notifyListeners();
    return true;
  }

  /// Sends unsent lines to Kitchen / KDS and parks the order into 'En attente',
  /// opening a fresh counter order so the register is ready for the next customer.
  String? sendActiveOrderToKitchenAndPark() {
    final order = activeOrder;
    if (order == null) return null;
    final kdsText = sendActiveOrderToKitchen();
    if (kdsText == null) return null;
    final current = _openOrdersById[order.id];
    if (current != null) {
      _openOrdersById[order.id] = current.copyWith(status: 'waiting_kitchen');
    }
    logAuditEvent(
      action: 'MISE EN ATTENTE',
      ticketNumber: order.ticketNumber,
      comment: order.tableCode != null
          ? 'Table N°${order.tableCode} · ${order.items.length} art.'
          : '${order.serviceMode.name} · ${order.items.length} art.',
    );
    startCounterOrder();
    return kdsText;
  }

  /// Commandes prises par un Serveur (tablette) en attente de validation Caissier
  /// avant envoi effectif en Cuisine / imprimantes de préparation.
  List<PosOrder> get pendingCashierOrders {
    final list = _openOrdersById.values
        .where((o) => o.status == 'pending_cashier' && o.items.isNotEmpty)
        .toList();
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  /// True si la commande en cours doit passer par la validation Caisse avant Cuisine.
  bool get shouldGateActiveOrderAtCashier =>
      waiterOrdersRequireCashierApproval &&
      currentStaff?.role == PosRole.waiter;

  /// Envoie la commande serveur vers la Caisse (sans déclencher KDS ni imprimantes cuisine).
  PosOrder? submitActiveOrderForCashierApproval() {
    final order = activeOrder;
    if (order == null || order.items.isEmpty) return null;
    final updated = order.copyWith(
      status: 'pending_cashier',
      serverName: order.serverName ?? currentStaff?.name ?? order.staffName,
    );
    _openOrdersById[order.id] = updated;
    if (updated.tableId != null) {
      final tIdx = tables.indexWhere((t) => t.id == updated.tableId);
      if (tIdx != -1) {
        tables[tIdx] = tables[tIdx].copyWith(
          status: TableStatus.occupied,
          activeOrderId: updated.id,
          occupiedSince: tables[tIdx].occupiedSince ?? DateTime.now(),
        );
      }
    }
    logAuditEvent(
      action: 'ATTENTE VALIDATION CAISSE',
      ticketNumber: updated.ticketNumber,
      comment:
          'Serveur ${updated.serverName ?? updated.staffName} · ${updated.tableCode != null ? 'Table ${updated.tableCode}' : updated.serviceMode.name} · ${updated.items.length} art.',
    );
    startCounterOrder();
    _saveToStorage();
    syncLanRelayNow();
    notifyListeners();
    return updated;
  }

  /// Récupère l'archive des captures de paiement QR / Livraison des 45 derniers jours.
  Future<List<Map<String, dynamic>>> fetchQrPaymentReceiptsArchive({
    int days = 45,
  }) async {
    final out = <Map<String, dynamic>>[];
    final seenCodes = <String>{};
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'GET',
          '$apiBaseUrl/api/pos/qr/payment-receipts?days=$days',
          headers: {
            'Authorization': 'Bearer $cloudJwtToken',
            'Accept': 'application/json',
          },
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final body = jsonDecode(res.body);
          if (body is Map && body['receipts'] is List) {
            for (final raw in (body['receipts'] as List).whereType<Map>()) {
              final m = Map<String, dynamic>.from(raw);
              final code = '${m['orderCode'] ?? ''}'.trim();
              if (code.isNotEmpty) seenCodes.add(code);
              out.add(m);
            }
          }
        }
      } catch (_) {}
    }
    // Also merge local cached proofs (offline / direct POS uploads)
    for (final entry in onlinePaymentProofsByKey.entries) {
      final k = entry.key.trim();
      if (k.isEmpty || seenCodes.contains(k)) continue;
      final p = entry.value;
      if (p.receiptDataUrl.isEmpty && p.ref.isEmpty) continue;
      seenCodes.add(k);
      out.add({
        'orderCode': k,
        'status': 'PAID',
        'serviceMode': 'pos',
        'totalMru': p.paidMru,
        'payMethod': p.method,
        'paymentRef': p.ref,
        'hasImage': p.receiptDataUrl.isNotEmpty,
        'receiptImageData': p.receiptDataUrl,
        'createdAt': DateTime.now().toIso8601String(),
      });
    }
    return out;
  }

  /// Le Caissier rejette / annule une commande serveur en attente de validation.
  void rejectPendingCashierOrder(String orderId) {
    final order = _openOrdersById.remove(orderId);
    if (order == null) return;
    if (order.tableId != null) {
      final tIdx = tables.indexWhere((t) => t.id == order.tableId);
      if (tIdx != -1 && tables[tIdx].activeOrderId == orderId) {
        tables[tIdx] = tables[tIdx].copyWith(
          status: TableStatus.free,
          clearOrder: true,
          clearOccupied: true,
          guests: 0,
        );
      }
    }
    logAuditEvent(
      action: 'REFUS CAISSE (SERVEUR)',
      ticketNumber: order.ticketNumber,
      comment:
          'Refusée par ${currentStaff?.name ?? 'Caisse'} · ${order.tableCode != null ? 'Table ${order.tableCode}' : order.serviceMode.name}',
    );
    _saveToStorage();
    syncLanRelayNow();
    notifyListeners();
  }

  /// Option « Impression après Note » (ON by default; when OFF, skips auto-printing
  /// the Final Ticket at checkout if a Note was already printed for the order to save paper).
  bool printReceiptAfterNote = true;
  bool tvaEnabled = false;
  double tvaRatePercent = 16.0;
  final Set<String> _notePrintedOrderIds = {};
  bool lastCheckoutHadNote = false;
  String? lastCheckoutKitchenTicketText;

  bool hasNotePrinted(String orderId) => _notePrintedOrderIds.contains(orderId);

  bool get shouldAutoPrintLastReceipt =>
      printReceiptAfterNote || !lastCheckoutHadNote;

  void setPrintReceiptAfterNote(bool value) {
    printReceiptAfterNote = value;
    notifyListeners();
  }

  void setTvaSettings({bool? enabled, double? ratePercent}) {
    if (enabled != null) tvaEnabled = enabled;
    if (ratePercent != null && ratePercent >= 0 && ratePercent <= 50) {
      tvaRatePercent = ratePercent;
    }
    notifyListeners();
  }

  /// Generates the 80mm Note / Pre-Bill ("La Note") before checkout
  /// and marks any linked table as [TableStatus.billRequested].
  String? requestAdditionForActiveOrder() {
    final order = activeOrder;
    if (order == null || order.items.isEmpty) return null;
    _notePrintedOrderIds.add(order.id);
    if (order.tableId != null) {
      final tIdx = tables.indexWhere((t) =>
          t.id == order.tableId ||
          (order.tableCode != null &&
              t.code.trim().toLowerCase() ==
                  order.tableCode!.trim().toLowerCase()));
      if (tIdx != -1) {
        final tbl = tables[tIdx];
        tables[tIdx] = tbl.copyWith(
          status: TableStatus.billRequested,
          activeOrderId: order.id,
          occupiedSince: tbl.occupiedSince ?? DateTime.now(),
          serverName: order.serverName ?? tbl.serverName ?? _currentStaff?.name,
        );
      }
    }
    logAuditEvent(
      action: 'EDITION NOTE',
      ticketNumber: order.ticketNumber,
      comment: order.tableCode != null
          ? 'Table N°${order.tableCode} · ${order.netTotal.toStringAsFixed(0)} MRU'
          : 'Comptoir · ${order.netTotal.toStringAsFixed(0)} MRU',
    );
    notifyListeners();
    return ReceiptFormatter.formatAdditionReceipt80mm(
      order: order,
      restaurantName: tenantName,
      restaurantNameAr: storeNameAr,
      address: storeAddress,
      phone: storePhone,
      nif: storeNif,
      rc: storeRc,
      showTva: tvaEnabled,
      tvaRatePercent: tvaRatePercent,
    );
  }

  /// Marks unsent items as sent to Kitchen / KDS, creates a persistent [KdsTicket],
  /// and returns formatted KDS ticket text.
  String? sendActiveOrderToKitchen() {
    final order = activeOrder;
    if (order == null) return null;
    final unsent = order.items.where((i) => !i.sentToKitchen).toList();
    if (unsent.isEmpty) return null;
    final updated =
        order.items.map((i) => i.copyWith(sentToKitchen: true)).toList();
    _openOrdersById[order.id] = order.copyWith(items: updated);

    // Mark the linked table as OFFICIALLY OCCUPIED with start timestamp when sent to kitchen
    if (order.tableId != null) {
      final tIdx = tables.indexWhere((t) =>
          t.id == order.tableId ||
          (order.tableCode != null &&
              t.code.trim().toLowerCase() ==
                  order.tableCode!.trim().toLowerCase()));
      if (tIdx != -1) {
        final tbl = tables[tIdx];
        tables[tIdx] = tbl.copyWith(
          status: TableStatus.occupied,
          activeOrderId: order.id,
          occupiedSince: tbl.occupiedSince ?? DateTime.now(),
          serverName: order.serverName ?? tbl.serverName ?? _currentStaff?.name,
        );
      }
    }

    final kdsItems = unsent
        .map(
          (l) => KdsTicketItem(
            lineId: l.lineId,
            productId: l.item.id,
            sku: l.item.sku,
            nameFr: l.item.nameFr,
            nameAr: l.item.nameAr,
            nameEn: l.item.nameEn,
            quantity: l.quantity,
            kitchenStation: l.item.kitchenStation,
            selectedModifiers: l.selectedModifiers,
            kitchenNote: l.kitchenNote,
          ),
        )
        .toList();

    _kdsTickets.insert(
      0,
      KdsTicket(
        id: _nextUniqueKdsId(),
        orderId: order.id,
        orderCode: order.ticketNumber,
        tableCode: order.tableCode,
        serviceMode: order.serviceMode,
        deliveryZoneName: order.deliveryZone?.nameFr,
        takeawayNumber: order.takeawayNumber,
        staffName: order.serverName ?? order.staffName,
        orderComment: order.orderComment,
        isTraining: order.isTraining,
        sentAt: DateTime.now(),
        items: kdsItems,
      ),
    );

    notifyListeners();
    updateCloudQrOrderStatus(order.ticketNumber, 'KDS_PREP');
    if (lanRelayEnabled) {
      Future.microtask(() => pushLanRelayState());
    }
    Future.microtask(() => pushCloudLiveState());
    return ReceiptFormatter.formatKitchenTicket(order: order, newItems: unsent);
  }

  /// Marks a KDS ticket (or a single station on it) as ready.
  Future<bool> markKdsTicketReady(
    String ticketId, {
    String? station,
  }) async {
    final idx = _kdsTickets.indexWhere((t) => t.id == ticketId);
    if (idx == -1) return false;
    final ticket = _kdsTickets[idx];
    final targetStation = station?.trim().toUpperCase();
    final markAll = targetStation == null || targetStation == 'ALL';

    final updatedItems = ticket.items
        .map((i) => (markAll || i.kitchenStation.toUpperCase() == targetStation)
            ? i.copyWith(ready: true)
            : i)
        .toList();
    final allReady = updatedItems.every((i) => i.ready);
    final nextTicket = ticket.copyWith(
      items: updatedItems,
      status: allReady ? 'ready' : ticket.status,
      readyAt: allReady ? DateTime.now() : ticket.readyAt,
    );
    _kdsTickets[idx] = nextTicket;
    notifyListeners();
    if (lanRelayEnabled) {
      Future.microtask(() => pushLanRelayState());
    }
    Future.microtask(() => pushCloudLiveState());

    if (allReady) {
      final openOrd = _openOrdersById[ticket.orderId];
      if (openOrd != null) {
        _openOrdersById[ticket.orderId] = openOrd.copyWith(status: 'ready');
      }
      updateCloudQrOrderStatus(
        ticket.orderCode,
        'READY',
        driverName: openOrd?.deliveryDriverName,
        driverPhone: openOrd?.deliveryDriverPhone,
      );
    }

    if (!ticket.isTraining) {
      _enqueueSync(
        entityType: 'kds_ready',
        summary: 'KDS Prêt · ${ticket.orderCode}',
        payload: {
          'order_id': ticket.orderId,
          'ticket_number': ticket.orderCode,
          'station': targetStation ?? 'ALL',
          'status': nextTicket.status,
        },
      );
      if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
        try {
          await _httpRequest(
            'PATCH',
            '$apiBaseUrl/api/pos/kds/${Uri.encodeComponent(ticket.orderId)}',
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $cloudJwtToken',
            },
            body: jsonEncode({
              'status': 'READY',
              'station': targetStation ?? 'ALL',
            }),
          );
        } catch (_) {}
      }
    }
    return true;
  }

  /// Marks a ready KDS ticket as picked up by the customer so it clears from the Customer Call TV screen.
  final Set<String> _dismissedCallScreenCodes = {};
  Set<String> get dismissedCallScreenCodes => _dismissedCallScreenCodes;

  /// Accurate badge count for the top Cuisine / Appel Client tab:
  /// - When KDS is ON: counts active KDS tickets.
  /// - When KDS is OFF and Appel Client is ON: counts ONLY recent (< 3h) non-dismissed
  ///   orders currently visible on the Customer Call Screen (no ghost old counts!).
  int get visibleKdsOrCallBadgeCount {
    if (kdsScreensEnabled) return activeKdsTickets().length;
    if (!customerCallScreenEnabled) return 0;
    final now = DateTime.now();
    final codes = <String>{};
    for (final t in activeKdsTickets()) {
      if (_dismissedCallScreenCodes.contains(t.orderCode)) continue;
      if (now.difference(t.sentAt).inMinutes.abs() <= 180) {
        codes.add(t.orderCode);
      }
    }
    for (final t in _kdsTickets.where((t) => t.status == 'ready')) {
      if (_dismissedCallScreenCodes.contains(t.orderCode)) continue;
      if (now.difference(t.readyAt ?? t.sentAt).inMinutes.abs() <= 60) {
        codes.add(t.orderCode);
      }
    }
    for (final o in waitingOrders) {
      if (_dismissedCallScreenCodes.contains(o.ticketNumber)) continue;
      if (now.difference(o.createdAt).inMinutes.abs() <= 180) {
        codes.add(o.ticketNumber);
      }
    }
    return codes.length;
  }

  /// Marks all KDS tickets (and open waiting order) for [orderCode] as READY directly
  /// from the Customer Call TV screen — essential when Kitchen Screen (KDS) is disabled!
  void markKdsOrderReadyByCode(String orderCode) {
    final code = orderCode.trim();
    if (code.isEmpty) return;
    _dismissedCallScreenCodes.remove(code);
    final now = DateTime.now();
    for (int i = 0; i < _kdsTickets.length; i++) {
      if (_kdsTickets[i].orderCode.trim() == code &&
          _kdsTickets[i].status != 'picked_up') {
        _kdsTickets[i] = _kdsTickets[i].copyWith(
          status: 'ready',
          readyAt: now,
          items: _kdsTickets[i]
              .items
              .map((it) => it.copyWith(ready: true))
              .toList(),
        );
      }
    }
    for (final entry in _openOrdersById.entries.toList()) {
      if (entry.value.ticketNumber.trim() == code &&
          entry.value.status != 'ready') {
        _openOrdersById[entry.key] = entry.value.copyWith(status: 'ready');
      }
    }
    notifyListeners();
  }

  /// Marks all ready KDS tickets for [orderCode] as picked_up so it clears
  /// from the Customer Call TV screen and NEVER bounces back into EN PREPARATION.
  void markKdsOrderPickedUp(String orderCode) {
    final code = orderCode.trim();
    if (code.isEmpty) return;
    _dismissedCallScreenCodes.add(code);
    for (int i = 0; i < _kdsTickets.length; i++) {
      if (_kdsTickets[i].orderCode.trim() == code) {
        _kdsTickets[i] = _kdsTickets[i].copyWith(
          status: 'picked_up',
          items: _kdsTickets[i]
              .items
              .map((it) => it.copyWith(ready: true))
              .toList(),
        );
      }
    }
    for (final entry in _openOrdersById.entries.toList()) {
      if (entry.value.ticketNumber.trim() == code &&
          entry.value.status == 'ready') {
        _openOrdersById[entry.key] = entry.value.copyWith(status: 'open');
      }
    }
    notifyListeners();
  }

  /// Clears all currently shown orders from the Customer Call TV screen in 1 click.
  void clearCustomerCallScreen() {
    for (int i = 0; i < _kdsTickets.length; i++) {
      if (_kdsTickets[i].status != 'picked_up') {
        _dismissedCallScreenCodes.add(_kdsTickets[i].orderCode.trim());
        _kdsTickets[i] = _kdsTickets[i].copyWith(
          status: 'picked_up',
          items: _kdsTickets[i]
              .items
              .map((it) => it.copyWith(ready: true))
              .toList(),
        );
      }
    }
    for (final o in waitingOrders) {
      _dismissedCallScreenCodes.add(o.ticketNumber.trim());
    }
    notifyListeners();
  }

  /// Toggles or sets item availability (86 Rupture / ÉPUISÉ).
  Future<bool> toggleItemAvailability(
    String itemId, {
    bool? available,
  }) async {
    final idx = menuItems.indexWhere((m) => m.id == itemId || m.sku == itemId);
    if (idx == -1) return false;
    final old = menuItems[idx];
    final nextAvail = available ?? !old.available;
    menuItems[idx] = old.copyWith(available: nextAvail);

    _enqueueSync(
      entityType: 'stock_86',
      summary: '${nextAvail ? "Dispo" : "ÉPUISÉ (86)"} · ${old.nameFr}',
      payload: {
        'product_id': old.id,
        'sku': old.sku,
        'available': nextAvail,
        'is_out_of_stock': !nextAvail,
      },
    );
    notifyListeners();

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final key = old.sku.isNotEmpty ? old.sku : old.id;
        await _httpRequest(
          'PATCH',
          '$apiBaseUrl/api/pos/products/${Uri.encodeComponent(key)}/availability',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'available': nextAvail,
            'isOutOfStock': !nextAvail,
          }),
        );
      } catch (_) {}
    }
    return true;
  }

  // --- Familles / Catégories CRUD (Ajouter / Renommer / Supprimer + "Sans famille") ---

  Future<String?> saveCategory({
    String? existingId,
    required String nameFr,
    String? nameAr,
    String icon = '🍽',
    String? imageUrl,
  }) async {
    final trimmed = nameFr.trim();
    if (trimmed.isEmpty) return 'Nom de la famille / catégorie requis.';
    final ar =
        (nameAr != null && nameAr.trim().isNotEmpty) ? nameAr.trim() : trimmed;

    if (existingId != null) {
      final idx = categories.indexWhere((c) => c.id == existingId);
      if (idx == -1) return 'Famille introuvable.';
      final old = categories[idx];
      final nextImg = imageUrl != null ? imageUrl.trim() : old.imageUrl;
      categories[idx] = MenuCategory(
        id: old.id,
        nameFr: trimmed,
        nameAr: ar,
        nameEn: trimmed,
        icon: icon.trim().isEmpty ? old.icon : icon.trim(),
        imageUrl: nextImg,
        sortOrder: old.sortOrder,
        active: true,
      );
      notifyListeners();

      if (cloudConnected &&
          cloudJwtToken != null &&
          RegExp(r'^\d+$').hasMatch(old.id)) {
        try {
          await _httpRequest(
            'PATCH',
            '$apiBaseUrl/api/pos/categories/${old.id}',
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $cloudJwtToken',
            },
            body: jsonEncode({
              'nameFr': trimmed,
              'nameAr': ar,
              'nameEn': trimmed,
              'icon': icon.trim().isEmpty ? old.icon : icon.trim(),
              'imageUrl': nextImg,
            }),
          );
        } catch (_) {}
      }
      return null;
    }

    final cleanImg = (imageUrl ?? '').trim();
    var newId = 'cat-${DateTime.now().millisecondsSinceEpoch % 1000000}';
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/categories',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'nameFr': trimmed,
            'nameAr': ar,
            'nameEn': trimmed,
            'icon': icon.trim().isEmpty ? '🍽' : icon.trim(),
            'imageUrl': cleanImg,
            'sortOrder': categories.length + 1,
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final map = jsonDecode(res.body) as Map<String, dynamic>;
          final c = map['category'] as Map<String, dynamic>?;
          if (c != null && c['id'] != null) {
            newId = '${c['id']}';
          }
        }
      } catch (_) {}
    }

    categories.add(
      MenuCategory(
        id: newId,
        nameFr: trimmed,
        nameAr: ar,
        nameEn: trimmed,
        icon: icon.trim().isEmpty ? '🍽' : icon.trim(),
        imageUrl: cleanImg,
        sortOrder: categories.length + 1,
      ),
    );
    notifyListeners();
    return null;
  }

  String? lastDeleteError;

  /// Returns true if a menu dish already has sales, open orders, or remake/void movements.
  bool hasProductMovements(MenuItem m) {
    bool matches(OrderItem l) =>
        l.item.id == m.id ||
        (m.sku.isNotEmpty && l.item.sku == m.sku) ||
        l.item.nameFr.trim().toLowerCase() == m.nameFr.trim().toLowerCase();

    if (_completedOrders.any((o) => !o.isTraining && o.items.any(matches))) {
      return true;
    }
    if (_openOrdersById.values
        .any((o) => !o.isTraining && o.items.any(matches))) {
      return true;
    }
    if (_remakeRecords.any((r) =>
        r.itemName.trim().toLowerCase() == m.nameFr.trim().toLowerCase())) {
      return true;
    }
    for (final q in _syncQueue) {
      if (q.entityType == 'order') {
        final rawItems = q.payload['items'];
        if (rawItems is List) {
          for (final it in rawItems.whereType<Map>()) {
            final pid = '${it['product_id'] ?? it['id'] ?? ''}';
            final sku = '${it['sku'] ?? ''}';
            final name = '${it['name'] ?? it['name_fr'] ?? ''}'.trim().toLowerCase();
            if (pid == m.id ||
                (m.sku.isNotEmpty && sku == m.sku) ||
                (name.isNotEmpty && name == m.nameFr.trim().toLowerCase())) {
              return true;
            }
          }
        }
      }
    }
    return false;
  }

  /// Returns true if any dish in [catId] has recorded movements.
  bool hasCategoryMovements(String catId) {
    final inCat = menuItems.where((m) => m.categoryId == catId);
    if (inCat.any(hasProductMovements)) return true;
    if (_completedOrders.any(
        (o) => !o.isTraining && o.items.any((l) => l.item.categoryId == catId))) {
      return true;
    }
    if (_openOrdersById.values.any(
        (o) => !o.isTraining && o.items.any((l) => l.item.categoryId == catId))) {
      return true;
    }
    return false;
  }

  /// Returns true if a staff account already has recorded tickets, Z-closings, or voids.
  bool hasStaffMovements(StaffMember s) {
    final name = s.name.trim().toLowerCase();
    if (_completedOrders.any((o) =>
        !o.isTraining &&
        (o.staffName.trim().toLowerCase() == name ||
            (o.serverName?.trim().toLowerCase() == name) ||
            (o.cashierName?.trim().toLowerCase() == name)))) {
      return true;
    }
    if (_openOrdersById.values.any((o) =>
        !o.isTraining &&
        (o.staffName.trim().toLowerCase() == name ||
            (o.serverName?.trim().toLowerCase() == name)))) {
      return true;
    }
    if (_closingsZ.any((z) => z.cashierName.trim().toLowerCase() == name)) {
      return true;
    }
    if (_remakeRecords.any((r) =>
        r.staffName.trim().toLowerCase() == name ||
        (r.approvedBy?.trim().toLowerCase() == name))) {
      return true;
    }
    return false;
  }

  /// Deletes a staff account ONLY if it has zero recorded movements.
  String? deleteStaffMember(String staffId) {
    lastDeleteError = null;
    final idx = staff.indexWhere((s) => s.id == staffId);
    if (idx == -1) return 'Compte introuvable.';
    final target = staff[idx];
    if (target.role == PosRole.owner &&
        staff.where((s) => s.role == PosRole.owner && s.isActive).length <= 1) {
      lastDeleteError =
          'Impossible de supprimer le dernier compte Propriétaire.';
      return lastDeleteError;
    }
    if (hasStaffMovements(target)) {
      lastDeleteError =
          'Suppression impossible : le compte « ${target.name} » est déjà mouvementé (ventes ou clôtures Z enregistrées). Désactivez-le à la place.';
      return lastDeleteError;
    }
    staff.removeAt(idx);
    notifyListeners();
    return null;
  }

  Future<String?> deleteCategory(String id) async {
    lastDeleteError = null;
    if (id == 'sans-famille') {
      lastDeleteError =
          'La famille par défaut "Sans famille" ne peut pas être supprimée.';
      return lastDeleteError;
    }
    final idx = categories.indexWhere((c) => c.id == id);
    if (idx == -1) return 'Famille introuvable.';
    final cat = categories[idx];

    if (hasCategoryMovements(id)) {
      lastDeleteError =
          'Suppression impossible : la famille « ${cat.nameFr} » est déjà mouvementée (ventes enregistrées sur ses articles).';
      return lastDeleteError;
    }

    if (cloudConnected &&
        cloudJwtToken != null &&
        !accountOffline &&
        RegExp(r'^\d+$').hasMatch(id)) {
      try {
        final res = await _httpRequest(
          'DELETE',
          '$apiBaseUrl/api/pos/categories/$id',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
        if (res.statusCode == 409 || res.statusCode >= 400) {
          try {
            final map = jsonDecode(res.body);
            if (map is Map && map['error'] != null) {
              lastDeleteError = '${map['error']}';
              return lastDeleteError;
            }
          } catch (_) {}
          lastDeleteError =
              'Suppression refusée par le serveur (HTTP ${res.statusCode}).';
          return lastDeleteError;
        }
      } catch (_) {}
    }

    categories.removeAt(idx);
    // Reassign items to 'sans-famille'
    if (!categories.any((c) => c.id == 'sans-famille')) {
      categories.insert(
        0,
        const MenuCategory(
          id: 'sans-famille',
          nameFr: 'Sans famille',
          nameAr: 'بدون تصنيف',
          nameEn: 'No family',
          icon: '📦',
          sortOrder: 0,
        ),
      );
    }
    menuItems = [
      for (final m in menuItems)
        m.categoryId == id ? m.copyWith(categoryId: 'sans-famille') : m,
    ];
    notifyListeners();
    return null;
  }

  /// Moves a category up (delta = -1) or down (delta = +1) in the POS sidebar order.
  void moveCategoryOrder(String categoryId, int delta) {
    final idx = categories.indexWhere((c) => c.id == categoryId);
    if (idx == -1) return;
    final nextIdx = (idx + delta).clamp(0, categories.length - 1);
    if (nextIdx == idx) return;
    final moved = categories.removeAt(idx);
    categories.insert(nextIdx, moved);
    for (int i = 0; i < categories.length; i++) {
      final c = categories[i];
      categories[i] = MenuCategory(
        id: c.id,
        nameFr: c.nameFr,
        nameAr: c.nameAr,
        nameEn: c.nameEn,
        icon: c.icon,
        imageUrl: c.imageUrl,
        sortOrder: i,
        active: c.active,
      );
    }
    notifyListeners();
  }

  /// Moves a menu item up (-1), down (+1), or straight to the top of its category (toTop = true).
  void moveMenuItemOrder(String itemId, {int delta = 0, bool toTop = false}) {
    final idx = menuItems.indexWhere((m) => m.id == itemId);
    if (idx == -1) return;
    final item = menuItems[idx];
    if (toTop) {
      menuItems.removeAt(idx);
      menuItems.insert(0, item);
      notifyListeners();
      return;
    }
    if (delta == 0) return;
    // Find previous/next item in the same category for intuitive per-family reordering
    final sameCatIndices = <int>[];
    for (int i = 0; i < menuItems.length; i++) {
      if (menuItems[i].categoryId == item.categoryId) {
        sameCatIndices.add(i);
      }
    }
    final posInCat = sameCatIndices.indexOf(idx);
    if (posInCat == -1) return;
    final targetPosInCat = (posInCat + delta).clamp(0, sameCatIndices.length - 1);
    if (targetPosInCat == posInCat) return;
    final swapIdx = sameCatIndices[targetPosInCat];
    final tmp = menuItems[swapIdx];
    menuItems[swapIdx] = item;
    menuItems[idx] = tmp;
    notifyListeners();
  }

  /// Sets or clears the Mode 86 portion counter for a menu item.
  /// Passing `null` restores unlimited availability; `0` marks the item sold out (86).
  void setMenuItemPortionCounter(String itemId, int? portions) {
    final idx = menuItems.indexWhere((m) => m.id == itemId);
    if (idx == -1) return;
    final cur = menuItems[idx];
    if (portions == null) {
      menuItems[idx] = cur.copyWith(
        clearRemainingPortions: true,
        available: true,
      );
    } else {
      final safe = portions < 0 ? 0 : portions;
      menuItems[idx] = cur.copyWith(
        remainingPortions: safe,
        available: safe > 0,
      );
    }
    notifyListeners();
  }

  static const Map<String, String> _offlineCulinaryFrToAr = {
    'shawarma': 'شاورما',
    'chawarma': 'شاورما',
    'poulet': 'دجاج',
    'viande': 'لحم',
    'agneau': 'خروف',
    'boeuf': 'بقري',
    'bœuf': 'بقري',
    'poisson': 'سمك',
    'crevette': 'جمبري',
    'crevettes': 'جمبري',
    'burger': 'برغر',
    'pizza': 'بيتزا',
    'tacos': 'تاكوس',
    'sandwich': 'ساندويتش',
    'tajine': 'طاجين',
    'couscous': 'كسكس',
    'riz': 'أرز',
    'frites': 'بطاطس مقلية',
    'salade': 'سلطة',
    'soupe': 'شوربة',
    'brochettes': 'أسياخ',
    'brochette': 'سيخ',
    'grillades': 'مشويات',
    'grille': 'مشوي',
    'grillé': 'مشوي',
    'roti': 'محمر',
    'rôti': 'محمر',
    'mechoui': 'مشوي',
    'méchoui': 'مشوي',
    'fromage': 'جبن',
    'jus': 'عصير',
    'bissap': 'كركديه',
    'bouye': 'بوي',
    'orange': 'برتقال',
    'citron': 'ليمون',
    'mangue': 'مانجو',
    'fraise': 'فراولة',
    'frais': 'طازج',
    'fraiche': 'طازجة',
    'fraîche': 'طازجة',
    'eau': 'ماء',
    'cafe': 'قهوة',
    'café': 'قهوة',
    'the': 'شاي',
    'thé': 'شاي',
    'ataya': 'أتاي',
    'lait': 'حليب',
    'dessert': 'تحلية',
    'gateau': 'كيك',
    'gâteau': 'كيك',
    'tiramisu': 'تيراميسو',
    'pain': 'خبز',
    'plat': 'طبق',
    'assiette': 'صحن',
    'menu': 'وجبة',
    'royal': 'ملكي',
    'special': 'خاص',
    'spécial': 'خاص',
    'classique': 'كلاسيك',
    'classic': 'كلاسيك',
    'double': 'مزدوج',
    'grand': 'كبير',
    'petit': 'صغير',
    'moyen': 'متوسط',
    'chaud': 'ساخن',
    'froid': 'بارد',
    'glace': 'مثلج',
    'glacé': 'مثلج',
    'menthe': 'نعناع',
    'chocolat': 'شوكولاتة',
    'vanille': 'فانيليا',
  };

  /// Translates a menu item or category name automatically (FR <-> AR <-> EN)
  /// using Cloud API (/api/pos/translate) with instant offline culinary fallback.
  Future<String?> translateMenuText(
    String text, {
    required String sourceLang,
    required String targetLang,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return null;

    // 1. Try Cloud AI/NMT endpoint if connected
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/translate',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'text': clean,
            'sourceLang': sourceLang,
            'targetLang': targetLang,
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final parsed = jsonDecode(res.body);
          if (parsed is Map && parsed['translatedText'] is String) {
            final t = (parsed['translatedText'] as String).trim();
            if (t.isNotEmpty) return t;
          }
        }
      } catch (_) {}
    }

    // 2. Instant offline culinary word-by-word fallback
    final words = clean.split(RegExp(r'\s+'));
    if (sourceLang == 'fr' && targetLang == 'ar') {
      final out = <String>[];
      int hits = 0;
      for (final w in words) {
        final key = w.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
        final tr = _offlineCulinaryFrToAr[key];
        if (tr != null) {
          out.add(tr);
          hits++;
        } else if (w.isNotEmpty) {
          out.add(w);
        }
      }
      if (hits > 0) return out.join(' ');
    } else if (sourceLang == 'ar' && targetLang == 'fr') {
      final arToFr = <String, String>{
        for (final e in _offlineCulinaryFrToAr.entries) e.value: e.key,
      };
      final out = <String>[];
      int hits = 0;
      for (final w in words) {
        final key = w.trim();
        final tr = arToFr[key];
        if (tr != null) {
          out.add(tr[0].toUpperCase() + tr.substring(1));
          hits++;
        } else if (w.isNotEmpty) {
          out.add(w);
        }
      }
      if (hits > 0) return out.join(' ');
    }
    return null;
  }

  /// Creates or updates a menu dish locally and on Cloud API (/api/pos/products).
  Future<String?> saveMenuItem({
    String? existingId,
    required String nameFr,
    String? nameAr,
    String? nameEn,
    required String categoryId,
    required double priceMru,
    String kitchenStation = 'KITCHEN',
    String iconEmoji = '🍽',
    String imageUrl = '',
    bool manualPrice = false,
    bool isTop = false,
    bool available = true,
    List<ModifierGroup>? modifiers,
    bool? isCombo,
    int? remainingPortions,
    bool clearRemainingPortions = false,
    double? takeawayPriceMru,
    bool clearTakeawayPrice = false,
    double? deliveryPriceMru,
    bool clearDeliveryPrice = false,
    double? vipPriceMru,
    bool clearVipPrice = false,
    String? activeSchedule,
  }) async {
    final trimmedFr = nameFr.trim();
    if (trimmedFr.isEmpty) return 'Nom du plat requis.';
    if (priceMru < 0) return 'Prix invalide.';
    final ar = (nameAr != null && nameAr.trim().isNotEmpty)
        ? nameAr.trim()
        : trimmedFr;
    final en = (nameEn != null && nameEn.trim().isNotEmpty)
        ? nameEn.trim()
        : trimmedFr;
    final cleanImage = imageUrl.trim();

    if (existingId != null) {
      final idx = menuItems.indexWhere((m) => m.id == existingId);
      if (idx == -1) return 'Plat introuvable.';
      final old = menuItems[idx];
      menuItems[idx] = old.copyWith(
        nameFr: trimmedFr,
        nameAr: ar,
        nameEn: en,
        categoryId: categoryId,
        priceMru: priceMru,
        kitchenStation: kitchenStation,
        icon: iconEmoji,
        imageUrl: cleanImage,
        manualPrice: manualPrice,
        isTop: isTop,
        available: available,
        modifiers: modifiers ?? old.modifiers,
        isCombo: isCombo ?? old.isCombo,
        remainingPortions: remainingPortions,
        clearRemainingPortions: clearRemainingPortions,
        takeawayPriceMru: takeawayPriceMru,
        clearTakeawayPrice: clearTakeawayPrice,
        deliveryPriceMru: deliveryPriceMru,
        clearDeliveryPrice: clearDeliveryPrice,
        vipPriceMru: vipPriceMru,
        clearVipPrice: clearVipPrice,
        activeSchedule: activeSchedule ?? old.activeSchedule,
      );
      notifyListeners();

      if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
        try {
          final key = old.sku.isNotEmpty ? old.sku : old.id;
          final cat = categories.where((c) => c.id == categoryId).firstOrNull;
          await _httpRequest(
            'PATCH',
            '$apiBaseUrl/api/pos/products/${Uri.encodeComponent(key)}',
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $cloudJwtToken',
            },
            body: jsonEncode({
              'nameFr': trimmedFr,
              'nameAr': ar,
              'nameEn': en,
              'categoryId': int.tryParse(categoryId),
              if (cat != null) 'categoryName': cat.nameFr,
              'priceMru': priceMru.round(),
              'kitchenStation': kitchenStation,
              'icon': iconEmoji,
              'imageUrl': cleanImage,
              'manualPrice': manualPrice,
              'isTop': isTop,
              'available': available,
              if (modifiers != null)
                'modifiers': modifiers.map((g) => g.toJson()).toList(),
            }),
          );
        } catch (_) {}
      }
      return null;
    }

    final newId = 'M-${DateTime.now().millisecondsSinceEpoch}';
    final newSku = 'SKU-${DateTime.now().millisecondsSinceEpoch % 1000000}';
    var finalItem = MenuItem(
      id: newId,
      sku: newSku,
      categoryId: categoryId,
      nameFr: trimmedFr,
      nameAr: ar,
      nameEn: en,
      priceMru: priceMru,
      kitchenStation: kitchenStation,
      icon: iconEmoji,
      imageUrl: cleanImage,
      manualPrice: manualPrice,
      isTop: isTop,
      available: available,
      modifiers: modifiers ?? const [],
      isCombo: isCombo ?? false,
      remainingPortions: clearRemainingPortions ? null : remainingPortions,
      takeawayPriceMru: clearTakeawayPrice ? null : takeawayPriceMru,
      deliveryPriceMru: clearDeliveryPrice ? null : deliveryPriceMru,
      vipPriceMru: clearVipPrice ? null : vipPriceMru,
      activeSchedule: activeSchedule ?? '',
    );

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final cat = categories.where((c) => c.id == categoryId).firstOrNull;
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/products',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'sku': newSku,
            'nameFr': trimmedFr,
            'nameAr': ar,
            'nameEn': en,
            'categoryId': int.tryParse(categoryId),
            if (cat != null) 'categoryName': cat.nameFr,
            'priceMru': priceMru.round(),
            'kitchenStation': kitchenStation,
            'icon': iconEmoji,
            'imageUrl': cleanImage,
            'manualPrice': manualPrice,
            'isTop': isTop,
            'available': available,
            'modifiers': (modifiers ?? const []).map((g) => g.toJson()).toList(),
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          cloudConnected = true;
          final map = jsonDecode(res.body) as Map<String, dynamic>;
          final p = map['product'] as Map<String, dynamic>?;
          if (p != null && p['id'] != null) {
            finalItem = MenuItem(
              id: '${p['id']}',
              sku: '${p['sku'] ?? newSku}',
              categoryId: p['category_id'] != null
                  ? '${p['category_id']}'
                  : finalItem.categoryId,
              nameFr: finalItem.nameFr,
              nameAr: finalItem.nameAr,
              nameEn: finalItem.nameEn,
              priceMru: finalItem.priceMru,
              kitchenStation: finalItem.kitchenStation,
              icon: finalItem.icon,
              imageUrl: finalItem.imageUrl,
              manualPrice: finalItem.manualPrice,
              isTop: finalItem.isTop,
              available: finalItem.available,
              modifiers: finalItem.modifiers,
              isCombo: finalItem.isCombo,
              remainingPortions: finalItem.remainingPortions,
              takeawayPriceMru: finalItem.takeawayPriceMru,
              deliveryPriceMru: finalItem.deliveryPriceMru,
              vipPriceMru: finalItem.vipPriceMru,
              activeSchedule: finalItem.activeSchedule,
            );
          }
        } else if (res.statusCode == 401) {
          return 'Session expirée — veuillez vous reconnecter pour enregistrer cet article.';
        } else if (res.statusCode >= 400) {
          try {
            final err = jsonDecode(res.body);
            if (err is Map && err['error'] != null) {
              return 'Erreur serveur : ${err['error']}';
            }
          } catch (_) {}
          return 'Erreur serveur (HTTP ${res.statusCode}) lors de l\'enregistrement.';
        }
      } catch (_) {}
    }

    menuItems.insert(0, finalItem);
    notifyListeners();
    return null;
  }

  /// Deactivates / deletes a menu dish locally and on Cloud API.
  /// Strictly blocked if the dish already has recorded sales/void movements.
  Future<bool> deleteMenuItem(String id) async {
    lastDeleteError = null;
    final idx = menuItems.indexWhere((m) => m.id == id);
    if (idx == -1) return false;
    final target = menuItems[idx];

    if (hasProductMovements(target)) {
      lastDeleteError =
          'Suppression impossible : « ${target.nameFr} » est déjà mouvementé (ventes enregistrées). Désactivez-le (Rupture 86) à la place.';
      return false;
    }

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final key = target.sku.isNotEmpty ? target.sku : target.id;
        final res = await _httpRequest(
          'DELETE',
          '$apiBaseUrl/api/pos/products/${Uri.encodeComponent(key)}',
          headers: {
            'Authorization': 'Bearer $cloudJwtToken',
          },
        );
        if (res.statusCode == 409 || res.statusCode >= 400) {
          try {
            final map = jsonDecode(res.body);
            if (map is Map && map['error'] != null) {
              lastDeleteError = '${map['error']}';
              return false;
            }
          } catch (_) {}
          lastDeleteError =
              'Suppression refusée par le serveur (HTTP ${res.statusCode}).';
          return false;
        }
      } catch (_) {}
    }

    menuItems.removeAt(idx);
    notifyListeners();
    return true;
  }

  // --- Dining Zones & Tables Management (Add / Edit / Delete / Dedup) ---

  Future<String?> addDiningZone({
    required String nameFr,
    String? nameAr,
    bool isVip = false,
  }) async {
    final clean = nameFr.trim();
    if (clean.isEmpty) return 'Nom de zone requis.';
    final dup = zones.any(
      (z) => z.nameFr.trim().toLowerCase() == clean.toLowerCase(),
    );
    if (dup) {
      return 'Une zone « $clean » existe déjà.';
    }
    final ar = (nameAr != null && nameAr.trim().isNotEmpty)
        ? nameAr.trim()
        : clean;
    var zoneId = 'Z-${DateTime.now().millisecondsSinceEpoch % 1000000}';

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/zones',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'nameFr': clean,
            'nameAr': ar,
            'isVip': isVip,
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final map = jsonDecode(res.body) as Map<String, dynamic>;
          final z = map['zone'] as Map<String, dynamic>?;
          if (z != null && z['id'] != null) {
            zoneId = '${z['id']}';
          }
        } else if (res.statusCode == 409 || res.statusCode >= 400) {
          try {
            final map = jsonDecode(res.body);
            if (map is Map && map['error'] != null) {
              return '${map['error']}';
            }
          } catch (_) {}
          return 'Erreur serveur (HTTP ${res.statusCode}).';
        }
      } catch (_) {}
    }

    zones.add(
      DiningZone(
        id: zoneId,
        nameFr: clean,
        nameAr: ar,
        nameEn: clean,
        isVip: isVip,
        zoneType: isVip ? 'VIP' : 'SALLE',
      ),
    );
    notifyListeners();
    return null;
  }

  Future<String?> renameDiningZone({
    required String zoneId,
    required String nameFr,
    String? nameAr,
    bool? isVip,
  }) async {
    final clean = nameFr.trim();
    if (clean.isEmpty) return 'Nom de zone requis.';
    final idx = zones.indexWhere((z) => z.id == zoneId);
    if (idx == -1) return 'Zone introuvable.';
    final old = zones[idx];
    final dup = zones.any(
      (z) =>
          z.id != zoneId &&
          z.nameFr.trim().toLowerCase() == clean.toLowerCase(),
    );
    if (dup) return 'Une zone « $clean » existe déjà.';

    final nextAr = (nameAr != null && nameAr.trim().isNotEmpty)
        ? nameAr.trim()
        : (clean != old.nameFr ? clean : old.nameAr);
    final nextVip = isVip ?? old.isVip;

    if (cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline &&
        RegExp(r'^\d+$').hasMatch(zoneId)) {
      try {
        final res = await _httpRequest(
          'PATCH',
          '$apiBaseUrl/api/pos/zones/$zoneId',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'nameFr': clean,
            'nameAr': nextAr,
            'isVip': nextVip,
          }),
        );
        if (res.statusCode == 409 || res.statusCode >= 400) {
          try {
            final map = jsonDecode(res.body);
            if (map is Map && map['error'] != null) {
              return '${map['error']}';
            }
          } catch (_) {}
          return 'Erreur serveur (HTTP ${res.statusCode}).';
        }
      } catch (_) {}
    }

    zones[idx] = DiningZone(
      id: old.id,
      nameFr: clean,
      nameAr: nextAr,
      nameEn: clean,
      isVip: nextVip,
      zoneType: nextVip ? 'VIP' : 'SALLE',
      minSpendMru: old.minSpendMru,
    );
    notifyListeners();
    return null;
  }

  Future<String?> deleteDiningZone(String zoneId) async {
    lastDeleteError = null;
    if (zones.length <= 1) {
      lastDeleteError = 'Impossible de supprimer la dernière zone de salle.';
      return lastDeleteError;
    }
    final idx = zones.indexWhere((z) => z.id == zoneId);
    if (idx == -1) return 'Zone introuvable.';
    final z = zones[idx];
    final zoneTables = tables.where((t) => t.zoneId == zoneId).toList();
    if (zoneTables.isNotEmpty) {
      lastDeleteError =
          'Suppression refusée : la zone « ${z.nameFr} » contient ${zoneTables.length} table(s). Déplacez ou supprimez ses tables d\'abord.';
      return lastDeleteError;
    }

    if (cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline &&
        RegExp(r'^\d+$').hasMatch(zoneId)) {
      try {
        final res = await _httpRequest(
          'DELETE',
          '$apiBaseUrl/api/pos/zones/$zoneId',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
        if (res.statusCode == 409 || res.statusCode >= 400) {
          try {
            final map = jsonDecode(res.body);
            if (map is Map && map['error'] != null) {
              lastDeleteError = '${map['error']}';
              return lastDeleteError;
            }
          } catch (_) {}
          lastDeleteError =
              'Suppression refusée par le serveur (HTTP ${res.statusCode}).';
          return lastDeleteError;
        }
      } catch (_) {}
    }

    zones.removeAt(idx);
    notifyListeners();
    return null;
  }

  /// Removes all duplicate zones (same name case-insensitively) that have 0 tables.
  Future<int> cleanupDuplicateEmptyZones() async {
    final seenNames = <String>{};
    final toDeleteIds = <String>[];
    for (final z in zones) {
      final key = z.nameFr.trim().toLowerCase();
      if (!seenNames.add(key)) {
        final hasTables = tables.any((t) => t.zoneId == z.id);
        if (!hasTables) {
          toDeleteIds.add(z.id);
        }
      }
    }
    int removed = 0;
    for (final id in toDeleteIds) {
      final err = await deleteDiningZone(id);
      if (err == null) removed++;
    }
    return removed;
  }

  Future<String?> saveDiningTable({
    String? existingId,
    required String code,
    required String zoneId,
    int capacity = 4,
    TableShape shape = TableShape.square,
  }) async {
    final cleanCode = code.trim();
    if (cleanCode.isEmpty) return 'Numéro / code de table requis.';
    if (capacity < 1) return 'Capacité invalide.';
    final duplicate = tables.any(
      (t) =>
          t.id != existingId &&
          t.code.trim().toLowerCase() == cleanCode.toLowerCase(),
    );
    if (duplicate) return 'Une table "$cleanCode" existe déjà.';

    if (existingId != null) {
      final idx = tables.indexWhere((t) => t.id == existingId);
      if (idx == -1) return 'Table introuvable.';
      final old = tables[idx];
      tables[idx] = DiningTable(
        id: old.id,
        zoneId: zoneId,
        code: cleanCode,
        capacity: capacity,
        shape: shape,
        status: old.status,
        guests: old.guests,
        activeOrderId: old.activeOrderId,
        occupiedSince: old.occupiedSince,
        serverName: old.serverName,
        arbounMru: old.arbounMru,
      );
      notifyListeners();

      if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
        try {
          await _httpRequest(
            'PATCH',
            '$apiBaseUrl/api/pos/tables/${Uri.encodeComponent(old.id)}',
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $cloudJwtToken',
            },
            body: jsonEncode({
              'code': cleanCode,
              'capacity': capacity,
              'shape': shape.name,
              if (int.tryParse(zoneId) != null) 'zoneId': int.parse(zoneId),
            }),
          );
        } catch (_) {}
      }
      return null;
    }

    final newId = 'TBL-${DateTime.now().millisecondsSinceEpoch % 1000000}';
    final z = zones.where((z) => z.id == zoneId).firstOrNull;
    tables.add(
      DiningTable(
        id: newId,
        zoneId: zoneId,
        code: cleanCode,
        capacity: capacity,
        shape: shape,
      ),
    );
    notifyListeners();

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/tables',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'id': newId,
            'code': cleanCode,
            'zoneId': int.tryParse(zoneId),
            if (z != null) 'zoneName': z.nameFr,
            'capacity': capacity,
            'shape': shape.name,
          }),
        );
      } catch (_) {}
    }
    return null;
  }

  Future<String?> deleteDiningTable(String id) async {
    final idx = tables.indexWhere((t) => t.id == id);
    if (idx == -1) return 'Table introuvable.';
    final t = tables[idx];
    if (t.status == TableStatus.occupied || orderForTable(id) != null) {
      return 'Impossible de supprimer une table occupée.';
    }
    tables.removeAt(idx);
    notifyListeners();

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        await _httpRequest(
          'DELETE',
          '$apiBaseUrl/api/pos/tables/${Uri.encodeComponent(t.id)}',
          headers: {
            'Authorization': 'Bearer $cloudJwtToken',
          },
        );
      } catch (_) {}
    }
    return null;
  }

  /// Adds a new raw ingredient locally and on Cloud API (/api/pos/ingredients).
  // --- Back-Office ERP (Fournisseurs, Achats, Charges, Facturation B2B, Comptabilité) ---

  Future<void> fetchBackOfficeData() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    isLoadingBackOffice = true;
    notifyListeners();
    try {
      await _flushPendingCloudPurges();
      await _flushPendingOfflineBackOfficeDocs();
      final res = await _httpRequest(
        'GET',
        '$apiBaseUrl/api/pos/backoffice/summary',
        headers: {
          'Authorization': 'Bearer $cloudJwtToken',
          'Accept': 'application/json',
        },
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        // 0. Appliquer d'abord tout événement de Mise à zéro reçu du Cloud avant de fusionner !
        _ingestRemotePurgeEvents(data['purgeEvents'], pushLanAfter: false);

        final cloudSuppliers = ((data['suppliers'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => RestoSupplier.fromJson(m.cast<String, dynamic>()))
            .toList();
        _mergeCloudSuppliers(cloudSuppliers);
        final cloudKarni = ((data['karniCustomers'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => KarniCustomer.fromJson(m.cast<String, dynamic>()))
            .toList();
        _mergeCloudKarniCustomers(cloudKarni);

        final cloudPurchases = ((data['purchases'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => RestoPurchase.fromJson(m.cast<String, dynamic>()))
            .toList();
        _mergeRestoPurchases(cloudPurchases, preferIncoming: true);
        if (cloudPurchases.length < 200) {
          final cIds = cloudPurchases.map((x) => x.id).toSet();
          final cDocs = cloudPurchases
              .map((x) => x.docNumber.trim().toUpperCase())
              .where((s) => s.isNotEmpty)
              .toSet();
          restoPurchases.removeWhere((p) =>
              p.id > 0 &&
              !cIds.contains(p.id) &&
              !cDocs.contains(p.docNumber.trim().toUpperCase()));
        }

        final cloudExpenses = ((data['expenses'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => RestoExpense.fromJson(m.cast<String, dynamic>()))
            .toList();
        _mergeRestoExpenses(cloudExpenses, preferIncoming: true);
        if (cloudExpenses.length < 200) {
          final cIds = cloudExpenses.map((x) => x.id).toSet();
          restoExpenses.removeWhere((e) => e.id > 0 && !cIds.contains(e.id));
        }

        final cloudInvoices = ((data['invoices'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => RestoB2bInvoice.fromJson(m.cast<String, dynamic>()))
            .toList();
        _mergeRestoInvoices(cloudInvoices, preferIncoming: true);
        // Réconciliation autoritaire : retire toute facture/BL/Avoir Cloud (id > 0) supprimée ou purgée sur le serveur !
        if (cloudInvoices.length < 200) {
          final cIds = cloudInvoices.map((x) => x.id).toSet();
          final cDocs = cloudInvoices
              .map((x) => x.docNumber.trim().toUpperCase())
              .where((s) => s.isNotEmpty)
              .toSet();
          restoInvoices.removeWhere((inv) =>
              inv.id > 0 &&
              !cIds.contains(inv.id) &&
              !cDocs.contains(inv.docNumber.trim().toUpperCase()));
        }

        // Si le serveur Cloud n'a plus aucune commande (ex: Mise à zéro faite avant SW v189) et aucun ticket en attente d'envoi
        final rawCloudOrders = data['orders'];
        if (rawCloudOrders is List &&
            rawCloudOrders.isEmpty &&
            !_syncQueue.any((q) =>
                q.status == 'pending' &&
                (q.entityType == 'order' || q.entityType == 'remake'))) {
          final nowDt = DateTime.now();
          _completedOrders.removeWhere(
              (o) => nowDt.difference(o.paidAt ?? o.createdAt).inMinutes >= 2);
          _remakeRecords.removeWhere(
              (r) => nowDt.difference(r.createdAt).inMinutes >= 2);
        }

        _mergeCloudOrdersAndRemakes(data);
        _saveRestoSuppliers();
        _saveBackOfficeLedgers();
        _saveOfflineCatalogCacheFromState();
        await _fetchErpFinancialStateFromCloud();
        unawaited(pushLanRelayState());
      }
    } catch (_) {} finally {
      isLoadingBackOffice = false;
      notifyListeners();
    }
  }

  Future<String?> saveRestoSupplier({
    int? existingId,
    required String name,
    String phone = '',
    String category = 'Alimentaire',
    String nif = '',
    String address = '',
    double balanceDueMru = 0,
    String notes = '',
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) return 'Nom du fournisseur requis.';
    // Contrôle strict anti-doublon (nom normalisé + téléphone)
    final normName = clean.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final dupName = restoSuppliers
        .where((s) =>
            s.id != existingId &&
            s.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') ==
                normName)
        .firstOrNull;
    if (dupName != null) {
      final ref = '401-${dupName.id.toString().padLeft(4, '0')}';
      return '⛔ Doublon interdit : le fournisseur « ${dupName.name} » existe déjà (Réf. $ref).';
    }
    final normPhone = phone.trim().replaceAll(RegExp(r'\s+'), '');
    if (normPhone.isNotEmpty) {
      final dupPhone = restoSuppliers
          .where((s) =>
              s.id != existingId &&
              s.phone.trim().replaceAll(RegExp(r'\s+'), '') == normPhone)
          .firstOrNull;
      if (dupPhone != null) {
        final ref = '401-${dupPhone.id.toString().padLeft(4, '0')}';
        return '⛔ Ce numéro ($normPhone) appartient déjà au fournisseur « ${dupPhone.name} » (Réf. $ref).';
      }
    }
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final method = existingId != null ? 'PATCH' : 'POST';
        final url = existingId != null
            ? '$apiBaseUrl/api/pos/backoffice/suppliers/$existingId'
            : '$apiBaseUrl/api/pos/backoffice/suppliers';
        final res = await _httpRequest(
          method,
          url,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'name': clean,
            'phone': phone.trim(),
            'category': category.trim(),
            'nif': nif.trim(),
            'address': address.trim(),
            'balanceDueMru': balanceDueMru,
            'notes': notes.trim(),
          }),
        );
        if (res.statusCode >= 400) {
          return 'Erreur serveur (HTTP ${res.statusCode})';
        }
        if (res.statusCode >= 200 && res.statusCode < 300) {
          await fetchBackOfficeData();
          return null;
        }
      } catch (_) {
        // Hors-ligne : enregistrement local + synchro LAN
      }
    }
    final nextSeq = restoSuppliers.isEmpty
        ? 1
        : (restoSuppliers.map((s) => s.id).reduce((a, b) => a > b ? a : b) + 1);
    final localId = existingId ?? nextSeq;
    restoSuppliers.removeWhere((s) => s.id == localId);
    restoSuppliers.insert(
      0,
      RestoSupplier(
        id: localId,
        name: clean,
        phone: phone.trim(),
        category: category.trim(),
        nif: nif.trim(),
        address: address.trim(),
        balanceDueMru: balanceDueMru,
        notes: notes.trim(),
      ),
    );
    _saveRestoSuppliers();
    unawaited(pushLanRelayState());
    notifyListeners();
    return null;
  }

  Future<String?> deleteRestoSupplier(int id) async {
    final sup = restoSuppliers.where((s) => s.id == id).firstOrNull;
    if (sup != null) {
      final invCount = restoPurchases
          .where((p) =>
              p.supplierId == sup.id ||
              (sup.name.trim().isNotEmpty &&
                  p.supplierName.trim().toLowerCase() ==
                      sup.name.trim().toLowerCase()))
          .length;
      final hasSettlements = thirdPartySettlements.any((st) =>
          st.tierType == 'SUPPLIER_401' &&
          (st.tierRef == '${sup.id}' ||
              st.tierName.trim().toLowerCase() ==
                  sup.name.trim().toLowerCase()));
      if (invCount > 0 || sup.balanceDueMru.abs() > 0.01 || hasSettlements) {
        return '🚫 Impossible de supprimer « ${sup.name} » : fournisseur déjà mouvementé ($invCount facture(s), solde ${sup.balanceDueMru.toStringAsFixed(0)} MRU). Intégrité comptable protégée.';
      }
    }
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'DELETE',
          '$apiBaseUrl/api/pos/backoffice/suppliers/$id',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
        if (res.statusCode >= 400) {
          try {
            final parsed = jsonDecode(res.body);
            if (parsed is Map && parsed['error'] is String && (parsed['error'] as String).trim().isNotEmpty) {
              return (parsed['error'] as String).trim();
            }
          } catch (_) {}
          return 'Erreur serveur (HTTP ${res.statusCode})';
        }
        restoSuppliers.removeWhere((s) => s.id == id);
        _saveRestoSuppliers();
        await fetchBackOfficeData();
        return null;
      } catch (_) {
        return 'Serveur injoignable.';
      }
    }
    restoSuppliers.removeWhere((s) => s.id == id);
    _saveRestoSuppliers();
    notifyListeners();
    return null;
  }

  Future<String?> createRestoPurchase({
    int? supplierId,
    required String supplierName,
    required double totalTtcMru,
    double paidMru = 0,
    double freightMru = 0,
    bool includeTva = true,
    String payMethod = 'Cash',
    String notes = '',
    List<RestoPurchaseLine> items = const [],
  }) async {
    if (supplierName.trim().isEmpty) return 'Fournisseur requis.';
    final computedLines =
        items.fold<double>(0, (s, l) => s + l.lineTotalMru) + freightMru;
    final effectiveTotal = totalTtcMru > 0 ? totalTtcMru : computedLines;
    if (effectiveTotal <= 0) return 'Montant invalide.';
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/backoffice/purchases',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'supplierId': supplierId,
            'supplierName': supplierName.trim(),
            'totalTtcMru': effectiveTotal,
            'paidMru': paidMru,
            'freightMru': freightMru,
            'includeTva': includeTva,
            'payMethod': payMethod,
            'notes': notes.trim(),
            'items': items.map((e) => e.toJson()).toList(),
          }),
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
        }
        if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
        if (res.statusCode >= 200 && res.statusCode < 300) {
          await fetchCloudCatalog();
          await fetchBackOfficeData();
          return null;
        }
      } catch (_) {
        // Hors-ligne : bascule automatiquement en enregistrement local + synchro LAN
      }
    }
    final tva = includeTva ? (effectiveTotal * 16 / 116).roundToDouble() : 0.0;
    restoPurchases.insert(
      0,
      RestoPurchase(
        id: -(DateTime.now().millisecondsSinceEpoch % 100000000),
        docNumber: nextSequentialPurchaseDocNumber('ACH'),
        supplierId: supplierId,
        supplierName: supplierName.trim(),
        docDate: DateTime.now().toIso8601String().substring(0, 10),
        status: paidMru >= effectiveTotal ? 'PAID' : (paidMru > 0 ? 'PARTIAL' : 'UNPAID'),
        subtotalHtMru: effectiveTotal - tva,
        tvaMru: tva,
        totalTtcMru: effectiveTotal,
        paidMru: paidMru,
        payMethod: payMethod,
        items: items,
        notes: notes.trim(),
      ),
    );
    _saveBackOfficeLedgers();
    unawaited(pushLanRelayState());
    notifyListeners();
    return null;
  }

  /// Crée une pièce officielle de Retour Fournisseur (RET-xxxx, montant négatif, statut RETURNED)
  /// qui apparaît dans Factures & Réceptions, réduit la dette Fournisseur (401) et se synchronise Cloud + LAN.
  Future<RestoPurchase> createStandaloneSupplierReturn({
    int? supplierId,
    required String supplierName,
    String itemId = '',
    String itemName = '',
    String unit = 'u',
    double qty = 0,
    double unitCostMru = 0,
    List<RestoPurchaseLine>? items,
    required String reason,
    String? docNumber,
  }) async {
    final now = DateTime.now();
    final retNum = (docNumber != null && docNumber.trim().isNotEmpty)
        ? docNumber.trim()
        : nextSequentialPurchaseDocNumber('RET');
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final returnLines = (items != null && items.isNotEmpty)
        ? items
        : <RestoPurchaseLine>[
            RestoPurchaseLine(
              ingredientId: itemId,
              name: itemName,
              unit: unit,
              qty: qty,
              unitCostMru: unitCostMru,
            ),
          ];
    final absTotal = returnLines.fold<double>(
      0.0,
      (sum, l) => sum + (l.qty * l.unitCostMru).abs(),
    );
    final cleanSup = supplierName.trim().isNotEmpty
        ? supplierName.trim()
        : 'Fournisseur Divers';
    final cleanReason = reason.trim().isNotEmpty
        ? reason.trim()
        : 'Retour marchandise fournisseur';

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/backoffice/purchases',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'isReturn': true,
            'status': 'RETURNED',
            'docNumber': retNum,
            'docDate': today,
            'supplierId': supplierId,
            'supplierName': cleanSup,
            'totalTtcMru': absTotal,
            'paidMru': 0,
            'includeTva': false,
            'payMethod': 'Avoir Fournisseur',
            'notes': 'Retour Fournisseur · $cleanReason',
            'items': returnLines
                .map((l) => {
                      'ingredientId': l.ingredientId,
                      'name': l.name,
                      'unit': l.unit,
                      'qty': l.qty,
                      'unitCostMru': l.unitCostMru,
                    })
                .toList(),
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          await fetchBackOfficeData();
          final found = restoPurchases
              .where((p) => p.docNumber.trim().toUpperCase() == retNum.toUpperCase())
              .firstOrNull;
          if (found != null) return found;
        }
      } catch (_) {}
    }

    final localRet = RestoPurchase(
      id: -(now.millisecondsSinceEpoch % 100000000),
      supplierId: supplierId,
      supplierName: cleanSup,
      docNumber: retNum,
      docDate: today,
      createdAt: now.toIso8601String(),
      status: 'RETURNED',
      subtotalHtMru: -absTotal,
      tvaMru: 0,
      totalTtcMru: -absTotal,
      paidMru: 0,
      payMethod: 'Avoir Fournisseur',
      notes: 'Retour Fournisseur · $cleanReason',
      items: returnLines,
    );
    restoPurchases.insert(0, localRet);
    if (supplierId != null) {
      final sIdx = restoSuppliers.indexWhere((s) => s.id == supplierId);
      if (sIdx != -1) {
        final s = restoSuppliers[sIdx];
        restoSuppliers[sIdx] = RestoSupplier(
          id: s.id,
          name: s.name,
          phone: s.phone,
          category: s.category,
          nif: s.nif,
          address: s.address,
          balanceDueMru: (s.balanceDueMru - absTotal).clamp(0.0, 999999999.0),
          notes: s.notes,
        );
        _saveRestoSuppliers();
      }
    }
    _saveBackOfficeLedgers();
    unawaited(pushLanRelayState());
    notifyListeners();
    return localRet;
  }

  Future<String?> payRestoPurchase(int purchaseId, double amountMru,
      {String payMethod = 'Cash'}) async {
    if (amountMru <= 0) return 'Montant invalide.';
    final existingPur =
        restoPurchases.where((p) => p.id == purchaseId).firstOrNull;
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      int targetId = purchaseId;
      if (targetId <= 0 && existingPur != null) {
        final syncedId = await _ensurePurchaseSyncedToCloud(existingPur);
        if (syncedId != null && syncedId > 0) targetId = syncedId;
      }
      if (targetId > 0) {
        try {
          final res = await _httpRequest(
            'POST',
            '$apiBaseUrl/api/pos/backoffice/purchases/$targetId/pay',
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $cloudJwtToken',
            },
            body: jsonEncode({'amountMru': amountMru, 'payMethod': payMethod}),
          );
          if (res.statusCode == 401) {
            return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
          }
          if (res.statusCode == 404 && existingPur != null) {
            final syncedId = await _ensurePurchaseSyncedToCloud(existingPur);
            if (syncedId != null && syncedId > 0 && syncedId != targetId) {
              final retry = await _httpRequest(
                'POST',
                '$apiBaseUrl/api/pos/backoffice/purchases/$syncedId/pay',
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $cloudJwtToken',
                },
                body: jsonEncode(
                    {'amountMru': amountMru, 'payMethod': payMethod}),
              );
              if (retry.statusCode >= 200 && retry.statusCode < 300) {
                await fetchBackOfficeData();
                return null;
              }
            }
          } else {
            if (res.statusCode >= 400) {
              return 'Erreur serveur (HTTP ${res.statusCode})';
            }
            if (res.statusCode >= 200 && res.statusCode < 300) {
              await fetchBackOfficeData();
              return null;
            }
          }
        } catch (_) {
          // Hors-ligne : enregistrement local + synchro LAN
        }
      }
    }
    final idx = restoPurchases.indexWhere((p) => p.id == purchaseId);
    if (idx >= 0) {
      final cur = restoPurchases[idx];
      final nextPaid = (cur.paidMru + amountMru).clamp(0.0, cur.totalTtcMru);
      final nextStatus = nextPaid >= cur.totalTtcMru ? 'PAID' : 'PARTIAL';
      restoPurchases[idx] = RestoPurchase(
        id: cur.id,
        supplierId: cur.supplierId,
        supplierName: cur.supplierName,
        docNumber: cur.docNumber,
        docDate: cur.docDate,
        status: nextStatus,
        subtotalHtMru: cur.subtotalHtMru,
        tvaMru: cur.tvaMru,
        totalTtcMru: cur.totalTtcMru,
        paidMru: nextPaid,
        payMethod: payMethod,
        notes: cur.notes,
        items: cur.items,
      );
      _saveBackOfficeLedgers();
      unawaited(pushLanRelayState());
      notifyListeners();
    }
    return null;
  }

  Future<String?> addRestoExpense({
    required String category,
    required String label,
    required double amountMru,
    bool includeTva = false,
    String payMethod = 'Cash',
    String ref = '',
    String notes = '',
  }) async {
    if (label.trim().isEmpty) return 'Libellé requis.';
    if (amountMru <= 0) return 'Montant invalide.';
    final treasErr = checkTreasurySufficientForPayout(payMethod, amountMru);
    if (treasErr != null) return treasErr;
    void recordCaisseExpenseInXzIfNeeded() {
      if (!notes.toLowerCase().contains('sortie caisse')) return;
      final now = DateTime.now();
      thirdPartySettlements.insert(
        0,
        ThirdPartySettlement(
          id: 'DEP-${now.millisecondsSinceEpoch % 100000}',
          tierType: 'SUPPLIER_401',
          tierRef: '600',
          tierName: 'Depense · ${label.trim()}',
          amountMru: amountMru,
          paymentMethod: payMethod,
          source: 'CAISSE',
          staffName: _currentStaff?.name ?? 'Caissier',
          note: 'Sortie Caisse · $category',
          createdAt: now,
        ),
      );
      _saveThirdPartySettlements();
    }

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/backoffice/expenses',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'category': category,
            'label': label.trim(),
            'amountMru': amountMru,
            'includeTva': includeTva,
            'payMethod': payMethod,
            'ref': ref.trim(),
            'notes': notes.trim(),
          }),
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
        }
        if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
        if (res.statusCode >= 200 && res.statusCode < 300) {
          recordCaisseExpenseInXzIfNeeded();
          await fetchBackOfficeData();
          unawaited(pushLanRelayState());
          return null;
        }
      } catch (_) {
        // Hors-ligne : enregistrement local + synchro LAN
      }
    }
    final tva = includeTva ? (amountMru * 16 / 116).roundToDouble() : 0.0;
    restoExpenses.insert(
      0,
      RestoExpense(
        id: -(DateTime.now().millisecondsSinceEpoch % 100000000),
        category: category,
        label: label.trim(),
        amountMru: amountMru,
        tvaMru: tva,
        payMethod: payMethod,
        expenseDate: DateTime.now().toIso8601String().substring(0, 10),
        ref: ref.trim(),
        notes: notes.trim(),
      ),
    );
    recordCaisseExpenseInXzIfNeeded();
    _saveBackOfficeLedgers();
    unawaited(pushLanRelayState());
    notifyListeners();
    return null;
  }

  Future<String?> updateRestoExpense({
    required int id,
    required String category,
    required String label,
    required double amountMru,
    bool includeTva = false,
    String payMethod = 'Cash',
    String notes = '',
  }) async {
    if (label.trim().isEmpty || amountMru < 0) return 'Libellé et montant requis.';
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'PATCH',
          '$apiBaseUrl/api/pos/backoffice/expenses/$id',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'category': category,
            'label': label.trim(),
            'amountMru': amountMru,
            'includeTva': includeTva,
            'payMethod': payMethod,
            'notes': notes.trim(),
          }),
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous.';
        }
        if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
        if (res.statusCode >= 200 && res.statusCode < 300) {
          await fetchBackOfficeData();
          logAuditEvent(
            action: 'MODIF_CHARGE',
            ticketNumber: 'DEP-$id',
            comment: '$category · ${label.trim()} · ${amountMru.toStringAsFixed(0)} MRU ($payMethod)',
          );
          return null;
        }
      } catch (_) {
        // Hors-ligne : modification locale + synchro LAN
      }
    }
    final idx = restoExpenses.indexWhere((e) => e.id == id);
    if (idx >= 0) {
      final cur = restoExpenses[idx];
      final tva = includeTva ? (amountMru * 16 / 116).roundToDouble() : 0.0;
      restoExpenses[idx] = RestoExpense(
        id: cur.id,
        category: category,
        label: label.trim(),
        amountMru: amountMru,
        tvaMru: tva,
        payMethod: payMethod,
        expenseDate: cur.expenseDate,
        ref: cur.ref,
        notes: notes.trim(),
      );
      logAuditEvent(
        action: 'MODIF_CHARGE',
        ticketNumber: 'DEP-$id',
        comment: '$category · ${label.trim()} · ${amountMru.toStringAsFixed(0)} MRU ($payMethod)',
      );
      _saveBackOfficeLedgers();
      unawaited(pushLanRelayState());
      notifyListeners();
    }
    return null;
  }

  Future<String?> cancelRestoExpense(int id, {required String reason}) async {
    final cleanReason = reason.trim().isNotEmpty ? reason.trim() : 'Erreur de saisie';
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/backoffice/expenses/$id/cancel',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({'reason': cleanReason}),
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous.';
        }
        if (res.statusCode == 409) {
          return 'Cette charge est déjà annulée.';
        }
        if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
        await fetchBackOfficeData();
        logAuditEvent(
          action: 'ANNULATION_CHARGE',
          ticketNumber: 'DEP-$id',
          comment: 'Charge annulée · Motif : $cleanReason',
        );
        return null;
      } catch (_) {
        return 'Serveur injoignable.';
      }
    }
    final idx = restoExpenses.indexWhere((e) => e.id == id);
    if (idx >= 0) {
      final cur = restoExpenses[idx];
      if (cur.notes.contains('[ANNULÉE')) {
        return 'Cette charge est déjà annulée.';
      }
      final cancelNote =
          '[ANNULÉE · Montant initial: ${cur.amountMru.toStringAsFixed(0)} MRU · Motif: $cleanReason]${cur.notes.isNotEmpty ? ' · ${cur.notes}' : ''}';
      restoExpenses[idx] = RestoExpense(
        id: cur.id,
        category: cur.category,
        label: cur.label,
        amountMru: 0,
        tvaMru: 0,
        payMethod: cur.payMethod,
        expenseDate: cur.expenseDate,
        ref: cur.ref,
        notes: cancelNote,
      );
      logAuditEvent(
        action: 'ANNULATION_CHARGE',
        ticketNumber: 'DEP-$id',
        comment: 'Charge annulée · Motif : $cleanReason',
      );
      notifyListeners();
    }
    return null;
  }

  Future<String?> deleteRestoExpense(int id) async {
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'DELETE',
          '$apiBaseUrl/api/pos/backoffice/expenses/$id',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
        }
        if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
        await fetchBackOfficeData();
        return null;
      } catch (_) {
        return 'Serveur injoignable.';
      }
    }
    restoExpenses.removeWhere((e) => e.id == id);
    notifyListeners();
    return null;
  }

  void _applyB2bStockDeduction({
    required String refDoc,
    required String docType,
    required String clientName,
    required List<RestoInvoiceLine> items,
    RestoB2bInvoice? sourceDoc,
    String defaultDepotId = '',
  }) {
    final dt = docType.trim().toUpperCase();
    // Règle ERP stricte :
    // - DEVIS & AVOIR : jamais de sortie stock
    // - FACTURE convertie depuis un BL : zéro double sortie (le stock est déjà sorti sur le BL !)
    if (dt == 'DEVIS' || dt == 'AVOIR' || items.isEmpty) return;
    if (sourceDoc != null && sourceDoc.isBl) return;

    final isMkt = tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    if (isMkt) {
      market.deductB2bDocumentStock(
        refDoc: refDoc,
        docType: dt,
        clientName: clientName,
        defaultDepotId: defaultDepotId,
        staffName: _currentStaff?.name ?? 'Back-Office',
        lines: items
            .map((l) => (
                  articleId: l.articleId,
                  sku: l.sku,
                  label: l.label,
                  qty: l.qty,
                  conversionFactor: l.effectiveConversionFactor,
                  depotId: l.depotId,
                ))
            .toList(),
      );
    } else {
      bool ingChanged = false;
      for (final ln in items) {
        if (ln.qty <= 0) continue;
        final norm = ln.label.trim().toLowerCase();
        final idx = ingredients.indexWhere((g) =>
            (ln.articleId.isNotEmpty &&
                (g.id == ln.articleId || g.sku == ln.articleId)) ||
            g.nameFr.trim().toLowerCase() == norm);
        if (idx >= 0) {
          final ing = ingredients[idx];
          final nextStock =
              (ing.currentStock - ln.baseUnitsQty).clamp(0.0, double.infinity);
          ingredients[idx] = ing.copyWith(currentStock: nextStock);
          if (defaultDepotId.isNotEmpty) {
            DepotPosLinkService.recordAutoDepotDelta(
              tenantCode,
              isMarket: false,
              depotId: defaultDepotId,
              itemId: ing.id,
              qtyDelta: -ln.baseUnitsQty,
              currentTotalBeforeDelta: ing.currentStock,
            );
          }
          ingChanged = true;
        }
      }
      if (ingChanged) _saveToStorage();
    }
  }

  void _applyB2bStockRestoration({
    required String refDoc,
    required String sourceDocNumber,
    required String clientName,
    required List<RestoInvoiceLine> items,
    String reason = 'Retour marchandise client (Avoir)',
  }) {
    if (items.isEmpty) return;
    final isMkt = tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    if (isMkt) {
      market.restoreB2bClientReturnStock(
        refDoc: refDoc,
        sourceDocNumber: sourceDocNumber,
        clientName: clientName,
        reason: reason,
        staffName: _currentStaff?.name ?? 'Back-Office',
        lines: items
            .map((l) => (
                  articleId: l.articleId,
                  sku: l.sku,
                  label: l.label,
                  qty: l.qty,
                  conversionFactor: l.effectiveConversionFactor,
                  depotId: l.depotId,
                ))
            .toList(),
      );
    } else {
      bool ingChanged = false;
      for (final ln in items) {
        final absQty = ln.baseUnitsQty.abs();
        if (absQty <= 0) continue;
        final norm = ln.label.trim().toLowerCase();
        final idx = ingredients.indexWhere((g) =>
            (ln.articleId.isNotEmpty &&
                (g.id == ln.articleId || g.sku == ln.articleId)) ||
            g.nameFr.trim().toLowerCase() == norm);
        if (idx >= 0) {
          final ing = ingredients[idx];
          ingredients[idx] =
              ing.copyWith(currentStock: ing.currentStock + absQty);
          ingChanged = true;
        }
      }
      if (ingChanged) _saveToStorage();
    }
  }

  /// Numérotation strictement séquentielle (DEV-1001, BL-1001, FAC-1001, AVO-1001)
  /// en ignorant les anciens suffixes timestamp aléatoires (5 ou 6 chiffres).
  String nextSequentialB2bDocNumber(String docType) {
    final dt = docType.trim().toUpperCase();
    final prefix = dt == 'DEVIS'
        ? 'DEV'
        : (dt == 'BL' ? 'BL' : (dt == 'AVOIR' ? 'AVO' : 'FAC'));
    final startAt = dt == 'DEVIS'
        ? (market.initialQuoteNumber > 0 ? market.initialQuoteNumber : 1001)
        : (dt == 'BL'
            ? (market.initialBlNumber > 0 ? market.initialBlNumber : 1001)
            : (market.initialInvoiceNumber > 0
                ? market.initialInvoiceNumber
                : 1001));
    int maxNum = startAt - 1;
    final ignoreThreshold = restoInvoices.length < 50 ? 10000 : 100000;
    final re = RegExp('^$prefix-(\\d+)\$', caseSensitive: false);
    for (final inv in restoInvoices) {
      final m = re.firstMatch(inv.docNumber.trim());
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n < ignoreThreshold && n > maxNum) maxNum = n;
      }
    }
    return '$prefix-${maxNum + 1}';
  }

  /// Numérotation strictement séquentielle des achats/retours fournisseurs (ACH-1001, RET-1001).
  String nextSequentialPurchaseDocNumber(String prefix) {
    final p = prefix.trim().toUpperCase();
    int maxNum = 1000;
    final ignoreThreshold = restoPurchases.length < 50 ? 10000 : 100000;
    final re = RegExp('^$p-(\\d+)\$', caseSensitive: false);
    for (final pur in restoPurchases) {
      final m = re.firstMatch(pur.docNumber.trim());
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n < ignoreThreshold && n > maxNum) maxNum = n;
      }
    }
    return '$p-${maxNum + 1}';
  }

  /// Pousse sur le Cloud une facture/BL créée hors-ligne (id <= 0) afin d'obtenir son vrai ID Cloud
  /// et éviter toute erreur HTTP 404 lors d'un encaissement, conversion ou avoir ultérieur.
  Future<int?> _ensureInvoiceSyncedToCloud(RestoB2bInvoice inv) async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return null;
    }
    final existingCloud = restoInvoices
        .where((x) =>
            x.id > 0 &&
            x.docNumber.trim().isNotEmpty &&
            x.docNumber.trim().toUpperCase() ==
                inv.docNumber.trim().toUpperCase())
        .firstOrNull;
    if (existingCloud != null) {
      restoInvoices.removeWhere((x) => x.id == inv.id);
      return existingCloud.id;
    }
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/backoffice/invoices',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $cloudJwtToken',
        },
        body: jsonEncode({
          'docType': inv.docType,
          'docNumber': inv.docNumber,
          'docDate': inv.docDate,
          'clientName': inv.clientName,
          'clientPhone': inv.clientPhone,
          'clientNif': inv.clientNif,
          'totalTtcMru': inv.totalTtcMru,
          'paidMru': inv.paidMru,
          'includeTva': inv.tvaMru > 0,
          'payMethod': inv.payMethod,
          'notes': inv.notes,
          'items': inv.items.map((e) => e.toJson()).toList(),
        }),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(res.body);
        if (body is Map && body['invoice'] is Map) {
          final created = RestoB2bInvoice.fromJson(
              (body['invoice'] as Map).cast<String, dynamic>());
          if (created.id > 0) {
            final idx = restoInvoices.indexWhere((x) => x.id == inv.id);
            if (idx >= 0) {
              restoInvoices[idx] = created;
            } else {
              restoInvoices.insert(0, created);
            }
            _saveBackOfficeLedgers();
            return created.id;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Pousse sur le Cloud un achat/réception créé hors-ligne (id <= 0) afin d'obtenir son vrai ID Cloud.
  Future<int?> _ensurePurchaseSyncedToCloud(RestoPurchase pur) async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return null;
    }
    final existingCloud = restoPurchases
        .where((x) =>
            x.id > 0 &&
            x.docNumber.trim().isNotEmpty &&
            x.docNumber.trim().toUpperCase() ==
                pur.docNumber.trim().toUpperCase())
        .firstOrNull;
    if (existingCloud != null) {
      restoPurchases.removeWhere((x) => x.id == pur.id);
      return existingCloud.id;
    }
    try {
      final isRet = pur.status.toUpperCase() == 'RETURNED' ||
          pur.totalTtcMru < 0 ||
          pur.docNumber.toUpperCase().startsWith('RET-');
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/backoffice/purchases',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $cloudJwtToken',
        },
        body: jsonEncode({
          'isReturn': isRet,
          'status': pur.status,
          'docNumber': pur.docNumber,
          'docDate': pur.docDate,
          'supplierId': pur.supplierId,
          'supplierName': pur.supplierName,
          'totalTtcMru': pur.totalTtcMru.abs(),
          'paidMru': pur.paidMru,
          'includeTva': pur.tvaMru > 0,
          'payMethod': pur.payMethod,
          'notes': pur.notes,
          'items': pur.items.map((e) => e.toJson()).toList(),
        }),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(res.body);
        if (body is Map && body['purchase'] is Map) {
          final created = RestoPurchase.fromJson(
              (body['purchase'] as Map).cast<String, dynamic>());
          if (created.id > 0) {
            final idx = restoPurchases.indexWhere((x) => x.id == pur.id);
            if (idx >= 0) {
              restoPurchases[idx] = created;
            } else {
              restoPurchases.insert(0, created);
            }
            _saveBackOfficeLedgers();
            return created.id;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Synchronise automatiquement vers le Cloud les factures B2B et achats créés hors-ligne (id <= 0).
  Future<void> _flushPendingOfflineBackOfficeDocs() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    final offlineInvs = restoInvoices
        .where((x) => x.id <= 0 && !x.isAvoir && x.totalTtcMru > 0)
        .toList();
    for (final inv in offlineInvs) {
      await _ensureInvoiceSyncedToCloud(inv);
    }
    final offlinePurs = restoPurchases
        .where((x) => x.id <= 0 && x.totalTtcMru.abs() > 0)
        .toList();
    for (final pur in offlinePurs) {
      await _ensurePurchaseSyncedToCloud(pur);
    }
  }

  Future<String?> createRestoB2bInvoice({
    String docType = 'FACTURE',
    required String clientName,
    String clientPhone = '',
    String clientNif = '',
    required double totalTtcMru,
    double paidMru = 0,
    bool includeTva = true,
    String payMethod = 'Bankily',
    String notes = '',
    List<RestoInvoiceLine> items = const [],
    int? sourceInvoiceId,
    String depotId = '',
  }) async {
    if (clientName.trim().isEmpty) return 'Nom du client requis.';
    final computedLines = items.fold<double>(0, (s, l) => s + l.lineTotalMru);
    final effectiveTotal = totalTtcMru > 0 ? totalTtcMru : computedLines;
    if (effectiveTotal <= 0) return 'Montant invalide.';
    final RestoB2bInvoice? sourceDoc = sourceInvoiceId != null
        ? restoInvoices.where((i) => i.id == sourceInvoiceId).firstOrNull
        : null;
    if (sourceDoc != null && sourceDoc.isConverted) {
      return 'Ce document a déjà été converti et ne peut pas être reconverti.';
    }
    if (docType.toUpperCase() != 'DEVIS') {
      ensureKarniCustomerForB2b(clientName, clientPhone);
    }
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/backoffice/invoices',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'docType': docType,
            'clientName': clientName.trim(),
            'clientPhone': clientPhone.trim(),
            'clientNif': clientNif.trim(),
            'totalTtcMru': effectiveTotal,
            'paidMru': paidMru,
            'includeTva': includeTva,
            'payMethod': payMethod,
            'notes': notes.trim(),
            'items': items.map((e) => e.toJson()).toList(),
            if (sourceInvoiceId != null) 'sourceInvoiceId': sourceInvoiceId,
          }),
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
        }
        if (res.statusCode == 409) {
          return 'Ce document a déjà été converti et ne peut pas être reconverti.';
        }
        if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
        if (res.statusCode >= 200 && res.statusCode < 300) {
          String createdDocNum = '';
          try {
            final body = jsonDecode(res.body);
            if (body is Map && body['invoice'] is Map) {
              createdDocNum =
                  '${body['invoice']['doc_number'] ?? body['invoice']['docNumber'] ?? ''}';
            }
          } catch (_) {}
          await fetchBackOfficeData();
          if (createdDocNum.isEmpty && restoInvoices.isNotEmpty) {
            createdDocNum = restoInvoices.first.docNumber;
          }
          final effectiveDocNum = createdDocNum.isNotEmpty
              ? createdDocNum
              : nextSequentialB2bDocNumber(docType);
          if (docType.toUpperCase() == 'AVOIR') {
            if (items.isNotEmpty) {
              _applyB2bStockRestoration(
                refDoc: effectiveDocNum,
                sourceDocNumber: effectiveDocNum,
                clientName: clientName.trim(),
                items: items,
                reason: notes.trim().isNotEmpty
                    ? 'Avoir Client · ${notes.trim()}'
                    : 'Avoir Client (Retour marchandise)',
              );
            }
          } else {
            _applyB2bStockDeduction(
              refDoc: effectiveDocNum,
              docType: docType,
              clientName: clientName.trim(),
              items: items,
              sourceDoc: sourceDoc,
              defaultDepotId: depotId,
            );
          }
          if (docType.toUpperCase() != 'DEVIS') {
            _syncClientCachedBalanceFromLedger(clientName,
                clientPhone: clientPhone);
          }
          unawaited(pushLanRelayState());
          notifyListeners();
          return null;
        }
      } catch (_) {
        // Hors-ligne : création locale + synchro LAN
      }
    }
    final tva = includeTva ? (effectiveTotal * 16 / 116).roundToDouble() : 0.0;
    final newDocNum = nextSequentialB2bDocNumber(docType);
    if (sourceInvoiceId != null) {
      final idx = restoInvoices.indexWhere((i) => i.id == sourceInvoiceId);
      if (idx >= 0) {
        final src = restoInvoices[idx];
        restoInvoices[idx] = RestoB2bInvoice(
          id: src.id,
          docType: src.docType,
          docNumber: src.docNumber,
          clientName: src.clientName,
          clientPhone: src.clientPhone,
          clientNif: src.clientNif,
          docDate: src.docDate,
          status: 'CONVERTED',
          subtotalHtMru: src.subtotalHtMru,
          tvaMru: src.tvaMru,
          totalTtcMru: src.totalTtcMru,
          paidMru: src.paidMru,
          payMethod: src.payMethod,
          notes: '${src.notes.isNotEmpty ? '${src.notes} · ' : ''}[Converti → $newDocNum]',
          items: src.items,
        );
      }
    }
    final isAvoirDoc = docType.toUpperCase() == 'AVOIR';
    final signedSub = isAvoirDoc ? -(effectiveTotal - tva) : (effectiveTotal - tva);
    final signedTva = isAvoirDoc ? -tva : tva;
    final signedTotal = isAvoirDoc ? -effectiveTotal : effectiveTotal;
    final signedPaid = isAvoirDoc
        ? (paidMru > 0 ? -paidMru.clamp(0.0, effectiveTotal) : 0.0)
        : paidMru;
    restoInvoices.insert(
      0,
      RestoB2bInvoice(
        id: -(DateTime.now().millisecondsSinceEpoch % 100000000),
        docType: docType,
        docNumber: newDocNum,
        clientName: clientName.trim(),
        clientPhone: clientPhone.trim(),
        clientNif: clientNif.trim(),
        docDate: DateTime.now().toIso8601String().substring(0, 10),
        createdAt: DateTime.now().toIso8601String(),
        status: isAvoirDoc
            ? 'CREDITED'
            : (docType == 'DEVIS'
                ? 'DRAFT'
                : (paidMru >= effectiveTotal - 0.01
                    ? 'PAID'
                    : (paidMru > 0 ? 'PARTIAL' : 'UNPAID'))),
        subtotalHtMru: signedSub,
        tvaMru: signedTva,
        totalTtcMru: signedTotal,
        paidMru: signedPaid,
        payMethod: payMethod,
        items: items,
        notes: notes.trim(),
      ),
    );
    if (isAvoirDoc) {
      if (items.isNotEmpty) {
        _applyB2bStockRestoration(
          refDoc: newDocNum,
          sourceDocNumber: newDocNum,
          clientName: clientName.trim(),
          items: items,
          reason: notes.trim().isNotEmpty
              ? 'Avoir Client · ${notes.trim()}'
              : 'Avoir Client (Retour marchandise)',
        );
      }
    } else {
      _applyB2bStockDeduction(
        refDoc: newDocNum,
        docType: docType,
        clientName: clientName.trim(),
        items: items,
        sourceDoc: sourceDoc,
        defaultDepotId: depotId,
      );
    }
    if (docType.toUpperCase() != 'DEVIS') {
      _syncClientCachedBalanceFromLedger(clientName, clientPhone: clientPhone);
    }
    _saveBackOfficeLedgers();
    unawaited(pushLanRelayState());
    notifyListeners();
    return null;
  }

  Future<String?> convertRestoDevisToInvoice(
    int invoiceId, {
    String targetDocType = 'FACTURE',
  }) async {
    final target = targetDocType.toUpperCase() == 'BL' ? 'BL' : 'FACTURE';
    final srcIdx = restoInvoices.indexWhere((i) => i.id == invoiceId);
    final srcDoc = srcIdx >= 0 ? restoInvoices[srcIdx] : null;
    if (srcDoc != null) {
      if (srcDoc.isConverted || srcDoc.isFacture || srcDoc.isAvoir || srcDoc.isCredited) {
        return 'Ce document a déjà été converti ou annulé et ne peut pas être reconverti.';
      }
      if (srcDoc.isBl && target == 'BL') {
        return 'Ce document est déjà un Bon de Livraison.';
      }
      ensureKarniCustomerForB2b(srcDoc.clientName, srcDoc.clientPhone);
    }
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      int targetId = invoiceId;
      if (targetId <= 0 && srcDoc != null) {
        final syncedId = await _ensureInvoiceSyncedToCloud(srcDoc);
        if (syncedId != null && syncedId > 0) targetId = syncedId;
      }
      if (targetId > 0) {
        try {
          final res = await _httpRequest(
            'POST',
            '$apiBaseUrl/api/pos/backoffice/invoices/$targetId/convert',
            headers: {
              'Authorization': 'Bearer $cloudJwtToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'targetDocType': target}),
          );
          if (res.statusCode == 401) {
            return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
          }
          if (res.statusCode == 409) {
            return 'Ce document a déjà été converti et ne peut pas être reconverti.';
          }
          if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
          if (res.statusCode >= 200 && res.statusCode < 300) {
          String createdDocNum = '';
          try {
            final body = jsonDecode(res.body);
            if (body is Map && body['invoice'] is Map) {
              createdDocNum =
                  '${body['invoice']['doc_number'] ?? body['invoice']['docNumber'] ?? ''}';
            }
          } catch (_) {}
          await fetchBackOfficeData();
          if (srcDoc != null) {
            _applyB2bStockDeduction(
              refDoc: createdDocNum.isNotEmpty
                  ? createdDocNum
                  : (restoInvoices.isNotEmpty ? restoInvoices.first.docNumber : '$target-$invoiceId'),
              docType: target,
              clientName: srcDoc.clientName,
              items: srcDoc.items,
              sourceDoc: srcDoc,
            );
            _syncClientCachedBalanceFromLedger(srcDoc.clientName,
                clientPhone: srcDoc.clientPhone);
          }
          unawaited(pushLanRelayState());
          notifyListeners();
          return null;
        }
      } catch (_) {
        // Hors-ligne : conversion locale + synchro LAN
      }
      }
    }
    if (srcIdx >= 0) {
      final src = restoInvoices[srcIdx];
      final nextNum = nextSequentialB2bDocNumber(target);
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final carriedPaid = src.paidMru.clamp(0.0, src.totalTtcMru);
      final nextSt = carriedPaid >= src.totalTtcMru - 0.01
          ? 'PAID'
          : (carriedPaid > 0 ? 'PARTIAL' : 'UNPAID');
      restoInvoices[srcIdx] = RestoB2bInvoice(
        id: src.id,
        docType: src.docType,
        docNumber: src.docNumber,
        clientName: src.clientName,
        clientPhone: src.clientPhone,
        clientNif: src.clientNif,
        docDate: src.docDate,
        status: 'CONVERTED',
        subtotalHtMru: src.subtotalHtMru,
        tvaMru: src.tvaMru,
        totalTtcMru: src.totalTtcMru,
        paidMru: src.paidMru,
        payMethod: src.payMethod,
        notes: '${src.notes.isNotEmpty ? '${src.notes} · ' : ''}[Converti → $nextNum]',
        items: src.items,
      );
      restoInvoices.insert(
        0,
        RestoB2bInvoice(
          id: -(DateTime.now().millisecondsSinceEpoch % 100000000),
          docType: target,
          docNumber: nextNum,
          clientName: src.clientName,
          clientPhone: src.clientPhone,
          clientNif: src.clientNif,
          docDate: today,
          status: nextSt,
          subtotalHtMru: src.subtotalHtMru,
          tvaMru: src.tvaMru,
          totalTtcMru: src.totalTtcMru,
          paidMru: carriedPaid,
          payMethod: carriedPaid > 0 ? src.payMethod : 'À terme (Crédit Client)',
          notes: 'Issu de ${src.docNumber}${src.notes.isNotEmpty ? ' · ${src.notes}' : ''}',
          items: src.items,
        ),
      );
      _applyB2bStockDeduction(
        refDoc: nextNum,
        docType: target,
        clientName: src.clientName,
        items: src.items,
        sourceDoc: src,
      );
      _syncClientCachedBalanceFromLedger(src.clientName,
          clientPhone: src.clientPhone);
      _saveBackOfficeLedgers();
      unawaited(pushLanRelayState());
      notifyListeners();
    }
    return null;
  }

  bool get allowModifyValidatedInvoices {
    final k = tenantCode.trim().isNotEmpty
        ? 'fulltek_allow_mod_inv_${tenantCode.trim()}'
        : 'fulltek_allow_mod_inv';
    return localStorageRead(k) == '1';
  }

  void setAllowModifyValidatedInvoices(bool value) {
    final k = tenantCode.trim().isNotEmpty
        ? 'fulltek_allow_mod_inv_${tenantCode.trim()}'
        : 'fulltek_allow_mod_inv';
    localStorageWrite(k, value ? '1' : '0');
    notifyListeners();
  }

  Future<String?> createCreditNoteForInvoice(
    int invoiceId, {
    String reason = 'Annulation / Retour client',
    bool returnToStock = true,
    bool refundPayment = true,
    String? refundMethod,
  }) async {
    final idx = restoInvoices.indexWhere((i) => i.id == invoiceId);
    final srcDoc = idx >= 0 ? restoInvoices[idx] : null;
    if (srcDoc != null) {
      if (srcDoc.isDevis || srcDoc.isConverted) {
        return 'Un Devis ou document déjà converti ne peut pas recevoir d\'avoir.';
      }
      if (srcDoc.isAvoir || srcDoc.isCredited) {
        return 'Un avoir a déjà été émis pour ce document.';
      }
    }
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      int targetId = invoiceId;
      if (targetId <= 0 && srcDoc != null) {
        final syncedId = await _ensureInvoiceSyncedToCloud(srcDoc);
        if (syncedId != null && syncedId > 0) targetId = syncedId;
      }
      if (targetId > 0) {
        try {
          final res = await _httpRequest(
            'POST',
            '$apiBaseUrl/api/pos/backoffice/invoices/$targetId/credit-note',
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $cloudJwtToken',
            },
            body: jsonEncode({
              'reason': reason,
              'refundPayment': refundPayment,
              if (refundMethod != null && refundMethod.trim().isNotEmpty)
                'refundMethod': refundMethod.trim(),
            }),
          );
          if (res.statusCode == 401) {
            return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous.';
          }
          if (res.statusCode == 409) {
            return 'Un avoir a déjà été émis pour ce document.';
          }
          if (res.statusCode >= 400) {
            return 'Erreur serveur (HTTP ${res.statusCode})';
          }
          if (res.statusCode >= 200 && res.statusCode < 300) {
          String createdAvoNum = '';
          try {
            final body = jsonDecode(res.body);
            if (body is Map && body['creditNote'] is Map) {
              createdAvoNum =
                  '${body['creditNote']['doc_number'] ?? body['creditNote']['docNumber'] ?? ''}';
            }
          } catch (_) {}
          await fetchBackOfficeData();
          if (srcDoc != null) {
            if (returnToStock) {
              _applyB2bStockRestoration(
                refDoc: createdAvoNum.isNotEmpty
                    ? createdAvoNum
                    : 'AVO-${srcDoc.docNumber}',
                sourceDocNumber: srcDoc.docNumber,
                clientName: srcDoc.clientName,
                items: srcDoc.items,
                reason: reason,
              );
            }
            _syncClientCachedBalanceFromLedger(srcDoc.clientName,
                clientPhone: srcDoc.clientPhone);
          }
          logAuditEvent(
            action: 'AVOIR_CLIENT',
            ticketNumber: srcDoc?.docNumber ?? 'FAC-$invoiceId',
            comment:
                'Facture d\'avoir émise${returnToStock ? ' · Stock réintégré' : ''} · $reason',
          );
          unawaited(pushLanRelayState());
          notifyListeners();
          return null;
        }
      } catch (_) {
        // Hors-ligne : avoir local + synchro LAN
      }
      }
    }
    if (idx >= 0) {
      final src = restoInvoices[idx];
      final avoNum = nextSequentialB2bDocNumber('AVOIR');
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final origPaid = src.paidMru.abs();
      final avoPaidMru = refundPayment && origPaid > 0 ? -origPaid : 0.0;
      final avoPayMethod = refundPayment && origPaid > 0
          ? ((refundMethod != null && refundMethod.trim().isNotEmpty)
              ? refundMethod.trim()
              : src.payMethod)
          : (origPaid > 0 ? 'Avoir Compte Client 411' : src.payMethod);
      restoInvoices[idx] = RestoB2bInvoice(
        id: src.id,
        docType: src.docType,
        docNumber: src.docNumber,
        clientName: src.clientName,
        clientPhone: src.clientPhone,
        clientNif: src.clientNif,
        docDate: src.docDate,
        status: 'CREDITED',
        subtotalHtMru: src.subtotalHtMru,
        tvaMru: src.tvaMru,
        totalTtcMru: src.totalTtcMru,
        paidMru: src.paidMru,
        payMethod: src.payMethod,
        notes: '${src.notes.isNotEmpty ? '${src.notes} · ' : ''}[Avoir → $avoNum]',
        items: src.items,
      );
      restoInvoices.insert(
        0,
        RestoB2bInvoice(
          id: -(DateTime.now().millisecondsSinceEpoch % 100000000),
          docType: 'AVOIR',
          docNumber: avoNum,
          clientName: src.clientName,
          clientPhone: src.clientPhone,
          clientNif: src.clientNif,
          docDate: today,
          status: 'CREDITED',
          subtotalHtMru: -src.subtotalHtMru.abs(),
          tvaMru: -src.tvaMru.abs(),
          totalTtcMru: -src.totalTtcMru.abs(),
          paidMru: avoPaidMru,
          payMethod: avoPayMethod,
          notes:
              'Avoir sur ${src.docNumber} · $reason${!refundPayment && origPaid > 0 ? ' · [Crédit conservé Compte Client 411]' : ''}',
          items: src.items,
        ),
      );
      if (returnToStock) {
        _applyB2bStockRestoration(
          refDoc: avoNum,
          sourceDocNumber: src.docNumber,
          clientName: src.clientName,
          items: src.items,
          reason: reason,
        );
      }
      _syncClientCachedBalanceFromLedger(src.clientName,
          clientPhone: src.clientPhone);
      logAuditEvent(
        action: 'AVOIR_CLIENT',
        ticketNumber: avoNum,
        comment:
            'Avoir sur ${src.docNumber}${returnToStock ? ' · Stock réintégré' : ''} · $reason',
      );
      _saveBackOfficeLedgers();
      unawaited(pushLanRelayState());
      notifyListeners();
    }
    return null;
  }

  Future<String?> createSupplierReturnForPurchase(
    int purchaseId, {
    String reason = 'Retour marchandise fournisseur',
  }) async {
    final idx = restoPurchases.indexWhere((p) => p.id == purchaseId);
    final srcPurchase = idx >= 0 ? restoPurchases[idx] : null;
    if (srcPurchase != null && srcPurchase.status.toUpperCase() == 'RETURNED') {
      return 'Un retour/annulation a déjà été émis pour cette réception.';
    }
    void reverseMarketStockForReturn() {
      if (srcPurchase == null || srcPurchase.items.isEmpty) return;
      market.reversePurchaseStock(
        lines: srcPurchase.items
            .map((l) => (
                  articleId: l.ingredientId,
                  articleName: l.name,
                  qtyBase: l.qty,
                  unitCostHtMru: l.unitCostMru,
                ))
            .toList(),
        ref: 'RET-${srcPurchase.docNumber}',
        reason: 'Retour / Annulation ${srcPurchase.docNumber} · $reason',
        staffName: currentStaff?.name ?? 'Gérant',
      );
    }
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      int targetId = purchaseId;
      if (targetId <= 0 && srcPurchase != null) {
        final syncedId = await _ensurePurchaseSyncedToCloud(srcPurchase);
        if (syncedId != null && syncedId > 0) targetId = syncedId;
      }
      if (targetId > 0) {
        try {
          final res = await _httpRequest(
            'POST',
            '$apiBaseUrl/api/pos/backoffice/purchases/$targetId/return',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({'reason': reason}),
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous.';
        }
        if (res.statusCode == 409) {
          return 'Un retour/annulation a déjà été émis pour cette réception.';
        }
        if (res.statusCode >= 400) {
          return 'Erreur serveur (HTTP ${res.statusCode})';
        }
        if (res.statusCode >= 200 && res.statusCode < 300) {
          reverseMarketStockForReturn();
          await fetchBackOfficeData();
          logAuditEvent(
            action: 'RETOUR_FOURNISSEUR',
            ticketNumber: srcPurchase?.docNumber ?? 'ACH-$purchaseId',
            comment: 'Retour / Annulation fournisseur · $reason',
          );
          return null;
        }
      } catch (_) {
        // Hors-ligne : retour local + synchro LAN
      }
      }
    }
    if (idx >= 0) {
      final src = restoPurchases[idx];
      // Deduct returned stock locally
      for (final l in src.items) {
        final iIdx = ingredients.indexWhere(
            (g) => g.id == l.ingredientId || g.sku == l.ingredientId);
        if (iIdx >= 0) {
          final curIng = ingredients[iIdx];
          ingredients[iIdx] = curIng.copyWith(
            currentStock:
                (curIng.currentStock - l.qty).clamp(0.0, double.infinity),
          );
        }
      }
      reverseMarketStockForReturn();
      final retNum = nextSequentialPurchaseDocNumber('RET');
      final today = DateTime.now().toIso8601String().substring(0, 10);
      restoPurchases[idx] = RestoPurchase(
        id: src.id,
        supplierId: src.supplierId,
        supplierName: src.supplierName,
        docNumber: src.docNumber,
        docDate: src.docDate,
        status: 'RETURNED',
        subtotalHtMru: src.subtotalHtMru,
        tvaMru: src.tvaMru,
        totalTtcMru: src.totalTtcMru,
        paidMru: src.paidMru,
        payMethod: src.payMethod,
        notes: '${src.notes.isNotEmpty ? '${src.notes} · ' : ''}[Retour → $retNum]',
        items: src.items,
      );
      restoPurchases.insert(
        0,
        RestoPurchase(
          id: -(DateTime.now().millisecondsSinceEpoch % 100000000),
          supplierId: src.supplierId,
          supplierName: src.supplierName,
          docNumber: retNum,
          docDate: today,
          status: 'RETURNED',
          subtotalHtMru: -src.subtotalHtMru.abs(),
          tvaMru: -src.tvaMru.abs(),
          totalTtcMru: -src.totalTtcMru.abs(),
          paidMru: -src.paidMru.abs(),
          payMethod: src.payMethod,
          notes: 'Retour/Annulation sur ${src.docNumber} · $reason',
          items: src.items,
        ),
      );
      logAuditEvent(
        action: 'RETOUR_FOURNISSEUR',
        ticketNumber: retNum,
        comment: 'Retour sur ${src.docNumber} · $reason',
      );
      _saveBackOfficeLedgers();
      unawaited(pushLanRelayState());
      notifyListeners();
    }
    return null;
  }

  Future<String?> deleteRestoB2bInvoice(int invoiceId) async {
    final cur = restoInvoices.where((i) => i.id == invoiceId).firstOrNull;
    final force = allowModifyValidatedInvoices;
    if (cur != null && !force) {
      final t = cur.docType.toUpperCase();
      final st = cur.status.toUpperCase();
      if (t == 'FACTURE' ||
          t == 'AVOIR' ||
          st == 'CONVERTED' ||
          st == 'CREDITED') {
        return 'Document validé/converti verrouillé : utilisez "Facture d\'Avoir" pour conserver la trace comptable.';
      }
    }
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'DELETE',
          '$apiBaseUrl/api/pos/backoffice/invoices/$invoiceId${force ? '?force=1' : ''}',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
        }
        if (res.statusCode == 403) {
          return 'Document validé/converti verrouillé : utilisez "Facture d\'Avoir".';
        }
        if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
        if (res.statusCode >= 200 && res.statusCode < 300) {
          if (cur != null && cur.isBl && !cur.isConverted && !cur.isCredited) {
            _applyB2bStockRestoration(
              refDoc: 'DEL-${cur.docNumber}',
              sourceDocNumber: cur.docNumber,
              clientName: cur.clientName,
              items: cur.items,
              reason: 'Suppression BL ${cur.docNumber}',
            );
          }
          await fetchBackOfficeData();
          if (cur != null && !cur.isDevis) {
            _syncClientCachedBalanceFromLedger(cur.clientName,
                clientPhone: cur.clientPhone);
          }
          unawaited(pushLanRelayState());
          return null;
        }
      } catch (_) {
        // Hors-ligne : suppression locale + synchro LAN
      }
    }
    if (cur != null && cur.isBl && !cur.isConverted && !cur.isCredited) {
      _applyB2bStockRestoration(
        refDoc: 'DEL-${cur.docNumber}',
        sourceDocNumber: cur.docNumber,
        clientName: cur.clientName,
        items: cur.items,
        reason: 'Suppression BL ${cur.docNumber}',
      );
    }
    restoInvoices.removeWhere((i) => i.id == invoiceId);
    if (cur != null && !cur.isDevis) {
      _syncClientCachedBalanceFromLedger(cur.clientName,
          clientPhone: cur.clientPhone);
    }
    _saveBackOfficeLedgers();
    unawaited(pushLanRelayState());
    notifyListeners();
    return null;
  }

  Future<String?> saveRecipeBomLine({
    required String productId,
    required String ingredientId,
    required double qtyPerUnit,
    String conditionChannel = 'ALL',
  }) async {
    if (qtyPerUnit <= 0) return 'Quantité invalide.';
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/backoffice/recipes',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'productId': productId,
            'ingredientId': ingredientId,
            'qtyPerUnit': qtyPerUnit,
            'conditionChannel': conditionChannel,
          }),
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
        }
        if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
        await fetchCloudCatalog();
        return null;
      } catch (_) {
        return 'Serveur injoignable.';
      }
    }
    recipesBom.add(
      RecipeBomLine(
        id: 'bom-${DateTime.now().millisecondsSinceEpoch % 100000}',
        productId: productId,
        ingredientId: ingredientId,
        qtyPerUnit: qtyPerUnit,
        conditionChannel: conditionChannel,
      ),
    );
    notifyListeners();
    return null;
  }

  Future<String?> deleteRecipeBomLine(String id) async {
    recipesBom.removeWhere((r) => r.id == id);
    notifyListeners();
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        await _httpRequest(
          'DELETE',
          '$apiBaseUrl/api/pos/backoffice/recipes/${Uri.encodeComponent(id)}',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
        await fetchCloudCatalog();
      } catch (_) {}
    }
    return null;
  }

  Future<String?> updateRecipeBomLine({
    required String oldLineId,
    required String productId,
    required String ingredientId,
    required double qtyPerUnit,
    String conditionChannel = 'ALL',
  }) async {
    if (qtyPerUnit <= 0) return 'Quantité invalide.';
    await deleteRecipeBomLine(oldLineId);
    return saveRecipeBomLine(
      productId: productId,
      ingredientId: ingredientId,
      qtyPerUnit: qtyPerUnit,
      conditionChannel: conditionChannel,
    );
  }

  void saveRecipeTechSheet({
    required String productId,
    required String steps,
    required List<String> allergens,
    int prepMinutes = 15,
    int portions = 1,
    String notes = '',
  }) {
    recipeTechSheets[productId] = {
      'steps': steps.trim(),
      'allergens': allergens,
      'prepMinutes': prepMinutes < 1 ? 1 : prepMinutes,
      'portions': portions < 1 ? 1 : portions,
      'notes': notes.trim(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _saveToStorage();
    notifyListeners();
  }

  double computeSubRecipeUnitCost(Map<String, dynamic> sub) {
    final yieldQty = ((sub['yieldQty'] as num?)?.toDouble() ?? 1.0);
    final safeYield = yieldQty <= 0 ? 1.0 : yieldQty;
    final rawLines = (sub['lines'] as List?) ?? const [];
    double total = 0;
    for (final l in rawLines) {
      if (l is! Map) continue;
      final ingId = '${l['ingredientId'] ?? ''}';
      final qty = ((l['qtyPerBatch'] as num?)?.toDouble() ?? 0.0);
      final ing = ingredients.where((i) => i.id == ingId || i.sku == ingId).firstOrNull;
      if (ing != null) {
        total += qty * ing.pmpCostMru;
      }
    }
    return total / safeYield;
  }

  void saveSubRecipe({
    String? id,
    required String name,
    required double yieldQty,
    required String yieldUnit,
    required List<Map<String, dynamic>> lines,
    String notes = '',
  }) {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return;
    final safeYield = yieldQty <= 0 ? 1.0 : yieldQty;
    final subId = (id != null && id.isNotEmpty)
        ? id
        : 'sub-${DateTime.now().millisecondsSinceEpoch % 1000000}';
    final linkedIngId = 'ing-$subId';
    final subObj = <String, dynamic>{
      'id': subId,
      'name': cleanName,
      'yieldQty': safeYield,
      'yieldUnit': yieldUnit,
      'ingredientId': linkedIngId,
      'lines': lines,
      'notes': notes.trim(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    final unitPmp = computeSubRecipeUnitCost(subObj);
    subObj['computedUnitPmp'] = unitPmp;

    final idx = subRecipes.indexWhere((s) => s['id'] == subId);
    if (idx >= 0) {
      subRecipes[idx] = subObj;
    } else {
      subRecipes.insert(0, subObj);
    }

    // Automatically sync as a reusable Ingredient so any dish BOM can use this sub-recipe!
    final ingIdx = ingredients.indexWhere((i) => i.id == linkedIngId);
    final ingLabel = '[Sous-recette] $cleanName';
    if (ingIdx >= 0) {
      final cur = ingredients[ingIdx];
      ingredients[ingIdx] = Ingredient(
        id: cur.id,
        sku: cur.sku,
        nameFr: ingLabel,
        nameAr: ingLabel,
        unit: yieldUnit,
        currentStock: cur.currentStock,
        minStock: cur.minStock,
        pmpCostMru: unitPmp,
      );
    } else {
      ingredients.add(
        Ingredient(
          id: linkedIngId,
          sku: 'SUB-${subId.substring(subId.length > 4 ? subId.length - 4 : 0)}',
          nameFr: ingLabel,
          nameAr: ingLabel,
          unit: yieldUnit,
          currentStock: safeYield,
          minStock: 0.5,
          pmpCostMru: unitPmp,
        ),
      );
    }
    _saveToStorage();
    notifyListeners();
  }

  void deleteSubRecipe(String id) {
    subRecipes.removeWhere((s) => s['id'] == id);
    ingredients.removeWhere((i) => i.id == 'ing-$id');
    _saveToStorage();
    notifyListeners();
  }

  void setStockValuationMode(String mode) {
    if (mode != 'PMP' && mode != 'LAST_PURCHASE') return;
    stockValuationMode = mode;
    _saveToStorage();
    notifyListeners();
  }

  double lastPurchaseCostOf(Ingredient ing) {
    final explicit = lastPurchasePriceByIngId[ing.id];
    if (explicit != null && explicit > 0) return explicit;
    // Derive from most recent supplier purchase line matching this ingredient
    for (final pur in restoPurchases) {
      for (final line in pur.items) {
        if ((line.ingredientId.isNotEmpty && line.ingredientId == ing.id) ||
            line.name.trim().toLowerCase() == ing.nameFr.trim().toLowerCase()) {
          if (line.unitCostMru > 0) return line.unitCostMru;
        }
      }
    }
    return ing.pmpCostMru;
  }

  /// Returns the effective unit cost of an ingredient according to the user's
  /// selected valuation method: PMP (Prix Moyen Pondéré) or LAST_PURCHASE (Dernier Prix d'Achat).
  double effectiveIngredientCost(Ingredient ing) {
    if (stockValuationMode == 'LAST_PURCHASE') {
      return lastPurchaseCostOf(ing);
    }
    return ing.pmpCostMru;
  }

  String get stockValuationShortLabel =>
      stockValuationMode == 'LAST_PURCHASE' ? 'Dernier Achat' : 'PMP';

  void setPrintBridgeSettings({String? url, bool? silentDirect}) {
    if (url != null && url.trim().isNotEmpty) {
      printBridgeUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    }
    if (silentDirect != null) {
      silentDirectPrintEnabled = silentDirect;
    }
    _savePrinterConfigDedicated();
    _saveToStorage();
    notifyListeners();
  }

  void updateStationPrinter(String stationKey, Map<String, dynamic> patch) {
    final cur = stationPrinters[stationKey] ?? <String, dynamic>{};
    stationPrinters[stationKey] = {...cur, ...patch};
    _savePrinterConfigDedicated();
    _saveToStorage();
    notifyListeners();
  }

  static const Set<String> builtInPrinterKeys = {
    'CAISSE',
    'KITCHEN',
    'GRILL',
    'BAR',
    'KIOSK',
  };

  /// Adds a new custom preparation printer (e.g. Pizza, Fast-Food, Pâtisserie, Sushi, Jus...).
  /// Restaurants can add 10, 12, 15+ prep printers freely.
  String addCustomPrepPrinter({
    required String name,
    String type = 'network',
    String target = '',
    int port = 9100,
  }) {
    final cleanName = name.trim();
    final slug = cleanName
        .toUpperCase()
        .replaceAll(RegExp(r'[ÀÁÂÃÄÅ]'), 'A')
        .replaceAll(RegExp(r'[ÈÉÊË]'), 'E')
        .replaceAll(RegExp(r'[ÌÍÎÏ]'), 'I')
        .replaceAll(RegExp(r'[ÒÓÔÕÖ]'), 'O')
        .replaceAll(RegExp(r'[ÙÚÛÜ]'), 'U')
        .replaceAll(RegExp(r'[Ç]'), 'C')
        .replaceAll(RegExp(r'[^A-Z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    String key = slug.isEmpty
        ? 'PREP_${DateTime.now().millisecondsSinceEpoch % 10000}'
        : slug;
    int suffix = 2;
    while (stationPrinters.containsKey(key)) {
      key = '${slug}_$suffix';
      suffix++;
    }
    stationPrinters[key] = {
      'label': cleanName.isEmpty ? key : cleanName,
      'enabled': true,
      'type': type,
      'target': target.trim(),
      'port': port,
      'paperWidth': 80,
      'autoCut': true,
      'openDrawer': false,
      'buzzer': true,
      'copies': 1,
      'isCustom': true,
    };
    _savePrinterConfigDedicated();
    _saveToStorage();
    notifyListeners();
    return key;
  }

  void deleteCustomPrepPrinter(String stationKey) {
    if (builtInPrinterKeys.contains(stationKey)) return;
    stationPrinters.remove(stationKey);
    _savePrinterConfigDedicated();
    _saveToStorage();
    notifyListeners();
  }

  /// Dynamic list of preparation stations / printers for the Article creation screen.
  List<({String key, String label})> get availableKitchenStations {
    final out = <({String key, String label})>[];
    final seen = <String>{};
    void addIfMissing(String k, String label) {
      final uk = k.toUpperCase();
      if (seen.add(uk)) out.add((key: uk, label: label));
    }

    // 1. All configured prep printers (built-in + custom added by restaurant)
    for (final entry in stationPrinters.entries) {
      if (entry.key == 'CAISSE' || entry.key == 'KIOSK') continue;
      addIfMissing(entry.key, '${entry.value['label'] ?? entry.key}');
    }
    // 2. Classic defaults so existing articles keep working cleanly
    addIfMissing('PASTRY', 'Pâtisserie');
    addIfMissing('PIZZA', 'Pizza');
    addIfMissing('FASTFOOD', 'Fast-Food / Snack');
    addIfMissing('POULET', 'Poulet');
    addIfMissing('SNACK', 'Snack');
    addIfMissing('TRADITIONAL', 'Traditionnel');
    return out;
  }

  /// Splits order items by their assigned kitchenStation (prep printer) and sends
  /// each station's items directly to its configured ESC/POS printer (ZERO preview).
  /// Returns printed count and any disconnected/unreachable printer errors.
  Future<({int printedCount, List<String> errors})> dispatchKitchenTicketsSilently(
    PosOrder order, {
    List<OrderItem>? onlyItems,
  }) async {
    if (!silentDirectPrintEnabled) {
      return (printedCount: 0, errors: const <String>[]);
    }
    final items = (onlyItems ?? order.items).where((i) => i.quantity > 0).toList();
    if (items.isEmpty) {
      return (printedCount: 0, errors: const <String>[]);
    }

    final grouped = <String, List<OrderItem>>{};
    bool isStationEnabled(String stKey) {
      final cfg = stationPrinters[stKey];
      return cfg != null &&
          cfg['enabled'] == true &&
          '${cfg['target'] ?? ''}'.trim().isNotEmpty;
    }

    String resolveModifierStation(SelectedModifier mod, String fallbackStation) {
      final direct = mod.kitchenStation.trim().toUpperCase();
      if (direct.isNotEmpty) return direct;
      if (mod.linkedMenuItemId.isNotEmpty) {
        final linked = menuItems.cast<MenuItem?>().firstWhere(
              (m) => m?.id == mod.linkedMenuItemId,
              orElse: () => null,
            );
        if (linked != null && linked.kitchenStation.trim().isNotEmpty) {
          return linked.kitchenStation.trim().toUpperCase();
        }
      }
      return fallbackStation;
    }

    for (final line in items) {
      final rawStation = line.item.kitchenStation.trim().toUpperCase();
      final baseStation = rawStation.isEmpty ? 'KITCHEN' : rawStation;

      // Multi-station Combo splitting: if a Combo (or item with routed modifiers)
      // contains components belonging to different prep stations (e.g. Grill + Bar),
      // route each component strictly to its own station printer!
      final componentStations = <String, List<SelectedModifier>>{};
      if (line.item.isCombo && line.selectedModifiers.isNotEmpty) {
        for (final mod in line.selectedModifiers) {
          final st = resolveModifierStation(mod, baseStation);
          componentStations.putIfAbsent(st, () => <SelectedModifier>[]).add(mod);
        }
      }

      if (componentStations.length > 1) {
        for (final stEntry in componentStations.entries) {
          if (!isStationEnabled(stEntry.key)) continue;
          final subName =
              '[${line.item.nameFr}] ${stEntry.value.map((m) => m.nameFr).join(' + ')}';
          grouped.putIfAbsent(stEntry.key, () => <OrderItem>[]).add(
                OrderItem(
                  lineId: '${line.lineId}-${stEntry.key}',
                  item: line.item.copyWith(
                    nameFr: subName,
                    kitchenStation: stEntry.key,
                  ),
                  quantity: line.quantity,
                  kitchenNote: line.kitchenNote,
                  isTakeaway: line.isTakeaway,
                ),
              );
        }
        continue;
      }

      // STRICT per-station routing: an item ONLY prints on its own assigned prep printer,
      // and ONLY if that exact printer is enabled and configured. Never divert BAR/PIZZA onto KITCHEN!
      if (!isStationEnabled(baseStation)) continue;
      grouped.putIfAbsent(baseStation, () => <OrderItem>[]).add(line);
    }

    int printedCount = 0;
    final errors = <String>[];
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');

    for (final entry in grouped.entries) {
      final stKey = entry.key;
      final stLabel = '${stationPrinters[stKey]?['label'] ?? stKey}';
      final sb = StringBuffer();
      sb.writeln('--- BON ${stLabel.toUpperCase()} | #${order.ticketNumber} | $hh:$mm ---');
      final metaParts = <String>[
        order.serviceMode.label('fr'),
        if ((order.tableCode ?? '').trim().isNotEmpty) 'TABLE ${order.tableCode}',
        if ((order.customerName ?? '').trim().isNotEmpty) order.customerName!.trim(),
        if ((order.serverName ?? '').trim().isNotEmpty) 'Srv:${order.serverName!.trim()}',
      ];
      sb.writeln(metaParts.join(' · '));
      sb.writeln('----------------------------------------');
      for (final l in entry.value) {
        final frName = l.item.nameFr.trim();
        final arName = l.item.nameAr.trim();
        if (ticketLanguageMode == 'AR' && arName.isNotEmpty) {
          sb.writeln('${l.quantity}x $arName');
        } else {
          sb.writeln('${l.quantity}x ${frName.toUpperCase()}');
          if (ticketLanguageMode != 'FR' &&
              arName.isNotEmpty &&
              arName.toLowerCase() != frName.toLowerCase()) {
            sb.writeln('  $arName');
          }
        }
        if (l.selectedModifiers.isNotEmpty) {
          sb.writeln('  + ${l.selectedModifiers.map((m) => m.nameFr).join(', ')}');
        }
        final cleanNote = (l.kitchenNote ?? '').trim();
        if (cleanNote.isNotEmpty &&
            cleanNote.toLowerCase() != l.item.nameFr.trim().toLowerCase()) {
          sb.writeln('  ! $cleanNote');
        }
      }
      if ((order.orderComment ?? '').trim().isNotEmpty) {
        sb.writeln('NOTE: ${order.orderComment!.trim()}');
      }
      sb.writeln('----------------------------------------');

      final err = await sendDirectPrintJob(
        stationKey: stKey,
        text: sb.toString(),
        isKitchen: true,
      );
      if (err == null) {
        printedCount++;
      } else {
        errors.add('$stLabel : $err');
      }
    }
    return (printedCount: printedCount, errors: errors);
  }

  void setShowReduceFullscreenButton(bool enabled) {
    showReduceFullscreenButton = enabled;
    _savePrinterConfigDedicated();
    notifyListeners();
  }

  void setKdsScreensEnabled(bool enabled) {
    kdsScreensEnabled = enabled;
    _savePrinterConfigDedicated();
    notifyListeners();
  }

  void setCustomerCallScreenEnabled(bool enabled) {
    customerCallScreenEnabled = enabled;
    _savePrinterConfigDedicated();
    notifyListeners();
  }

  void setTicketLanguageMode(String mode) {
    final norm = mode.trim().toUpperCase();
    if (norm != 'FR' && norm != 'AR' && norm != 'BILINGUAL') return;
    ticketLanguageMode = norm;
    _savePrinterConfigDedicated();
    notifyListeners();
  }

  /// Seuls le Propriétaire, l'Admin Site et le Gérant peuvent activer/désactiver le mode "Ticket Caisse OFF" (paramètre sensible).
  bool get canToggleReceiptTicketOff =>
      currentStaff?.role == PosRole.owner ||
      currentStaff?.role == PosRole.adminSite ||
      currentStaff?.role == PosRole.manager;

  String? setReceiptTicketOff(bool off) {
    if (!canToggleReceiptTicketOff) {
      return 'Accès refusé : seul un Administrateur ou Gérant peut modifier le mode Ticket OFF.';
    }
    receiptTicketOff = off;
    _savePrinterConfigDedicated();
    notifyListeners();
    return null;
  }

  /// Updates merchant QR image & account number for a Mauritanian wallet (Bankily, Masrivi, Sedad, etc.)
  /// and persists it both to localStorage and to the Windows PC disk via Print Bridge.
  void updateWalletMerchantQr(
    String walletCode, {
    String? accountNumber,
    String? accountHolder,
    String? qrImageDataUrl,
    bool clearQrImage = false,
  }) {
    final key = walletCode.trim().toUpperCase();
    if (key.isEmpty) return;
    final cur = Map<String, String>.from(walletMerchantQr[key] ?? const {});
    if (accountNumber != null) cur['accountNumber'] = accountNumber.trim();
    if (accountHolder != null) cur['accountHolder'] = accountHolder.trim();
    if (clearQrImage) {
      cur.remove('qrImageDataUrl');
    } else if (qrImageDataUrl != null) {
      cur['qrImageDataUrl'] = qrImageDataUrl;
    }
    walletMerchantQr[key] = cur;
    _savePrinterConfigDedicated();
    // Sync to Cloud so online QR Menu (Livraison / Emporter / Table QR) displays this exact merchant number & QR!
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      _httpRequest(
        'PATCH',
        '$apiBaseUrl/api/pos/tenant-profile',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $cloudJwtToken',
        },
        body: jsonEncode({'walletMerchantQr': walletMerchantQr}),
      ).catchError((_) => const HttpBridgeResponse(0, ''));
    }
    notifyListeners();
  }

  void openCustomerDisplay() {
    openCustomerDisplayWindow();
    broadcastCustomerDisplayCart();
  }

  void broadcastCustomerDisplayCart() {
    _cfdShowingWalletQr = false;
    final order = activeOrder;
    if (order == null || order.items.isEmpty) {
      final promos = <Map<String, dynamic>>[];
      if (market.enableVitrineCustomerDisplay) {
        for (final pr in market.promotions.where((p) => p.isActiveNow()).take(4)) {
          promos.add({
            'tag': pr.type == 'BUY_X_GET_Y'
                ? 'OFFRE ${pr.buyQty}+${pr.freeQty}'
                : (pr.type == 'PERCENT_OFF'
                    ? 'PROMO -${pr.discountPercent.toStringAsFixed(0)} %'
                    : 'PRIX CHOC'),
            'title': pr.name,
            'price': pr.fixedUnitPriceMru > 0
                ? '${pr.fixedUnitPriceMru.toStringAsFixed(0)} MRU'
                : 'Offre Spéciale',
          });
        }
        if (promos.isEmpty && market.articles.isNotEmpty) {
          for (final a in market.articles.take(4)) {
            promos.add({
              'tag': 'SÉLECTION DU JOUR',
              'title': a.nameFr,
              'price': '${a.retailPriceMru.toStringAsFixed(0)} MRU',
            });
          }
        } else if (promos.isEmpty && menuItems.isNotEmpty) {
          for (final it in menuItems.where((i) => i.available).take(4)) {
            promos.add({
              'tag': 'SPÉCIALITÉ MAISON',
              'title': it.nameFr,
              'price': '${it.priceMru.toStringAsFixed(0)} MRU',
            });
          }
        }
      }
      String qrSvg = '';
      try {
        qrSvg = QrCodeEncoder.encode(qrMenuUrl())
            .toSvg(pixelSize: 160, quietZone: 3);
      } catch (_) {}
      publishCustomerDisplayState({
        'mode': 'idle',
        'restaurantName': tenantName,
        'phone': storePhone,
        'tagline': market.brandedLoginTagline.isNotEmpty
            ? market.brandedLoginTagline
            : storeAddress,
        'vitrineEnabled': market.enableVitrineCustomerDisplay,
        'vitrinePromos': promos,
        'qrSvg': qrSvg,
      });
      return;
    }
    publishCustomerDisplayState({
      'mode': 'cart',
      'restaurantName': tenantName,
      'totalMru': order.netTotal,
      'items': order.items
          .map((l) => {
                'qty': l.quantity,
                'name': l.item.nameFr,
                'total': l.lineTotal,
              })
          .toList(),
    });
  }

  void broadcastCustomerDisplayWalletQr({
    required String walletCode,
    required String walletLabel,
    required double amountMru,
  }) {
    _cfdShowingWalletQr = true;
    final key = walletCode.trim().toUpperCase();
    final cfg = walletMerchantQr[key] ?? const <String, String>{};
    final img = (cfg['qrImageDataUrl'] ?? '').trim();
    final accNum = (cfg['accountNumber'] ?? '').trim();
    final accHolder = (cfg['accountHolder'] ?? '').trim();
    String fallbackSvg = '';
    if (img.isEmpty && accNum.isNotEmpty) {
      try {
        fallbackSvg = QrCodeEncoder.encode(accNum).toSvg(pixelSize: 320);
      } catch (_) {}
    }
    publishCustomerDisplayState({
      'mode': 'wallet_qr',
      'restaurantName': tenantName,
      'walletCode': key,
      'walletLabel': walletLabel,
      'amountMru': amountMru,
      'accountNumber': accNum,
      'accountHolder': accHolder.isNotEmpty ? accHolder : tenantName,
      'qrImageDataUrl': img,
      'fallbackQrSvg': fallbackSvg,
    });
  }

  void broadcastCustomerDisplayPaid({
    required double totalMru,
    double changeDueMru = 0,
  }) {
    _cfdShowingWalletQr = false;
    _lastCfdCartSignature = 'empty';
    publishCustomerDisplayState({
      'mode': 'paid',
      'restaurantName': tenantName,
      'totalMru': totalMru,
      'changeDueMru': changeDueMru,
    });
  }

  // --- Multi-Postes: per-terminal catalog visibility (local to each POS PC) ---

  List<MenuCategory> get visibleCategoriesForTerminal => categories
      .where((c) => !hiddenCategoryIdsOnTerminal.contains(c.id))
      .toList(growable: false);

  bool isMenuItemVisibleOnTerminal(MenuItem m) =>
      !hiddenCategoryIdsOnTerminal.contains(m.categoryId) &&
      !hiddenMenuItemIdsOnTerminal.contains(m.id);

  void setPosTerminalName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    posTerminalName = clean;
    _savePrinterConfigDedicated();
    notifyListeners();
  }

  void toggleCategoryVisibleOnTerminal(String catId, bool visible) {
    if (visible) {
      hiddenCategoryIdsOnTerminal.remove(catId);
    } else {
      hiddenCategoryIdsOnTerminal.add(catId);
    }
    _savePrinterConfigDedicated();
    notifyListeners();
  }

  void toggleMenuItemVisibleOnTerminal(String itemId, bool visible) {
    if (visible) {
      hiddenMenuItemIdsOnTerminal.remove(itemId);
    } else {
      hiddenMenuItemIdsOnTerminal.add(itemId);
    }
    _savePrinterConfigDedicated();
    notifyListeners();
  }

  void resetTerminalCatalogFilter() {
    hiddenCategoryIdsOnTerminal.clear();
    hiddenMenuItemIdsOnTerminal.clear();
    _savePrinterConfigDedicated();
    notifyListeners();
  }

  // --- Comptes Clients (Débit/Crédit) & Scan Carte Code-Barres / Magnétique ---

  /// Prochaine référence comptable Client selon le Plan Comptable (Classe 4 : 411001, 411002…).
  String get nextCustomerAccountRef {
    int maxSeq = 0;
    for (final c in karniCustomers) {
      final m = RegExp(r'^411(\d+)$').firstMatch(c.accountRef.trim());
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxSeq) maxSeq = n;
      }
    }
    final next = (maxSeq > 0 ? maxSeq : karniCustomers.length) + 1;
    return '411${next.toString().padLeft(3, '0')}';
  }

  KarniCustomer? findCustomerByCardOrQuery(String raw) {
    final q = raw.trim().toLowerCase();
    if (q.isEmpty) return null;
    for (final c in karniCustomers) {
      if ((c.cardCode.isNotEmpty && c.cardCode.trim().toLowerCase() == q) ||
          (c.accountRef.isNotEmpty && c.accountRef.trim().toLowerCase() == q)) {
        return c;
      }
    }
    for (final c in karniCustomers) {
      if (c.phone.replaceAll(' ', '').toLowerCase() == q.replaceAll(' ', '')) {
        return c;
      }
    }
    for (final c in karniCustomers) {
      if (c.name.toLowerCase().contains(q) ||
          c.phone.toLowerCase().contains(q) ||
          c.cardCode.toLowerCase().contains(q) ||
          c.accountRef.toLowerCase().contains(q)) {
        return c;
      }
    }
    return null;
  }

  void updateKarniCustomerCardCode(String customerId, String cardCode) {
    final idx = karniCustomers.indexWhere((c) => c.id == customerId);
    if (idx == -1) return;
    karniCustomers[idx] = karniCustomers[idx].copyWith(
      cardCode: cardCode.trim(),
      lastActivity: DateTime.now(),
    );
    _saveKarniCustomers();
    _syncKarniCustomerToCloud(karniCustomers[idx]);
    notifyListeners();
  }

  KarniCustomer addQuickKarniCustomer({
    required String name,
    String phone = '',
    String cardCode = '',
    String accountRef = '',
    String accountType = 'POSTPAID',
    double prepaidBalanceMru = 0,
    int paymentTermDays = 30,
    double creditLimitMru = 50000,
    double balanceDueMru = 0,
  }) {
    final now = DateTime.now();
    final ref = accountRef.trim().isNotEmpty
        ? accountRef.trim()
        : nextCustomerAccountRef;
    final created = KarniCustomer(
      id: 'karni-${now.microsecondsSinceEpoch}-${karniCustomers.length}',
      accountRef: ref,
      name: name.trim(),
      phone: phone.trim(),
      cardCode: cardCode.trim(),
      accountType: accountType.toUpperCase() == 'PREPAID' ? 'PREPAID' : 'POSTPAID',
      prepaidBalanceMru: prepaidBalanceMru.clamp(0.0, 1e12),
      paymentTermDays: paymentTermDays.clamp(0, 365),
      creditLimitMru: creditLimitMru,
      balanceDueMru: balanceDueMru.clamp(0.0, 1e12),
      lastActivity: now,
    );
    karniCustomers.insert(0, created);
    final openingNetDue = created.balanceDueMru - created.prepaidBalanceMru;
    if (openingNetDue.abs() > 0.01) {
      thirdPartySettlements.insert(
        0,
        ThirdPartySettlement(
          id: 'OPEN-C-${now.millisecondsSinceEpoch % 100000}',
          tierType: 'CLIENT_411',
          tierRef: created.accountRef.isNotEmpty ? created.accountRef : '411',
          tierName: created.name,
          amountMru: openingNetDue,
          paymentMethod: 'Solde d\'ouverture',
          source: 'ADJUSTMENT',
          staffName: _currentStaff?.name ?? 'Gérant',
          note: 'Solde initial à l\'ouverture',
          createdAt: now,
        ),
      );
      _saveThirdPartySettlements();
    }
    _saveKarniCustomers();
    _syncKarniCustomerToCloud(created);
    notifyListeners();
    return created;
  }

  /// Mass-import helper (CSV/Excel migration) preserving initial balance (411) & prepaid credit.
  ({bool created, KarniCustomer customer}) upsertImportedKarniCustomer({
    required String name,
    String phone = '',
    String accountRef = '',
    String cardCode = '',
    String accountType = 'POSTPAID',
    double balanceDueMru = 0,
    double prepaidBalanceMru = 0,
    double creditLimitMru = 50000,
    int paymentTermDays = 30,
  }) {
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final cleanRef = accountRef.trim();
    final now = DateTime.now();

    final idx = karniCustomers.indexWhere((c) =>
        (cleanRef.isNotEmpty &&
            c.accountRef.toLowerCase() == cleanRef.toLowerCase()) ||
        (cleanPhone.isNotEmpty && c.phone.trim() == cleanPhone) ||
        c.name.toLowerCase() == cleanName.toLowerCase());

    if (idx != -1) {
      final cur = karniCustomers[idx];
      final updated = KarniCustomer(
        id: cur.id,
        accountRef: cleanRef.isNotEmpty ? cleanRef : cur.accountRef,
        name: cleanName,
        phone: cleanPhone.isNotEmpty ? cleanPhone : cur.phone,
        cardCode: cardCode.trim().isNotEmpty ? cardCode.trim() : cur.cardCode,
        accountType:
            accountType.toUpperCase() == 'PREPAID' ? 'PREPAID' : 'POSTPAID',
        prepaidBalanceMru: prepaidBalanceMru.clamp(0.0, 1e12),
        paymentTermDays: paymentTermDays.clamp(0, 365),
        creditLimitMru:
            creditLimitMru > 0 ? creditLimitMru : cur.creditLimitMru,
        balanceDueMru: balanceDueMru.clamp(0.0, 1e12),
        lastActivity: now,
        linkedEmployeeId: cur.linkedEmployeeId,
      );
      karniCustomers[idx] = updated;
      _saveKarniCustomers();
      _syncKarniCustomerToCloud(updated);
      notifyListeners();
      return (created: false, customer: updated);
    }

    final created = KarniCustomer(
      id: 'karni-imp-${now.microsecondsSinceEpoch}-${karniCustomers.length}',
      accountRef: cleanRef.isNotEmpty ? cleanRef : nextCustomerAccountRef,
      name: cleanName,
      phone: cleanPhone,
      cardCode: cardCode.trim(),
      accountType:
          accountType.toUpperCase() == 'PREPAID' ? 'PREPAID' : 'POSTPAID',
      prepaidBalanceMru: prepaidBalanceMru.clamp(0.0, 1e12),
      paymentTermDays: paymentTermDays.clamp(0, 365),
      creditLimitMru: creditLimitMru > 0 ? creditLimitMru : 50000,
      balanceDueMru: balanceDueMru.clamp(0.0, 1e12),
      lastActivity: now,
    );
    karniCustomers.insert(0, created);
    _saveKarniCustomers();
    _syncKarniCustomerToCloud(created);
    notifyListeners();
    return (created: true, customer: created);
  }

  /// Mass-import helper for Suppliers (401) from CSV/Excel.
  ({bool created, RestoSupplier supplier}) upsertImportedSupplier({
    required String name,
    String phone = '',
    String category = '',
    String nif = '',
    String address = '',
    String notes = '',
  }) {
    final cleanName = name.trim();
    final idx = restoSuppliers
        .indexWhere((s) => s.name.toLowerCase() == cleanName.toLowerCase());
    if (idx != -1) {
      final cur = restoSuppliers[idx];
      final updated = RestoSupplier(
        id: cur.id,
        name: cleanName,
        phone: phone.trim().isNotEmpty ? phone.trim() : cur.phone,
        category: category.trim().isNotEmpty ? category.trim() : cur.category,
        nif: nif.trim().isNotEmpty ? nif.trim() : cur.nif,
        address: address.trim().isNotEmpty ? address.trim() : cur.address,
        notes: notes.trim().isNotEmpty ? notes.trim() : cur.notes,
      );
      restoSuppliers[idx] = updated;
      _saveRestoSuppliers();
      notifyListeners();
      return (created: false, supplier: updated);
    }
    final created = RestoSupplier(
      id: (DateTime.now().microsecondsSinceEpoch % 1000000) +
          restoSuppliers.length +
          1,
      name: cleanName,
      phone: phone.trim(),
      category: category.trim(),
      nif: nif.trim(),
      address: address.trim(),
      notes: notes.trim(),
    );
    restoSuppliers.insert(0, created);
    _saveRestoSuppliers();
    notifyListeners();
    return (created: true, supplier: created);
  }

  void rechargePrepaidCustomer(String customerId, double depositMru) {
    if (depositMru <= 0) return;
    final idx = karniCustomers.indexWhere((c) => c.id == customerId);
    if (idx == -1) return;
    final cur = karniCustomers[idx];
    karniCustomers[idx] = cur.copyWith(
      accountType: 'PREPAID',
      prepaidBalanceMru: cur.prepaidBalanceMru + depositMru,
      lastActivity: DateTime.now(),
    );
    _saveKarniCustomers();
    _syncKarniCustomerToCloud(karniCustomers[idx]);
    logAuditEvent(
      action: 'RECHARGE_PREPAYE',
      ticketNumber: cur.cardCode.isNotEmpty ? cur.cardCode : cur.id,
      comment:
          'Recharge carte prépayée ${cur.name} : +${depositMru.toStringAsFixed(0)} MRU (Nouveau solde : ${karniCustomers[idx].prepaidBalanceMru.toStringAsFixed(0)} MRU)',
    );
    notifyListeners();
  }

  /// Débite une carte prépayée ; renvoie un message d'erreur clair si le solde est insuffisant.
  String? debitPrepaidCustomer(String customerId, double amountMru) {
    final idx = karniCustomers.indexWhere((c) => c.id == customerId);
    if (idx == -1) return 'Compte client introuvable.';
    final cur = karniCustomers[idx];
    if (cur.prepaidBalanceMru + 0.01 < amountMru) {
      return '⚠️ Solde prépayé insuffisant pour ${cur.name} (Disponible : ${cur.prepaidBalanceMru.toStringAsFixed(0)} MRU · Requis : ${amountMru.toStringAsFixed(0)} MRU). Veuillez recharger la carte.';
    }
    karniCustomers[idx] = cur.copyWith(
      prepaidBalanceMru: (cur.prepaidBalanceMru - amountMru).clamp(0.0, 1e12),
      lastActivity: DateTime.now(),
    );
    _saveKarniCustomers();
    _syncKarniCustomerToCloud(karniCustomers[idx]);
    notifyListeners();
    return null;
  }

  // --- Persistance Locale & Sync Cloud des Comptes Clients (411) & Fournisseurs (401) ---

  static const _karniCustomersStorageKey = 'fulltek_karni_customers_v1';
  static const _restoSuppliersStorageKey = 'fulltek_resto_suppliers_v1';

  String get _scopedKarniKey => tenantCode.trim().isNotEmpty
      ? '${_karniCustomersStorageKey}_${tenantCode.trim()}'
      : _karniCustomersStorageKey;

  String get _scopedSuppliersKey => tenantCode.trim().isNotEmpty
      ? '${_restoSuppliersStorageKey}_${tenantCode.trim()}'
      : _restoSuppliersStorageKey;

  void _saveKarniCustomers() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _scopedKarniKey,
        jsonEncode(karniCustomers.map((c) => c.toJson()).toList()),
      );
    } catch (_) {}
  }

  void _restoreKarniCustomers() {
    try {
      final raw = localStorageRead(_scopedKarniKey) ??
          localStorageRead(_karniCustomersStorageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      karniCustomers = list
          .whereType<Map>()
          .map((e) => KarniCustomer.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {}
  }

  void _saveRestoSuppliers() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _scopedSuppliersKey,
        jsonEncode(restoSuppliers.map((s) => s.toJson()).toList()),
      );
    } catch (_) {}
  }

  String get _scopedBackOfficeLedgersKey => tenantCode.trim().isNotEmpty
      ? 'fulltek_bo_ledgers_v1_${tenantCode.trim()}'
      : 'fulltek_bo_ledgers_v1';

  void _saveBackOfficeLedgers() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _scopedBackOfficeLedgersKey,
        jsonEncode({
          'purchases': restoPurchases.take(300).map((e) => e.toJson()).toList(),
          'expenses': restoExpenses.take(300).map((e) => e.toJson()).toList(),
          'invoices': restoInvoices.take(300).map((e) => e.toJson()).toList(),
        }),
      );
      unawaited(pushLanRelayState());
    } catch (_) {}
  }

  void _restoreBackOfficeLedgers() {
    try {
      final raw = localStorageRead(_scopedBackOfficeLedgersKey);
      if (raw == null || raw.trim().isEmpty) return;
      final map = jsonDecode(raw);
      if (map is! Map) return;
      final rawP = map['purchases'];
      if (rawP is List) {
        _mergeRestoPurchases(
          rawP
              .whereType<Map>()
              .map((e) => RestoPurchase.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
        );
      }
      final rawE = map['expenses'];
      if (rawE is List) {
        _mergeRestoExpenses(
          rawE
              .whereType<Map>()
              .map((e) => RestoExpense.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
        );
      }
      final rawI = map['invoices'];
      if (rawI is List) {
        _mergeRestoInvoices(
          rawI
              .whereType<Map>()
              .map((e) => RestoB2bInvoice.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
        );
      }
    } catch (_) {}
  }

  bool _mergeRestoPurchases(List<RestoPurchase> incoming,
      {bool preferIncoming = false}) {
    bool changed = false;
    const rank = {'UNPAID': 0, 'PARTIAL': 1, 'PAID': 2, 'RETURNED': 3};
    for (final p in incoming) {
      final key = p.docNumber.trim().toUpperCase();
      final idx = restoPurchases.indexWhere(
        (x) =>
            (key.isNotEmpty && x.docNumber.trim().toUpperCase() == key) ||
            (p.id > 0 && x.id == p.id),
      );
      if (idx == -1) {
        restoPurchases.add(p);
        changed = true;
      } else {
        final cur = restoPurchases[idx];
        final curRank = rank[cur.status.toUpperCase()] ?? 0;
        final inRank = rank[p.status.toUpperCase()] ?? 0;
        if (preferIncoming ||
            inRank > curRank ||
            p.paidMru > cur.paidMru + 0.01) {
          if (cur.status != p.status ||
              (cur.paidMru - p.paidMru).abs() > 0.01 ||
              cur.notes != p.notes ||
              cur.id != p.id) {
            restoPurchases[idx] = p;
            changed = true;
          }
        }
      }
    }
    if (changed) {
      restoPurchases.sort((a, b) {
        final d = b.docDate.compareTo(a.docDate);
        return d != 0 ? d : b.id.compareTo(a.id);
      });
    }
    return changed;
  }

  bool _mergeRestoExpenses(List<RestoExpense> incoming,
      {bool preferIncoming = false}) {
    bool changed = false;
    for (final e in incoming) {
      final idx = restoExpenses.indexWhere(
        (x) =>
            (e.id > 0 && x.id == e.id) ||
            (x.expenseDate == e.expenseDate &&
                x.label.trim().toLowerCase() == e.label.trim().toLowerCase() &&
                (x.amountMru - e.amountMru).abs() < 0.01),
      );
      if (idx == -1) {
        restoExpenses.add(e);
        changed = true;
      } else if (preferIncoming &&
          (restoExpenses[idx].amountMru != e.amountMru ||
              restoExpenses[idx].notes != e.notes ||
              restoExpenses[idx].label != e.label)) {
        restoExpenses[idx] = e;
        changed = true;
      }
    }
    if (changed) {
      restoExpenses.sort((a, b) {
        final d = b.expenseDate.compareTo(a.expenseDate);
        return d != 0 ? d : b.id.compareTo(a.id);
      });
    }
    return changed;
  }

  bool _mergeRestoInvoices(List<RestoB2bInvoice> incoming,
      {bool preferIncoming = false}) {
    bool changed = false;
    const rank = {
      'DRAFT': 0,
      'UNPAID': 1,
      'PARTIAL': 2,
      'PAID': 3,
      'CONVERTED': 4,
      'CREDITED': 5,
    };
    for (final inv in incoming) {
      final key = inv.docNumber.trim().toUpperCase();
      final idx = restoInvoices.indexWhere(
        (x) =>
            (key.isNotEmpty && x.docNumber.trim().toUpperCase() == key) ||
            (inv.id > 0 && x.id == inv.id),
      );
      if (idx == -1) {
        restoInvoices.add(inv);
        changed = true;
      } else {
        final cur = restoInvoices[idx];
        final curRank = rank[cur.status.toUpperCase()] ?? 0;
        final inRank = rank[inv.status.toUpperCase()] ?? 0;
        if (preferIncoming ||
            inRank > curRank ||
            inv.paidMru > cur.paidMru + 0.01) {
          if (cur.status != inv.status ||
              (cur.paidMru - inv.paidMru).abs() > 0.01 ||
              cur.notes != inv.notes ||
              cur.id != inv.id) {
            restoInvoices[idx] = inv;
            changed = true;
          }
        }
      }
    }
    if (changed) {
      restoInvoices.sort((a, b) {
        final d = b.docDate.compareTo(a.docDate);
        return d != 0 ? d : b.id.compareTo(a.id);
      });
    }
    // Dédoublonnage strict par docNumber (empêche toute double ligne FAC-1001 issue d'une synchro hors-ligne)
    final seenDocs = <String>{};
    final beforeLen = restoInvoices.length;
    restoInvoices.removeWhere((x) {
      final k = x.docNumber.trim().toUpperCase();
      if (k.isEmpty) return false;
      return !seenDocs.add(k);
    });
    if (restoInvoices.length != beforeLen) changed = true;
    return changed;
  }

  void _restoreRestoSuppliers() {
    try {
      final raw = localStorageRead(_scopedSuppliersKey) ??
          localStorageRead(_restoSuppliersStorageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final list = jsonDecode(raw);
        if (list is List) {
          restoSuppliers = list
              .whereType<Map>()
              .map((e) => RestoSupplier.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      }
    } catch (_) {}
    _restoreBackOfficeLedgers();
  }

  Future<String?> syncKarniCustomerNow(KarniCustomer c) =>
      _syncKarniCustomerToCloud(c);

  Future<String?> _syncKarniCustomerToCloud(KarniCustomer c) async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return 'Mode hors-ligne';
    }
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/backoffice/karni-customers',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $cloudJwtToken',
        },
        body: jsonEncode(c.toJson()),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return null;
      }
      return 'HTTP ${res.statusCode}';
    } catch (_) {
      return 'Serveur injoignable';
    }
  }

  void _mergeCloudKarniCustomers(List<KarniCustomer> cloudList) {
    final merged = List<KarniCustomer>.from(cloudList);
    for (final local in karniCustomers) {
      final matchIdx = merged.indexWhere((c) =>
          (local.accountRef.isNotEmpty &&
              c.accountRef.trim().toLowerCase() ==
                  local.accountRef.trim().toLowerCase()) ||
          (c.name.trim().toLowerCase() == local.name.trim().toLowerCase() &&
              c.phone.trim() == local.phone.trim()));
      if (matchIdx == -1) {
        merged.insert(0, local);
        Future.microtask(() => _syncKarniCustomerToCloud(local));
      } else if (local.lastActivity.isAfter(merged[matchIdx].lastActivity)) {
        merged[matchIdx] = local;
        Future.microtask(() => _syncKarniCustomerToCloud(local));
      }
    }
    karniCustomers = merged;
    _saveKarniCustomers();
  }

  void _mergeCloudSuppliers(List<RestoSupplier> cloudList) {
    final merged = List<RestoSupplier>.from(cloudList);
    for (final local in restoSuppliers) {
      final exists = merged.any((s) =>
          s.id == local.id ||
          s.name.trim().toLowerCase() == local.name.trim().toLowerCase());
      if (!exists) {
        merged.add(local);
      }
    }
    restoSuppliers = merged;
    _saveRestoSuppliers();
  }

  // --- Règlements Tiers (Clients 411 & Fournisseurs 401) · Caisse & Back-Office ---

  static const _settlementsStorageKey = 'fulltek_thirdparty_settlements_v1';
  final List<ThirdPartySettlement> thirdPartySettlements = [];

  void _saveThirdPartySettlements() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _settlementsStorageKey,
        jsonEncode(
            thirdPartySettlements.take(400).map((e) => e.toJson()).toList()),
      );
      _scheduleErpFinancialCloudSync();
      unawaited(pushLanRelayState());
    } catch (_) {}
  }

  void _restoreThirdPartySettlements() {
    try {
      final raw = localStorageRead(_settlementsStorageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      thirdPartySettlements
        ..clear()
        ..addAll(list
            .whereType<Map>()
            .map((e) => ThirdPartySettlement.fromJson(
                Map<String, dynamic>.from(e))));
    } catch (_) {}
  }

  List<ThirdPartySettlement> get _unclosedThirdPartySettlements {
    final cutoff = _effectiveXzCutoff;
    return thirdPartySettlements
        .where((s) => s.createdAt.toLocal().isAfter(cutoff))
        .toList(growable: false);
  }

  /// Total des encaissements Clients (411 / Karni / Prépayé) reçus en ESPÈCES en Caisse depuis le dernier Z.
  double get unclosedCaisseClientCashInMru => _unclosedThirdPartySettlements
      .where((s) => s.tierType == 'CLIENT_411' && s.isFromCaisse && s.isCash)
      .fold<double>(0.0, (sum, s) => sum + s.amountMru);

  /// Total des décaissements Fournisseurs (401) payés en ESPÈCES depuis le tiroir-caisse depuis le dernier Z.
  double get unclosedCaisseSupplierCashOutMru => _unclosedThirdPartySettlements
      .where((s) => s.tierType == 'SUPPLIER_401' && s.isFromCaisse && s.isCash)
      .fold<double>(0.0, (sum, s) => sum + s.amountMru);

  /// Total des avances/prêts/salaires employés (421) payés en ESPÈCES depuis le tiroir-caisse POS depuis le dernier Z.
  double get unclosedCaissePayrollCashOutMru {
    final cutoff = _effectiveXzCutoff;
    return payrollTransactions
        .where((t) =>
            t.createdAt.toLocal().isAfter(cutoff) &&
            !t.treasuryAccount.toLowerCase().contains('compensation') &&
            normalizeTreasuryAccount(t.treasuryAccount) ==
                'Cash (Tiroir POS)')
        .fold<double>(0.0, (sum, t) => sum + t.amountMru);
  }

  ThirdPartySettlement? recordClientSettlement({
    required String customerId,
    required double amountMru,
    required String paymentMethod,
    String source = 'CAISSE',
    bool isPrepaidRecharge = false,
    String note = '',
  }) {
    if (amountMru <= 0) return null;
    final idx = karniCustomers.indexWhere((c) => c.id == customerId);
    if (idx == -1) return null;
    final cur = karniCustomers[idx];
    final now = DateTime.now();

    // Compte client souple (+Avance / -Dette) :
    // Tout encaissement augmente le solde signé net (rembourse d'abord la dette éventuelle,
    // puis crédite automatiquement le surplus en avance/avoir disponible !).
    final nextNet = cur.netSignedBalanceMru + amountMru;
    karniCustomers[idx] = cur.copyWith(
      prepaidBalanceMru: nextNet > 0 ? nextNet : 0.0,
      balanceDueMru: nextNet < 0 ? -nextNet : 0.0,
      lastActivity: now,
    );

    final rec = ThirdPartySettlement(
      id: 'REG-C-${now.millisecondsSinceEpoch % 100000}',
      tierType: 'CLIENT_411',
      tierRef: cur.accountRef.isNotEmpty ? cur.accountRef : '411',
      tierName: cur.name,
      amountMru: amountMru,
      paymentMethod: paymentMethod,
      source: source,
      staffName: _currentStaff?.name ?? 'Caissier',
      note: note.trim(),
      createdAt: now,
    );
    thirdPartySettlements.insert(0, rec);
    _saveThirdPartySettlements();
    _saveKarniCustomers();
    _syncKarniCustomerToCloud(karniCustomers[idx]);
    logAuditEvent(
      action: 'REGLEMENT_CLIENT_411',
      ticketNumber: rec.id,
      comment:
          '[${rec.tierRef}] ${cur.name} · +${amountMru.toStringAsFixed(0)} MRU ($paymentMethod · $source) · Nouveau solde: ${karniCustomers[idx].formattedSignedBalance}',
    );
    notifyListeners();
    // Auto-print thermal 80mm ONLY when settling directly from the physical POS Caisse.
    // Back-Office / Karni settlements open an A4 / A5 / PDF / WhatsApp receipt dialog instead.
    if (source.trim().toUpperCase() == 'CAISSE') {
      _autoPrintCashMovementTicket80mm(
        title: 'RECU REGLEMENT CLIENT (411)',
        refNumber: rec.id,
        tierLabel: 'Client',
        tierName: cur.name,
        amountMru: amountMru,
        payMethod: paymentMethod,
        extraLine: 'Solde  : ${karniCustomers[idx].formattedSignedBalance}',
        note: note,
      );
    }
    return rec;
  }

  /// Imprime automatiquement un ticket thermique 80mm officiel lors d'un règlement
  /// client (411), règlement fournisseur (401) ou mouvement de caisse.
  void _autoPrintCashMovementTicket80mm({
    required String title,
    required String refNumber,
    required String tierLabel,
    required String tierName,
    required double amountMru,
    required String payMethod,
    String extraLine = '',
    String note = '',
  }) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final dtStr =
        '${two(now.day)}/${two(now.month)}/${now.year} ${two(now.hour)}:${two(now.minute)}';
    final buf = StringBuffer()
      ..writeln('====================================')
      ..writeln(tenantName.toUpperCase())
      ..writeln(title.toUpperCase())
      ..writeln('------------------------------------')
      ..writeln('Ref    : $refNumber')
      ..writeln('Date   : $dtStr')
      ..writeln(
          'Caiss. : ${_currentStaff?.name ?? 'Caisse'} (${market.activeTerminal.code})')
      ..writeln('------------------------------------')
      ..writeln('$tierLabel : $tierName')
      ..writeln('Mode   : $payMethod')
      ..writeln('TOTAL  : ${amountMru.toStringAsFixed(0)} MRU');
    if (extraLine.trim().isNotEmpty) buf.writeln(extraLine.trim());
    if (note.trim().isNotEmpty) buf.writeln('Note   : ${note.trim()}');
    buf
      ..writeln('------------------------------------')
      ..writeln('Signature : ________________________');
    final txt = buf.toString();
    final isCash = payMethod.toLowerCase().contains('esp') ||
        payMethod.toLowerCase().contains('cash');
    Future.microtask(() async {
      final err = await sendDirectPrintJob(
        stationKey: 'CAISSE',
        text: txt,
        openDrawerOverride: isCash ? true : false,
      );
      if (err != null) {
        printThermal80mm(
          '$title $refNumber',
          txt,
          logoDataUrl: receiptLogoDataUrl,
          logoPosition: receiptLogoPosition,
          includeBarcodeQr: market.printBarcodeQrOnThermalTicket &&
              (market.printBarcodeOnDocs || market.printQrOnDocs),
        );
      }
    });
  }

  /// Vérifie si un achat à imputer sur le compte d'un client respecte son mode / plafond.
  /// Renvoie null si autorisé, ou un message d'erreur clair sinon.
  String? validateCustomerAccountCharge(KarniCustomer c, double amountMru) {
    if (amountMru <= 0) return null;
    final nextNet = c.netSignedBalanceMru - amountMru;
    if (nextNet >= -0.01) {
      // Couvert intégralement par l'avance / avoir disponible sur le compte !
      return null;
    }
    final resultingDebt = -nextNet;
    if (c.isPrepaid && c.creditLimitMru <= 0) {
      return '⚠️ Solde prépayé insuffisant pour ${c.name} (Disponible : ${c.prepaidBalanceMru.toStringAsFixed(0)} MRU · Ticket : ${amountMru.toStringAsFixed(0)} MRU).';
    }
    if (c.creditLimitMru > 0 && resultingDebt > c.creditLimitMru + 0.01) {
      return '⚠️ Plafond crédit dépassé pour ${c.name} (Nouvelle dette : -${resultingDebt.toStringAsFixed(0)} MRU · Plafond : ${c.creditLimitMru.toStringAsFixed(0)} MRU).';
    }
    return null;
  }

  /// Enregistre un paiement Fournisseur (401). Depuis la Caisse, exige un compte Gérant/Owner OU un PIN Gérant valide.
  ({ThirdPartySettlement? record, String? error}) recordSupplierPayment({
    required String supplierName,
    String supplierRef = '',
    required double amountMru,
    required String paymentMethod,
    String source = 'CAISSE',
    String note = '',
    String? managerPin,
  }) {
    if (supplierName.trim().isEmpty) {
      return (record: null, error: 'Veuillez indiquer le nom du fournisseur.');
    }
    if (amountMru <= 0) {
      return (record: null, error: 'Montant invalide.');
    }
    final treasErr = checkTreasurySufficientForPayout(paymentMethod, amountMru);
    if (treasErr != null) {
      return (record: null, error: treasErr);
    }
    final isFromCaisse = source.toUpperCase() == 'CAISSE';
    final isManager = _currentStaff?.role == PosRole.owner ||
        _currentStaff?.role == PosRole.adminSite ||
        _currentStaff?.role == PosRole.manager;
    if (isFromCaisse && !isManager) {
      final approver = verifyManagerPin((managerPin ?? '').trim());
      if (approver == null) {
        return (
          record: null,
          error:
              '🔒 Sortie caisse fournisseur protégée : saisissez un PIN Gérant valide.'
        );
      }
    }
    final now = DateTime.now();
    final ref = supplierRef.trim().isNotEmpty
        ? supplierRef.trim()
        : '401${(thirdPartySettlements.where((s) => s.tierType == 'SUPPLIER_401').length + 1).toString().padLeft(3, '0')}';
    final rec = ThirdPartySettlement(
      id: 'REG-F-${now.millisecondsSinceEpoch % 100000}',
      tierType: 'SUPPLIER_401',
      tierRef: ref,
      tierName: supplierName.trim(),
      amountMru: amountMru,
      paymentMethod: paymentMethod,
      source: source,
      staffName: _currentStaff?.name ?? 'Caissier',
      note: note.trim(),
      createdAt: now,
    );
    thirdPartySettlements.insert(0, rec);
    _saveThirdPartySettlements();
    logAuditEvent(
      action: 'PAIEMENT_FOURNISSEUR_401',
      ticketNumber: rec.id,
      comment:
          '[${rec.tierRef}] ${rec.tierName} · -${amountMru.toStringAsFixed(0)} MRU ($paymentMethod · $source)',
    );
    notifyListeners();
    _autoPrintCashMovementTicket80mm(
      title: 'RECU REGLEMENT FOURNISSEUR (401)',
      refNumber: rec.id,
      tierLabel: 'Fourn.',
      tierName: rec.tierName,
      amountMru: amountMru,
      payMethod: paymentMethod,
      note: note,
    );
    return (record: rec, error: null);
  }

  /// Compte comptable standard 401xxx pour un fournisseur enregistré.
  String supplierAccountRef(RestoSupplier s) =>
      '401${s.id.toString().padLeft(3, '0')}';

  bool _matchesSupplierSettlement(ThirdPartySettlement t, RestoSupplier s) {
    if (t.tierType != 'SUPPLIER_401') return false;
    final ref = supplierAccountRef(s);
    if (t.tierRef.trim().toLowerCase() == ref.toLowerCase()) return true;
    return t.tierName.trim().toLowerCase() == s.name.trim().toLowerCase();
  }

  /// Solde réel dû à un fournisseur (401) : Réceptions achats - Règlements Caisse/Back-Office ± Réajustements.
  double effectiveSupplierBalanceDueMru(RestoSupplier s) {
    final matchingPurchases = restoPurchases.where((p) =>
        p.supplierId == s.id ||
        p.supplierName.trim().toLowerCase() == s.name.trim().toLowerCase());
    double baseDue;
    if (matchingPurchases.isNotEmpty) {
      baseDue = matchingPurchases.fold<double>(
        0.0,
        (sum, p) => sum + (p.totalTtcMru - p.paidMru),
      );
    } else {
      baseDue = s.balanceDueMru;
    }
    for (final t in thirdPartySettlements) {
      if (!_matchesSupplierSettlement(t, s)) continue;
      if (t.source.toUpperCase() == 'ADJUSTMENT') {
        baseDue += t.amountMru;
      } else {
        baseDue -= t.amountMru;
      }
    }
    return baseDue;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 📊 SOURCE UNIQUE DE VÉRITÉ — COMPTE CLIENT (411) : POS + FACTURES/BL/AVOIRS + RÈGLEMENTS
  // ═══════════════════════════════════════════════════════════════════════════

  KarniCustomer? findKarniCustomerForB2b(String clientName, [String clientPhone = '']) {
    final nameLower = clientName.trim().toLowerCase();
    final phoneDigits = clientPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (nameLower.isEmpty && phoneDigits.length < 6) return null;
    for (final c in karniCustomers) {
      if (nameLower.isNotEmpty && c.name.trim().toLowerCase() == nameLower) {
        return c;
      }
      final cPhone = c.phone.replaceAll(RegExp(r'[^0-9]'), '');
      if (phoneDigits.length >= 6 && cPhone == phoneDigits) {
        return c;
      }
    }
    return null;
  }

  /// Garantit que tout client B2B facturé ou livré (hors Devis) dispose bien de son Compte 411.
  KarniCustomer ensureKarniCustomerForB2b(String clientName, [String clientPhone = '']) {
    final existing = findKarniCustomerForB2b(clientName, clientPhone);
    if (existing != null) return existing;
    return addQuickKarniCustomer(
      name: clientName.trim(),
      phone: clientPhone.trim(),
      accountType: 'POSTPAID',
      creditLimitMru: 0, // Sans plafond bloquant par défaut pour clients B2B créés à la volée
      balanceDueMru: 0,
    );
  }

  bool _invoiceMatchesClient(RestoB2bInvoice inv, KarniCustomer c) {
    final nameLower = c.name.trim().toLowerCase();
    final phoneDigits = c.phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (nameLower.isNotEmpty && inv.clientName.trim().toLowerCase() == nameLower) {
      return true;
    }
    final iPhone = inv.clientPhone.replaceAll(RegExp(r'[^0-9]'), '');
    return phoneDigits.length >= 6 && iPhone == phoneDigits;
  }

  bool _settlementMatchesClient(ThirdPartySettlement t, KarniCustomer c) {
    if (t.tierType != 'CLIENT_411') return false;
    final refLower = c.accountRef.trim().toLowerCase();
    final nameLower = c.name.trim().toLowerCase();
    if (refLower.isNotEmpty && t.tierRef.trim().toLowerCase() == refLower) {
      return true;
    }
    return nameLower.isNotEmpty && t.tierName.trim().toLowerCase() == nameLower;
  }

  /// Solde signé unifié du Compte Client (411) — identique dans Comptes Tiers, Grand Livre,
  /// Relevé Client, Tableau de Bord Financier, Clients Échus et Bilan :
  ///  • > 0 : Avance / Avoir disponible en faveur du client (+)
  ///  • < 0 : Dette client / Reste à recouvrer (-)
  ///  • = 0 : Compte soldé
  double effectiveClientSignedBalanceMru(KarniCustomer c) {
    final nameLower = c.name.trim().toLowerCase();
    final phoneDigits = c.phone.replaceAll(RegExp(r'[^0-9]'), '');
    bool hasAnyLedgerEntry = false;

    double posCreditDue = 0.0;
    for (final o in completedOrders) {
      if (o.isTraining) continue;
      final byKarni = o.payments.any((pay) => pay.karniCustomerId == c.id);
      final oName = (o.customerName ?? '').trim().toLowerCase();
      final oPhone = (o.customerPhone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      final matches = byKarni ||
          (nameLower.isNotEmpty && oName == nameLower) ||
          (phoneDigits.length >= 6 && oPhone == phoneDigits);
      if (!matches) continue;
      hasAnyLedgerEntry = true;
      final karniAmt = o.payments
          .where((p) =>
              p.karniCustomerId == c.id || p.method == PaymentMethod.karni)
          .fold<double>(0.0, (s, p) => s + p.amountMru);
      posCreditDue += karniAmt;
    }

    double b2bNetDue = 0.0;
    for (final inv in restoInvoices) {
      if (inv.isDevis || inv.isConverted) continue;
      if (!_invoiceMatchesClient(inv, c)) continue;
      hasAnyLedgerEntry = true;
      b2bNetDue += (inv.totalTtcMru - inv.paidMru);
    }

    double settlementsPaid = 0.0;
    double adjustmentsDue = 0.0;
    for (final t in thirdPartySettlements) {
      if (!_settlementMatchesClient(t, c)) continue;
      hasAnyLedgerEntry = true;
      if (t.source.toUpperCase() == 'ADJUSTMENT') {
        adjustmentsDue += t.amountMru;
      } else {
        settlementsPaid += t.amountMru;
      }
    }

    if (!hasAnyLedgerEntry) {
      return c.netSignedBalanceMru;
    }
    return settlementsPaid - (posCreditDue + b2bNetDue + adjustmentsDue);
  }

  double effectiveClientBalanceDueMru(KarniCustomer c) {
    final s = effectiveClientSignedBalanceMru(c);
    return s < -0.01 ? -s : 0.0;
  }

  double effectiveClientAdvanceMru(KarniCustomer c) {
    final s = effectiveClientSignedBalanceMru(c);
    return s > 0.01 ? s : 0.0;
  }

  String effectiveClientFormattedBalance(KarniCustomer c) {
    final net = effectiveClientSignedBalanceMru(c);
    if (net > 0.01) return '+${net.toStringAsFixed(0)} MRU (Avance)';
    if (net < -0.01) return '-${(-net).toStringAsFixed(0)} MRU (Dette)';
    return '0 MRU (Soldé)';
  }

  /// Calcule l'acompte / avance Client (411) disponible pour régler une facture précise [inv].
  double availableClientAdvanceForInvoice(RestoB2bInvoice inv) {
    final c = findKarniCustomerForB2b(inv.clientName, inv.clientPhone);
    if (c == null) return 0.0;
    final avail = effectiveClientSignedBalanceMru(c) + inv.remainingMru;
    return avail > 0.01 ? avail : 0.0;
  }

  /// Impute tout ou partie de l'Acompte Client (411) sur [inv] sans double-compter en Trésorerie.
  Future<({double appliedMru, double remainingAfterMru, double advanceAfterMru, String? error})>
      imputeClientAdvanceOnInvoice(RestoB2bInvoice inv) async {
    final c = findKarniCustomerForB2b(inv.clientName, inv.clientPhone);
    if (c == null) {
      return (
        appliedMru: 0.0,
        remainingAfterMru: inv.remainingMru,
        advanceAfterMru: 0.0,
        error: 'Aucun compte Client 411 associé.',
      );
    }
    final avail = availableClientAdvanceForInvoice(inv);
    if (avail <= 0.01 || inv.remainingMru <= 0.01) {
      return (
        appliedMru: 0.0,
        remainingAfterMru: inv.remainingMru,
        advanceAfterMru: avail > 0.01 ? avail : 0.0,
        error: 'Aucun acompte disponible à déduire.',
      );
    }
    final apply = avail >= inv.remainingMru ? inv.remainingMru : avail;
    final err = await payRestoB2bInvoice(
      inv.id,
      apply,
      payMethod: 'Imputation Acompte 411',
    );
    if (err != null) {
      return (
        appliedMru: 0.0,
        remainingAfterMru: inv.remainingMru,
        advanceAfterMru: avail,
        error: err,
      );
    }
    final now = DateTime.now();
    final ref = c.accountRef.isNotEmpty ? c.accountRef : '411';
    thirdPartySettlements.insert(
      0,
      ThirdPartySettlement(
        id: 'IMP-C-${now.millisecondsSinceEpoch % 100000}',
        tierType: 'CLIENT_411',
        tierRef: ref,
        tierName: c.name,
        amountMru: apply,
        paymentMethod: 'Imputation Acompte 411',
        source: 'ADJUSTMENT',
        staffName: _currentStaff?.name ?? 'Gérant',
        note: 'Imputation Acompte 411 sur ${inv.docNumber}',
        createdAt: now,
      ),
    );
    _saveThirdPartySettlements();
    _syncClientCachedBalanceFromLedger(c.name, clientPhone: c.phone);
    logAuditEvent(
      action: 'IMPUTATION_ACOMPTE_411',
      ticketNumber: inv.docNumber,
      comment:
          '[$ref] ${c.name} · -${apply.toStringAsFixed(0)} MRU déduit de l\'acompte sur ${inv.docNumber} · Acompte restant : ${(avail - apply).toStringAsFixed(0)} MRU',
    );
    unawaited(pushLanRelayState());
    notifyListeners();
    return (
      appliedMru: apply,
      remainingAfterMru: (inv.remainingMru - apply).clamp(0.0, 1e12),
      advanceAfterMru: (avail - apply).clamp(0.0, 1e12),
      error: null,
    );
  }

  /// Calcule l'avance Fournisseur (401) disponible pour régler une réception/facture achat [pur].
  double availableSupplierAdvanceForPurchase(RestoPurchase pur) {
    final s = restoSuppliers
        .where((x) =>
            (pur.supplierId != null && x.id == pur.supplierId) ||
            x.name.trim().toLowerCase() ==
                pur.supplierName.trim().toLowerCase())
        .firstOrNull;
    if (s == null) return 0.0;
    final rem = pur.remainingMru > 0 ? pur.remainingMru : pur.totalTtcMru;
    final avail = -(effectiveSupplierBalanceDueMru(s) - rem);
    return avail > 0.01 ? avail : 0.0;
  }

  /// Impute tout ou partie de l'Avance Fournisseur (401) sur [pur] sans double-compter en Trésorerie.
  Future<({double appliedMru, double remainingAfterMru, double advanceAfterMru, String? error})>
      imputeSupplierAdvanceOnPurchase(RestoPurchase pur) async {
    final s = restoSuppliers
        .where((x) =>
            (pur.supplierId != null && x.id == pur.supplierId) ||
            x.name.trim().toLowerCase() ==
                pur.supplierName.trim().toLowerCase())
        .firstOrNull;
    final rem = pur.remainingMru > 0 ? pur.remainingMru : pur.totalTtcMru;
    if (s == null) {
      return (
        appliedMru: 0.0,
        remainingAfterMru: rem,
        advanceAfterMru: 0.0,
        error: 'Aucun compte Fournisseur 401 associé.',
      );
    }
    final avail = availableSupplierAdvanceForPurchase(pur);
    if (avail <= 0.01 || rem <= 0.01) {
      return (
        appliedMru: 0.0,
        remainingAfterMru: rem,
        advanceAfterMru: avail > 0.01 ? avail : 0.0,
        error: 'Aucune avance fournisseur disponible à déduire.',
      );
    }
    final apply = avail >= rem ? rem : avail;
    final err = await payRestoPurchase(
      pur.id,
      apply,
      payMethod: 'Imputation Avance 401',
    );
    if (err != null) {
      return (
        appliedMru: 0.0,
        remainingAfterMru: rem,
        advanceAfterMru: avail,
        error: err,
      );
    }
    final now = DateTime.now();
    final ref = supplierAccountRef(s);
    thirdPartySettlements.insert(
      0,
      ThirdPartySettlement(
        id: 'IMP-F-${now.millisecondsSinceEpoch % 100000}',
        tierType: 'SUPPLIER_401',
        tierRef: ref,
        tierName: s.name,
        amountMru: apply,
        paymentMethod: 'Imputation Avance 401',
        source: 'ADJUSTMENT',
        staffName: _currentStaff?.name ?? 'Gérant',
        note: 'Imputation Avance 401 sur ${pur.docNumber}',
        createdAt: now,
      ),
    );
    _saveThirdPartySettlements();
    logAuditEvent(
      action: 'IMPUTATION_AVANCE_401',
      ticketNumber: pur.docNumber,
      comment:
          '[$ref] ${s.name} · -${apply.toStringAsFixed(0)} MRU déduit de l\'avance fournisseur sur ${pur.docNumber} · Avance restante : ${(avail - apply).toStringAsFixed(0)} MRU',
    );
    unawaited(pushLanRelayState());
    notifyListeners();
    return (
      appliedMru: apply,
      remainingAfterMru: (rem - apply).clamp(0.0, 1e12),
      advanceAfterMru: (avail - apply).clamp(0.0, 1e12),
      error: null,
    );
  }

  void _syncClientCachedBalanceFromLedger(String clientName,
      {String clientPhone = ''}) {
    final found = findKarniCustomerForB2b(clientName, clientPhone);
    if (found == null) return;
    final idx = karniCustomers.indexWhere((c) => c.id == found.id);
    if (idx < 0) return;
    final signed = effectiveClientSignedBalanceMru(karniCustomers[idx]);
    karniCustomers[idx] = karniCustomers[idx].copyWith(
      prepaidBalanceMru: signed > 0.01 ? signed : 0.0,
      balanceDueMru: signed < -0.01 ? -signed : 0.0,
      lastActivity: DateTime.now(),
    );
    _saveKarniCustomers();
    unawaited(_syncKarniCustomerToCloud(karniCustomers[idx]));
  }

  /// Règlement intelligent Compte Client (411) depuis le Back-Office :
  /// 1) Lettre d'abord par ordre chronologique (FIFO) les Factures/BL B2B impayés du client (sans doublon Trésorerie !)
  /// 2) Affecte le reliquat (dette POS / avance) via [recordClientSettlement].
  Future<
      ({
        int invoicesPaidCount,
        double appliedToInvoicesMru,
        ThirdPartySettlement? surplusRecord,
        String? error,
      })> settleClientAccountSmart({
    required KarniCustomer client,
    required double amountMru,
    required String paymentMethod,
    String note = '',
  }) async {
    if (amountMru <= 0) {
      return (
        invoicesPaidCount: 0,
        appliedToInvoicesMru: 0.0,
        surplusRecord: null,
        error: 'Montant invalide.',
      );
    }
    double remainingToAllocate = amountMru;
    int invoicesPaidCount = 0;
    double appliedToInvoices = 0.0;

    final unpaidB2b = restoInvoices
        .where((inv) =>
            !inv.isDevis &&
            !inv.isAvoir &&
            !inv.isConverted &&
            !inv.isCredited &&
            inv.remainingMru > 0.01 &&
            _invoiceMatchesClient(inv, client))
        .toList()
      ..sort((a, b) {
        final d = a.docDate.compareTo(b.docDate);
        return d != 0 ? d : a.id.compareTo(b.id);
      });

    for (final inv in unpaidB2b) {
      if (remainingToAllocate <= 0.01) break;
      final payNow = remainingToAllocate >= inv.remainingMru
          ? inv.remainingMru
          : remainingToAllocate;
      final err = await payRestoB2bInvoice(
        inv.id,
        payNow,
        payMethod: paymentMethod,
      );
      if (err != null) {
        return (
          invoicesPaidCount: invoicesPaidCount,
          appliedToInvoicesMru: appliedToInvoices,
          surplusRecord: null,
          error: err,
        );
      }
      remainingToAllocate -= payNow;
      appliedToInvoices += payNow;
      invoicesPaidCount++;
    }

    ThirdPartySettlement? surplusRec;
    if (remainingToAllocate > 0.01) {
      surplusRec = recordClientSettlement(
        customerId: client.id,
        amountMru: remainingToAllocate,
        paymentMethod: paymentMethod,
        source: 'BACKOFFICE',
        isPrepaidRecharge: client.isPrepaid,
        note: note,
      );
    } else {
      _syncClientCachedBalanceFromLedger(client.name,
          clientPhone: client.phone);
      notifyListeners();
    }

    return (
      invoicesPaidCount: invoicesPaidCount,
      appliedToInvoicesMru: appliedToInvoices,
      surplusRecord: surplusRec,
      error: null,
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ⚖️ TIERS HYBRIDES : EMPLOYÉ-CLIENT (421 ↔ 411) & COMPENSATION (411 ↔ 401)
  // ═══════════════════════════════════════════════════════════════════════════

  /// Associe ou crée automatiquement le compte Client (411) lié à un Employé Paie (421).
  /// Retourne `true` si ce ticket caisse a été imputé sur un Compte Employé (421)
  /// ou un Compte Fournisseur (401) par compensation interne — il NE DOIT PAS
  /// figurer en débit dans le Relevé / Grand Livre Client (411).
  bool isOrderSettledViaNonClientAccount(PosOrder o) {
    final hasCompRef = o.payments.any((p) {
      final ref = (p.reference ?? '').toLowerCase();
      return ref.contains('compensation 421') ||
          ref.contains('compensation 411/401') ||
          ref.contains('421/411');
    });
    if (hasCompRef) return true;
    final tNo = o.ticketNumber.trim();
    if (tNo.isEmpty) return false;
    // Rétrocompatibilité immédiate pour les tickets 421/401 enregistrés avant v269
    if (payrollTransactions
        .any((t) => t.id.startsWith('ACH-421-') && t.note.contains(tNo))) {
      return true;
    }
    if (thirdPartySettlements.any((s) =>
        s.tierType == 'SUPPLIER_401' &&
        s.source.toUpperCase() == 'COMPENSATION' &&
        s.note.contains(tNo))) {
      return true;
    }
    return false;
  }

  KarniCustomer? ensureClientForEmployee(String employeeId) {
    final eIdx = payrollEmployees.indexWhere((e) => e.id == employeeId);
    if (eIdx == -1) return null;
    final emp = payrollEmployees[eIdx];
    final dedicatedId = 'karni-emp-${emp.id}';
    final existing = karniCustomers.cast<KarniCustomer?>().firstWhere(
          (c) => c?.id == dedicatedId || c?.linkedEmployeeId == emp.id,
          orElse: () => null,
        );
    if (existing != null) return existing;

    // IMPORTANT : Ne JAMAIS fusionner par simple homonymie de nom avec un Client 411
    // externe (ex. Client TAHA 411002 != Employé TAHA 421001). Créer un compte technique dédié.
    final created = KarniCustomer(
      id: dedicatedId,
      accountRef: '411${(karniCustomers.length + 1).toString().padLeft(3, '0')}',
      name: emp.name,
      phone: emp.phone,
      accountType: 'POSTPAID',
      creditLimitMru: (emp.baseSalaryMru * 2).clamp(10000.0, 1e9),
      balanceDueMru: 0.0,
      lastActivity: DateTime.now(),
      linkedEmployeeId: emp.id,
    );
    karniCustomers.insert(0, created);
    _saveKarniCustomers();
    notifyListeners();
    return created;
  }

  /// Encaisse la commande active sur le Compte Employé (421 ↔ 411) :
  /// - Stock & Chiffre d'Affaires déduits normalement (0 écart Cash dans X/Z)
  /// - Mode A (`!installmentMode`) : retenue sur le salaire du mois en cours (avec contrôle plafond)
  /// - Mode B (`installmentMode`) : échelonnement automatique sur `installmentMonths` mois (ex. 2, 3, 4 mois)
  ({PosOrder? order, PayrollTransaction? payrollTx, String? error})
      checkoutOrderOnEmployeeAccount({
    required String employeeId,
    bool installmentMode = false,
    int installmentMonths = 1,
    String? managerPin,
    bool applyPrivilegeDiscount = true,
  }) {
    final order = activeOrder;
    if (order == null || order.items.isEmpty) {
      return (order: null, payrollTx: null, error: 'Commande vide.');
    }
    final eIdx = payrollEmployees.indexWhere((e) => e.id == employeeId);
    if (eIdx == -1) {
      return (order: null, payrollTx: null, error: 'Employé introuvable.');
    }
    final emp = payrollEmployees[eIdx];
    // Appliquer automatiquement la Remise Privilège (VIP) liée à l'employé avant contrôle plafond & encaissement
    if (applyPrivilegeDiscount) {
      autoApplyPrivilegeForEmployee(emp);
    }
    final effectiveOrder = activeOrder ?? order;
    final amount = effectiveOrder.netTotal;
    final isManager = _currentStaff?.role == PosRole.owner ||
        _currentStaff?.role == PosRole.adminSite ||
        _currentStaff?.role == PosRole.manager;
    final hasValidPin = (managerPin ?? '').trim().isNotEmpty &&
        verifyManagerPin(managerPin!.trim()) != null;

    if (installmentMode) {
      final months = installmentMonths.clamp(2, 24);
      if (!isManager && !hasValidPin) {
        return (
          order: null,
          payrollTx: null,
          error:
              '🔒 Validation PIN Gérant requise pour échelonner un achat employé sur $months mois.',
        );
      }
      final maxDebt = (emp.baseSalaryMru * 2).clamp(10000.0, 1e9);
      if (emp.totalOutstandingLoansMru + amount > maxDebt + 0.01 &&
          !isManager &&
          !hasValidPin) {
        return (
          order: null,
          payrollTx: null,
          error:
              '⚠️ Plafond d\'endettement interne dépassé (${maxDebt.toStringAsFixed(0)} MRU).',
        );
      }
    } else {
      // Mode A : Retenue mois en cours — blocage strict anti-dépassement salaire (si activé sur la fiche employé)
      if (emp.enforceSalaryCap &&
          amount > emp.remainingMonthlyAvailableMru + 0.01 &&
          !hasValidPin) {
        return (
          order: null,
          payrollTx: null,
          error:
              '⛔ Plafond salaire dépassé pour ${emp.name} (Salaire net disponible : ${emp.remainingMonthlyAvailableMru.toStringAsFixed(0)} MRU · Ticket : ${amount.toStringAsFixed(0)} MRU). Saisissez le PIN Propriétaire/Gérant pour déroger ou utilisez l\'échelonnement multi-mois.',
        );
      }
    }

    final client = ensureClientForEmployee(employeeId);
    if (client == null) {
      return (
        order: null,
        payrollTx: null,
        error: 'Impossible de lier le compte client 411 de l\'employé.',
      );
    }

    // 1. Clôturer la vente en caisse via Compte interne (421/411) -> déduit le stock & enregistre le CA, 0 Cash
    final closed = completeCheckout([
      PaymentEntry(
        method: PaymentMethod.karni,
        amountMru: amount,
        karniCustomerId: client.id,
        reference: 'Compensation 421/411',
      ),
    ]);
    if (closed == null) {
      return (
        order: null,
        payrollTx: null,
        error: lastCheckoutError ?? 'Erreur lors de l\'encaissement.',
      );
    }

    // 2. OD de transfert interne 411 -> 421 (solde 411 ramené à 0 pour ce ticket, 0 mouvement Trésorerie)
    final chargedAmount = closed.netTotal;
    final cIdx = karniCustomers.indexWhere((c) => c.id == client.id);
    if (cIdx != -1) {
      final curC = karniCustomers[cIdx];
      karniCustomers[cIdx] = curC.copyWith(
        balanceDueMru: (curC.balanceDueMru - chargedAmount).clamp(0.0, 1e12),
        lastActivity: DateTime.now(),
      );
      _saveKarniCustomers();
    }

    final now = DateTime.now();
    PayrollTransaction? pTx;
    if (installmentMode) {
      final months = installmentMonths.clamp(2, 24);
      final monthlyInst = (chargedAmount / months).ceilToDouble();
      pTx = recordEmployeeLoan(
        employeeId: emp.id,
        amountMru: chargedAmount,
        monthlyInstallmentMru: monthlyInst,
        consolidateWithExisting: false,
        deferParallelUntilPrimaryPaid: false,
        treasuryAccount: 'Compensation 421/411',
        note: 'Achat interne ${closed.ticketNumber} ($months mois)',
      );
    } else {
      final refreshedIdx = payrollEmployees.indexWhere((e) => e.id == emp.id);
      if (refreshedIdx != -1) {
        final curE = payrollEmployees[refreshedIdx];
        payrollEmployees[refreshedIdx] = curE.copyWith(
          currentMonthAdvancesMru: curE.currentMonthAdvancesMru + chargedAmount,
        );
        pTx = PayrollTransaction(
          id: 'ACH-421-${now.millisecondsSinceEpoch % 100000}',
          employeeId: curE.id,
          employeeRef: curE.accountRef.isNotEmpty ? curE.accountRef : '421',
          employeeName: curE.name,
          type: 'ADVANCE',
          amountMru: chargedAmount,
          treasuryAccount: 'Compensation 421/411',
          note: 'Achat interne Caisse ${closed.ticketNumber} (Retenue fin de mois)',
          staffName: _currentStaff?.name ?? 'Caisse',
          createdAt: now,
        );
        final alreadyLogged = payrollTransactions.any((t) =>
            t.id.startsWith('ACH-421-') &&
            closed.ticketNumber.isNotEmpty &&
            t.note.contains(closed.ticketNumber));
        if (!alreadyLogged) {
          payrollTransactions.insert(0, pTx);
          _savePayrollEmployees();
          _savePayrollTransactions();
        }
      }
    }

    logAuditEvent(
      action: 'ACHAT_EMPLOYE_421',
      ticketNumber: closed.ticketNumber,
      comment:
          '[${emp.accountRef}] ${emp.name} · ${chargedAmount.toStringAsFixed(0)} MRU · ${installmentMode ? 'Échelonné ${installmentMonths.clamp(2, 24)} mois' : 'Retenue mois en cours'}',
    );
    _reconcilePayrollAdvancesFromTransactions();
    unawaited(pushLanRelayState());
    notifyListeners();
    return (order: closed, payrollTx: pTx, error: null);
  }

  /// Transfère un ticket Caisse (Market/Resto) directement sur le compte d'un Fournisseur (401).
  /// Crée une écriture OD `COMPENSATION` (`SUPPLIER_401`) qui déduit le montant du ticket de ce que
  /// le magasin doit au fournisseur (sans faux mouvement de trésorerie dans le tiroir-caisse).
  ({PosOrder? order, ThirdPartySettlement? settlement, String? error})
      checkoutOrderOnSupplierAccount({
    required int supplierId,
  }) {
    final sup = restoSuppliers.where((s) => s.id == supplierId).firstOrNull;
    if (sup == null) {
      return (order: null, settlement: null, error: 'Fournisseur introuvable.');
    }
    if (activeOrder == null || activeOrder!.items.isEmpty) {
      return (order: null, settlement: null, error: 'Panier vide.');
    }
    final amount = activeOrder!.netTotal;
    if (amount <= 0) {
      return (order: null, settlement: null, error: 'Montant ticket invalide.');
    }
    final client = ensureKarniCustomerForB2b(sup.name, sup.phone);
    final closed = completeCheckout([
      PaymentEntry(
        method: PaymentMethod.karni,
        amountMru: amount,
        karniCustomerId: client.id,
        reference: 'Compensation 411/401',
      ),
    ]);
    if (closed == null) {
      return (
        order: null,
        settlement: null,
        error: lastCheckoutError ?? 'Impossible de clôturer le ticket.',
      );
    }
    final now = DateTime.now();
    final ref = supplierAccountRef(sup);
    final cRef = client.accountRef.isNotEmpty ? client.accountRef : '411';
    final charged = closed.netTotal;

    // OD miroir : solde la dette client 411 créée par le ticket ET réduit la dette fournisseur 401 du même montant
    final clientOd = ThirdPartySettlement(
      id: 'TRF-C-${now.millisecondsSinceEpoch % 100000}',
      tierType: 'CLIENT_411',
      tierRef: cRef,
      tierName: client.name,
      amountMru: charged,
      paymentMethod: 'Compensation 411/401',
      source: 'COMPENSATION',
      staffName: _currentStaff?.name ?? 'Caisse',
      note: 'Transfert ticket ${closed.ticketNumber} vers Fournisseur $ref (${sup.name})',
      createdAt: now,
    );
    final suppOd = ThirdPartySettlement(
      id: 'TRF-F-${now.millisecondsSinceEpoch % 100000}',
      tierType: 'SUPPLIER_401',
      tierRef: ref,
      tierName: sup.name,
      amountMru: charged,
      paymentMethod: 'Compensation 411/401',
      source: 'COMPENSATION',
      staffName: _currentStaff?.name ?? 'Caisse',
      note: 'Achat Caisse ${closed.ticketNumber} (Déduit du compte Fournisseur 401)',
      createdAt: now,
    );
    thirdPartySettlements.insert(0, suppOd);
    thirdPartySettlements.insert(0, clientOd);
    _saveThirdPartySettlements();
    _syncClientCachedBalanceFromLedger(client.name, clientPhone: client.phone);
    logAuditEvent(
      action: 'TRANSFERT_FOURNISSEUR_401',
      ticketNumber: closed.ticketNumber,
      comment:
          '[$ref] ${sup.name} · -${charged.toStringAsFixed(0)} MRU déduit du compte fournisseur 401 (OD 411↔401)',
    );
    unawaited(pushLanRelayState());
    notifyListeners();
    return (order: closed, settlement: suppOd, error: null);
  }

  /// Lie un Client (411) et un Fournisseur (401) en tant que Tiers Hybride pour compensation.
  void linkHybridClientSupplier(String clientId, int supplierId) {
    final idx = karniCustomers.indexWhere((c) => c.id == clientId);
    if (idx == -1) return;
    karniCustomers[idx] =
        karniCustomers[idx].copyWith(linkedSupplierId: '$supplierId');
    _saveKarniCustomers();
    notifyListeners();
  }

  void unlinkHybridClientSupplier(String clientId) {
    final idx = karniCustomers.indexWhere((c) => c.id == clientId);
    if (idx == -1) return;
    karniCustomers[idx] =
        karniCustomers[idx].copyWith(clearLinkedSupplier: true);
    _saveKarniCustomers();
    notifyListeners();
  }

  /// Calcule en temps réel la vue consolidée d'un Tiers Hybride (Client 411 ↔ Fournisseur 401).
  /// - `clientOwes411` : créance client (ce qu'il nous doit)
  /// - `weOwe401` : dette fournisseur (ce que nous lui devons)
  /// - `maxCompensable` : min(clientOwes411, weOwe401)
  /// - `netConsolidated` : > 0 (net à encaisser) | < 0 (net à lui payer)
  ({
    double clientOwes411,
    double weOwe401,
    double maxCompensable,
    double netConsolidated,
  }) hybridBalanceFor({
    required String clientId,
    required int supplierId,
  }) {
    final cIdx = karniCustomers.indexWhere((c) => c.id == clientId);
    final sIdx = restoSuppliers.indexWhere((s) => s.id == supplierId);
    final clientOwes =
        cIdx == -1 ? 0.0 : karniCustomers[cIdx].balanceDueMru.clamp(0.0, 1e12);
    final weOwe = sIdx == -1
        ? 0.0
        : effectiveSupplierBalanceDueMru(restoSuppliers[sIdx]).clamp(0.0, 1e12);
    final maxComp = clientOwes < weOwe ? clientOwes : weOwe;
    return (
      clientOwes411: clientOwes,
      weOwe401: weOwe,
      maxCompensable: maxComp,
      netConsolidated: clientOwes - weOwe,
    );
  }

  /// Exécute une Compensation Bilatérale (OD Netting) entre un Client (411) et un Fournisseur (401).
  /// Génère une pièce `COMP-xxxx`, déduit simultanément la créance 411 et la dette 401,
  /// avec un impact strict de **0 MRU** en Trésorerie (580).
  ({
    ThirdPartySettlement? clientEntry,
    ThirdPartySettlement? supplierEntry,
    String? compRef,
    String? error,
  }) compensateClientSupplier({
    required String clientId,
    required int supplierId,
    double? amountMru,
    String note = '',
  }) {
    final cIdx = karniCustomers.indexWhere((c) => c.id == clientId);
    final sIdx = restoSuppliers.indexWhere((s) => s.id == supplierId);
    if (cIdx == -1 || sIdx == -1) {
      return (
        clientEntry: null,
        supplierEntry: null,
        compRef: null,
        error: 'Client (411) ou Fournisseur (401) introuvable.',
      );
    }
    final bal = hybridBalanceFor(clientId: clientId, supplierId: supplierId);
    if (bal.maxCompensable <= 0.01) {
      return (
        clientEntry: null,
        supplierEntry: null,
        compRef: null,
        error:
            'Aucune compensation possible : un des deux comptes (411 ou 401) est déjà à 0 MRU.',
      );
    }
    final amount =
        (amountMru == null || amountMru <= 0) ? bal.maxCompensable : amountMru;
    if (amount > bal.maxCompensable + 0.01) {
      return (
        clientEntry: null,
        supplierEntry: null,
        compRef: null,
        error:
            'Montant supérieur au maximum compensable (${bal.maxCompensable.toStringAsFixed(0)} MRU).',
      );
    }

    final client = karniCustomers[cIdx];
    final supplier = restoSuppliers[sIdx];
    final now = DateTime.now();
    final compRef =
        'COMP-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${now.millisecondsSinceEpoch % 10000}';
    final clientRef = client.accountRef.isNotEmpty
        ? client.accountRef
        : '411${(cIdx + 1).toString().padLeft(3, '0')}';
    final suppRef = supplierAccountRef(supplier);
    final staff = _currentStaff?.name ?? 'Gérant';
    final cleanNote = note.trim().isNotEmpty
        ? '$compRef · ${note.trim()}'
        : '$compRef · Compensation bilatérale $clientRef ↔ $suppRef';

    // 1. Crédite 411 (réduit la créance client) & assure le lien hybride
    karniCustomers[cIdx] = client.copyWith(
      balanceDueMru: (client.balanceDueMru - amount).clamp(0.0, 1e12),
      lastActivity: now,
      linkedSupplierId: '${supplier.id}',
    );
    _saveKarniCustomers();
    _syncKarniCustomerToCloud(karniCustomers[cIdx]);

    // 2. Écritures OD miroirs dans thirdPartySettlements (source = 'COMPENSATION' -> 0 impact Trésorerie)
    final clientRec = ThirdPartySettlement(
      id: '$compRef-411',
      tierType: 'CLIENT_411',
      tierRef: clientRef,
      tierName: client.name,
      amountMru: amount,
      paymentMethod: 'Compensation 411/401',
      source: 'COMPENSATION',
      staffName: staff,
      note: cleanNote,
      createdAt: now,
    );
    final suppRec = ThirdPartySettlement(
      id: '$compRef-401',
      tierType: 'SUPPLIER_401',
      tierRef: suppRef,
      tierName: supplier.name,
      amountMru: amount,
      paymentMethod: 'Compensation 411/401',
      source: 'COMPENSATION',
      staffName: staff,
      note: cleanNote,
      createdAt: now,
    );
    thirdPartySettlements.insert(0, clientRec);
    thirdPartySettlements.insert(0, suppRec);
    _saveThirdPartySettlements();

    logAuditEvent(
      action: 'COMPENSATION_411_401',
      ticketNumber: compRef,
      comment:
          '[$clientRef] ${client.name} ↔ [$suppRef] ${supplier.name} · ${amount.toStringAsFixed(0)} MRU (Hors Trésorerie)',
    );
    notifyListeners();
    return (
      clientEntry: clientRec,
      supplierEntry: suppRec,
      compRef: compRef,
      error: null,
    );
  }

  /// Réajustement manuel traçable d'un compte Client (411) : Solde d'ouverture, Avoir, Correction.
  /// - Client Post-Payé (كَرْنَ) : delta > 0 augmente la dette, delta < 0 réduit la dette (avoir/remise).
  /// - Client Prépayé : delta > 0 crédite la carte, delta < 0 débite la carte.
  ThirdPartySettlement? adjustClientAccountBalance({
    required String customerId,
    required double deltaMru,
    required String reason,
  }) {
    if (deltaMru == 0 || reason.trim().isEmpty) return null;
    final idx = karniCustomers.indexWhere((c) => c.id == customerId);
    if (idx == -1) return null;
    final cur = karniCustomers[idx];
    final now = DateTime.now();

    if (cur.isPrepaid) {
      final nextNet = cur.netSignedBalanceMru + deltaMru;
      karniCustomers[idx] = cur.copyWith(
        prepaidBalanceMru: nextNet > 0 ? nextNet : 0.0,
        balanceDueMru: nextNet < 0 ? -nextNet : 0.0,
        lastActivity: now,
      );
    } else {
      // Pour un compte Post-Payé : deltaMru > 0 augmente la dette (diminue netSignedBalanceMru),
      // deltaMru < 0 réduit la dette / crée un avoir (+).
      final nextNet = cur.netSignedBalanceMru - deltaMru;
      karniCustomers[idx] = cur.copyWith(
        prepaidBalanceMru: nextNet > 0 ? nextNet : 0.0,
        balanceDueMru: nextNet < 0 ? -nextNet : 0.0,
        lastActivity: now,
      );
    }

    final rec = ThirdPartySettlement(
      id: 'ADJ-C-${now.millisecondsSinceEpoch % 100000}',
      tierType: 'CLIENT_411',
      tierRef: cur.accountRef.isNotEmpty ? cur.accountRef : '411',
      tierName: cur.name,
      amountMru: deltaMru,
      paymentMethod: 'Réajustement',
      source: 'ADJUSTMENT',
      staffName: _currentStaff?.name ?? 'Gérant',
      note: reason.trim(),
      createdAt: now,
    );
    thirdPartySettlements.insert(0, rec);
    _saveThirdPartySettlements();
    _saveKarniCustomers();
    _syncKarniCustomerToCloud(karniCustomers[idx]);
    logAuditEvent(
      action: 'REAJUSTEMENT_CLIENT_411',
      ticketNumber: rec.id,
      comment:
          '[${rec.tierRef}] ${cur.name} · ${deltaMru >= 0 ? '+' : ''}${deltaMru.toStringAsFixed(0)} MRU · ${reason.trim()}',
    );
    notifyListeners();
    return rec;
  }

  /// Réajustement manuel traçable d'un compte Fournisseur (401) : Solde d'ouverture, Avoir fournisseur, Correction.
  /// delta > 0 augmente le dû fournisseur ; delta < 0 diminue le dû fournisseur (avoir / remise).
  ThirdPartySettlement? adjustSupplierAccountBalance({
    required int supplierId,
    required double deltaMru,
    required String reason,
  }) {
    if (deltaMru == 0 || reason.trim().isEmpty) return null;
    final idx = restoSuppliers.indexWhere((s) => s.id == supplierId);
    if (idx == -1) return null;
    final s = restoSuppliers[idx];
    final now = DateTime.now();
    final ref = supplierAccountRef(s);

    final rec = ThirdPartySettlement(
      id: 'ADJ-F-${now.millisecondsSinceEpoch % 100000}',
      tierType: 'SUPPLIER_401',
      tierRef: ref,
      tierName: s.name,
      amountMru: deltaMru,
      paymentMethod: 'Réajustement',
      source: 'ADJUSTMENT',
      staffName: _currentStaff?.name ?? 'Gérant',
      note: reason.trim(),
      createdAt: now,
    );
    thirdPartySettlements.insert(0, rec);
    _saveThirdPartySettlements();
    logAuditEvent(
      action: 'REAJUSTEMENT_FOURNISSEUR_401',
      ticketNumber: rec.id,
      comment:
          '[$ref] ${s.name} · ${deltaMru >= 0 ? '+' : ''}${deltaMru.toStringAsFixed(0)} MRU · ${reason.trim()}',
    );
    notifyListeners();
    return rec;
  }

  // =========================================================================
  // TRÉSORERIE MULTI-COMPTES (530 / 531 / 517 / 512), VIREMENTS (580) & ENQUÊTES
  // =========================================================================

  static const List<String> treasuryAccounts = [
    'Cash (Tiroir POS)',
    'Caisse Centrale',
    'Caisse Patron',
    'Bankily',
    'Masrivi',
    'Sedad',
    'Bimbank',
    'Click',
    'Virement Bancaire',
  ];

  /// Dynamic list of treasury accounts including ALL enabled wallets
  /// (Amanty, BCI-Pay, GazaPay, Moov Money, custom wallets, etc.)
  List<String> get dynamicTreasuryAccounts {
    final out = <String>[
      'Cash (Tiroir POS)',
      'Caisse Centrale',
      'Caisse Patron',
      'Bankily',
      'Masrivi',
      'Sedad',
      'Bimbank',
      'Click',
    ];
    final seen = out.map((e) => e.toLowerCase()).toSet();
    for (final w in activeWallets) {
      final norm = normalizeTreasuryAccount(w);
      if (norm != 'Cash (Tiroir POS)' && seen.add(norm.toLowerCase())) {
        out.add(norm);
      }
    }
    if (seen.add('virement bancaire')) {
      out.add('Virement Bancaire');
    }
    return out;
  }

  static const _treasuryStorageKey = 'fulltek_treasury_movements_v1';
  static const _payrollEmpStorageKey = 'fulltek_payroll_employees_v1';
  static const _payrollTxStorageKey = 'fulltek_payroll_tx_v1';
  static const _driversStorageKey = 'fulltek_delivery_drivers_v1';

  final List<TreasuryMovement> treasuryMovements = [];
  final List<PayrollEmployee> payrollEmployees = [];
  final List<PayrollTransaction> payrollTransactions = [];
  final List<DeliveryDriver> deliveryDrivers = [];
  final Set<String> _deletedDriverIds = {};

  // ── Comptabilité (Capital Social & Immobilisations) + Validation Caisse Serveur (Cloud-synced) ──
  double capitalSocialMru = 0;
  String? capitalSocialUpdatedAt;
  final List<Map<String, dynamic>> fixedAssets = [];
  final List<String> customAssetCategories = [];
  final Set<String> _deletedFixedAssetIds = {};
  bool waiterOrdersRequireCashierApproval = false;
  String? waiterApprovalUpdatedAt;

  String get _scopedAccountingCapitalKey => tenantCode.trim().isNotEmpty
      ? 'fulltek_accounting_capital_v1_${tenantCode.trim()}'
      : 'fulltek_accounting_capital_v1';

  String get _scopedAssetCatsKey => tenantCode.trim().isNotEmpty
      ? 'fulltek_custom_asset_cats_v1_${tenantCode.trim()}'
      : 'fulltek_custom_asset_cats_v1';

  String get _scopedWaiterApprovalKey => tenantCode.trim().isNotEmpty
      ? 'fulltek_waiter_cashier_approval_v1_${tenantCode.trim()}'
      : 'fulltek_waiter_cashier_approval_v1';

  void _restoreAccountingCapitalAndSettings() {
    try {
      final raw = localStorageRead(_scopedAccountingCapitalKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) {
          final cap = ((m['capitalSocialMru'] ?? 0) as num).toDouble();
          if (cap >= 0) capitalSocialMru = cap;
          if (m['capitalSocialUpdatedAt'] is String &&
              (m['capitalSocialUpdatedAt'] as String).trim().isNotEmpty) {
            capitalSocialUpdatedAt = '${m['capitalSocialUpdatedAt']}';
          } else if (cap > 0 && capitalSocialUpdatedAt == null) {
            capitalSocialUpdatedAt = DateTime.now().toIso8601String();
          }
          final rawAssets = m['assets'];
          if (rawAssets is List) {
            final existingIds = fixedAssets.map((a) => '${a['id'] ?? ''}').toSet();
            for (final item in rawAssets.whereType<Map>()) {
              final map = Map<String, dynamic>.from(item);
              final id = '${map['id'] ?? ''}'.trim();
              if (id.isNotEmpty &&
                  !_deletedFixedAssetIds.contains(id) &&
                  existingIds.add(id)) {
                fixedAssets.add(map);
              }
            }
          }
        }
      }
    } catch (_) {}
    try {
      final rawC = localStorageRead(_scopedAssetCatsKey);
      if (rawC != null && rawC.trim().isNotEmpty) {
        final list = jsonDecode(rawC);
        if (list is List) {
          for (final c in list) {
            final s = '$c'.trim();
            if (s.isNotEmpty && !customAssetCategories.contains(s)) {
              customAssetCategories.add(s);
            }
          }
        }
      }
    } catch (_) {}
    try {
      final rawW = localStorageRead(_scopedWaiterApprovalKey);
      if (rawW != null && rawW.trim().isNotEmpty) {
        final m = jsonDecode(rawW);
        if (m is Map) {
          waiterOrdersRequireCashierApproval = m['enabled'] == true;
          if (m['updatedAt'] is String) {
            waiterApprovalUpdatedAt = '${m['updatedAt']}';
          }
        }
      }
    } catch (_) {}
  }

  void saveAccountingCapitalState({
    required double capitalMru,
    required List<Map<String, dynamic>> assets,
    required List<String> customCategories,
    String? deletedAssetId,
  }) {
    capitalSocialMru = capitalMru < 0 ? 0 : capitalMru;
    capitalSocialUpdatedAt = DateTime.now().toIso8601String();
    fixedAssets
      ..clear()
      ..addAll(assets.map((e) => Map<String, dynamic>.from(e)));
    if (deletedAssetId != null && deletedAssetId.trim().isNotEmpty) {
      _deletedFixedAssetIds.add(deletedAssetId.trim());
    }
    customAssetCategories
      ..clear()
      ..addAll(customCategories.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet());
    _persistErpFinancialLocalOnly();
    _erpFinancialDirty = true;
    _scheduleErpFinancialCloudSync();
    Future.microtask(_syncErpFinancialStateToCloud);
    unawaited(pushLanRelayState());
    notifyListeners();
  }

  void setWaiterOrdersRequireCashierApproval(bool enabled) {
    waiterOrdersRequireCashierApproval = enabled;
    waiterApprovalUpdatedAt = DateTime.now().toIso8601String();
    _persistErpFinancialLocalOnly();
    _erpFinancialDirty = true;
    _scheduleErpFinancialCloudSync();
    Future.microtask(_syncErpFinancialStateToCloud);
    unawaited(pushLanRelayState());
    notifyListeners();
  }

  String get _scopedTreasuryKey => tenantCode.trim().isNotEmpty
      ? '${_treasuryStorageKey}_${tenantCode.trim()}'
      : _treasuryStorageKey;

  String get _scopedPayrollEmpKey => tenantCode.trim().isNotEmpty
      ? '${_payrollEmpStorageKey}_${tenantCode.trim()}'
      : _payrollEmpStorageKey;

  String get _scopedPayrollTxKey => tenantCode.trim().isNotEmpty
      ? '${_payrollTxStorageKey}_${tenantCode.trim()}'
      : _payrollTxStorageKey;

  String get _scopedDriversKey => tenantCode.trim().isNotEmpty
      ? '${_driversStorageKey}_${tenantCode.trim()}'
      : _driversStorageKey;

  void _saveDeliveryDrivers() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _scopedDriversKey,
        jsonEncode(deliveryDrivers.map((d) => d.toJson()).toList()),
      );
      _scheduleErpFinancialCloudSync();
    } catch (_) {}
  }

  void _restoreDeliveryDrivers() {
    try {
      final raw = localStorageRead(_scopedDriversKey) ??
          localStorageRead(_driversStorageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      for (final item in list.whereType<Map>()) {
        final d = DeliveryDriver.fromJson(Map<String, dynamic>.from(item));
        if (d.id.isNotEmpty &&
            !_deletedDriverIds.contains(d.id) &&
            !deliveryDrivers.any((x) => x.id == d.id)) {
          deliveryDrivers.add(d);
        }
      }
    } catch (_) {}
  }

  DeliveryDriver upsertDeliveryDriver({
    String? existingId,
    required String name,
    String phone = '',
    String vehicle = 'Moto',
    bool isActive = true,
  }) {
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final cleanVeh = vehicle.trim().isEmpty ? 'Moto' : vehicle.trim();
    if (existingId != null) {
      final idx = deliveryDrivers.indexWhere((d) => d.id == existingId);
      if (idx != -1) {
        final updated = deliveryDrivers[idx].copyWith(
          name: cleanName,
          phone: cleanPhone,
          vehicle: cleanVeh,
          isActive: isActive,
        );
        deliveryDrivers[idx] = updated;
        _saveDeliveryDrivers();
        notifyListeners();
        return updated;
      }
    }
    final created = DeliveryDriver(
      id: 'DRV-${DateTime.now().millisecondsSinceEpoch % 100000}-${math.Random().nextInt(999)}',
      name: cleanName,
      phone: cleanPhone,
      vehicle: cleanVeh,
      isActive: isActive,
    );
    deliveryDrivers.add(created);
    _saveDeliveryDrivers();
    notifyListeners();
    return created;
  }

  void deleteDeliveryDriver(String id) {
    deliveryDrivers.removeWhere((d) => d.id == id);
    _deletedDriverIds.add(id);
    _saveDeliveryDrivers();
    notifyListeners();
  }

  /// Répartition des ventes non clôturées par Vendeur / Caissier / Tablette
  /// pour contrôle dans Rapport X et avant Clôture Z.
  Map<String, ({int count, double totalMru})> get unclosedSalesByStaff {
    final map = <String, ({int count, double totalMru})>{};
    for (final o in completedOrders) {
      if (o.isTraining) continue;
      if (_lastZClosedAt != null &&
          o.paidAt != null &&
          !o.paidAt!.isAfter(_lastZClosedAt!)) {
        continue;
      }
      final label =
          (o.cashierName ?? o.serverName ?? o.staffName).trim().isNotEmpty
              ? (o.cashierName ?? o.serverName ?? o.staffName).trim()
              : 'Caisse';
      final prev = map[label] ?? (count: 0, totalMru: 0.0);
      map[label] = (
        count: prev.count + 1,
        totalMru: prev.totalMru + o.netTotal,
      );
    }
    return map;
  }

  /// Synchronisation complète multi-caisses & tablettes avant Clôture Z :
  /// 1) pousse la file locale en attente vers le Cloud
  /// 2) récupère toutes les ventes & tables ouvertes des autres caisses/tablettes
  Future<String> syncAllDevicesBeforeZ() async {
    int pushed = 0;
    if (pendingSyncCount > 0 || _erpFinancialDirty) {
      pushed = await syncPendingToCloud();
    }
    final catalogOk = await fetchCloudCatalog();
    await pullCloudLiveState();
    await fetchIncomingQrActivity();
    final byStaff = unclosedSalesByStaff;
    final totalTickets = byStaff.values.fold<int>(0, (s, v) => s + v.count);
    final totalMru = byStaff.values.fold<double>(0.0, (s, v) => s + v.totalMru);
    if (!catalogOk && accountOffline) {
      return '⚠️ Mode hors-ligne : $totalTickets ticket(s) locaux (${totalMru.toStringAsFixed(0)} MRU) · $pendingSyncCount en attente.';
    }
    return '✅ Synchro multi-caisses terminée : $totalTickets ticket(s) (${totalMru.toStringAsFixed(0)} MRU) sur ${byStaff.length} vendeur(s) · $pushed poussé(s), $pendingSyncCount en attente.';
  }

  bool _erpSyncScheduled = false;
  bool _erpFinancialDirty = false;
  Timer? _cloudAutoSyncTimer;
  Timer? _cloudLivePollTimer;
  int _cloudLiveRev = -1;
  bool _cloudLiveInFlight = false;

  void _startCloudAutoSyncTimer() {
    _cloudAutoSyncTimer?.cancel();
    _cloudLivePollTimer?.cancel();
    if (!_enablePersistence) return;
    _cloudAutoSyncTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (cloudJwtToken == null ||
          cloudJwtToken!.isEmpty ||
          isSyncing) {
        return;
      }
      if (pendingSyncCount > 0 || !cloudConnected || accountOffline) {
        syncPendingToCloud();
      }
    });
    // Real-time Cloud Multi-Device Sync (Tables, Open Orders & KDS) every 3s when online
    // + Full·Tek Market Multi-Terminal Live Sync (C1 ↔ C2 ↔ C3) every 6s (with automatic online recovery)
    // + ERP Treasury/Wallets/411/401/421/Back-Office Live Sync every 15s across all PCs
    _cloudLivePollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (cloudJwtToken == null || cloudJwtToken!.isEmpty) {
        return;
      }
      if (!accountOffline) {
        pullCloudLiveState();
      }
      _marketPollTick++;
      if (_marketPollTick % 2 == 0 &&
          (tenantModule == 'market' ||
              Uri.base.host.toLowerCase().contains('market.'))) {
        fetchMarketCloudState();
      }
      if (_marketPollTick % 5 == 0) {
        if (_erpFinancialDirty) {
          _syncErpFinancialStateToCloud();
        } else {
          _fetchErpFinancialStateFromCloud();
        }
        fetchBackOfficeData();
      }
    });
  }

  void _scheduleErpFinancialCloudSync() {
    _erpFinancialDirty = true;
    _saveToStorage();
    _scheduleLanLedgerPush(immediate: true);
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    if (_erpSyncScheduled) return;
    _erpSyncScheduled = true;
    Future.microtask(() async {
      _erpSyncScheduled = false;
      await _syncErpFinancialStateToCloud();
    });
  }

  void _persistErpFinancialLocalOnly() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _settlementsStorageKey,
        jsonEncode(
            thirdPartySettlements.take(400).map((e) => e.toJson()).toList()),
      );
      localStorageWrite(
        _scopedTreasuryKey,
        jsonEncode(treasuryMovements.take(500).map((m) => m.toJson()).toList()),
      );
      localStorageWrite(
        _scopedPayrollEmpKey,
        jsonEncode(payrollEmployees.map((e) => e.toJson()).toList()),
      );
      localStorageWrite(
        _scopedPayrollTxKey,
        jsonEncode(
            payrollTransactions.take(600).map((e) => e.toJson()).toList()),
      );
      localStorageWrite(
        _scopedDriversKey,
        jsonEncode(deliveryDrivers.map((d) => d.toJson()).toList()),
      );
      localStorageWrite(
        _scopedAccountingCapitalKey,
        jsonEncode({
          'capitalSocialMru': capitalSocialMru,
          if (capitalSocialUpdatedAt != null)
            'capitalSocialUpdatedAt': capitalSocialUpdatedAt,
          'assets': fixedAssets,
        }),
      );
      localStorageWrite(
        _scopedAssetCatsKey,
        jsonEncode(customAssetCategories),
      );
      localStorageWrite(
        _scopedWaiterApprovalKey,
        jsonEncode({
          'enabled': waiterOrdersRequireCashierApproval,
          if (waiterApprovalUpdatedAt != null)
            'updatedAt': waiterApprovalUpdatedAt,
        }),
      );
    } catch (_) {}
  }

  bool _applyErpFinancialStateMap(
    Map data, {
    bool persistLocal = true,
    bool notify = true,
  }) {
    bool updated = false;
    if (_ingestRemotePurgeEvents(data['purgeEvents'], pushLanAfter: false)) {
      updated = true;
    }
    // Merge settlements by id
    final rawSettl = (data['thirdPartySettlements'] as List?) ?? const [];
    final existingSIds = thirdPartySettlements.map((s) => s.id).toSet();
    for (final raw in rawSettl) {
      if (raw is! Map) continue;
      final s = ThirdPartySettlement.fromJson(Map<String, dynamic>.from(raw));
      if (existingSIds.add(s.id)) {
        thirdPartySettlements.add(s);
        updated = true;
      }
    }
    if (updated) {
      thirdPartySettlements.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }

    // Merge treasury movements by id (prefer RESOLVED over OPEN_INVESTIGATION)
    final rawMov = (data['treasuryMovements'] as List?) ?? const [];
    for (final raw in rawMov) {
      if (raw is! Map) continue;
      final m = TreasuryMovement.fromJson(Map<String, dynamic>.from(raw));
      final idx = treasuryMovements.indexWhere((x) => x.id == m.id);
      if (idx == -1) {
        treasuryMovements.add(m);
        updated = true;
      } else if (m.status == 'RESOLVED' &&
          treasuryMovements[idx].status == 'OPEN_INVESTIGATION') {
        treasuryMovements[idx] = m;
        updated = true;
      }
    }
    treasuryMovements.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    // Merge payroll employees by id (add missing AND update existing when cloud has newer state)
    final rawEmps = (data['payrollEmployees'] as List?) ?? const [];
    for (final raw in rawEmps) {
      if (raw is! Map) continue;
      final emp = PayrollEmployee.fromJson(Map<String, dynamic>.from(raw));
      final idx = payrollEmployees.indexWhere((e) => e.id == emp.id);
      if (idx == -1) {
        payrollEmployees.add(emp);
        updated = true;
      } else {
        final cur = payrollEmployees[idx];
        // Union-merge parallelLoans by id so an older Cloud/LAN snapshot can NEVER wipe out
        // a newly created Échelonnement (installment) or parallel loan!
        final mergedParallelById = <String, Map<String, dynamic>>{};
        for (final pl in cur.parallelLoans) {
          final pid = '${pl['id'] ?? ''}'.trim();
          if (pid.isEmpty) continue;
          mergedParallelById[pid] = Map<String, dynamic>.from(pl);
        }
        for (final pl in emp.parallelLoans) {
          final pid = '${pl['id'] ?? ''}'.trim();
          if (pid.isEmpty) continue;
          final existing = mergedParallelById[pid];
          if (existing == null) {
            mergedParallelById[pid] = Map<String, dynamic>.from(pl);
          } else {
            final curRem = ((existing['remainingMru'] ?? 0) as num).toDouble();
            final inRem = ((pl['remainingMru'] ?? 0) as num).toDouble();
            if (inRem < curRem) {
              mergedParallelById[pid] = Map<String, dynamic>.from(pl);
            }
          }
        }
        final mergedParallel = mergedParallelById.values.toList();
        final parallelChanged =
            mergedParallel.length != cur.parallelLoans.length ||
                mergedParallel.length != emp.parallelLoans.length;
        final changed = cur.name != emp.name ||
            cur.baseSalaryMru != emp.baseSalaryMru ||
            cur.monthlyBonusMru != emp.monthlyBonusMru ||
            cur.monthlyDeductionMru != emp.monthlyDeductionMru ||
            cur.currentMonthAdvancesMru != emp.currentMonthAdvancesMru ||
            cur.activeLoanBalanceMru != emp.activeLoanBalanceMru ||
            cur.monthlyLoanInstallmentMru != emp.monthlyLoanInstallmentMru ||
            parallelChanged ||
            cur.lastPaidMonth != emp.lastPaidMonth;
        if (changed) {
          payrollEmployees[idx] = emp.copyWith(parallelLoans: mergedParallel);
          updated = true;
        }
      }
    }

    // Merge payroll transactions by id
    final rawPt = (data['payrollTransactions'] as List?) ?? const [];
    final existingPtIds = payrollTransactions.map((t) => t.id).toSet();
    for (final raw in rawPt) {
      if (raw is! Map) continue;
      final pt = PayrollTransaction.fromJson(Map<String, dynamic>.from(raw));
      if (existingPtIds.add(pt.id)) {
        payrollTransactions.add(pt);
        updated = true;
      }
    }
    payrollTransactions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (_reconcilePayrollAdvancesFromTransactions()) {
      updated = true;
    }

    // Merge delivery drivers by id
    final rawDrivers = (data['deliveryDrivers'] as List?) ?? const [];
    for (final raw in rawDrivers) {
      if (raw is! Map) continue;
      final drv = DeliveryDriver.fromJson(Map<String, dynamic>.from(raw));
      if (drv.id.isEmpty || _deletedDriverIds.contains(drv.id)) continue;
      final idx = deliveryDrivers.indexWhere((d) => d.id == drv.id);
      if (idx == -1) {
        deliveryDrivers.add(drv);
        updated = true;
      } else {
        final cur = deliveryDrivers[idx];
        if (cur.name != drv.name ||
            cur.phone != drv.phone ||
            cur.vehicle != drv.vehicle ||
            cur.isActive != drv.isActive) {
          deliveryDrivers[idx] = drv;
          updated = true;
        }
      }
    }

    // Merge Capital Social (timestamped, never overwritten by older 0)
    if (data['capitalSocialMru'] != null) {
      final cloudCap = ((data['capitalSocialMru'] ?? 0) as num).toDouble();
      final cloudCapTs =
          DateTime.tryParse('${data['capitalSocialUpdatedAt'] ?? ''}')
                  ?.millisecondsSinceEpoch ??
              0;
      final localCapTs =
          DateTime.tryParse(capitalSocialUpdatedAt ?? '')
                  ?.millisecondsSinceEpoch ??
              0;
      if (cloudCapTs > localCapTs ||
          (localCapTs == 0 && cloudCap > 0 && capitalSocialMru == 0)) {
        if ((cloudCap - capitalSocialMru).abs() > 0.01 ||
            capitalSocialUpdatedAt != data['capitalSocialUpdatedAt']) {
          capitalSocialMru = cloudCap < 0 ? 0 : cloudCap;
          capitalSocialUpdatedAt = '${data['capitalSocialUpdatedAt'] ?? ''}'
                  .trim()
                  .isNotEmpty
              ? '${data['capitalSocialUpdatedAt']}'
              : DateTime.now().toIso8601String();
          updated = true;
        }
      }
    }

    // Merge Fixed Assets by id
    final rawAssets = (data['fixedAssets'] as List?) ?? const [];
    for (final raw in rawAssets) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final id = '${map['id'] ?? ''}'.trim();
      if (id.isEmpty || _deletedFixedAssetIds.contains(id)) continue;
      final idx = fixedAssets.indexWhere((a) => '${a['id'] ?? ''}' == id);
      if (idx == -1) {
        fixedAssets.add(map);
        updated = true;
      } else if (jsonEncode(fixedAssets[idx]) != jsonEncode(map)) {
        fixedAssets[idx] = map;
        updated = true;
      }
    }

    // Merge Custom Asset Categories
    final rawCats = (data['customAssetCategories'] as List?) ?? const [];
    for (final raw in rawCats) {
      final c = '$raw'.trim();
      if (c.isNotEmpty && !customAssetCategories.contains(c)) {
        customAssetCategories.add(c);
        updated = true;
      }
    }

    // Merge waiterOrdersRequireCashierApproval
    if (data['waiterOrdersRequireCashierApproval'] is bool) {
      final cloudVal = data['waiterOrdersRequireCashierApproval'] == true;
      final cloudTs =
          DateTime.tryParse('${data['waiterApprovalUpdatedAt'] ?? ''}')
                  ?.millisecondsSinceEpoch ??
              0;
      final localTs =
          DateTime.tryParse(waiterApprovalUpdatedAt ?? '')
                  ?.millisecondsSinceEpoch ??
              0;
      if (cloudTs > localTs) {
        if (waiterOrdersRequireCashierApproval != cloudVal) {
          waiterOrdersRequireCashierApproval = cloudVal;
          updated = true;
        }
        waiterApprovalUpdatedAt = '${data['waiterApprovalUpdatedAt']}';
      }
    }

    // Merge multi-terminal X/Z state (lastZClosedAt, closedOrderIdsInZ, closingsZ)
    final remoteZAtStr = '${data['lastZClosedAt'] ?? ''}'.trim();
    if (remoteZAtStr.isNotEmpty) {
      final remoteZAt = DateTime.tryParse(remoteZAtStr);
      if (remoteZAt != null &&
          (_lastZClosedAt == null || remoteZAt.isAfter(_lastZClosedAt!))) {
        _lastZClosedAt = remoteZAt;
        updated = true;
      }
    }
    final rawClosedOrd = data['closedOrderIdsInZ'];
    if (rawClosedOrd is List) {
      for (final id in rawClosedOrd) {
        final s = '$id'.trim();
        if (s.isNotEmpty && _closedOrderIdsInZ.add(s)) {
          updated = true;
        }
      }
    }
    final rawClosingsZ = data['closingsZ'];
    if (rawClosingsZ is List && rawClosingsZ.isNotEmpty) {
      final existingZIds = _closingsZ.map((z) => z.id).toSet();
      bool addedZ = false;
      for (final rawZ in rawClosingsZ.whereType<Map>()) {
        final zm = Map<String, dynamic>.from(rawZ);
        final zid = '${zm['id'] ?? ''}'.trim();
        if (zid.isEmpty || !existingZIds.add(zid)) continue;
        final rawOtherCnt = zm['other_wallets_counted'] as Map?;
        final rawOtherExp = zm['other_wallets_expected'] as Map?;
        _closingsZ.add(
          CashClosingZ(
            id: zid,
            closedAt: DateTime.tryParse('${zm['closed_at'] ?? zm['closedAt'] ?? ''}') ??
                DateTime.now(),
            cashierName: '${zm['cashier_name'] ?? zm['cashierName'] ?? 'Caissier'}',
            countedCashMru: ((zm['counted_cash_mru'] ?? zm['countedCashMru'] ?? 0) as num).toDouble(),
            expectedCashMru: ((zm['expected_cash_mru'] ?? zm['expectedCashMru'] ?? 0) as num).toDouble(),
            salesCashMru: ((zm['sales_cash_mru'] ?? zm['salesCashMru'] ?? 0) as num).toDouble(),
            clientCashInMru: ((zm['client_cash_in_mru'] ?? zm['clientCashInMru'] ?? 0) as num).toDouble(),
            supplierCashOutMru: ((zm['supplier_cash_out_mru'] ?? zm['supplierCashOutMru'] ?? 0) as num).toDouble(),
            countedBankilyMru: ((zm['counted_bankily_mru'] ?? zm['countedBankilyMru'] ?? 0) as num).toDouble(),
            expectedBankilyMru: ((zm['expected_bankily_mru'] ?? zm['expectedBankilyMru'] ?? 0) as num).toDouble(),
            countedMasriviMru: ((zm['counted_masrivi_mru'] ?? zm['countedMasriviMru'] ?? 0) as num).toDouble(),
            expectedMasriviMru: ((zm['expected_masrivi_mru'] ?? zm['expectedMasriviMru'] ?? 0) as num).toDouble(),
            countedSedadMru: ((zm['counted_sedad_mru'] ?? zm['countedSedadMru'] ?? 0) as num).toDouble(),
            expectedSedadMru: ((zm['expected_sedad_mru'] ?? zm['expectedSedadMru'] ?? 0) as num).toDouble(),
            countedBimbankMru: ((zm['counted_bimbank_mru'] ?? zm['countedBimbankMru'] ?? 0) as num).toDouble(),
            expectedBimbankMru: ((zm['expected_bimbank_mru'] ?? zm['expectedBimbankMru'] ?? 0) as num).toDouble(),
            countedClickMru: ((zm['counted_click_mru'] ?? zm['countedClickMru'] ?? 0) as num).toDouble(),
            expectedClickMru: ((zm['expected_click_mru'] ?? zm['expectedClickMru'] ?? 0) as num).toDouble(),
            otherWalletsCounted: rawOtherCnt == null
                ? const {}
                : rawOtherCnt.map((k, v) => MapEntry('$k', (v as num?)?.toDouble() ?? 0.0)),
            otherWalletsExpected: rawOtherExp == null
                ? const {}
                : rawOtherExp.map((k, v) => MapEntry('$k', (v as num?)?.toDouble() ?? 0.0)),
            karniIssuedMru: ((zm['karni_issued_mru'] ?? zm['karniIssuedMru'] ?? 0) as num).toDouble(),
            ordersCount: ((zm['orders_count'] ?? zm['ordersCount'] ?? 0) as num).toInt(),
            remakesCount: ((zm['remakes_count'] ?? zm['remakesCount'] ?? 0) as num).toInt(),
            frozenReceipt80mm:
                '${zm['frozen_receipt_80mm'] ?? zm['frozenReceipt80mm'] ?? ''}',
          ),
        );
        addedZ = true;
      }
      if (addedZ) {
        _closingsZ.sort((a, b) => b.closedAt.compareTo(a.closedAt));
        updated = true;
      }
    }

    if (updated) {
      if (persistLocal) _persistErpFinancialLocalOnly();
      if (notify) notifyListeners();
    }
    return updated;
  }

  /// Synchronisation manuelle ou à l'ouverture de Paie / Trésorerie / Comptabilité :
  /// pousse les modifications locales si besoin puis récupère & fusionne l'état Cloud.
  Future<bool> refreshErpFinancialState() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return false;
    }
    if (_erpFinancialDirty ||
        payrollEmployees.isNotEmpty ||
        payrollTransactions.isNotEmpty ||
        capitalSocialMru > 0 ||
        fixedAssets.isNotEmpty) {
      final ok = await _syncErpFinancialStateToCloud();
      if (ok) return true;
    }
    await _fetchErpFinancialStateFromCloud();
    return true;
  }

  Future<bool> _syncErpFinancialStateToCloud() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return false;
    }
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/backoffice/erp-state',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $cloudJwtToken',
        },
        body: jsonEncode({
          'thirdPartySettlements':
              thirdPartySettlements.take(400).map((e) => e.toJson()).toList(),
          'treasuryMovements':
              treasuryMovements.take(500).map((m) => m.toJson()).toList(),
          'payrollEmployees':
              payrollEmployees.map((e) => e.toJson()).toList(),
          'payrollTransactions':
              payrollTransactions.take(600).map((t) => t.toJson()).toList(),
          'deliveryDrivers':
              deliveryDrivers.map((d) => d.toJson()).toList(),
          if (_deletedDriverIds.isNotEmpty)
            'deletedDeliveryDriverIds': _deletedDriverIds.toList(),
          'capitalSocialMru': capitalSocialMru,
          if (capitalSocialUpdatedAt != null)
            'capitalSocialUpdatedAt': capitalSocialUpdatedAt,
          'fixedAssets': fixedAssets,
          if (_deletedFixedAssetIds.isNotEmpty)
            'deletedFixedAssetIds': _deletedFixedAssetIds.toList(),
          'customAssetCategories': customAssetCategories,
          'waiterOrdersRequireCashierApproval':
              waiterOrdersRequireCashierApproval,
          if (waiterApprovalUpdatedAt != null)
            'waiterApprovalUpdatedAt': waiterApprovalUpdatedAt,
          if (_lastZClosedAt != null)
            'lastZClosedAt': _lastZClosedAt!.toIso8601String(),
          if (_closedOrderIdsInZ.isNotEmpty)
            'closedOrderIdsInZ': _closedOrderIdsInZ.take(500).toList(),
          if (_closingsZ.isNotEmpty)
            'closingsZ': _closingsZ.take(60).map((z) => z.toSyncJson()).toList(),
          'appliedPurgeIds': _appliedPurgeIds.toList(),
        }),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        try {
          final merged = jsonDecode(res.body);
          if (merged is Map) {
            _applyErpFinancialStateMap(merged);
          }
        } catch (_) {}
        _erpFinancialDirty = false;
        _saveToStorage();
        notifyListeners();
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _fetchErpFinancialStateFromCloud() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    try {
      final res = await _httpRequest(
        'GET',
        '$apiBaseUrl/api/pos/backoffice/erp-state',
        headers: {
          'Authorization': 'Bearer $cloudJwtToken',
          'Accept': 'application/json',
        },
      );
      if (res.statusCode < 200 || res.statusCode >= 300) return;
      if (accountOffline || !cloudConnected) {
        accountOffline = false;
        cloudConnected = true;
      }
      final data = jsonDecode(res.body);
      if (data is! Map) return;
      // Si le poste n'a aucune modif locale ERP en attente et que le Cloud a été vidé (ex: purge pré-v189), nettoyer localement
      if (!_erpFinancialDirty) {
        final rawSettl = data['thirdPartySettlements'];
        if (rawSettl is List &&
            rawSettl.isEmpty &&
            thirdPartySettlements.isNotEmpty) {
          thirdPartySettlements.clear();
          _saveThirdPartySettlements();
        }
        final rawMov = data['treasuryMovements'];
        if (rawMov is List &&
            rawMov.isEmpty &&
            treasuryMovements.isNotEmpty) {
          treasuryMovements.clear();
          _saveTreasuryMovements();
        }
      }
      _applyErpFinancialStateMap(data);
    } catch (_) {}
  }

  void _saveTreasuryMovements() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _scopedTreasuryKey,
        jsonEncode(treasuryMovements.take(500).map((m) => m.toJson()).toList()),
      );
      _scheduleErpFinancialCloudSync();
      unawaited(pushLanRelayState());
    } catch (_) {}
  }

  void _restoreTreasuryMovements() {
    try {
      final raw = localStorageRead(_scopedTreasuryKey) ??
          localStorageRead(_treasuryStorageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      final existingIds = treasuryMovements.map((m) => m.id).toSet();
      for (final item in list.whereType<Map>()) {
        final m = TreasuryMovement.fromJson(Map<String, dynamic>.from(item));
        if (existingIds.add(m.id)) treasuryMovements.add(m);
      }
      treasuryMovements.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (_) {}
  }

  void _savePayrollEmployees() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _scopedPayrollEmpKey,
        jsonEncode(payrollEmployees.map((e) => e.toJson()).toList()),
      );
      _scheduleErpFinancialCloudSync();
    } catch (_) {}
  }

  void _restorePayrollEmployees() {
    try {
      final raw = localStorageRead(_scopedPayrollEmpKey) ??
          localStorageRead(_payrollEmpStorageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      for (final item in list.whereType<Map>()) {
        final emp = PayrollEmployee.fromJson(Map<String, dynamic>.from(item));
        if (!payrollEmployees.any((e) => e.id == emp.id)) {
          payrollEmployees.add(emp);
        }
      }
    } catch (_) {}
  }

  void _savePayrollTransactions() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
        _scopedPayrollTxKey,
        jsonEncode(
            payrollTransactions.take(600).map((e) => e.toJson()).toList()),
      );
      _scheduleErpFinancialCloudSync();
      unawaited(pushLanRelayState());
    } catch (_) {}
  }

  void _restorePayrollTransactions() {
    try {
      final raw = localStorageRead(_scopedPayrollTxKey) ??
          localStorageRead(_payrollTxStorageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      final existingIds = payrollTransactions.map((t) => t.id).toSet();
      for (final item in list.whereType<Map>()) {
        final pt = PayrollTransaction.fromJson(Map<String, dynamic>.from(item));
        if (existingIds.add(pt.id)) payrollTransactions.add(pt);
      }
      payrollTransactions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _reconcilePayrollAdvancesFromTransactions();
    } catch (_) {}
  }

  /// Recalcule strictement `currentMonthAdvancesMru` depuis le journal `payrollTransactions`
  /// (toutes les avances `AV-421-*` ET achats internes caisse `ACH-421-*` depuis la dernière paie)
  /// pour empêcher tout écrasement par une synchro Cloud/LAN plus ancienne.
  bool _reconcilePayrollAdvancesFromTransactions() {
    bool changed = false;
    for (int i = 0; i < payrollEmployees.length; i++) {
      final emp = payrollEmployees[i];
      double sumAdv = 0.0;
      bool foundAnyTx = false;
      for (final t in payrollTransactions) {
        if (t.employeeId != emp.id) continue;
        if (t.type == 'SALARY_PAYOUT') break;
        if (t.type == 'ADVANCE') {
          sumAdv += t.amountMru;
          foundAnyTx = true;
        }
      }
      if (foundAnyTx && (sumAdv - emp.currentMonthAdvancesMru).abs() > 0.01) {
        payrollEmployees[i] = emp.copyWith(currentMonthAdvancesMru: sumAdv);
        changed = true;
      }
    }
    return changed;
  }

  String normalizeTreasuryAccount(String raw) {
    final low = raw.trim().toLowerCase();
    if (low.contains('patron') ||
        low.contains('proprio') ||
        low.contains('propriétaire') ||
        low.contains('proprietaire') ||
        low.contains('owner')) {
      return 'Caisse Patron';
    }
    if (low.contains('centrale') || low.contains('coffre')) {
      return 'Caisse Centrale';
    }
    if (low.contains('bankily')) return 'Bankily';
    if (low.contains('masrivi') || low.contains('masrvi')) return 'Masrivi';
    if (low.contains('sedad')) return 'Sedad';
    if (low.contains('bimbank') ||
        low.contains('bim-bank') ||
        low.contains('bim bank')) {
      return 'Bimbank';
    }
    if (low.contains('click')) return 'Click';
    if (low.contains('virement') ||
        low.contains('banque') ||
        low.contains('chèque') ||
        low.contains('cheque')) {
      return 'Virement Bancaire';
    }
    // Match any other active/known Mauritanian or custom wallet (Amanty, BCI-Pay, GazaPay, etc.)
    for (final w in allAvailableWallets) {
      final wl = w.trim().toLowerCase();
      if (wl.isNotEmpty && (low == wl || low.contains(wl))) {
        return w.trim();
      }
    }
    return 'Cash (Tiroir POS)';
  }

  /// Option activable : vérifie que le compte trésorerie (Caisse / Portefeuille / Banque)
  /// dispose d'un solde suffisant (> 0 et >= montant) avant tout règlement ou dépense.
  String? checkTreasurySufficientForPayout(
    String accountOrMethod,
    double amountMru,
  ) {
    if (!market.blockNegativeTreasuryPayout) return null;
    final normAcc = normalizeTreasuryAccount(accountOrMethod);
    final bal = computeTreasuryBalances()[normAcc] ?? 0.0;
    if (bal <= 0.001 || amountMru > bal + 0.01) {
      return '⛔ Solde trésorerie insuffisant sur $normAcc (Disponible : ${bal.toStringAsFixed(0)} MRU < Règlement : ${amountMru.toStringAsFixed(0)} MRU).';
    }
    return null;
  }

  DateTime _parseDocAsOfTime(String createdAt, String docDate) {
    final raw = createdAt.trim();
    if (raw.isNotEmpty) {
      final norm = raw.contains('T') ? raw : raw.replaceFirst(' ', 'T');
      final parsed = DateTime.tryParse(norm);
      if (parsed != null) return parsed.toLocal();
    }
    final d = DateTime.tryParse(docDate.trim());
    if (d != null) return DateTime(d.year, d.month, d.day, 12, 0);
    return DateTime(2000);
  }

  /// Répartition exacte des espèces (Cash net de rendu monnaie) par Tiroir de Caisse (C1, C2, C3, Back-Office).
  /// Si [asOf] est fourni, calcule le solde historique exact à cette date & heure.
  Map<String, double> computeCashByTerminal({DateTime? asOf}) {
    final byTerm = <String, double>{};
    final isMarket = tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    if (isMarket) {
      for (final t in market.activeTerminals) {
        byTerm[t.code.trim().toUpperCase()] = 0.0;
      }
    }
    for (final o in completedOrders) {
      if (o.isTraining) continue;
      if (asOf != null && (o.paidAt ?? o.createdAt).toLocal().isAfter(asOf)) {
        continue;
      }
      final code = terminalCodeOfOrder(o);
      double cashDelta = 0.0;
      for (final pe in o.payments) {
        final k = pe.method == PaymentMethod.otherWallet
            ? normalizeTreasuryAccount(pe.displayLabel)
            : normalizeTreasuryAccount(pe.method.name);
        if (k == 'Cash (Tiroir POS)') {
          cashDelta += pe.amountMru;
        }
      }
      if (o.changeDue > 0) {
        cashDelta -= o.changeDue;
      }
      if (cashDelta.abs() > 0.001 || byTerm.containsKey(code)) {
        byTerm[code] = (byTerm[code] ?? 0.0) + cashDelta;
      }
    }
    return byTerm;
  }

  /// Calcul complet & exact en temps réel (ou à une date/heure historique [asOf]) de chaque compte de trésorerie :
  /// 530 Cash (Tiroir POS), 531 Caisse Centrale, 517 Wallets (Bankily, Masrivi, Sedad, Bimbank, Click, Amanty, BCI-Pay...), 512 Banque.
  /// [terminalFilter] = 'ALL' (Consolidé tous postes + Back-Office) ou un code caisse précis ('C1', 'C2', 'C3', 'BACK-OFFICE').
  Map<String, double> computeTreasuryBalances({
    String terminalFilter = 'ALL',
    DateTime? asOf,
  }) {
    final normFilter = terminalFilter.trim().toUpperCase();
    final filterPosOnly =
        normFilter != 'ALL' && normFilter.isNotEmpty && normFilter != 'BACK-OFFICE';
    final filterBoOnly = normFilter == 'BACK-OFFICE';

    final balances = <String, double>{
      for (final acct in dynamicTreasuryAccounts) acct: 0.0,
    };

    // 1. Ventes POS multi-caisses (inclut le rendu de monnaie Cash en sortie physique du tiroir)
    for (final o in completedOrders) {
      if (o.isTraining) continue;
      if (asOf != null && (o.paidAt ?? o.createdAt).toLocal().isAfter(asOf)) {
        continue;
      }
      if (normFilter != 'ALL' && normFilter.isNotEmpty) {
        if (terminalCodeOfOrder(o) != normFilter) continue;
      }
      for (final pe in o.payments) {
        if (pe.method == PaymentMethod.karni) continue;
        final k = pe.method == PaymentMethod.otherWallet
            ? normalizeTreasuryAccount(pe.displayLabel)
            : normalizeTreasuryAccount(pe.method.name);
        balances[k] = (balances[k] ?? 0) + pe.amountMru;
      }
      if (o.changeDue > 0) {
        balances['Cash (Tiroir POS)'] =
            (balances['Cash (Tiroir POS)'] ?? 0) - o.changeDue;
      }
    }

    if (filterPosOnly) {
      return balances;
    }

    // 2. Règlements Clients (411) & Paiements Fournisseurs (401) [hors réajustements & compensations purement comptables]
    for (final s in thirdPartySettlements) {
      if (asOf != null && s.createdAt.toLocal().isAfter(asOf)) continue;
      final src = s.source.toUpperCase();
      if (src == 'ADJUSTMENT' || src == 'COMPENSATION') continue;
      if (filterBoOnly && src == 'POS') continue;
      final k = normalizeTreasuryAccount(s.paymentMethod);
      if (s.tierType == 'CLIENT_411') {
        balances[k] = (balances[k] ?? 0) + s.amountMru;
      } else if (s.tierType == 'SUPPLIER_401') {
        balances[k] = (balances[k] ?? 0) - s.amountMru;
      }
    }

    // 3. Factures & BL B2B encaissés (hors Devis & Convertis ; inclut les remboursements Avoirs négatifs),
    //    Achats payés (inclut les remboursements Retours Fournisseurs négatifs) & Dépenses Back-Office
    for (final inv in restoInvoices) {
      if (inv.isDevis || inv.isConverted) continue;
      if (asOf != null &&
          _parseDocAsOfTime(inv.createdAt, inv.docDate).isAfter(asOf)) {
        continue;
      }
      final pm = inv.payMethod.toLowerCase();
      if (pm.contains('imputation') || pm.contains('acompte') || pm.contains('avance')) {
        continue;
      }
      if (inv.paidMru.abs() > 0.001) {
        final k = normalizeTreasuryAccount(inv.payMethod);
        balances[k] = (balances[k] ?? 0) + inv.paidMru;
      }
    }
    for (final pur in restoPurchases) {
      if (asOf != null &&
          _parseDocAsOfTime(pur.createdAt, pur.docDate).isAfter(asOf)) {
        continue;
      }
      final pm = pur.payMethod.toLowerCase();
      if (pm.contains('imputation') || pm.contains('acompte') || pm.contains('avance')) {
        continue;
      }
      if (pur.paidMru.abs() > 0.001) {
        final k = normalizeTreasuryAccount(pur.payMethod);
        balances[k] = (balances[k] ?? 0) - pur.paidMru;
      }
    }
    for (final exp in restoExpenses) {
      if (exp.payMethod.toLowerCase() == 'stock') continue;
      if (asOf != null &&
          _parseDocAsOfTime('', exp.expenseDate).isAfter(asOf)) {
        continue;
      }
      final k = normalizeTreasuryAccount(exp.payMethod);
      balances[k] = (balances[k] ?? 0) - exp.amountMru;
    }

    // 4. Décaissements Paie / Avances / Prêts Employés (421) [hors achats internes compensés 421/411]
    for (final pt in payrollTransactions) {
      if (asOf != null && pt.createdAt.toLocal().isAfter(asOf)) continue;
      if (pt.treasuryAccount.toLowerCase().contains('compensation')) continue;
      final k = normalizeTreasuryAccount(pt.treasuryAccount);
      balances[k] = (balances[k] ?? 0) - pt.amountMru;
    }

    // 5. Virements Inter-Comptes (580) & Réajustements de Trésorerie validés
    for (final m in treasuryMovements) {
      if (asOf != null && m.createdAt.toLocal().isAfter(asOf)) continue;
      if (m.type == 'TRANSFER_580') {
        final fromK = normalizeTreasuryAccount(m.fromAccount);
        final toK = normalizeTreasuryAccount(m.toAccount);
        balances[fromK] = (balances[fromK] ?? 0) - m.amountMru;
        balances[toK] = (balances[toK] ?? 0) + m.amountMru;
      } else if (m.type == 'ADJUSTMENT' &&
          (m.status == 'VALIDATED' || m.status == 'RESOLVED')) {
        final k = normalizeTreasuryAccount(m.fromAccount);
        balances[k] = (balances[k] ?? 0) + m.amountMru;
      }
    }

    return balances;
  }

  /// Virement Inter-Comptes (Compte 580) dans tous les sens :
  /// Portefeuille <-> Portefeuille, Tiroir POS <-> Caisse Centrale, Caisse Centrale <-> Banque/Wallet.
  String? recordTreasuryTransfer({
    required String fromAccount,
    required String toAccount,
    required double amountMru,
    String reason = '',
  }) {
    final fromK = normalizeTreasuryAccount(fromAccount);
    final toK = normalizeTreasuryAccount(toAccount);
    if (fromK == toK) {
      return 'Sélectionnez deux comptes différents.';
    }
    if (amountMru <= 0) return 'Montant du virement invalide.';
    final now = DateTime.now();
    final mv = TreasuryMovement(
      id: 'VIR-${now.millisecondsSinceEpoch % 100000}',
      type: 'TRANSFER_580',
      fromAccount: fromK,
      toAccount: toK,
      amountMru: amountMru,
      status: 'VALIDATED',
      reason: reason.trim().isNotEmpty
          ? reason.trim()
          : 'Virement interne $fromK → $toK',
      staffName: _currentStaff?.name ?? 'Gérant',
      createdAt: now,
    );
    treasuryMovements.insert(0, mv);
    _saveTreasuryMovements();
    logAuditEvent(
      action: 'VIREMENT_TRESORERIE_580',
      ticketNumber: mv.id,
      comment:
          '$fromK → $toK · ${amountMru.toStringAsFixed(0)} MRU${reason.trim().isNotEmpty ? ' · ${reason.trim()}' : ''}',
    );
    notifyListeners();
    return null;
  }

  /// Inventaire physique d'un compte / portefeuille :
  /// - [openInvestigation] = false : réajuste immédiatement le solde théorique vers [countedMru].
  /// - [openInvestigation] = true  : ouvre une ENQUÊTE D'ÉCART rouge sans masquer l'anomalie.
  TreasuryMovement recordTreasuryInventoryCheck({
    required String account,
    required double countedMru,
    required bool openInvestigation,
    required String reason,
  }) {
    final accKey = normalizeTreasuryAccount(account);
    final balances = computeTreasuryBalances();
    final theo = balances[accKey] ?? 0.0;
    final diff = countedMru - theo;
    final now = DateTime.now();
    final mv = TreasuryMovement(
      id: '${openInvestigation ? 'ENQ' : 'INV'}-${now.millisecondsSinceEpoch % 100000}',
      type: openInvestigation ? 'INVESTIGATION' : 'ADJUSTMENT',
      fromAccount: accKey,
      amountMru: diff,
      theoreticalMru: theo,
      countedMru: countedMru,
      status: openInvestigation ? 'OPEN_INVESTIGATION' : 'VALIDATED',
      reason: reason.trim().isNotEmpty
          ? reason.trim()
          : (openInvestigation
              ? 'Enquête ouverte sur écart de trésorerie'
              : 'Inventaire physique / réajustement'),
      staffName: _currentStaff?.name ?? 'Gérant',
      createdAt: now,
    );
    treasuryMovements.insert(0, mv);
    _saveTreasuryMovements();
    logAuditEvent(
      action: openInvestigation
          ? 'ENQUETE_ECART_TRESORERIE'
          : 'INVENTAIRE_TRESORERIE',
      ticketNumber: mv.id,
      comment:
          '[$accKey] Théorique: ${theo.toStringAsFixed(0)} | Compté: ${countedMru.toStringAsFixed(0)} | Écart: ${diff >= 0 ? '+' : ''}${diff.toStringAsFixed(0)} MRU · ${mv.reason}',
    );
    notifyListeners();
    return mv;
  }

  void addTreasuryInvestigationComment(String movementId, String comment) {
    final clean = comment.trim();
    if (clean.isEmpty) return;
    final idx = treasuryMovements.indexWhere((m) => m.id == movementId);
    if (idx == -1) return;
    final cur = treasuryMovements[idx];
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final stamp =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')} $hh:$mm';
    final nextReason =
        '${cur.reason} | [$stamp ${_currentStaff?.name ?? 'Gérant'}]: $clean';
    treasuryMovements[idx] = cur.copyWith(reason: nextReason);
    _saveTreasuryMovements();
    notifyListeners();
  }

  void resolveTreasuryInvestigation(
    String movementId, {
    required bool applyAdjustment,
    required String resolutionNote,
  }) {
    final idx = treasuryMovements.indexWhere((m) => m.id == movementId);
    if (idx == -1) return;
    final cur = treasuryMovements[idx];
    final nextNote =
        '${cur.reason} | Clôture: ${resolutionNote.trim().isEmpty ? 'Résolu' : resolutionNote.trim()}';
    treasuryMovements[idx] = cur.copyWith(
      type: applyAdjustment ? 'ADJUSTMENT' : 'INVESTIGATION',
      status: 'RESOLVED',
      reason: nextNote,
    );
    _saveTreasuryMovements();
    logAuditEvent(
      action: 'CLOTURE_ENQUETE_TRESORERIE',
      ticketNumber: cur.id,
      comment:
          '[${cur.fromAccount}] ${applyAdjustment ? 'Écart réajusté (${cur.amountMru.toStringAsFixed(0)} MRU)' : 'Mouvement régularisé hors ajustement'} · $resolutionNote',
    );
    notifyListeners();
  }

  /// Grand Livre chronologique détaillé d'un compte de trésorerie précis :
  /// rassemble toutes les Ventes POS, Règlements Clients 411, Paiements Fournisseurs 401,
  /// Factures B2B, Achats, Dépenses, Paie/Avances/Prêts 421, Virements 580 et Réajustements.
  List<({DateTime date, String piece, String category, String label, double deltaMru})>
      accountLedgerEntries(String accountName, {String terminalFilter = 'ALL'}) {
    final target = normalizeTreasuryAccount(accountName);
    final normFilter = terminalFilter.trim().toUpperCase();
    final filterPosOnly =
        normFilter != 'ALL' && normFilter.isNotEmpty && normFilter != 'BACK-OFFICE';
    final entries = <({DateTime date, String piece, String category, String label, double deltaMru})>[];

    // 1. Ventes POS multi-caisses & Rendu monnaie
    for (final o in completedOrders) {
      if (o.isTraining) continue;
      final termCode = terminalCodeOfOrder(o);
      if (normFilter != 'ALL' && normFilter.isNotEmpty && termCode != normFilter) {
        continue;
      }
      final dt = (o.paidAt ?? o.createdAt).toLocal();
      for (final pe in o.payments) {
        if (pe.method == PaymentMethod.karni) continue;
        final k = pe.method == PaymentMethod.otherWallet
            ? normalizeTreasuryAccount(pe.displayLabel)
            : normalizeTreasuryAccount(pe.method.name);
        if (k == target && pe.amountMru.abs() > 0.001) {
          entries.add((
            date: dt,
            piece: o.ticketNumber,
            category: 'VENTE $termCode',
            label:
                'Ticket ${o.ticketNumber} ($termCode)${o.tableCode != null ? ' · Table ${o.tableCode}' : ''}${o.customerName?.isNotEmpty == true ? ' · ${o.customerName}' : ''}',
            deltaMru: pe.amountMru,
          ));
        }
      }
      if (o.changeDue > 0 && target == 'Cash (Tiroir POS)') {
        entries.add((
          date: dt,
          piece: o.ticketNumber,
          category: 'RENDU MONNAIE',
          label: 'Monnaie rendue en espèces s/ticket ${o.ticketNumber} ($termCode)',
          deltaMru: -o.changeDue,
        ));
      }
    }

    if (filterPosOnly) {
      entries.sort((a, b) => b.date.compareTo(a.date));
      return entries;
    }

    // 2. Règlements Clients (411) & Paiements Fournisseurs (401)
    for (final s in thirdPartySettlements) {
      if (s.source.toUpperCase() == 'ADJUSTMENT') continue;
      final k = normalizeTreasuryAccount(s.paymentMethod);
      if (k != target) continue;
      final isClient = s.tierType == 'CLIENT_411';
      entries.add((
        date: s.createdAt.toLocal(),
        piece: s.id,
        category: isClient ? 'CLIENT 411' : 'FOURN. 401',
        label:
            '${s.tierRef} · ${s.tierName}${s.note.isNotEmpty ? ' · ${s.note}' : ''}',
        deltaMru: isClient ? s.amountMru : -s.amountMru,
      ));
    }

    // Helper so date-only Back-Office docs (YYYY-MM-DD) sort cleanly on their day
    // instead of appearing buried at 00:00 below morning POS tickets.
    DateTime parseBackOfficeDocDate(String rawDate) {
      final parsed = DateTime.tryParse(rawDate);
      if (parsed == null) return DateTime.now();
      if (rawDate.trim().length <= 10) {
        final now = DateTime.now();
        final isToday = parsed.year == now.year &&
            parsed.month == now.month &&
            parsed.day == now.day;
        return isToday
            ? DateTime(parsed.year, parsed.month, parsed.day, now.hour, now.minute)
            : DateTime(parsed.year, parsed.month, parsed.day, 23, 59);
      }
      return parsed.toLocal();
    }

    // 3. Factures B2B encaissées, Achats & Dépenses Back-Office
    for (final inv in restoInvoices) {
      if (inv.paidMru <= 0) continue;
      if (normalizeTreasuryAccount(inv.payMethod) != target) continue;
      final dt = parseBackOfficeDocDate(inv.docDate);
      entries.add((
        date: dt,
        piece: inv.docNumber,
        category: 'FACTURE B2B',
        label: 'Encaissement ${inv.docNumber} · ${inv.clientName}',
        deltaMru: inv.paidMru,
      ));
    }
    for (final pur in restoPurchases) {
      if (pur.paidMru <= 0) continue;
      if (normalizeTreasuryAccount(pur.payMethod) != target) continue;
      final dt = parseBackOfficeDocDate(pur.docDate);
      entries.add((
        date: dt,
        piece: pur.docNumber,
        category: 'ACHAT STOCK',
        label: 'Achat ${pur.docNumber} · ${pur.supplierName}',
        deltaMru: -pur.paidMru,
      ));
    }
    for (final exp in restoExpenses) {
      if (exp.payMethod.toLowerCase() == 'stock') continue;
      if (normalizeTreasuryAccount(exp.payMethod) != target) continue;
      final dt = parseBackOfficeDocDate(exp.expenseDate);
      entries.add((
        date: dt,
        piece: exp.ref.isNotEmpty ? exp.ref : 'DEP-${exp.id}',
        category: 'DÉPENSE',
        label: '${exp.category} · ${exp.label}',
        deltaMru: -exp.amountMru,
      ));
    }

    // 4. Paie, Avances & Prêts Employés (421)
    for (final pt in payrollTransactions) {
      if (normalizeTreasuryAccount(pt.treasuryAccount) != target) continue;
      entries.add((
        date: pt.createdAt.toLocal(),
        piece: pt.id,
        category: 'PAIE 421',
        label: '${pt.employeeRef} · ${pt.employeeName} · ${pt.note}',
        deltaMru: -pt.amountMru,
      ));
    }

    // 5. Virements Inter-Comptes (580) & Réajustements validés
    for (final m in treasuryMovements) {
      if (m.type == 'TRANSFER_580') {
        final fromK = normalizeTreasuryAccount(m.fromAccount);
        final toK = normalizeTreasuryAccount(m.toAccount);
        if (fromK == target) {
          entries.add((
            date: m.createdAt.toLocal(),
            piece: m.id,
            category: 'VIREMENT 580',
            label: 'Sortie vers $toK · ${m.reason}',
            deltaMru: -m.amountMru,
          ));
        }
        if (toK == target) {
          entries.add((
            date: m.createdAt.toLocal(),
            piece: m.id,
            category: 'VIREMENT 580',
            label: 'Entrée depuis $fromK · ${m.reason}',
            deltaMru: m.amountMru,
          ));
        }
      } else if (m.type == 'ADJUSTMENT' &&
          (m.status == 'VALIDATED' || m.status == 'RESOLVED')) {
        if (normalizeTreasuryAccount(m.fromAccount) == target) {
          entries.add((
            date: m.createdAt.toLocal(),
            piece: m.id,
            category: 'RÉAJUSTEMENT',
            label: m.reason,
            deltaMru: m.amountMru,
          ));
        }
      }
    }

    entries.sort((a, b) => b.date.compareTo(a.date));
    return entries;
  }

  // =========================================================================
  // PAIE EMPLOYÉS (421), AVANCES MULTIPLES & PRÊTS CUMULÉS (MAURITANIE)
  // =========================================================================

  String get currentMonthKey {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  String get nextPayrollAccountRef {
    int maxSeq = 0;
    for (final e in payrollEmployees) {
      final m = RegExp(r'^421(\d+)$').firstMatch(e.accountRef.trim());
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxSeq) maxSeq = n;
      }
    }
    final next = (maxSeq > 0 ? maxSeq : payrollEmployees.length) + 1;
    return '421${next.toString().padLeft(3, '0')}';
  }

  PayrollEmployee upsertPayrollEmployee({
    String? existingId,
    required String name,
    String roleLabel = 'Employé',
    String phone = '',
    required double baseSalaryMru,
    double monthlyBonusMru = 0,
    double monthlyDeductionMru = 0,
    double? privilegeDiscountPercent,
    bool? enforceSalaryCap,
  }) {
    final clean = name.trim();
    if (existingId != null) {
      final idx = payrollEmployees.indexWhere((e) => e.id == existingId);
      if (idx != -1) {
        final updated = payrollEmployees[idx].copyWith(
          name: clean,
          roleLabel: roleLabel.trim(),
          phone: phone.trim(),
          baseSalaryMru: baseSalaryMru.clamp(0.0, 1e12),
          monthlyBonusMru: monthlyBonusMru.clamp(0.0, 1e12),
          monthlyDeductionMru: monthlyDeductionMru.clamp(0.0, 1e12),
          privilegeDiscountPercent: privilegeDiscountPercent?.clamp(0.0, 100.0),
          enforceSalaryCap: enforceSalaryCap,
        );
        payrollEmployees[idx] = updated;
        _savePayrollEmployees();
        notifyListeners();
        return updated;
      }
    }
    final now = DateTime.now();
    final created = PayrollEmployee(
      id: 'emp-${now.millisecondsSinceEpoch % 100000}',
      accountRef: nextPayrollAccountRef,
      name: clean,
      roleLabel: roleLabel.trim().isEmpty ? 'Employé' : roleLabel.trim(),
      phone: phone.trim(),
      baseSalaryMru: baseSalaryMru.clamp(0.0, 1e12),
      monthlyBonusMru: monthlyBonusMru.clamp(0.0, 1e12),
      monthlyDeductionMru: monthlyDeductionMru.clamp(0.0, 1e12),
      privilegeDiscountPercent:
          (privilegeDiscountPercent ?? 0.0).clamp(0.0, 100.0),
      enforceSalaryCap: enforceSalaryCap ?? true,
    );
    payrollEmployees.add(created);
    _savePayrollEmployees();
    notifyListeners();
    return created;
  }

  /// Enregistre une avance sur salaire (plusieurs avances possibles dans le même mois).
  PayrollTransaction? recordEmployeeAdvance({
    required String employeeId,
    required double amountMru,
    required String treasuryAccount,
    String note = '',
  }) {
    if (amountMru <= 0) return null;
    final idx = payrollEmployees.indexWhere((e) => e.id == employeeId);
    if (idx == -1) return null;
    final cur = payrollEmployees[idx];
    final now = DateTime.now();
    final acc = normalizeTreasuryAccount(treasuryAccount);
    payrollEmployees[idx] = cur.copyWith(
      currentMonthAdvancesMru: cur.currentMonthAdvancesMru + amountMru,
    );
    final tx = PayrollTransaction(
      id: 'AV-421-${now.millisecondsSinceEpoch % 100000}',
      employeeId: cur.id,
      employeeRef: cur.accountRef.isNotEmpty ? cur.accountRef : '421',
      employeeName: cur.name,
      type: 'ADVANCE',
      amountMru: amountMru,
      treasuryAccount: acc,
      note: note.trim().isNotEmpty ? note.trim() : 'Avance sur salaire',
      staffName: _currentStaff?.name ?? 'Gérant',
      createdAt: now,
    );
    payrollTransactions.insert(0, tx);
    _savePayrollEmployees();
    _savePayrollTransactions();
    logAuditEvent(
      action: 'AVANCE_SALAIRE_421',
      ticketNumber: tx.id,
      comment:
          '[${tx.employeeRef}] ${cur.name} · -${amountMru.toStringAsFixed(0)} MRU ($acc) · Cumul mois: ${payrollEmployees[idx].currentMonthAdvancesMru.toStringAsFixed(0)} MRU',
    );
    unawaited(pushLanRelayState());
    notifyListeners();
    return tx;
  }

  /// Nombre d'avances prises par [employeeId] depuis la dernière clôture de salaire.
  int employeeAdvanceCountThisMonth(String employeeId) {
    int count = 0;
    for (final t in payrollTransactions) {
      if (t.employeeId != employeeId) continue;
      if (t.type == 'SALARY_PAYOUT') break;
      if (t.type == 'ADVANCE') count++;
    }
    return count;
  }

  /// Accorde un prêt employé, y compris si un prêt précédent est encore en cours :
  /// - [consolidateWithExisting] = true  : fusionne (ancien reste + nouveau prêt) et met à jour la mensualité.
  /// - [consolidateWithExisting] = false : ajoute un prêt parallèle indépendant ([deferParallelUntilPrimaryPaid] pour différer la retenue).
  PayrollTransaction? recordEmployeeLoan({
    required String employeeId,
    required double amountMru,
    required double monthlyInstallmentMru,
    required bool consolidateWithExisting,
    bool deferParallelUntilPrimaryPaid = false,
    required String treasuryAccount,
    String note = '',
  }) {
    if (amountMru <= 0) return null;
    final idx = payrollEmployees.indexWhere((e) => e.id == employeeId);
    if (idx == -1) return null;
    final cur = payrollEmployees[idx];
    final now = DateTime.now();
    final acc = treasuryAccount.toLowerCase().contains('compensation')
        ? treasuryAccount.trim()
        : normalizeTreasuryAccount(treasuryAccount);
    final safeInst = monthlyInstallmentMru > 0 ? monthlyInstallmentMru : amountMru;

    final hasExistingMain = cur.activeLoanBalanceMru > 0.01;
    if (consolidateWithExisting || !hasExistingMain) {
      payrollEmployees[idx] = cur.copyWith(
        activeLoanBalanceMru: cur.activeLoanBalanceMru + amountMru,
        monthlyLoanInstallmentMru: safeInst,
      );
    } else {
      final nextParallel = List<Map<String, dynamic>>.from(cur.parallelLoans)
        ..add({
          'id': 'PR-${now.millisecondsSinceEpoch % 10000}',
          'initialMru': amountMru,
          'remainingMru': amountMru,
          'installmentMru': safeInst,
          'deferred': deferParallelUntilPrimaryPaid,
          'note': note.trim(),
          'date': now.toIso8601String().substring(0, 10),
        });
      payrollEmployees[idx] = cur.copyWith(parallelLoans: nextParallel);
    }

    final tx = PayrollTransaction(
      id: 'PRT-421-${now.millisecondsSinceEpoch % 100000}',
      employeeId: cur.id,
      employeeRef: cur.accountRef.isNotEmpty ? cur.accountRef : '421',
      employeeName: cur.name,
      type: (hasExistingMain && consolidateWithExisting)
          ? 'LOAN_CONSOLIDATED'
          : 'LOAN_NEW',
      amountMru: amountMru,
      treasuryAccount: acc,
      note:
          '${note.trim().isNotEmpty ? '${note.trim()} · ' : ''}${hasExistingMain ? (consolidateWithExisting ? 'Consolidé s/prêt en cours' : (deferParallelUntilPrimaryPaid ? 'Prêt parallèle (retenue différée)' : 'Prêt parallèle (immédiat)')) : 'Nouveau prêt'} (Mensualité: ${safeInst.toStringAsFixed(0)} MRU/mois)',
      staffName: _currentStaff?.name ?? 'Gérant',
      createdAt: now,
    );
    payrollTransactions.insert(0, tx);
    _savePayrollEmployees();
    _savePayrollTransactions();
    logAuditEvent(
      action: 'PRET_EMPLOYE_421',
      ticketNumber: tx.id,
      comment:
          '[${tx.employeeRef}] ${cur.name} · +${amountMru.toStringAsFixed(0)} MRU ($acc) · Nouvel encours prêts: ${payrollEmployees[idx].totalOutstandingLoansMru.toStringAsFixed(0)} MRU',
    );
    unawaited(pushLanRelayState());
    notifyListeners();
    return tx;
  }

  /// Clôture & paie le solde net du mois pour un employé :
  /// remet à zéro les avances du mois, déduit les mensualités de prêts actives et décaisse le Net depuis [treasuryAccount].
  /// Pays a daily / casual employee wage (Journalier : 1 ou N jours × tarif journalier)
  /// directly from [treasuryAccount] without touching monthly salary closing.
  PayrollTransaction? payEmployeeDailyWage({
    required String employeeId,
    required double dailyRateMru,
    int days = 1,
    required String treasuryAccount,
    String note = '',
  }) {
    final idx = payrollEmployees.indexWhere((e) => e.id == employeeId);
    if (idx == -1 || dailyRateMru <= 0 || days <= 0) return null;
    final cur = payrollEmployees[idx];
    final now = DateTime.now();
    final acc = normalizeTreasuryAccount(treasuryAccount);
    final total = dailyRateMru * days;

    final tx = PayrollTransaction(
      id: 'PAY-DAY-${now.millisecondsSinceEpoch % 100000}',
      employeeId: cur.id,
      employeeRef: cur.accountRef.isNotEmpty ? cur.accountRef : '421',
      employeeName: cur.name,
      type: 'SALARY_PAYOUT',
      amountMru: total,
      treasuryAccount: acc,
      note:
          'Journalier (${days}j × ${dailyRateMru.toStringAsFixed(0)} MRU)${note.trim().isNotEmpty ? ' · ${note.trim()}' : ''}',
      staffName: _currentStaff?.name ?? 'Gérant',
      createdAt: now,
    );
    payrollTransactions.insert(0, tx);
    _savePayrollTransactions();
    _erpFinancialDirty = true;
    notifyListeners();
    return tx;
  }

  PayrollTransaction? payEmployeeMonthlySalary({
    required String employeeId,
    required String treasuryAccount,
    String note = '',
  }) {
    final idx = payrollEmployees.indexWhere((e) => e.id == employeeId);
    if (idx == -1) return null;
    final cur = payrollEmployees[idx];
    final now = DateTime.now();
    final acc = normalizeTreasuryAccount(treasuryAccount);
    final netPay = cur.remainingMonthlyAvailableMru > 0
        ? cur.remainingMonthlyAvailableMru
        : 0.0;
    final mainPaid = cur.activeLoanBalanceMru <= 0
        ? 0.0
        : (cur.monthlyLoanInstallmentMru < cur.activeLoanBalanceMru
            ? cur.monthlyLoanInstallmentMru
            : cur.activeLoanBalanceMru);
    final nextMainLoan = (cur.activeLoanBalanceMru - mainPaid).clamp(0.0, 1e12);

    final nextParallel = <Map<String, dynamic>>[];
    for (final raw in cur.parallelLoans) {
      final rem = ((raw['remainingMru'] ?? 0) as num).toDouble();
      final inst = ((raw['installmentMru'] ?? 0) as num).toDouble();
      final isDeferred =
          raw['deferred'] == true && cur.activeLoanBalanceMru > 0.01;
      final ded = isDeferred ? 0.0 : (inst < rem ? inst : rem);
      final newRem = (rem - ded).clamp(0.0, 1e12);
      if (newRem > 0.01) {
        nextParallel.add({...raw, 'remainingMru': newRem});
      }
    }

    payrollEmployees[idx] = cur.copyWith(
      monthlyBonusMru: 0.0,
      monthlyDeductionMru: 0.0,
      currentMonthAdvancesMru: 0.0,
      activeLoanBalanceMru: nextMainLoan,
      monthlyLoanInstallmentMru:
          nextMainLoan <= 0 ? 0.0 : cur.monthlyLoanInstallmentMru,
      parallelLoans: nextParallel,
      lastPaidMonth: currentMonthKey,
    );

    final tx = PayrollTransaction(
      id: 'PAY-421-${now.millisecondsSinceEpoch % 100000}',
      employeeId: cur.id,
      employeeRef: cur.accountRef.isNotEmpty ? cur.accountRef : '421',
      employeeName: cur.name,
      type: 'SALARY_PAYOUT',
      amountMru: netPay,
      treasuryAccount: acc,
      note:
          'Paie $currentMonthKey (Avances déduites: ${cur.currentMonthAdvancesMru.toStringAsFixed(0)} · Retenue Prêt: ${cur.effectiveMonthlyLoanInstallmentMru.toStringAsFixed(0)})${note.trim().isNotEmpty ? ' · ${note.trim()}' : ''}',
      staffName: _currentStaff?.name ?? 'Gérant',
      createdAt: now,
    );
    payrollTransactions.insert(0, tx);
    _savePayrollEmployees();
    _savePayrollTransactions();
    logAuditEvent(
      action: 'CLOTURE_PAIE_421',
      ticketNumber: tx.id,
      comment:
          '[${tx.employeeRef}] ${cur.name} · Net payé: ${netPay.toStringAsFixed(0)} MRU ($acc)',
    );
    notifyListeners();
    return tx;
  }

  /// Clôture & Paie Mensuelle de toute l'équipe en 1 clic (Page 6 §1).
  List<PayrollTransaction> payAllEmployeesMonthlySalary({
    required String treasuryAccount,
    String note = '',
  }) {
    final ids = payrollEmployees
        .where((e) => e.lastPaidMonth != currentMonthKey)
        .map((e) => e.id)
        .toList();
    final created = <PayrollTransaction>[];
    for (final id in ids) {
      final tx = payEmployeeMonthlySalary(
        employeeId: id,
        treasuryAccount: treasuryAccount,
        note: note.trim().isEmpty ? 'Clôture mensuelle globale' : note.trim(),
      );
      if (tx != null) created.add(tx);
    }
    return created;
  }

  /// Minimizes the active Windows Full-Tek window straight to the taskbar via the local Print Bridge.
  Future<bool> minimizeWindowViaBridge() async {
    try {
      final base = printBridgeUrl.replaceAll(RegExp(r'/+$'), '');
      final res = await _httpRequest('POST', '$base/window/minimize');
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = jsonDecode(res.body);
        return data is Map && data['minimized'] == true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> checkPrintBridgeStatus() async {
    final base = printBridgeUrl.replaceAll(RegExp(r'/+$'), '');
    final candidates = <String>[
      base,
      if (base.contains('127.0.0.1')) base.replaceFirst('127.0.0.1', 'localhost'),
    ];
    for (int attempt = 0; attempt < 2; attempt++) {
      for (final targetBase in candidates) {
        try {
          final res = await _httpRequest('GET', '$targetBase/health');
          if (res.statusCode >= 200 && res.statusCode < 300) {
            final data = jsonDecode(res.body);
            printBridgeConnected = data is Map && data['ok'] == true;
            printBridgeVersion =
                data is Map ? '${data['version'] ?? '1.0'}' : '1.0';
            if (data is Map && data['lanIps'] is List) {
              lanRelayHostIps = (data['lanIps'] as List)
                  .map((e) => '$e')
                  .where((s) => s.isNotEmpty)
                  .toList();
            }
            if (data is Map) {
              final hwid = '${data['hwid'] ?? ''}'.trim();
              final mac = '${data['macAddress'] ?? ''}'.trim();
              final mName = '${data['machineName'] ?? ''}'.trim();
              if (hwid.isNotEmpty && hwid != 'HWID-UNKNOWN') {
                localBridgeHwid = hwid;
                localStorageWrite('fulltek_hw_hwid_v1', hwid);
              }
              if (mac.isNotEmpty) {
                localBridgeMac = mac;
                localStorageWrite('fulltek_hw_mac_v1', mac);
              }
              if (mName.isNotEmpty) {
                localBridgeMachineName = mName;
                localStorageWrite('fulltek_hw_name_v1', mName);
              }
            }
            if (printBridgeConnected) {
              notifyListeners();
              try {
                final pRes = await _httpRequest('GET', '$targetBase/printers');
                if (pRes.statusCode >= 200 && pRes.statusCode < 300) {
                  final pData = jsonDecode(pRes.body);
                  if (pData is Map) {
                    discoveredUsbPrinters =
                        ((pData['usbPrinters'] as List?) ?? const [])
                            .whereType<Map>()
                            .map((m) => Map<String, dynamic>.from(m))
                            .toList();
                    discoveredSerialPorts =
                        ((pData['serialPorts'] as List?) ?? const [])
                            .whereType<Map>()
                            .map((m) => Map<String, dynamic>.from(m))
                            .toList();
                    discoveredBluetoothPrinters =
                        ((pData['bluetoothPrinters'] as List?) ?? const [])
                            .whereType<Map>()
                            .map((m) => Map<String, dynamic>.from(m))
                            .toList();
                  }
                }
              } catch (_) {}
            }
            notifyListeners();
            return printBridgeConnected;
          }
        } catch (_) {}
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    printBridgeConnected = false;
    notifyListeners();
    return false;
  }

  /// Sends a raw ESC/POS print job directly to the local Full-Tek Print Bridge (ZERO preview).
  /// Returns null on success, or an error string if not configured or failed.
  Future<String?> sendDirectPrintJob({
    required String stationKey,
    required String text,
    bool isKitchen = false,
    bool? openDrawerOverride,
    bool allowBackupFailover = true,
  }) async {
    final cfg = stationPrinters[stationKey];
    if (cfg == null || cfg['enabled'] != true) {
      return 'Imprimante $stationKey non activée.';
    }
    final target = '${cfg['target'] ?? ''}'.trim();
    if (target.isEmpty) {
      return 'Cible imprimante $stationKey non renseignée.';
    }
    final base = printBridgeUrl.replaceAll(RegExp(r'/+$'), '');
    String? primaryError;
    try {
      final res = await _httpRequest(
        'POST',
        '$base/print',
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'type': '${cfg['type'] ?? 'usb'}',
          'target': target,
          'port': (cfg['port'] as num?)?.toInt() ??
              (cfg['type'] == 'network' ? 9100 : 9600),
          'text': text,
          'isKitchen': isKitchen,
          'autoCut': cfg['autoCut'] != false,
          'openDrawer': openDrawerOverride ?? (cfg['openDrawer'] == true),
          'buzzer': cfg['buzzer'] == true,
          'copies': (cfg['copies'] as num?)?.toInt() ?? 1,
          'includeBarcodeQr': !isKitchen &&
              market.printBarcodeQrOnThermalTicket &&
              (market.printBarcodeOnDocs || market.printQrOnDocs),
        }),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        printBridgeConnected = true;
        return null;
      }
      try {
        final err = jsonDecode(res.body);
        primaryError = '${err['error'] ?? 'Erreur impression HTTP ${res.statusCode}'}';
      } catch (_) {
        primaryError = 'Erreur impression HTTP ${res.statusCode}';
      }
    } catch (_) {
      // Ne pas désactiver durablement le Bridge sur un simple timeout d'impression :
      // relancer silencieusement un check santé après 1.5 s.
      Future.delayed(
        const Duration(milliseconds: 1500),
        () => checkPrintBridgeStatus(),
      );
      primaryError = 'Print Bridge occupé ou lent sur $base';
    }

    // Automatic Failover to Backup Printer ("Imprimante de Secours") if configured
    final backupKey = '${cfg['backupStation'] ?? ''}'.trim().toUpperCase();
    if (allowBackupFailover &&
        backupKey.isNotEmpty &&
        backupKey != stationKey &&
        stationPrinters.containsKey(backupKey)) {
      final backupCfg = stationPrinters[backupKey];
      if (backupCfg != null &&
          backupCfg['enabled'] == true &&
          '${backupCfg['target'] ?? ''}'.trim().isNotEmpty) {
        final backupErr = await sendDirectPrintJob(
          stationKey: backupKey,
          text: '*** SECOURS $stationKey ***\n$text',
          isKitchen: isKitchen,
          openDrawerOverride: false,
          allowBackupFailover: false,
        );
        if (backupErr == null) {
          return null;
        }
      }
    }
    return primaryError;
  }

  Future<bool> trySilentDirectPrint({
    required String stationKey,
    required String text,
    bool isKitchen = false,
    bool? openDrawerOverride,
  }) async {
    if (!silentDirectPrintEnabled) return false;
    final cfg = stationPrinters[stationKey];
    if (cfg == null || cfg['enabled'] != true) return false;
    if ('${cfg['target'] ?? ''}'.trim().isEmpty) return false;
    final err = await sendDirectPrintJob(
      stationKey: stationKey,
      text: text,
      isKitchen: isKitchen,
      openDrawerOverride: openDrawerOverride,
    );
    return err == null;
  }

  Future<String?> testStationPrinter(String stationKey) async {
    final cfg = stationPrinters[stationKey];
    final label = '${cfg?['label'] ?? stationKey}';
    final now = DateTime.now();
    final ts =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final sample = '''
========================================
        $tenantName
      TEST IMPRIMANTE FULL-TEK POS
========================================
Poste : $label
Mode  : ${cfg?['type'] ?? 'usb'} -> ${cfg?['target'] ?? ''}
Date  : $ts
----------------------------------------
1x Shawarma Poulet               180 MRU
1x Jus Bissap Frais               70 MRU
----------------------------------------
TOTAL TEST :                     250 MRU
========================================
   IMPRESSION DIRECTE SANS APERCU OK !
''';
    return sendDirectPrintJob(
      stationKey: stationKey,
      text: sample,
      isKitchen: stationKey == 'KITCHEN' || stationKey == 'GRILL' || stationKey == 'BAR',
    );
  }

  Future<String?> openCashDrawerNow() async {
    final cfg = stationPrinters['CAISSE'];
    if (cfg == null || '${cfg['target'] ?? ''}'.trim().isEmpty) {
      return 'Configurez d’abord l’imprimante Caisse (USB ou Réseau).';
    }
    final base = printBridgeUrl.replaceAll(RegExp(r'/+$'), '');
    try {
      final res = await _httpRequest(
        'POST',
        '$base/drawer',
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'type': '${cfg['type'] ?? 'usb'}',
          'target': '${cfg['target'] ?? ''}'.trim(),
          'port': (cfg['port'] as num?)?.toInt() ??
              (cfg['type'] == 'network' ? 9100 : 9600),
        }),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) return null;
      return 'Erreur tiroir-caisse (HTTP ${res.statusCode})';
    } catch (_) {
      return 'Print Bridge non joignable sur $base';
    }
  }

  Future<String?> adjustIngredientInventory({
    required String ingredientId,
    double? newStock,
    double? wasteQty,
    String reason = '',
    bool recordAsExpense = true,
  }) async {
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/backoffice/inventory-adjust',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'ingredientId': ingredientId,
            if (newStock != null) 'newStock': newStock,
            if (wasteQty != null) 'wasteQty': wasteQty,
            'reason': reason.trim(),
            'recordAsExpense': recordAsExpense,
          }),
        );
        if (res.statusCode == 401) {
          return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
        }
        if (res.statusCode >= 400) return 'Erreur serveur (HTTP ${res.statusCode})';
        await fetchCloudCatalog();
        await fetchBackOfficeData();
        return null;
      } catch (_) {
        return 'Serveur injoignable.';
      }
    }
    final idx = ingredients.indexWhere((i) => i.id == ingredientId);
    if (idx != -1) {
      final cur = ingredients[idx];
      final target = newStock ??
          ((cur.currentStock - (wasteQty ?? 0)) > 0
              ? (cur.currentStock - (wasteQty ?? 0))
              : 0.0);
      ingredients[idx] = cur.copyWith(currentStock: target);
      notifyListeners();
    }
    return null;
  }

  Future<String?> payRestoB2bInvoice(int invoiceId, double amountMru,
      {String payMethod = 'Bankily'}) async {
    if (amountMru <= 0) return 'Montant invalide.';
    final existingInv =
        restoInvoices.where((i) => i.id == invoiceId).firstOrNull;
    if (existingInv != null &&
        (existingInv.isDevis ||
            existingInv.isAvoir ||
            existingInv.isConverted ||
            existingInv.isCredited)) {
      return 'Ce document ne peut pas être encaissé.';
    }
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      int targetId = invoiceId;
      if (targetId <= 0 && existingInv != null) {
        final syncedId = await _ensureInvoiceSyncedToCloud(existingInv);
        if (syncedId != null && syncedId > 0) targetId = syncedId;
      }
      if (targetId > 0) {
        try {
          final res = await _httpRequest(
            'POST',
            '$apiBaseUrl/api/pos/backoffice/invoices/$targetId/pay',
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $cloudJwtToken',
            },
            body: jsonEncode({'amountMru': amountMru, 'payMethod': payMethod}),
          );
          if (res.statusCode == 401) {
            return 'Session Cloud expirée (HTTP 401) : déconnectez-vous puis reconnectez-vous pour renouveler la session.';
          }
          if (res.statusCode == 404 && existingInv != null) {
            final syncedId = await _ensureInvoiceSyncedToCloud(existingInv);
            if (syncedId != null && syncedId > 0 && syncedId != targetId) {
              final retry = await _httpRequest(
                'POST',
                '$apiBaseUrl/api/pos/backoffice/invoices/$syncedId/pay',
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $cloudJwtToken',
                },
                body: jsonEncode(
                    {'amountMru': amountMru, 'payMethod': payMethod}),
              );
              if (retry.statusCode >= 200 && retry.statusCode < 300) {
                await fetchBackOfficeData();
                _syncClientCachedBalanceFromLedger(existingInv.clientName,
                    clientPhone: existingInv.clientPhone);
                unawaited(pushLanRelayState());
                notifyListeners();
                return null;
              }
            }
          } else {
            if (res.statusCode >= 400) {
              return 'Erreur serveur (HTTP ${res.statusCode})';
            }
            await fetchBackOfficeData();
            if (existingInv != null) {
              _syncClientCachedBalanceFromLedger(existingInv.clientName,
                  clientPhone: existingInv.clientPhone);
            }
            unawaited(pushLanRelayState());
            notifyListeners();
            return null;
          }
        } catch (_) {
          // Hors-ligne : encaissement local + synchro LAN
        }
      }
    }
    final idx = restoInvoices.indexWhere((i) => i.id == invoiceId);
    if (idx >= 0) {
      final cur = restoInvoices[idx];
      final nextPaid = (cur.paidMru + amountMru).clamp(0.0, cur.totalTtcMru);
      final nextStatus =
          nextPaid >= cur.totalTtcMru - 0.01 ? 'PAID' : 'PARTIAL';
      restoInvoices[idx] = RestoB2bInvoice(
        id: cur.id,
        docType: cur.isBl ? 'BL' : 'FACTURE',
        docNumber: cur.docNumber,
        clientName: cur.clientName,
        clientPhone: cur.clientPhone,
        clientNif: cur.clientNif,
        docDate: cur.docDate,
        status: nextStatus,
        subtotalHtMru: cur.subtotalHtMru,
        tvaMru: cur.tvaMru,
        totalTtcMru: cur.totalTtcMru,
        paidMru: nextPaid,
        payMethod: payMethod,
        notes: cur.notes,
        items: cur.items,
      );
      _syncClientCachedBalanceFromLedger(cur.clientName,
          clientPhone: cur.clientPhone);
      _saveBackOfficeLedgers();
      unawaited(pushLanRelayState());
      notifyListeners();
    }
    return null;
  }

  Future<String?> addIngredient({
    required String nameFr,
    String? nameAr,
    String barcode = '',
    required String unit,
    required double currentStock,
    required double minThreshold,
    required double pmpCostMru,
  }) async {
    final trimmed = nameFr.trim();
    if (trimmed.isEmpty) return 'Nom de l\'ingrédient requis.';
    final sku = 'ING-${DateTime.now().millisecondsSinceEpoch % 1000000}';
    var ing = Ingredient(
      id: sku,
      sku: sku,
      barcode: barcode.trim(),
      nameFr: trimmed,
      nameAr: (nameAr != null && nameAr.trim().isNotEmpty) ? nameAr.trim() : trimmed,
      nameEn: trimmed,
      unit: unit.trim().isEmpty ? 'kg' : unit.trim(),
      currentStock: currentStock < 0 ? 0 : currentStock,
      minStock: minThreshold < 0 ? 0 : minThreshold,
      pmpCostMru: pmpCostMru < 0 ? 0 : pmpCostMru,
    );

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/ingredients',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'sku': sku,
            'nameFr': ing.nameFr,
            'nameAr': ing.nameAr,
            'unit': ing.unit,
            'currentStock': ing.currentStock,
            'minStock': ing.minStock,
            'pmpCostMru': ing.pmpCostMru,
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final map = jsonDecode(res.body) as Map<String, dynamic>;
          final row = map['ingredient'] as Map<String, dynamic>?;
          if (row != null && row['id'] != null) {
            ing = Ingredient(
              id: '${row['id']}',
              sku: ing.sku,
              nameFr: ing.nameFr,
              nameAr: ing.nameAr,
              nameEn: ing.nameEn,
              unit: ing.unit,
              pmpCostMru: ing.pmpCostMru,
              currentStock: ing.currentStock,
              minStock: ing.minStock,
            );
          }
        }
      } catch (_) {}
    }

    ingredients.add(ing);
    notifyListeners();
    return null;
  }

  /// Checks whether an ingredient / marchandise has already been moved or used
  /// in a recipe BOM, sub-recipe, or supplier purchase (protects accounting integrity).
  bool isIngredientMoved(Ingredient ing) {
    final usedInBom = recipesBom.any(
      (b) =>
          b.ingredientId == ing.id ||
          (ing.sku.isNotEmpty && b.ingredientSku == ing.sku),
    );
    if (usedInBom) return true;

    final usedInSub = subRecipes.any((sub) {
      final lines = (sub['lines'] as List?) ?? const [];
      return lines.any((l) => l is Map && '${l['ingredientId'] ?? ''}' == ing.id);
    });
    if (usedInSub) return true;

    final usedInPurchases = restoPurchases.any((p) {
      return p.items.any((line) =>
          line.ingredientId == ing.id ||
          (ing.nameFr.isNotEmpty &&
              line.name.trim().toLowerCase() ==
                  ing.nameFr.trim().toLowerCase()));
    });
    if (usedInPurchases) return true;

    return false;
  }

  /// Updates an existing ingredient / marchandise locally and syncs if online.
  Future<String?> updateIngredient({
    required String id,
    required String nameFr,
    String? nameAr,
    String? barcode,
    required String unit,
    required double currentStock,
    required double minThreshold,
    required double pmpCostMru,
  }) async {
    final idx = ingredients.indexWhere((i) => i.id == id);
    if (idx == -1) return 'Marchandise introuvable.';
    final trimmed = nameFr.trim();
    if (trimmed.isEmpty) return 'Nom de la marchandise requis.';
    final old = ingredients[idx];
    final updated = Ingredient(
      id: old.id,
      sku: old.sku,
      barcode: barcode != null ? barcode.trim() : old.barcode,
      nameFr: trimmed,
      nameAr: (nameAr != null && nameAr.trim().isNotEmpty)
          ? nameAr.trim()
          : trimmed,
      nameEn: old.nameEn.isNotEmpty ? old.nameEn : trimmed,
      unit: unit.trim().isEmpty ? old.unit : unit.trim(),
      currentStock: currentStock < 0 ? 0 : currentStock,
      minStock: minThreshold < 0 ? 0 : minThreshold,
      pmpCostMru: pmpCostMru < 0 ? 0 : pmpCostMru,
    );
    ingredients[idx] = updated;
    notifyListeners();

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final key = old.sku.isNotEmpty ? old.sku : old.id;
        await _httpRequest(
          'PATCH',
          '$apiBaseUrl/api/pos/ingredients/${Uri.encodeComponent(key)}',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'nameFr': updated.nameFr,
            'nameAr': updated.nameAr,
            'unit': updated.unit,
            'currentStock': updated.currentStock,
            'minStock': updated.minStock,
            'pmpCostMru': updated.pmpCostMru,
          }),
        );
      } catch (_) {}
    }
    return null;
  }

  /// Deletes an ingredient ONLY if it has never been moved (no recipe, sub-recipe, or purchase).
  Future<String?> deleteIngredient(String id) async {
    final idx = ingredients.indexWhere((i) => i.id == id);
    if (idx == -1) return 'Marchandise introuvable.';
    final ing = ingredients[idx];
    if (isIngredientMoved(ing)) {
      return 'Suppression refusée : « ${ing.nameFr} » est déjà mouvementé (utilisé dans une fiche technique, une sous-recette ou un achat fournisseur).';
    }
    ingredients.removeAt(idx);
    notifyListeners();

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final key = ing.sku.isNotEmpty ? ing.sku : ing.id;
        await _httpRequest(
          'DELETE',
          '$apiBaseUrl/api/pos/ingredients/${Uri.encodeComponent(key)}',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
      } catch (_) {}
    }
    return null;
  }

  /// Smart AI Purchase Forecaster: computes recommended order quantities for each
  /// ingredient over the next [horizonDays] (e.g. 3, 7, or 14 days) based on
  /// recent sales consumption (recipes BOM) + safety min-stock threshold.
  List<Map<String, dynamic>> buildAiPurchaseForecast({int horizonDays = 7}) {
    final days = horizonDays < 1 ? 1 : horizonDays;
    final cutoff = DateTime.now().subtract(const Duration(days: 14));
    final recentOrders = _completedOrders
        .where((o) => o.createdAt.isAfter(cutoff))
        .toList();
    final observedDays = recentOrders.isEmpty
        ? 1.0
        : DateTime.now()
            .difference(recentOrders
                .map((o) => o.createdAt)
                .reduce((a, b) => a.isBefore(b) ? a : b))
            .inDays
            .clamp(1, 14)
            .toDouble();

    final usedByIngId = <String, double>{};
    for (final ord in recentOrders) {
      for (final line in ord.items) {
        final matching = _matchingBomLinesForItem(line, ord.serviceMode);
        for (final b in matching) {
          usedByIngId[b.ingredientId] =
              (usedByIngId[b.ingredientId] ?? 0) + (b.qtyPerUnit * line.quantity);
        }
      }
    }

    final suggestions = <Map<String, dynamic>>[];
    for (final ing in ingredients) {
      final totalUsed = usedByIngId[ing.id] ?? 0.0;
      final dailyUse = totalUsed > 0
          ? (totalUsed / observedDays)
          : (ing.minStock > 0 ? ing.minStock / 3.0 : 0.0);
      final neededForHorizon = (dailyUse * days) + ing.minStock;
      final toOrderRaw = neededForHorizon - ing.currentStock;
      if (toOrderRaw > 0.01) {
        final toOrder = ing.unit == 'pcs'
            ? toOrderRaw.ceilToDouble()
            : double.parse(toOrderRaw.toStringAsFixed(2));
        final unitCost = effectiveIngredientCost(ing);
        final estCost = toOrder * unitCost;
        suggestions.add({
          'ingredient': ing,
          'dailyUse': dailyUse,
          'needed': neededForHorizon,
          'toOrder': toOrder,
          'unitCost': unitCost,
          'estCost': estCost,
          'urgent': ing.currentStock <= ing.minStock,
        });
      }
    }
    suggestions.sort((a, b) {
      final ua = a['urgent'] == true ? 0 : 1;
      final ub = b['urgent'] == true ? 0 : 1;
      if (ua != ub) return ua.compareTo(ub);
      return (b['estCost'] as double).compareTo(a['estCost'] as double);
    });
    return suggestions;
  }

  /// Restocks or adjusts an ingredient's stock & recalculates weighted PMP cost.
  Future<String?> restockIngredient({
    required String ingredientId,
    double? deltaQty,
    double? newStock,
    double? unitCostMru,
    double? minThreshold,
  }) async {
    final idx = ingredients.indexWhere((i) => i.id == ingredientId);
    if (idx == -1) return 'Ingrédient introuvable.';
    final old = ingredients[idx];
    double nextStock = old.currentStock;
    double nextPmp = old.pmpCostMru;

    if (newStock != null) {
      nextStock = newStock < 0 ? 0 : newStock;
    } else if (deltaQty != null) {
      nextStock = (old.currentStock + deltaQty).clamp(0.0, double.infinity);
      if (deltaQty > 0 && unitCostMru != null && unitCostMru > 0) {
        final totalQty = old.currentStock + deltaQty;
        nextPmp = totalQty > 0
            ? ((old.currentStock * old.pmpCostMru) + (deltaQty * unitCostMru)) /
                totalQty
            : unitCostMru;
      }
    } else {
      return 'Quantité requise.';
    }

    ingredients[idx] = old.copyWith(
      currentStock: nextStock,
      pmpCostMru: nextPmp,
      minStock: minThreshold ?? old.minStock,
    );
    notifyListeners();

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final key = old.sku.isNotEmpty ? old.sku : old.id;
        await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/ingredients/${Uri.encodeComponent(key)}/restock',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'deltaQty': ?deltaQty,
            'newStock': ?newStock,
            'unitCostMru': ?unitCostMru,
            'minStock': ?minThreshold,
          }),
        );
      } catch (_) {}
    }
    return null;
  }

  // --- BOM Matching & Auto-Deduction ---

  List<RecipeBomLine> _matchingBomLinesForItem(
    OrderItem line,
    ServiceMode mode,
  ) {
    final isTakeawayOrDelivery =
        mode == ServiceMode.takeaway || mode == ServiceMode.delivery;
    return recipesBom.where((b) {
      final matchesProduct = b.productId == line.item.id ||
          (b.productSku.isNotEmpty && b.productSku == line.item.sku);
      if (!matchesProduct) return false;

      final channel = b.conditionChannel.toUpperCase();
      final matchesChannel = channel == 'ALL' ||
          (channel == 'TAKEAWAY_DELIVERY' && isTakeawayOrDelivery);
      if (!matchesChannel) return false;

      if (b.modifierKey.isEmpty) return true;
      return line.selectedModifiers.any(
        (m) =>
            m.bomKey == b.modifierKey ||
            m.optionId == b.modifierKey ||
            m.nameFr == b.modifierKey,
      );
    }).toList();
  }

  /// Coût matière estimé (Fiche Technique / BOM) d'un plat pour l'Aide au Calcul du Prix de Vente.
  double computeDishFoodCostMru(MenuItem item) {
    final fakeLine = OrderItem(
      lineId: 'preview-${item.id}',
      item: item,
      quantity: 1,
    );
    double cost = 0.0;
    for (final b in _matchingBomLinesForItem(fakeLine, ServiceMode.dineIn)) {
      final ingIdx = ingredients.indexWhere(
        (i) =>
            i.id == b.ingredientId ||
            (b.ingredientSku.isNotEmpty && i.sku == b.ingredientSku),
      );
      if (ingIdx == -1) continue;
      cost += b.qtyPerUnit * effectiveIngredientCost(ingredients[ingIdx]);
    }
    return cost;
  }

  double _deductBomForOrderLine(OrderItem line, ServiceMode mode) {
    double cost = 0.0;
    void applyBom(List<RecipeBomLine> bomLines, int qty) {
      for (final b in bomLines) {
        final ingIdx = ingredients.indexWhere(
          (i) =>
              i.id == b.ingredientId ||
              (b.ingredientSku.isNotEmpty && i.sku == b.ingredientSku),
        );
        if (ingIdx == -1) continue;
        final ing = ingredients[ingIdx];
        final used = b.qtyPerUnit * qty;
        final prevIngStock = ing.currentStock;
        final nextStock = (prevIngStock - used).clamp(0.0, double.infinity);
        ingredients[ingIdx] = ing.copyWith(currentStock: nextStock);
        final restoDepot = DepotPosLinkService.linkedDepotForTerminal(
          tenantCode,
          'RESTO-POS',
          isMarket: false,
        );
        DepotPosLinkService.recordAutoDepotDelta(
          tenantCode,
          isMarket: false,
          depotId: restoDepot.id,
          itemId: ing.id,
          qtyDelta: -used,
          currentTotalBeforeDelta: prevIngStock,
        );
        cost += used * ing.pmpCostMru;
      }
    }

    applyBom(_matchingBomLinesForItem(line, mode), line.quantity);

    // Multi-component Combo stock deduction: deduct each linked component's recipe/BOM too!
    for (final mod in line.selectedModifiers) {
      if (mod.linkedMenuItemId.isEmpty) continue;
      final linked = menuItems.cast<MenuItem?>().firstWhere(
            (m) => m?.id == mod.linkedMenuItemId,
            orElse: () => null,
          );
      if (linked == null) continue;
      final subLine = OrderItem(
        lineId: '${line.lineId}-${linked.id}',
        item: linked,
        quantity: line.quantity,
        isTakeaway: line.isTakeaway,
      );
      applyBom(_matchingBomLinesForItem(subLine, mode), line.quantity);
    }
    return cost;
  }

  void _decrementMode86PortionsForOrder(PosOrder order) {
    void dec(String itemId, int qty) {
      final idx = menuItems.indexWhere((m) => m.id == itemId);
      if (idx == -1) return;
      final cur = menuItems[idx];
      if (cur.remainingPortions == null) return;
      final next = (cur.remainingPortions! - qty).clamp(0, 999999);
      menuItems[idx] = cur.copyWith(
        remainingPortions: next,
        available: next > 0 ? cur.available : false,
      );
    }

    for (final line in order.items) {
      dec(line.item.id, line.quantity);
      for (final mod in line.selectedModifiers) {
        if (mod.linkedMenuItemId.isNotEmpty) {
          dec(mod.linkedMenuItemId, line.quantity);
        }
      }
    }
  }

  /// Return / Remake / Comp with mandatory reason & RBAC check
  bool recordReturnRemakeComp({
    required String lineId,
    required String type, // remake | return | comp
    required String reason,
    String? managerPin,
  }) {
    final order = activeOrder;
    if (order == null || reason.trim().isEmpty) return false;

    String? approver;
    if (canCurrent(PosPermission.voidOrComp)) {
      approver = _currentStaff!.name;
    } else if (managerPin != null) {
      final mgr = verifyManagerPin(managerPin);
      if (mgr == null) return false;
      approver = mgr.name;
    } else {
      return false;
    }

    final items = List<OrderItem>.from(order.items);
    final idx = items.indexWhere((l) => l.lineId == lineId);
    if (idx == -1) return false;
    final line = items[idx];

    if (type == 'return') {
      items.removeAt(idx);
    } else if (type == 'comp') {
      items[idx] = line.copyWith(isComp: true);
    }
    _openOrdersById[order.id] =
        _withRecomputedDelivery(order.copyWith(items: items));

    // Training Mode strict isolation: do not pollute remake records, BOM waste, or SyncQueue
    if (order.isTraining) {
      notifyListeners();
      return true;
    }

    if (type == 'remake') {
      _todayRemakeWasteMru += _deductBomForOrderLine(line, order.serviceMode);
    }

    final rec = ReturnRemakeCompRecord(
      id: 'RRC-${DateTime.now().millisecondsSinceEpoch}',
      type: type,
      orderTicket: order.ticketNumber,
      itemName: line.item.nameFr,
      quantity: line.quantity,
      amountMru: line.unitPriceWithModifiers * line.quantity,
      reason: reason.trim(),
      staffName: _currentStaff?.name ?? 'Staff',
      approvedBy: approver,
      createdAt: DateTime.now(),
    );
    _remakeRecords.insert(0, rec);
    _enqueueSync(
      entityType: 'remake',
      summary: '${type.toUpperCase()} · ${line.item.nameFr} (${rec.reason})',
      payload: {
        'id': rec.id,
        'type': rec.type,
        'ticket': rec.orderTicket,
        'item': rec.itemName,
        'sku': line.item.sku,
        'qty': line.quantity,
        'amount_mru': rec.amountMru,
        'reason': rec.reason,
        'approved_by': rec.approvedBy,
      },
    );
    notifyListeners();
    return true;
  }

  /// Multi-item OR whole-ticket Return / Remake / Offert (Comp).
  /// When [wholeOrder] is true, applies to all eligible items in the active order.
  /// If [autoCloseCompOrder] is true and the resulting netTotal == 0, closes the ticket cleanly.
  bool recordOrderCompOrReturn({
    required String type, // remake | return | comp
    required String reason,
    List<String>? lineIds,
    bool wholeOrder = false,
    bool autoCloseCompOrder = false,
    String? managerPin,
  }) {
    final order = activeOrder;
    if (order == null || order.items.isEmpty || reason.trim().isEmpty) {
      return false;
    }

    String? approver;
    if (canCurrent(PosPermission.voidOrComp)) {
      approver = _currentStaff!.name;
    } else if (managerPin != null) {
      final mgr = verifyManagerPin(managerPin);
      if (mgr == null) return false;
      approver = mgr.name;
    } else {
      return false;
    }

    final targetIds = wholeOrder
        ? order.items
            .where((l) => type != 'comp' || !l.isComp)
            .map((l) => l.lineId)
            .toSet()
        : (lineIds ?? const []).toSet();
    if (targetIds.isEmpty) return false;

    final nextItems = <OrderItem>[];
    final affected = <OrderItem>[];
    for (final line in order.items) {
      if (!targetIds.contains(line.lineId)) {
        nextItems.add(line);
        continue;
      }
      if (type == 'comp' && line.isComp) {
        nextItems.add(line);
        continue;
      }
      affected.add(line);
      if (type == 'return') {
        // Removed from order
      } else if (type == 'comp') {
        nextItems.add(line.copyWith(isComp: true));
      } else {
        // remake: keep item in order
        nextItems.add(line);
      }
    }
    if (affected.isEmpty) return false;

    final updatedOrder = _withRecomputedDelivery(
      order.copyWith(
        items: nextItems,
        deliveryFeeMru:
            (wholeOrder && type == 'comp') ? 0.0 : order.deliveryFeeMru,
      ),
    );
    _openOrdersById[order.id] = updatedOrder;

    if (!order.isTraining) {
      final now = DateTime.now();
      for (var i = 0; i < affected.length; i++) {
        final line = affected[i];
        if (type == 'remake') {
          _todayRemakeWasteMru +=
              _deductBomForOrderLine(line, order.serviceMode);
        }
        final rec = ReturnRemakeCompRecord(
          id: 'RRC-${now.millisecondsSinceEpoch}-$i',
          type: type,
          orderTicket: order.ticketNumber,
          itemName: wholeOrder
              ? '${line.item.nameFr} (Ticket offert)'
              : line.item.nameFr,
          quantity: line.quantity,
          amountMru: line.unitPriceWithModifiers * line.quantity,
          reason: reason.trim(),
          staffName: _currentStaff?.name ?? 'Staff',
          approvedBy: approver,
          createdAt: now,
        );
        _remakeRecords.insert(0, rec);
        _enqueueSync(
          entityType: 'remake',
          summary: '${type.toUpperCase()} · ${rec.itemName} (${rec.reason})',
          payload: {
            'id': rec.id,
            'type': rec.type,
            'ticket': rec.orderTicket,
            'item': rec.itemName,
            'sku': line.item.sku,
            'qty': line.quantity,
            'amount_mru': rec.amountMru,
            'reason': rec.reason,
            'approved_by': rec.approvedBy,
            'whole_order': wholeOrder,
          },
        );
      }
    }

    if (autoCloseCompOrder &&
        type == 'comp' &&
        updatedOrder.items.isNotEmpty &&
        updatedOrder.netTotal <= 0.01) {
      completeCheckout(const []);
      return true;
    }

    notifyListeners();
    return true;
  }

  /// Split bill by selected line IDs -> creates a separate paid/open sub-order
  PosOrder? splitSelectedLines(Set<String> lineIds) {
    final order = activeOrder;
    if (order == null || lineIds.isEmpty) return null;
    final moved = order.items.where((l) => lineIds.contains(l.lineId)).toList();
    final remaining =
        order.items.where((l) => !lineIds.contains(l.lineId)).toList();
    if (moved.isEmpty || remaining.isEmpty) return null;

    _openOrdersById[order.id] =
        _withRecomputedDelivery(order.copyWith(items: remaining));
    final splitId = _nextUniqueOrderId();
    final splitOrder = PosOrder(
      id: splitId,
      ticketNumber: 'FT-$_ticketCounter-S',
      tableId: order.tableId,
      tableCode: order.tableCode != null ? '${order.tableCode} (Part)' : null,
      staffName: _currentStaff?.name ?? order.staffName,
      items: moved,
      createdAt: DateTime.now(),
      serviceMode: order.serviceMode,
      isTraining: order.isTraining,
    );
    _openOrdersById[splitId] = splitOrder;
    _activeOrderId = splitId;
    notifyListeners();
    _scheduleLiveStatePush(immediate: true);
    return splitOrder;
  }

  /// Checks Karni credit limits before finalizing a checkout.
  /// Returns an error message if any Karni customer exceeds [creditLimitMru], else null.
  String? validateKarniLimits(List<PaymentEntry> payments, {bool isTraining = false}) {
    if (isTraining) return null;
    final karniByCustomer = <String, double>{};
    for (final p in payments) {
      if (p.method == PaymentMethod.karni && p.karniCustomerId != null) {
        karniByCustomer[p.karniCustomerId!] =
            (karniByCustomer[p.karniCustomerId!] ?? 0) + p.amountMru;
      }
    }
    for (final entry in karniByCustomer.entries) {
      final idx = karniCustomers.indexWhere((c) => c.id == entry.key);
      if (idx == -1) return 'Client Karni introuvable.';
      final c = karniCustomers[idx];
      if (c.creditLimitMru > 0 &&
          c.balanceDueMru + entry.value > c.creditLimitMru + 0.01) {
        final avail = (c.creditLimitMru - c.balanceDueMru).clamp(0.0, double.infinity);
        return 'Plafond Karni dépassé pour ${c.name} (disponible : ${avail.toStringAsFixed(0)} MRU / plafond : ${c.creditLimitMru.toStringAsFixed(0)} MRU).';
      }
    }
    return null;
  }

  /// Complete checkout (single or mixed payments) -> updates Karni, deducts BOM,
  /// frees table, queues Sync (strictly skipped in Training Mode).
  PosOrder? completeCheckout(List<PaymentEntry> payments) {
    lastCheckoutError = null;
    final initialOrder = activeOrder;
    if (initialOrder == null || initialOrder.items.isEmpty) {
      lastCheckoutError = 'Commande vide.';
      return null;
    }
    PosOrder order = initialOrder;

    // Safety net: if a Postpaid/Prepaid (Karni) customer has an active Privilege Card
    // discount and the order has no discount applied yet, auto-apply it and adjust the
    // matching Karni payment entry so the customer is NEVER charged full price without discount.
    var effectivePayments = List<PaymentEntry>.from(payments);
    if (order.discountAmount <= 0.001) {
      final karniEntryIdx = effectivePayments.indexWhere(
        (p) => p.method == PaymentMethod.karni && p.karniCustomerId != null,
      );
      if (karniEntryIdx != -1) {
        final custId = effectivePayments[karniEntryIdx].karniCustomerId!;
        final cust = karniCustomers
            .cast<KarniCustomer?>()
            .firstWhere((c) => c?.id == custId, orElse: () => null);
        if (cust != null) {
          final card = privilegeCardForCustomer(cust);
          if (card != null && card.discountPercent > 0) {
            final oldNet = order.netTotal;
            order = order.copyWith(
              customerName: cust.name,
              customerPhone: cust.phone,
              privilegeCardCode: card.cardCode,
              discountPercent: card.discountPercent.clamp(0.0, 50.0),
              discountAmountFixedMru: 0,
            );
            _openOrdersById[order.id] = order;
            final newNet = order.netTotal;
            final kp = effectivePayments[karniEntryIdx];
            if ((kp.amountMru - oldNet).abs() < 0.05) {
              effectivePayments[karniEntryIdx] = PaymentEntry(
                method: kp.method,
                amountMru: newNet,
                karniCustomerId: kp.karniCustomerId,
                reference: kp.reference,
              );
            }
          }
        }
      }
    }

    final paidSum = effectivePayments.fold(0.0, (s, p) => s + p.amountMru);
    if (paidSum + 0.01 < order.netTotal) {
      lastCheckoutError = 'Montant insuffisant pour clôturer le ticket.';
      return null;
    }
    final karniErr =
        validateKarniLimits(effectivePayments, isTraining: order.isTraining);
    if (karniErr != null) {
      lastCheckoutError = karniErr;
      return null;
    }

    lastCheckoutHadNote = _notePrintedOrderIds.remove(order.id);
    lastCheckoutKitchenTicketText = null;

    final closed = order.copyWith(
      payments: effectivePayments,
      status: 'paid',
      paidAt: DateTime.now(),
      cashierName: _currentStaff?.name ?? order.cashierName ?? order.staffName,
    );

    _openOrdersById.remove(order.id);

    final isKioskOrder =
        order.ticketNumber.startsWith('B-') || order.status == 'kiosk_unpaid';
    if (isKioskOrder) {
      incomingKioskOrders.removeWhere(
        (k) => '${k['orderCode'] ?? ''}'.trim() == order.ticketNumber,
      );
      updateCloudKioskOrderStatus(closed.ticketNumber, 'KDS_PREP');
    }

    // Auto-send any unsent items to Kitchen / KDS + TV Call Screen on direct checkout
    // (covers Vente Comptoir directe, Emporter direct, AND Borne Client orders!)
    final unsentOnPay = order.items.where((i) => !i.sentToKitchen).toList();
    if (unsentOnPay.isNotEmpty) {
      _kdsTickets.insert(
        0,
        KdsTicket(
          id: _nextUniqueKdsId(),
          orderId: closed.id,
          orderCode: closed.ticketNumber,
          tableCode: closed.tableCode,
          serviceMode: closed.serviceMode,
          deliveryZoneName: closed.deliveryZone?.nameFr,
          takeawayNumber: closed.takeawayNumber ??
              int.tryParse(closed.ticketNumber.replaceAll(RegExp(r'[^0-9]'), '')),
          staffName: isKioskOrder
              ? 'Borne · ${closed.cashierName ?? closed.staffName}'
              : (closed.serverName ?? closed.cashierName ?? closed.staffName),
          orderComment: closed.orderComment,
          isTraining: closed.isTraining,
          sentAt: DateTime.now(),
          items: unsentOnPay
              .map(
                (l) => KdsTicketItem(
                  lineId: l.lineId,
                  productId: l.item.id,
                  sku: l.item.sku,
                  nameFr: l.item.nameFr,
                  nameAr: l.item.nameAr,
                  nameEn: l.item.nameEn,
                  quantity: l.quantity,
                  kitchenStation: l.item.kitchenStation,
                  selectedModifiers: l.selectedModifiers,
                  kitchenNote: l.kitchenNote,
                ),
              )
              .toList(),
        ),
      );
      lastCheckoutKitchenTicketText = ReceiptFormatter.formatKitchenTicket(
        order: closed,
        newItems: unsentOnPay,
      );
    }

    // Free table only if this order was the table's primary activeOrderId
    if (order.tableId != null) {
      final tIdx = tables.indexWhere((t) => t.id == order.tableId);
      if (tIdx != -1 && tables[tIdx].activeOrderId == order.id) {
        tables[tIdx] = tables[tIdx].copyWith(
          status: TableStatus.free,
          guests: 0,
          clearOrder: true,
          clearOccupied: true,
          clearServer: true,
          waitAlert: false,
          arbounMru: 0,
        );
      }
      // Mark any seated VIP reservation on this table as completed so it disappears from active list
      for (var i = 0; i < reservations.length; i++) {
        if (reservations[i].tableId == order.tableId &&
            reservations[i].status == 'seated') {
          reservations[i] = reservations[i].copyWith(status: 'completed');
        }
      }
    }

    if (closed.isTraining) {
      _trainingOrders.insert(0, closed);
      startCounterOrder();
      return closed;
    }

    // Update customer account (411) balance: consumes any positive advance first, then adds debt!
    for (final p in effectivePayments) {
      if (p.method == PaymentMethod.karni && p.karniCustomerId != null) {
        final cIdx =
            karniCustomers.indexWhere((c) => c.id == p.karniCustomerId);
        if (cIdx != -1) {
          final c = karniCustomers[cIdx];
          final nextNet = c.netSignedBalanceMru - p.amountMru;
          karniCustomers[cIdx] = c.copyWith(
            prepaidBalanceMru: nextNet > 0 ? nextNet : 0.0,
            balanceDueMru: nextNet < 0 ? -nextNet : 0.0,
            lastActivity: DateTime.now(),
          );
          _saveKarniCustomers();
          _syncKarniCustomerToCloud(karniCustomers[cIdx]);
        }
      }
    }

    // Update Privilege Card points & totalSpentMru if attached
    if (closed.privilegeCardCode != null &&
        closed.privilegeCardCode!.trim().isNotEmpty) {
      final pIdx = privilegeCards.indexWhere((c) =>
          c.cardCode.toLowerCase() ==
          closed.privilegeCardCode!.trim().toLowerCase());
      if (pIdx != -1) {
        final curCard = privilegeCards[pIdx];
        final earnedPts = (closed.netTotal / 100).floor();
        privilegeCards[pIdx] = curCard.copyWith(
          totalSpentMru: curCard.totalSpentMru + closed.netTotal,
          points: curCard.points + (earnedPts > 0 ? earnedPts : 1),
        );
      }
    }

    // Deduct BOM ingredients & track food cost + Mode 86 portion counters
    double orderFoodCost = 0.0;
    for (final line in closed.items) {
      orderFoodCost += _deductBomForOrderLine(line, closed.serviceMode);
    }
    _decrementMode86PortionsForOrder(closed);
    _orderFoodCostById[closed.id] = orderFoodCost;

    _completedOrders.insert(0, closed);
    final closedCode = closed.ticketNumber.trim();
    incomingQrOrders.removeWhere(
      (o) => '${o['orderCode'] ?? ''}'.trim() == closedCode,
    );
    _saveOfflineCatalogCacheFromState();
    updateCloudQrOrderStatus(closed.ticketNumber, 'PAID');

    logAuditEvent(
      action: 'VENTE',
      ticketNumber: closed.ticketNumber,
      comment:
          '${closed.tableCode != null ? 'Table N°${closed.tableCode}, ' : ''}Montant : ${closed.netTotal.toStringAsFixed(0)} MRU',
    );

    final syncPayload = closed.toSyncJson();
    final proof = onlinePaymentProofsByKey[closed.id] ??
        onlinePaymentProofsByKey[closed.ticketNumber];
    if (proof != null) {
      if (proof.receiptDataUrl.isNotEmpty) {
        syncPayload['payment_receipt_url'] = proof.receiptDataUrl;
      }
      if (proof.ref.isNotEmpty) {
        syncPayload['payment_ref'] = proof.ref;
      }
      if (proof.method.isNotEmpty) {
        syncPayload['online_pay_method'] = proof.method;
      }
    }

    _enqueueSync(
      entityType: 'order',
      summary:
          'Ticket ${closed.ticketNumber} · ${closed.netTotal.toStringAsFixed(0)} MRU',
      payload: syncPayload,
    );

    // Notify LAN Relay & Cloud Live Sync (tablets/KDS/PC) that this order/table is now paid & closed
    _lanClosedOrderIds.add(closed.id);
    if (lanRelayEnabled) {
      Future.microtask(
        () => pushLanRelayState(newlyClosedOrderIds: [closed.id]),
      );
    }
    Future.microtask(
      () => pushCloudLiveState(newlyClosedOrderIds: [closed.id]),
    );

    // Start fresh counter order
    startCounterOrder();
    return closed;
  }

  /// Enregistre une vente directe de service annexe (Poste Parking ou Espace Enfants / Attractions)
  /// directement dans `_completedOrders` sous le nom du caissier connecté afin qu'elle remonte
  /// automatiquement dans le Rapport X, la Clôture Z globale, le Détail par Caissier,
  /// le Tableau de Bord et la Synchronisation Cloud.
  /// Prepares a synthetic activeOrder so Market POS can reuse the exact same
  /// Customer Account (411) & Employee Account (421 <-> 411) transfer + Privilege Discount engine as Resto.
  PosOrder prepareSyntheticActiveOrder({
    required String ticketNumber,
    required String itemLabel,
    required double amountMru,
    double discountPercent = 0.0,
  }) {
    final now = DateTime.now();
    final cashier = _currentStaff?.name ?? 'Caissier';
    final syntheticItem = MenuItem(
      id: 'mkt-ord-${now.millisecondsSinceEpoch}',
      sku: ticketNumber,
      categoryId: 'cat-market',
      nameFr: itemLabel,
      nameAr: itemLabel,
      nameEn: itemLabel,
      priceMru: amountMru,
      kitchenStation: 'CAISSE',
      icon: '🛒',
    );
    final line = OrderItem(
      lineId: 'mkt-line-${now.millisecondsSinceEpoch}',
      item: syntheticItem,
      quantity: 1,
      sentToKitchen: false,
    );
    _openOrdersById.removeWhere((_, o) =>
        o.id.startsWith('MKT-') &&
        o.ticketNumber.trim().toUpperCase() ==
            ticketNumber.trim().toUpperCase());
    final order = PosOrder(
      id: 'MKT-${now.millisecondsSinceEpoch}',
      ticketNumber: ticketNumber,
      serviceMode: ServiceMode.takeaway,
      status: 'open',
      staffName: cashier,
      serverName: cashier,
      cashierName: cashier,
      createdAt: now,
      items: [line],
      discountPercent: discountPercent.clamp(0.0, 100.0),
    );
    _openOrdersById[order.id] = order;
    _activeOrderId = order.id;
    notifyListeners();
    return order;
  }

  PosOrder recordDirectServiceSale({
    required String serviceTag, // 'PARKING' | 'ATTRACTIONS' | 'MARKET'
    required String ticketId,
    required String itemLabel,
    required double amountMru,
    required String paymentMethodLabel,
    int quantity = 1,
    double discountMru = 0.0,
    double discountPercent = 0.0,
    List<({String label, double amountMru, String? reference})>? splitPayments,
  }) {
    final now = DateTime.now();
    final cashier = _currentStaff?.name ?? 'Caissier';
    final isFree =
        amountMru <= 0.01 || paymentMethodLabel.toLowerCase().contains('offert');
    final cleanLabel = paymentMethodLabel.trim();

    PaymentMethod resolveMethod(String rawLabel) {
      final low = rawLabel.trim().toLowerCase();
      if (low.isEmpty || low.contains('esp') || low.contains('cash')) {
        return PaymentMethod.cash;
      }
      if (low.contains('bankily')) return PaymentMethod.bankily;
      if (low.contains('masrivi') || low.contains('masrvi')) {
        return PaymentMethod.masrivi;
      }
      if (low.contains('sedad')) return PaymentMethod.sedad;
      if (low.contains('bimbank') ||
          low.contains('bim-bank') ||
          low.contains('bim bank')) {
        return PaymentMethod.bimbank;
      }
      if (low.contains('click')) return PaymentMethod.click;
      if (low.contains('karni') || low.contains('crédit')) {
        return PaymentMethod.karni;
      }
      return PaymentMethod.otherWallet;
    }

    final pm = resolveMethod(cleanLabel);

    final cleanDiscountMru = isFree ? 0.0 : discountMru.clamp(0.0, 1e12);
    final grossAmountMru = amountMru + cleanDiscountMru;
    final unitPrice =
        quantity > 0 ? (grossAmountMru / quantity) : grossAmountMru;
    final isMarketSale = serviceTag.toUpperCase().startsWith('MARKET');
    final catId = serviceTag == 'PARKING'
        ? 'cat-parking'
        : (isMarketSale ? 'cat-market' : 'cat-attractions');
    final syntheticItem = MenuItem(
      id: 'srv-${serviceTag.toLowerCase()}-${now.millisecondsSinceEpoch}',
      sku: ticketId,
      categoryId: catId,
      nameFr: itemLabel,
      nameAr: serviceTag == 'PARKING'
          ? 'تذكرة موقف سيارات'
          : (isMarketSale ? '' : 'تذكرة ألعاب أطفال'),
      nameEn: itemLabel,
      priceMru: isFree ? 0.0 : unitPrice,
      kitchenStation: 'CAISSE',
      icon: serviceTag == 'PARKING'
          ? '🅿️'
          : (isMarketSale ? '🛒' : '🎡'),
    );
    final line = OrderItem(
      lineId: 'srv-line-${now.millisecondsSinceEpoch}',
      item: syntheticItem,
      quantity: quantity.clamp(1, 999),
      isComp: isFree,
      sentToKitchen: true,
    );
    final List<PaymentEntry> payments;
    if (isFree) {
      payments = const <PaymentEntry>[];
    } else if (splitPayments != null && splitPayments.isNotEmpty) {
      payments = splitPayments.map((sp) {
        final spm = resolveMethod(sp.label);
        return PaymentEntry(
          method: spm,
          amountMru: sp.amountMru,
          walletLabel: spm == PaymentMethod.cash ? null : sp.label.trim(),
          reference: (sp.reference ?? '').trim().isEmpty
              ? null
              : sp.reference!.trim(),
        );
      }).toList();
    } else {
      payments = <PaymentEntry>[
        PaymentEntry(
          method: pm,
          amountMru: amountMru,
          walletLabel: pm == PaymentMethod.cash ? null : cleanLabel,
        ),
      ];
    }

    final closed = PosOrder(
      id: 'SRV-${now.millisecondsSinceEpoch}',
      ticketNumber: ticketId,
      serviceMode: ServiceMode.takeaway,
      status: 'paid',
      staffName: cashier,
      serverName: cashier,
      cashierName: cashier,
      createdAt: now,
      paidAt: now,
      items: [line],
      payments: payments,
      discountPercent: isFree ? 0.0 : discountPercent,
      discountAmountFixedMru: cleanDiscountMru,
      isTraining: trainingMode,
      orderComment: serviceTag == 'PARKING'
          ? 'Poste Parking'
          : (isMarketSale ? null : 'Espace Enfants'),
    );

    _completedOrders.insert(0, closed);
    _saveOfflineCatalogCacheFromState();
    _scheduleLanLedgerPush(immediate: true);
    logAuditEvent(
      action: 'VENTE',
      ticketNumber: closed.ticketNumber,
      comment:
          '[$serviceTag] $itemLabel · ${closed.netTotal.toStringAsFixed(0)} MRU ($cleanLabel)',
    );
    _enqueueSync(
      entityType: 'order',
      summary:
          '[$serviceTag] $ticketId · ${closed.netTotal.toStringAsFixed(0)} MRU',
      payload: closed.toSyncJson(),
    );
    notifyListeners();
    return closed;
  }

  // --- Owner Live KPIs & Food Cost ---

  bool _isSameDay(DateTime a, DateTime b) {
    final ba = businessDateOf(a);
    final bb = businessDateOf(b);
    return ba.year == bb.year && ba.month == bb.month && ba.day == bb.day;
  }

  List<PosOrder> get _todayRealOrders {
    final now = DateTime.now();
    return completedOrders
        .where((o) => !o.isTraining && _isSameDay(o.paidAt ?? o.createdAt, now))
        .toList(growable: false);
  }

  double get todayRevenueMru =>
      _todayRealOrders.fold(0.0, (s, o) => s + o.grossTotal);

  int get todayTicketsCount => _todayRealOrders.length;

  double get averageBasketMru =>
      todayTicketsCount == 0 ? 0.0 : todayRevenueMru / todayTicketsCount;

  Map<PaymentMethod, double> get revenueByPaymentMethod {
    final breakdown = {for (final m in PaymentMethod.values) m: 0.0};
    for (final o in _todayRealOrders) {
      var remainingChange = o.changeDue;
      for (final p in o.payments) {
        var effective = p.amountMru;
        if (p.method == PaymentMethod.cash && remainingChange > 0) {
          final deducted =
              remainingChange > effective ? effective : remainingChange;
          effective -= deducted;
          remainingChange -= deducted;
        }
        breakdown[p.method] = (breakdown[p.method] ?? 0.0) + effective;
      }
    }
    return breakdown;
  }

  double get todayFoodCostMru {
    final ordersCost = _todayRealOrders.fold<double>(
      0.0,
      (sum, o) => sum + (_orderFoodCostById[o.id] ?? 0.0),
    );
    return ordersCost + _todayRemakeWasteMru;
  }

  double get foodCostPercent =>
      todayRevenueMru <= 0 ? 0.0 : (todayFoodCostMru / todayRevenueMru) * 100.0;

  double get grossMarginPercent => todayRevenueMru <= 0
      ? 0.0
      : ((todayRevenueMru - todayFoodCostMru) / todayRevenueMru) * 100.0;

  Map<int, double> get todayHourlyRevenue {
    final map = <int, double>{};
    for (final o in _todayRealOrders) {
      final hr = (o.paidAt ?? o.createdAt).hour;
      map[hr] = (map[hr] ?? 0.0) + o.netTotal;
    }
    return map;
  }

  List<MapEntry<String, int>> get topSellingDishes {
    final counts = <String, int>{};
    for (final o in _todayRealOrders) {
      for (final item in o.items) {
        final name = item.item.label(_lang);
        counts[name] = (counts[name] ?? 0) + item.quantity;
      }
    }
    final list = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return list;
  }

  // --- VIP Reservations & Arboun ---

  void addVipReservation({
    required String customerName,
    required String phone,
    required String tableId,
    required int guests,
    required String timeSlot,
    required double arbounMru,
    String? note,
  }) {
    final table = tables.firstWhere((t) => t.id == tableId);
    final res = VipReservation(
      id: 'RES-${DateTime.now().millisecondsSinceEpoch}',
      customerName: customerName.trim(),
      phone: phone.trim(),
      zoneId: table.zoneId,
      tableId: table.id,
      guests: guests,
      timeSlot: timeSlot.trim(),
      arbounMru: arbounMru,
      status: 'confirmed',
      note: note?.trim(),
    );
    reservations.insert(0, res);
    final tIdx = tables.indexWhere((t) => t.id == tableId);
    if (tIdx != -1 && tables[tIdx].status == TableStatus.free) {
      tables[tIdx] = tables[tIdx].copyWith(
        status: TableStatus.reserved,
        guests: guests,
        arbounMru: arbounMru,
      );
    }
    _enqueueSync(
      entityType: 'reservation',
      summary:
          'VIP ${res.customerName} · Arboun ${arbounMru.toStringAsFixed(0)} MRU',
      payload: {
        'id': res.id,
        'customer': res.customerName,
        'table_id': res.tableId,
        'arboun_mru': res.arbounMru,
      },
    );
    notifyListeners();
  }

  PosOrder seatReservation(String reservationId) {
    final rIdx = reservations.indexWhere((r) => r.id == reservationId);
    if (rIdx == -1) return startCounterOrder();
    final res = reservations[rIdx];
    // Automatically archive any older seated reservations on the same table so duplicates never pile up
    for (var i = 0; i < reservations.length; i++) {
      if (i != rIdx &&
          reservations[i].tableId == res.tableId &&
          reservations[i].status == 'seated') {
        reservations[i] = reservations[i].copyWith(status: 'completed');
      }
    }
    reservations[rIdx] = res.copyWith(status: 'seated');
    return openOrSelectTable(
      res.tableId,
      guests: res.guests,
      arbounMru: res.arbounMru,
    );
  }

  /// Marks a reservation as completed (archives it from the active Floor Plan list).
  void completeReservation(String reservationId) {
    final rIdx = reservations.indexWhere((r) => r.id == reservationId);
    if (rIdx == -1) return;
    reservations[rIdx] = reservations[rIdx].copyWith(status: 'completed');
    notifyListeners();
  }

  /// Cancels a pending/seated reservation and frees the table if it was only 'reserved' (no active order).
  void cancelReservation(String reservationId) {
    final rIdx = reservations.indexWhere((r) => r.id == reservationId);
    if (rIdx == -1) return;
    final res = reservations[rIdx];
    reservations[rIdx] = res.copyWith(status: 'cancelled');
    final tIdx = tables.indexWhere((t) => t.id == res.tableId);
    if (tIdx != -1) {
      final tbl = tables[tIdx];
      final hasOrder = tbl.activeOrderId != null &&
          _openOrdersById.containsKey(tbl.activeOrderId) &&
          (_openOrdersById[tbl.activeOrderId]?.items.isNotEmpty ?? false);
      if (!hasOrder && tbl.status == TableStatus.reserved) {
        tables[tIdx] = tbl.copyWith(
          status: TableStatus.free,
          guests: 0,
          arbounMru: 0,
          clearOrder: true,
        );
      }
    }
    notifyListeners();
  }

  // --- Karni Credit ---

  void settleKarniBalance(String customerId, double amountMru) {
    if (amountMru <= 0) return;
    final idx = karniCustomers.indexWhere((c) => c.id == customerId);
    if (idx == -1) return;
    final c = karniCustomers[idx];
    final nextBal = (c.balanceDueMru - amountMru).clamp(0.0, double.infinity);
    karniCustomers[idx] = c.copyWith(
      balanceDueMru: nextBal,
      lastActivity: DateTime.now(),
    );
    _saveKarniCustomers();
    _syncKarniCustomerToCloud(karniCustomers[idx]);
    _enqueueSync(
      entityType: 'karni',
      summary: 'Règlement Karni ${c.name} · -${amountMru.toStringAsFixed(0)} MRU',
      payload: {
        'customer_id': c.id,
        'customer_name': c.name,
        'paid_mru': amountMru,
        'remaining_balance_mru': nextBal,
      },
    );
    notifyListeners();
  }

  // --- Blind Z-Closing ---

  final Set<String> _closedOrderIdsInZ = {};
  final Set<String> _closedRemakeIdsInZ = {};

  int get unclosedOrdersCount => _unclosedRealOrders.length;

  List<PosOrder> get _unclosedRealOrders {
    final cutoff = _effectiveXzCutoff;
    // Z (Clôture globale) et X (Global / par caissier / par terminal) doivent toujours
    // agréger TOUS les terminaux connectés (C1 + C2 + C3 + Back-Office) ; le filtrage
    // éventuel par terminal est appliqué explicitement dans generateReportX80mm(terminalCode: ...).
    return completedOrders.where((o) {
      if (o.isTraining) return false;
      if (_closedOrderIdsInZ.contains(o.id)) return false;
      final dt = (o.paidAt ?? o.createdAt).toLocal();
      return !dt.isBefore(cutoff);
    }).toList(growable: false);
  }

  List<ReturnRemakeCompRecord> get _unclosedRemakes {
    final cutoff = _effectiveXzCutoff;
    return _remakeRecords.where((r) {
      if (_closedRemakeIdsInZ.contains(r.id)) return false;
      return r.createdAt.toLocal().isAfter(cutoff);
    }).toList(growable: false);
  }

  double _expectedForMethodInOrders(
      List<PosOrder> orders, PaymentMethod method) {
    double sum = 0;
    for (final o in orders) {
      for (final p in o.payments) {
        if (p.method == method) {
          sum += p.amountMru;
        }
      }
      // All change returned to the customer (whether from Cash overpayment OR
      // Wallet cashback like Bankily 500 MRU on a 230 MRU bill -> 270 MRU cash returned)
      // comes out of the physical Cash drawer!
      if (method == PaymentMethod.cash && o.changeDue > 0) {
        sum -= o.changeDue;
      }
    }
    return sum;
  }

  /// Cash returned from the physical drawer on wallet/non-cash overpayments
  /// (e.g. client transfers 500 MRU Bankily on a 230 MRU bill -> 270 MRU cash given back).
  double walletCashbackGivenInOrders(List<PosOrder> orders) {
    double total = 0;
    for (final o in orders) {
      if (o.changeDue <= 0) continue;
      final cashPaid = o.payments
          .where((p) => p.method == PaymentMethod.cash)
          .fold<double>(0.0, (s, p) => s + p.amountMru);
      final excessFromNonCash = (o.changeDue - cashPaid).clamp(0.0, o.changeDue);
      total += excessFromNonCash;
    }
    return total;
  }

  double get walletCashbackGivenMru =>
      walletCashbackGivenInOrders(_unclosedRealOrders);

  double _expectedForMethod(PaymentMethod method) =>
      _expectedForMethodInOrders(_unclosedRealOrders, method);

  Map<String, double> _expectedOtherWalletsInOrders(List<PosOrder> orders) {
    final out = <String, double>{};
    for (final o in orders) {
      for (final p in o.payments) {
        if (p.method == PaymentMethod.otherWallet) {
          final label = p.displayLabel;
          out[label] = (out[label] ?? 0.0) + p.amountMru;
        }
      }
    }
    return out;
  }

  /// Non-enum electronic wallets that are either enabled or used in the current shift.
  List<String> get activeAdditionalWalletsForZ {
    final seen = <String>{};
    final out = <String>[];
    for (final w in activeWallets) {
      if (MauritanianWallets.methodForWallet(w) == PaymentMethod.otherWallet &&
          seen.add(w.toLowerCase())) {
        out.add(w);
      }
    }
    for (final k in _expectedOtherWalletsInOrders(_unclosedRealOrders).keys) {
      if (seen.add(k.toLowerCase())) out.add(k);
    }
    return out;
  }

  final Map<
      String,
      ({
        List<({String name, int qty, double totalMru})> byFamily,
        List<({String name, int qty, double totalMru})> byArticle,
        List<({String name, int ordersCount, double totalMru})> byCustomer,
        List<CashierXzRow> byCashier,
        DateTime? firstSaleAt,
        DateTime? lastSaleAt,
        int compCount,
        double compTotalMru,
        int returnCount,
        double returnTotalMru,
        List<({String label, int qty, double amountMru, String reason})>
            compDetails,
      })> _zBreakdownsById = {};

  ({
    int compCount,
    double compTotalMru,
    int returnCount,
    double returnTotalMru,
    List<({String label, int qty, double amountMru, String reason})>
        compDetails,
  }) _summarizeRemakes(List<ReturnRemakeCompRecord> list) {
    int compCount = 0;
    double compTotal = 0.0;
    int returnCount = 0;
    double returnTotal = 0.0;
    final compDetails =
        <({String label, int qty, double amountMru, String reason})>[];
    for (final r in list) {
      if (r.type == 'comp') {
        compCount += r.quantity;
        compTotal += r.amountMru;
        compDetails.add((
          label: r.itemName,
          qty: r.quantity,
          amountMru: r.amountMru,
          reason: r.reason,
        ));
      } else if (r.type == 'return' || r.type == 'void_kitchen') {
        returnCount += r.quantity;
        returnTotal += r.amountMru;
      }
    }
    return (
      compCount: compCount,
      compTotalMru: compTotal,
      returnCount: returnCount,
      returnTotalMru: returnTotal,
      compDetails: compDetails,
    );
  }

  int get unclosedCompCount => _summarizeRemakes(_unclosedRemakes).compCount;
  double get unclosedCompTotalMru =>
      _summarizeRemakes(_unclosedRemakes).compTotalMru;
  int get unclosedReturnCount =>
      _summarizeRemakes(_unclosedRemakes).returnCount;
  double get unclosedReturnTotalMru =>
      _summarizeRemakes(_unclosedRemakes).returnTotalMru;

  ({
    List<({String name, int qty, double totalMru})> byFamily,
    List<({String name, int qty, double totalMru})> byArticle,
    List<({String name, int ordersCount, double totalMru})> byCustomer,
    List<CashierXzRow> byCashier,
    DateTime? firstSaleAt,
    DateTime? lastSaleAt,
    int compCount,
    double compTotalMru,
    int returnCount,
    double returnTotalMru,
    List<({String label, int qty, double amountMru, String reason})>
        compDetails,
  }) _computeXzBreakdown(
    List<PosOrder> orders, {
    List<ReturnRemakeCompRecord> remakes = const [],
  }) {
    final catNames = <String, String>{
      for (final c in categories) c.id: c.label(lang),
    };
    final famQty = <String, int>{};
    final famTot = <String, double>{};
    final artQty = <String, int>{};
    final artTot = <String, double>{};
    final custCount = <String, int>{};
    final custTot = <String, double>{};

    for (final o in orders) {
      for (final line in o.items) {
        final fKey = catNames[line.item.categoryId] ?? line.item.categoryId;
        famQty[fKey] = (famQty[fKey] ?? 0) + line.quantity;
        famTot[fKey] = (famTot[fKey] ?? 0.0) + line.lineTotal;

        final aKey = line.item.label(lang);
        artQty[aKey] = (artQty[aKey] ?? 0) + line.quantity;
        artTot[aKey] = (artTot[aKey] ?? 0.0) + line.lineTotal;
      }

      String cName = (o.customerName ?? '').trim();
      if (cName.isEmpty) {
        for (final p in o.payments) {
          if (p.method == PaymentMethod.karni &&
              (p.karniCustomerId ?? '').isNotEmpty) {
            final kc = karniCustomers
                .where((k) => k.id == p.karniCustomerId)
                .firstOrNull;
            if (kc != null && kc.name.trim().isNotEmpty) {
              cName = kc.name.trim();
              break;
            }
          }
        }
      }
      if (cName.isEmpty) {
        cName = o.tableCode != null
            ? 'Table ${o.tableCode}'
            : 'Client passage';
      }
      custCount[cName] = (custCount[cName] ?? 0) + 1;
      custTot[cName] = (custTot[cName] ?? 0.0) + o.netTotal;
    }

    final byFamily = famTot.entries
        .map((e) => (
              name: e.key,
              qty: famQty[e.key] ?? 0,
              totalMru: e.value,
            ))
        .toList()
      ..sort((a, b) => b.totalMru.compareTo(a.totalMru));

    final byArticle = artTot.entries
        .map((e) => (
              name: e.key,
              qty: artQty[e.key] ?? 0,
              totalMru: e.value,
            ))
        .toList()
      ..sort((a, b) => b.totalMru.compareTo(a.totalMru));

    final byCustomer = custTot.entries
        .map((e) => (
              name: e.key,
              ordersCount: custCount[e.key] ?? 0,
              totalMru: e.value,
            ))
        .toList()
      ..sort((a, b) => b.totalMru.compareTo(a.totalMru));

    final ordersByCashier = <String, List<PosOrder>>{};
    for (final o in orders) {
      final cname = (o.cashierName ?? o.staffName).trim();
      final key = cname.isEmpty ? 'Caisse' : cname;
      ordersByCashier.putIfAbsent(key, () => <PosOrder>[]).add(o);
    }
    final byCashier = ordersByCashier.entries.map((e) {
      final list = e.value;
      final cash = _expectedForMethodInOrders(list, PaymentMethod.cash);
      final bankily = _expectedForMethodInOrders(list, PaymentMethod.bankily);
      final masrivi = _expectedForMethodInOrders(list, PaymentMethod.masrivi);
      final sedad = _expectedForMethodInOrders(list, PaymentMethod.sedad);
      final bimbank = _expectedForMethodInOrders(list, PaymentMethod.bimbank);
      final click = _expectedForMethodInOrders(list, PaymentMethod.click);
      final otherW = _expectedOtherWalletsInOrders(list);
      final otherSum = otherW.values.fold(0.0, (s, v) => s + v);
      final karni = _expectedForMethodInOrders(list, PaymentMethod.karni);
      final tot =
          cash + bankily + masrivi + sedad + bimbank + click + otherSum + karni;
      return (
        name: e.key,
        ordersCount: list.length,
        cashMru: cash,
        bankilyMru: bankily,
        masriviMru: masrivi,
        sedadMru: sedad,
        bimbankMru: bimbank,
        clickMru: click,
        otherWallets: otherW,
        karniMru: karni,
        totalMru: tot,
      );
    }).toList()
      ..sort((a, b) => b.totalMru.compareTo(a.totalMru));

    DateTime? firstSaleAt;
    DateTime? lastSaleAt;
    for (final o in orders) {
      final t1 = o.createdAt;
      final t2 = o.paidAt ?? o.createdAt;
      if (firstSaleAt == null || t1.isBefore(firstSaleAt)) firstSaleAt = t1;
      if (lastSaleAt == null || t2.isAfter(lastSaleAt)) lastSaleAt = t2;
    }

    final rSum = _summarizeRemakes(remakes);
    return (
      byFamily: byFamily,
      byArticle: byArticle,
      byCustomer: byCustomer,
      byCashier: byCashier,
      firstSaleAt: firstSaleAt,
      lastSaleAt: lastSaleAt,
      compCount: rSum.compCount,
      compTotalMru: rSum.compTotalMru,
      returnCount: rSum.returnCount,
      returnTotalMru: rSum.returnTotalMru,
      compDetails: rSum.compDetails,
    );
  }

  final Map<String, List<ThirdPartySettlement>> _zSettlementsById = {};
  final Map<String, List<({String label, double amountMru})>>
      _zAccountSalesById = {};
  final Map<String, String> _zTerminalBreakdownById = {};

  List<({String label, double amountMru})> _computeAccountSalesDetails(
      List<PosOrder> orders) {
    final map = <String, double>{};
    for (final o in orders) {
      if (o.isTraining) continue;
      final karniPays =
          o.payments.where((p) => p.method == PaymentMethod.karni).toList();
      if (karniPays.isEmpty) continue;
      final amt = karniPays.fold<double>(0.0, (s, p) => s + p.amountMru);
      if (amt <= 0.005) continue;

      String label = '411 Client';
      final isEmpComp = karniPays.any((p) =>
              (p.reference ?? '').toLowerCase().contains('421')) ||
          payrollTransactions.any((t) =>
              t.id.startsWith('ACH-421-') &&
              o.ticketNumber.isNotEmpty &&
              t.note.contains(o.ticketNumber));
      final isSupComp = karniPays.any((p) =>
              (p.reference ?? '').toLowerCase().contains('411/401')) ||
          thirdPartySettlements.any((s) =>
              s.tierType == 'SUPPLIER_401' &&
              s.source.toUpperCase() == 'COMPENSATION' &&
              o.ticketNumber.isNotEmpty &&
              s.note.contains(o.ticketNumber));

      final cid = karniPays
          .map((p) => p.karniCustomerId)
          .whereType<String>()
          .firstOrNull;
      final cust = cid != null
          ? karniCustomers.where((c) => c.id == cid).firstOrNull
          : null;

      if (isEmpComp) {
        final empTx = payrollTransactions
            .where((t) =>
                t.id.startsWith('ACH-421-') &&
                o.ticketNumber.isNotEmpty &&
                t.note.contains(o.ticketNumber))
            .firstOrNull;
        final empRef = empTx?.employeeRef.isNotEmpty == true
            ? empTx!.employeeRef
            : '421';
        final empName = empTx?.employeeName ?? cust?.name ?? 'Employe';
        label = '$empRef $empName (Emp)';
      } else if (isSupComp) {
        final supSettl = thirdPartySettlements
            .where((s) =>
                s.tierType == 'SUPPLIER_401' &&
                s.source.toUpperCase() == 'COMPENSATION' &&
                o.ticketNumber.isNotEmpty &&
                s.note.contains(o.ticketNumber))
            .firstOrNull;
        final sRef = supSettl?.tierRef.isNotEmpty == true
            ? supSettl!.tierRef
            : '401';
        final sName = supSettl?.tierName ?? cust?.name ?? 'Fournisseur';
        label = '$sRef $sName (Fourn)';
      } else if (cust != null) {
        final cRef =
            cust.accountRef.isNotEmpty ? cust.accountRef : '411';
        label = '$cRef ${cust.name}';
      } else if ((o.customerName ?? '').trim().isNotEmpty) {
        label = '411 ${o.customerName!.trim()}';
      }
      map[label] = (map[label] ?? 0.0) + amt;
    }
    final list = map.entries
        .map((e) => (label: e.key, amountMru: e.value))
        .toList()
      ..sort((a, b) => b.amountMru.compareTo(a.amountMru));
    return list;
  }

  String formatClosingZ80mm(CashClosingZ z) {
    if (z.frozenReceipt80mm.trim().isNotEmpty) {
      return z.frozenReceipt80mm;
    }
    final bd = _zBreakdownsById[z.id];
    final zSettl = _zSettlementsById[z.id] ?? const [];
    final clientSettl = zSettl
        .where((s) =>
            s.tierType == 'CLIENT_411' &&
            s.source.toUpperCase() != 'ADJUSTMENT')
        .toList();
    final supplierSettl = zSettl
        .where((s) =>
            s.tierType == 'SUPPLIER_401' &&
            s.source.toUpperCase() != 'ADJUSTMENT')
        .toList();
    final baseZ = ReceiptFormatter.formatClosingZReport(
      z,
      compCount: bd?.compCount ?? 0,
      compTotalMru: bd?.compTotalMru ?? 0,
      returnCount: bd?.returnCount ?? 0,
      returnTotalMru: bd?.returnTotalMru ?? 0,
      compDetails: bd?.compDetails ?? const [],
      showByFamily: xzShowByFamily,
      showByArticle: xzShowByArticle,
      showByCustomer: xzShowByCustomer,
      byFamily: bd?.byFamily ?? const [],
      byArticle: bd?.byArticle ?? const [],
      byCustomer: bd?.byCustomer ?? const [],
      byCashier: bd?.byCashier ?? const [],
      firstSaleAt: bd?.firstSaleAt,
      lastSaleAt: bd?.lastSaleAt,
      clientCashInMru: z.clientCashInMru,
      supplierCashOutMru: z.supplierCashOutMru,
      clientSettlements: clientSettl,
      supplierSettlements: supplierSettl,
      accountSalesDetails: _zAccountSalesById[z.id] ?? const [],
    );
    if (z.ordersCount <= 0) return baseZ;
    final frozenTermBlock = _zTerminalBreakdownById[z.id];
    if (frozenTermBlock != null) {
      return frozenTermBlock.isEmpty ? baseZ : '$baseZ\n$frozenTermBlock';
    }
    if (bd?.firstSaleAt == null) return baseZ;
    final zOrders = completedOrders.where((o) {
      if (o.isTraining) return false;
      final dt = o.paidAt ?? o.createdAt;
      if (dt.isAfter(z.closedAt.add(const Duration(seconds: 2)))) return false;
      if (dt.isBefore(bd!.firstSaleAt!.subtract(const Duration(seconds: 2)))) {
        return false;
      }
      return true;
    }).toList(growable: false);
    final termBlock = _formatTerminalBreakdownBlock(zOrders);
    return termBlock.isEmpty ? baseZ : '$baseZ\n$termBlock';
  }

  String _terminalCodeOfOrder(PosOrder o) => terminalCodeOfOrder(o);

  String _formatTerminalBreakdownBlock(List<PosOrder> orders) {
    if (orders.isEmpty) return '';
    final byTerm = <String, ({int count, double total})>{};
    for (final o in orders) {
      final code = _terminalCodeOfOrder(o);
      final sum = o.payments.fold<double>(0.0, (s, pay) => s + pay.amountMru);
      final prev = byTerm[code] ?? (count: 0, total: 0.0);
      byTerm[code] = (count: prev.count + 1, total: prev.total + sum);
    }
    final keys = byTerm.keys.toList()..sort();
    final buf = StringBuffer()
      ..writeln('------------------------------------')
      ..writeln('VENTILATION PAR TERMINAL (CAISSES)')
      ..writeln('------------------------------------');
    for (final k in keys) {
      final v = byTerm[k]!;
      final left = '$k (${v.count} tkt)';
      final right = '${v.total.toStringAsFixed(0)} MRU';
      final pad = (36 - left.length - right.length).clamp(1, 36);
      buf.writeln('$left${' ' * pad}$right');
    }
    buf.writeln('====================================');
    return buf.toString();
  }

  /// Generates an 80mm intermediate X-Report ("Rapport X Caissier" multi-terminaux,
  /// "X Terminal" ou "X Général") WITHOUT closing the shift or resetting counters.
  String generateReportX80mm({String? staffName, String? terminalCode}) {
    final target = staffName?.trim();
    final filterByStaff = target != null && target.isNotEmpty;
    final normTarget = target?.toLowerCase();
    final targetTerm = terminalCode?.trim().toUpperCase();
    final filterByTerminal = targetTerm != null && targetTerm.isNotEmpty;

    final orders = _unclosedRealOrders.where((o) {
      if (filterByStaff) {
        final cashier = (o.cashierName ?? o.staffName).trim().toLowerCase();
        if (cashier != normTarget) return false;
      }
      if (filterByTerminal) {
        if (_terminalCodeOfOrder(o) != targetTerm) return false;
      }
      return true;
    }).toList(growable: false);

    final remakesList = filterByStaff
        ? _unclosedRemakes
            .where((r) => r.staffName.trim().toLowerCase() == normTarget)
            .toList(growable: false)
        : _unclosedRemakes;

    final openTables = filterByStaff
        ? waitingOrders.where((o) {
            final op = (o.cashierName ?? o.staffName).trim().toLowerCase();
            return op == normTarget;
          }).length
        : waitingOrders.length;

    final settlementsList = _unclosedThirdPartySettlements.where((s) {
      if (s.source.toUpperCase() == 'ADJUSTMENT') return false;
      if (filterByStaff) {
        return s.staffName.trim().toLowerCase() == normTarget;
      }
      return true;
    }).toList(growable: false);

    final cutoffForX = _effectiveXzCutoff;
    final xPayrollOut = payrollTransactions.where((t) {
      if (!t.createdAt.toLocal().isAfter(cutoffForX)) return false;
      if (filterByStaff && t.staffName.trim().toLowerCase() != normTarget) {
        return false;
      }
      return normalizeTreasuryAccount(t.treasuryAccount) == 'Cash (Tiroir POS)';
    }).toList(growable: false);
    final xPayrollCashOut = xPayrollOut
        .where((t) => !t.treasuryAccount.toLowerCase().contains('compensation'))
        .fold<double>(0.0, (sum, t) => sum + t.amountMru);

    final xClientSettl = settlementsList
        .where((s) => s.tierType == 'CLIENT_411')
        .toList(growable: false);
    final xSupplierSettl = <ThirdPartySettlement>[
      ...settlementsList.where((s) => s.tierType == 'SUPPLIER_401'),
      ...xPayrollOut.map(
        (t) => ThirdPartySettlement(
          id: t.id,
          tierType: 'SUPPLIER_401',
          tierRef: t.employeeRef,
          tierName: 'Avance 421 · ${t.employeeName}',
          amountMru: t.amountMru,
          paymentMethod: t.treasuryAccount,
          source: 'CAISSE',
          staffName: t.staffName,
          note: t.note,
          createdAt: t.createdAt,
        ),
      ),
    ];
    final xClientCashIn = xClientSettl
        .where((s) => s.isFromCaisse && s.isCash)
        .fold<double>(0.0, (sum, s) => sum + s.amountMru);
    final xSupplierCashOut = settlementsList
            .where((s) =>
                s.tierType == 'SUPPLIER_401' && s.isFromCaisse && s.isCash)
            .fold<double>(0.0, (sum, s) => sum + s.amountMru) +
        xPayrollCashOut;

    final breakdown = _computeXzBreakdown(orders, remakes: remakesList);

    final scopeText = filterByTerminal
        ? 'X Terminal: $targetTerm'
        : (filterByStaff
            ? 'X Caissier: $target (Multi-Term.)'
            : 'X General (Tous Terminaux)');

    final baseX = ReceiptFormatter.formatReportX80mm(
      scopeLabel: scopeText,
      ordersCount: orders.length,
      openTablesCount: openTables,
      remakesCount: remakesList.length,
      cashMru: _expectedForMethodInOrders(orders, PaymentMethod.cash),
      bankilyMru: _expectedForMethodInOrders(orders, PaymentMethod.bankily),
      masriviMru: _expectedForMethodInOrders(orders, PaymentMethod.masrivi),
      sedadMru: _expectedForMethodInOrders(orders, PaymentMethod.sedad),
      bimbankMru: _expectedForMethodInOrders(orders, PaymentMethod.bimbank),
      clickMru: _expectedForMethodInOrders(orders, PaymentMethod.click),
      otherWallets: _expectedOtherWalletsInOrders(orders),
      karniMru: _expectedForMethodInOrders(orders, PaymentMethod.karni),
      walletCashbackMru: walletCashbackGivenInOrders(orders),
      compCount: breakdown.compCount,
      compTotalMru: breakdown.compTotalMru,
      returnCount: breakdown.returnCount,
      returnTotalMru: breakdown.returnTotalMru,
      compDetails: breakdown.compDetails,
      restaurantName: tenantName,
      showByFamily: xzShowByFamily,
      showByArticle: xzShowByArticle,
      showByCustomer: xzShowByCustomer,
      byFamily: breakdown.byFamily,
      byArticle: breakdown.byArticle,
      byCustomer: breakdown.byCustomer,
      byCashier: filterByStaff ? const [] : breakdown.byCashier,
      firstSaleAt: breakdown.firstSaleAt,
      lastSaleAt: breakdown.lastSaleAt,
      clientCashInMru: xClientCashIn,
      supplierCashOutMru: xSupplierCashOut,
      clientSettlements: xClientSettl,
      supplierSettlements: xSupplierSettl,
      accountSalesDetails: _computeAccountSalesDetails(orders),
    );
    if (filterByTerminal) return baseX;
    final termBlock = _formatTerminalBreakdownBlock(orders);
    return termBlock.isEmpty ? baseX : '$baseX\n$termBlock';
  }

  /// Shift handover: transfers all open/waiting orders from outgoing cashier
  /// [fromCashierName] to incoming cashier [toCashierName].
  int transferShiftCashier(String fromCashierName, String toCashierName) {
    final fromNorm = fromCashierName.trim().toLowerCase();
    final toClean = toCashierName.trim();
    if (fromNorm.isEmpty ||
        toClean.isEmpty ||
        fromNorm == toClean.toLowerCase()) {
      return 0;
    }
    int count = 0;
    for (final entry in _openOrdersById.entries.toList()) {
      final o = entry.value;
      if (o.items.isEmpty) continue;
      final curCashier = (o.cashierName ?? o.staffName).trim().toLowerCase();
      if (curCashier == fromNorm) {
        _openOrdersById[entry.key] = o.copyWith(
          cashierName: toClean,
        );
        count++;
      }
    }
    if (count > 0) notifyListeners();
    return count;
  }

  /// Shift handover: transfers all open/waiting tables & orders from outgoing server
  /// [fromServerName] to incoming server [toServerName].
  int transferShiftServer(String fromServerName, String toServerName) {
    final fromNorm = fromServerName.trim().toLowerCase();
    final toClean = toServerName.trim();
    if (fromNorm.isEmpty ||
        toClean.isEmpty ||
        fromNorm == toClean.toLowerCase()) {
      return 0;
    }
    int count = 0;
    for (final entry in _openOrdersById.entries.toList()) {
      final o = entry.value;
      if (o.items.isEmpty) continue;
      final curSrv = (o.serverName ?? o.staffName).trim().toLowerCase();
      if (curSrv == fromNorm) {
        _openOrdersById[entry.key] = o.copyWith(serverName: toClean);
        count++;
      }
    }
    for (var i = 0; i < tables.length; i++) {
      final t = tables[i];
      if (t.status != TableStatus.free &&
          (t.serverName ?? '').trim().toLowerCase() == fromNorm) {
        tables[i] = t.copyWith(serverName: toClean);
      }
    }
    if (count > 0) notifyListeners();
    return count;
  }

  CashClosingZ submitBlindClosingZ({
    required double countedCashMru,
    required double countedBankilyMru,
    required double countedMasriviMru,
    required double countedSedadMru,
    double countedBimbankMru = 0,
    double countedClickMru = 0,
    Map<String, double> countedOtherWallets = const {},
  }) {
    final closedOrdersForZ = _unclosedRealOrders;
    final zCutoff = _effectiveXzCutoff;
    final zPayrollPosOut = payrollTransactions
        .where((t) =>
            t.createdAt.toLocal().isAfter(zCutoff) &&
            normalizeTreasuryAccount(t.treasuryAccount) ==
                'Cash (Tiroir POS)')
        .toList(growable: false);
    final closedSettlementsForZ = <ThirdPartySettlement>[
      ..._unclosedThirdPartySettlements,
      ...zPayrollPosOut.map(
        (t) => ThirdPartySettlement(
          id: t.id,
          tierType: 'SUPPLIER_401',
          tierRef: t.employeeRef,
          tierName: 'Avance 421 · ${t.employeeName}',
          amountMru: t.amountMru,
          paymentMethod: t.treasuryAccount,
          source: 'CAISSE',
          staffName: t.staffName,
          note: t.note,
          createdAt: t.createdAt,
        ),
      ),
    ];
    final salesCash = _expectedForMethod(PaymentMethod.cash);
    final cIn = unclosedCaisseClientCashInMru;
    final sOut =
        unclosedCaisseSupplierCashOutMru + unclosedCaissePayrollCashOutMru;
    final zTime = DateTime.now();
    final z = CashClosingZ(
      id: 'Z-${zTime.millisecondsSinceEpoch % 100000}',
      closedAt: zTime,
      cashierName: _currentStaff?.name ?? 'Caissier',
      countedCashMru: countedCashMru,
      expectedCashMru: (salesCash + cIn - sOut).clamp(0.0, double.infinity),
      salesCashMru: salesCash,
      clientCashInMru: cIn,
      supplierCashOutMru: sOut,
      countedBankilyMru: countedBankilyMru,
      expectedBankilyMru: _expectedForMethod(PaymentMethod.bankily),
      countedMasriviMru: countedMasriviMru,
      expectedMasriviMru: _expectedForMethod(PaymentMethod.masrivi),
      countedSedadMru: countedSedadMru,
      expectedSedadMru: _expectedForMethod(PaymentMethod.sedad),
      countedBimbankMru: countedBimbankMru,
      expectedBimbankMru: _expectedForMethod(PaymentMethod.bimbank),
      countedClickMru: countedClickMru,
      expectedClickMru: _expectedForMethod(PaymentMethod.click),
      otherWalletsCounted: countedOtherWallets,
      otherWalletsExpected: _expectedOtherWalletsInOrders(closedOrdersForZ),
      karniIssuedMru: _expectedForMethod(PaymentMethod.karni),
      ordersCount: closedOrdersForZ.length,
      remakesCount: _unclosedRemakes.length,
    );
    final closedRemakesForZ = List<ReturnRemakeCompRecord>.from(_unclosedRemakes);
    for (final o in closedOrdersForZ) {
      _closedOrderIdsInZ.add(o.id);
    }
    for (final r in closedRemakesForZ) {
      _closedRemakeIdsInZ.add(r.id);
    }
    _lastZClosedAt = zTime;
    _zSettlementsById[z.id] = closedSettlementsForZ;
    _zAccountSalesById[z.id] = _computeAccountSalesDetails(closedOrdersForZ);
    _zTerminalBreakdownById[z.id] =
        _formatTerminalBreakdownBlock(closedOrdersForZ);
    _zBreakdownsById[z.id] =
        _computeXzBreakdown(closedOrdersForZ, remakes: closedRemakesForZ);
    final frozenText = formatClosingZ80mm(z);
    final zFrozen = CashClosingZ(
      id: z.id,
      closedAt: z.closedAt,
      cashierName: z.cashierName,
      countedCashMru: z.countedCashMru,
      expectedCashMru: z.expectedCashMru,
      salesCashMru: z.salesCashMru,
      clientCashInMru: z.clientCashInMru,
      supplierCashOutMru: z.supplierCashOutMru,
      countedBankilyMru: z.countedBankilyMru,
      expectedBankilyMru: z.expectedBankilyMru,
      countedMasriviMru: z.countedMasriviMru,
      expectedMasriviMru: z.expectedMasriviMru,
      countedSedadMru: z.countedSedadMru,
      expectedSedadMru: z.expectedSedadMru,
      countedBimbankMru: z.countedBimbankMru,
      expectedBimbankMru: z.expectedBimbankMru,
      countedClickMru: z.countedClickMru,
      expectedClickMru: z.expectedClickMru,
      otherWalletsCounted: z.otherWalletsCounted,
      otherWalletsExpected: z.otherWalletsExpected,
      karniIssuedMru: z.karniIssuedMru,
      ordersCount: z.ordersCount,
      remakesCount: z.remakesCount,
      frozenReceipt80mm: frozenText,
    );
    _closingsZ.insert(0, zFrozen);
    _erpFinancialDirty = true;
    unawaited(pushLanRelayState());
    unawaited(_syncErpFinancialStateToCloud());
    final transferAmt =
        countedCashMru > 0 ? countedCashMru : z.expectedCashMru;
    if (transferAmt > 0.01) {
      treasuryMovements.insert(
        0,
        TreasuryMovement(
          id: 'VIR-Z-${zTime.millisecondsSinceEpoch % 100000}',
          type: 'TRANSFER_580',
          fromAccount: 'Cash (Tiroir POS)',
          toAccount: 'Caisse Centrale',
          amountMru: transferAmt,
          status: 'VALIDATED',
          reason: 'Versement Clôture ${z.id} (${z.cashierName})',
          staffName: z.cashierName,
          createdAt: zTime,
        ),
      );
      _saveTreasuryMovements();
    }
    _saveToStorage();
    _enqueueSync(
      entityType: 'closing_z',
      summary:
          'Clôture ${z.id} · Écart ${z.cashVarianceMru >= 0 ? '+' : ''}${z.cashVarianceMru.toStringAsFixed(0)} MRU',
      payload: z.toSyncJson(),
    );
    notifyListeners();
    return z;
  }

  /// Activates an offline license from an 8/12-digit unlock code or signed Ed25519 Lease Token.
  String? activateOfflineLicense(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return 'Code ou jeton requis.';

    // 1. Signed Lease Token format: <base64url-payload>.<base64url-sig>
    if (trimmed.contains('.')) {
      try {
        final payloadB64 = trimmed.split('.').first;
        final normalized = base64Url.normalize(payloadB64);
        final decoded = utf8.decode(base64Url.decode(normalized));
        final jsonMap = jsonDecode(decoded);
        if (jsonMap is Map<String, dynamic>) {
          final expStr = jsonMap['expiresAt'] as String?;
          final days = (jsonMap['days'] as num?)?.toInt() ?? 30;
          final nextExp = expStr != null
              ? (DateTime.tryParse(expStr) ??
                  DateTime.now().add(Duration(days: days)))
              : DateTime.now().add(Duration(days: days));
          final code = '${jsonMap['code'] ?? license.code12}';
          license = OfflineLicenseInfo(
            tenantName: '${jsonMap['storeName'] ?? tenantName}',
            code12: code,
            expiresAt: nextExp,
            ed25519Verified: true,
          );
          notifyListeners();
          return null;
        }
      } catch (_) {
        return 'Jeton Lease Token invalide.';
      }
    }

    // 2. Numeric 8/12-digit unlock code (e.g. 7711-2233-4455 or 1234-5678)
    final digitsOnly = trimmed.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    if (digitsOnly.length < 8) {
      return 'Code de déblocage invalide (minimum 8 caractères).';
    }
    license = OfflineLicenseInfo(
      tenantName: tenantName,
      code12: trimmed.toUpperCase(),
      expiresAt: DateTime.now().add(const Duration(days: 30)),
      ed25519Verified: true,
    );
    notifyListeners();
    return null;
  }

  // --- Offline SyncQueue ---

  void _enqueueSync({
    required String entityType,
    required String summary,
    required Map<String, dynamic> payload,
  }) {
    _syncQueue.insert(
      0,
      SyncQueueItem(
        id: 'SYNC-${DateTime.now().millisecondsSinceEpoch}-${_syncCounter++}',
        entityType: entityType,
        summary: summary,
        payload: payload,
        status: 'pending',
        createdAt: DateTime.now(),
      ),
    );
    // In production web mode, automatically push to Cloud API immediately when online
    if (_enablePersistence &&
        cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline &&
        !isSyncing) {
      Future.microtask(() => syncPendingToCloud());
    }
  }

  Future<int> syncPendingToCloud() async {
    if (isSyncing) return 0;
    final isMarket = tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    // Auto-heal legacy rejected items from before v212 (Invalid Karni customerId)
    // so clicking "Synchroniser Cloud" re-syncs them cleanly to green.
    bool healedRejected = false;
    for (int i = 0; i < _syncQueue.length; i++) {
      final q = _syncQueue[i];
      if (q.status == 'rejected' &&
          (q.summary.contains('Invalid Karni customerId') ||
              q.summary.contains('Karni credit limit exceeded'))) {
        final cleanSummary =
            q.summary.replaceAll(RegExp(r'\s*\[Ignoré:[^\]]*\]'), '').trim();
        _syncQueue[i] = q.copyWith(status: 'pending', summary: cleanSummary);
        healedRejected = true;
      }
    }
    if (healedRejected) {
      _saveToStorage();
    }
    final pending = _syncQueue.where((q) => q.status == 'pending').toList();
    if (pending.isEmpty && !_erpFinancialDirty && !(isMarket && _marketCloudDirty)) {
      if (!cloudConnected &&
          cloudJwtToken != null &&
          cloudJwtToken!.isNotEmpty &&
          !accountOffline) {
        // Lightweight connectivity recovery check
        try {
          final ping = await _httpRequest('GET', '$apiBaseUrl/health');
          if (ping.statusCode >= 200 && ping.statusCode < 300) {
            cloudConnected = true;
            lastSyncMessage = 'Connexion Cloud rétablie.';
            notifyListeners();
            Future.microtask(fetchOwnerNotifications);
            if (isMarket) {
              Future.microtask(() => fetchMarketCloudState(force: true));
            }
          }
        } catch (_) {}
      } else {
        if (isMarket &&
            cloudJwtToken != null &&
            cloudJwtToken!.isNotEmpty &&
            !accountOffline) {
          await fetchMarketCloudState(force: true);
        }
        lastSyncMessage = 'Aucun élément en attente.';
        notifyListeners();
      }
      return 0;
    }

    isSyncing = true;
    notifyListeners();
    int syncedCount = 0;

    try {
      bool allOk = true;
      int rejectedCount = 0;
      String lastRejectedReason = '';

      String extractApiError(String body) {
        try {
          final dec = jsonDecode(body);
          if (dec is Map && dec['error'] != null) {
            return '${dec['error']}'.trim();
          }
        } catch (_) {}
        return body.trim().length > 120
            ? body.trim().substring(0, 120)
            : body.trim();
      }

      if (pending.isNotEmpty) {
        final headers = {
          'Content-Type': 'application/json',
          if (cloudJwtToken != null) 'Authorization': 'Bearer $cloudJwtToken',
        };
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/sync',
          headers: headers,
          body: jsonEncode({
            'items': pending
                .map((q) => {
                      'id': q.id,
                      'entity_type': q.entityType,
                      'payload': q.payload,
                    })
                .toList(),
          }),
        );

        if (res.statusCode >= 200 && res.statusCode < 300) {
          final now = DateTime.now();
          for (int i = 0; i < _syncQueue.length; i++) {
            if (_syncQueue[i].status == 'pending') {
              _syncQueue[i] =
                  _syncQueue[i].copyWith(status: 'synced', syncedAt: now);
              syncedCount++;
            }
          }
          if (syncedCount > 0) {
            unawaited(pushLanRelayState());
          }
        } else if (res.statusCode == 400 ||
            res.statusCode == 404 ||
            res.statusCode == 422) {
          // Poison-pill protection: 1 invalid item in a batch must NEVER block
          // the rest of the Offline-First queue. Isolate item-by-item!
          final now = DateTime.now();
          for (int i = 0; i < _syncQueue.length; i++) {
            if (_syncQueue[i].status != 'pending') continue;
            final q = _syncQueue[i];
            final oneRes = await _httpRequest(
              'POST',
              '$apiBaseUrl/api/pos/sync',
              headers: headers,
              body: jsonEncode({
                'items': [
                  {
                    'id': q.id,
                    'entity_type': q.entityType,
                    'payload': q.payload,
                  }
                ],
              }),
            );
            if (oneRes.statusCode >= 200 && oneRes.statusCode < 300) {
              _syncQueue[i] = q.copyWith(status: 'synced', syncedAt: now);
              syncedCount++;
            } else if (oneRes.statusCode == 400 ||
                oneRes.statusCode == 404 ||
                oneRes.statusCode == 422) {
              final reason = extractApiError(oneRes.body);
              lastRejectedReason = reason.isNotEmpty
                  ? reason
                  : 'HTTP ${oneRes.statusCode}';
              _syncQueue[i] = q.copyWith(
                status: 'rejected',
                syncedAt: now,
                summary: '${q.summary} [Ignoré: $lastRejectedReason]',
              );
              rejectedCount++;
            } else {
              allOk = false;
              cloudConnected = false;
              lastSyncMessage =
                  'API Cloud HTTP ${oneRes.statusCode} — file conservée en local (Offline-First).';
              break;
            }
          }
          _saveToStorage();
        } else {
          allOk = false;
          cloudConnected = false;
          final errTxt = extractApiError(res.body);
          lastSyncMessage =
              'API Cloud HTTP ${res.statusCode}${errTxt.isNotEmpty ? ' ($errTxt)' : ''} — file conservée en local (Offline-First).';
        }
      }

      if (allOk && _erpFinancialDirty) {
        final erpOk = await _syncErpFinancialStateToCloud();
        if (erpOk) {
          syncedCount++;
          // Also push updated 411 customer balances to Cloud SQLite
          for (final c in karniCustomers) {
            await _syncKarniCustomerToCloud(c);
          }
        } else {
          allOk = false;
          cloudConnected = false;
          lastSyncMessage =
              'Mode hors-ligne — opérations ERP (411/401/580/421) sécurisées en local.';
        }
      }

      if (allOk && isMarket) {
        final mktOk = await pushMarketCloudState();
        if (mktOk) {
          syncedCount++;
        }
      }

      if (allOk) {
        cloudConnected = true;
        _saveToStorage();
        lastSyncMessage = rejectedCount > 0
            ? 'Sync Cloud OK ($syncedCount envoyé(s) · $rejectedCount obsolète(s) ignoré(s) : $lastRejectedReason).'
            : 'Synchronisation Cloud réussie ($syncedCount éléments · POS & ERP).';
        Future.microtask(fetchOwnerNotifications);
      }
    } catch (_) {
      cloudConnected = false;
      lastSyncMessage =
          'Mode hors-ligne détecté — ${pendingSyncCount} élément(s) sécurisé(s) localement.';
    } finally {
      isSyncing = false;
      notifyListeners();
    }
    return syncedCount;
  }

  // --- Demo Seed Data (Mauritanie · Dar El-Karam / Restaurant Oasis Tevragh-Zeina) ---

  void _seedMauritanianRestaurantData() {
    license = OfflineLicenseInfo(
      tenantName: tenantName,
      code12: '4829-1904-7731',
      expiresAt: DateTime.now().add(const Duration(days: 28)),
      ed25519Verified: true,
    );

    profiles = [
      PosProfile(
        id: 'prof-master',
        name: 'Administrateur (Master)',
        baseRole: PosRole.owner,
        permissions: Set<PosPermission>.from(PosPermission.values),
        isMaster: true,
      ),
      PosProfile(
        id: 'prof-supervisor',
        name: 'Superviseur / Gérant',
        baseRole: PosRole.manager,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.manager] ?? const {}),
      ),
      PosProfile(
        id: 'prof-cashier-z',
        name: 'Caissier (+ Impression Z)',
        baseRole: PosRole.cashier,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.cashier] ?? const {}),
      ),
      PosProfile(
        id: 'prof-cashier',
        name: 'Caissier (Sans Z)',
        baseRole: PosRole.cashier,
        permissions: {
          PosPermission.openTable,
          PosPermission.serveTable,
          PosPermission.editCovers,
          PosPermission.openRegister,
          PosPermission.takeOrders,
          PosPermission.checkout,
          PosPermission.splitBill,
          PosPermission.manageReservations,
          PosPermission.manageKarni,
        },
      ),
      PosProfile(
        id: 'prof-waiter',
        name: 'Serveur (Table / Salle)',
        baseRole: PosRole.waiter,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.waiter] ?? const {}),
      ),
      PosProfile(
        id: 'prof-bo-accountant',
        name: 'Back-Office · Comptable',
        baseRole: PosRole.accountant,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.accountant] ?? const {}),
      ),
      PosProfile(
        id: 'prof-bo-stock',
        name: 'Back-Office · Achats & Stock',
        baseRole: PosRole.stockKeeper,
        permissions: Set<PosPermission>.from(
            RbacMatrix.grants[PosRole.stockKeeper] ?? const {}),
      ),
    ];

    staff = [
      const StaffMember(
        id: 'ST-1',
        name: 'Ahmed Ould Salem (Propriétaire)',
        role: PosRole.owner,
        pinCode: '7410',
        profileId: 'prof-master',
        badgeUid: 'BADGE-001',
      ),
      const StaffMember(
        id: 'ST-2',
        name: 'Aïcha (Caissière)',
        role: PosRole.cashier,
        pinCode: '1234',
        profileId: 'prof-cashier-z',
        badgeUid: 'BADGE-002',
      ),
      const StaffMember(
        id: 'ST-3',
        name: 'Sidi (Serveur)',
        role: PosRole.waiter,
        pinCode: '2222',
        profileId: 'prof-waiter',
        badgeUid: 'BADGE-003',
      ),
      const StaffMember(
        id: 'ST-4',
        name: 'Mariem (Manager)',
        role: PosRole.manager,
        pinCode: '9999',
        profileId: 'prof-supervisor',
        badgeUid: 'BADGE-004',
      ),
    ];

    deliveryZones = List<DeliveryZone>.from(DeliveryZone.nouakchottPresets);
    _selectedDeliveryZone = deliveryZones.first;

    categories = [
      const MenuCategory(
        id: 'sans-famille',
        nameFr: 'Sans famille',
        nameAr: 'بدون تصنيف',
        nameEn: 'No family',
        icon: '📦',
        sortOrder: 0,
      ),
      const MenuCategory(
        id: 'grill',
        nameFr: 'Grillades & Plats',
        nameAr: 'مشويات وأطباق',
        nameEn: 'Grills & Mains',
        icon: '🔥',
        sortOrder: 1,
      ),
      const MenuCategory(
        id: 'mauritanian',
        nameFr: 'Spécialités RIM',
        nameAr: 'أطباق موريتانية',
        nameEn: 'Mauritanian',
        icon: '🍲',
        sortOrder: 2,
      ),
      const MenuCategory(
        id: 'starters',
        nameFr: 'Entrées & Salades',
        nameAr: 'مقبلات وسلطات',
        nameEn: 'Starters',
        icon: '🥗',
        sortOrder: 3,
      ),
      const MenuCategory(
        id: 'drinks',
        nameFr: 'Boissons & Ataya',
        nameAr: 'مشروبات وأتاي',
        nameEn: 'Drinks & Tea',
        icon: '🍵',
        sortOrder: 4,
      ),
      const MenuCategory(
        id: 'desserts',
        nameFr: 'Desserts',
        nameAr: 'حلويات',
        nameEn: 'Desserts',
        icon: '🍰',
        sortOrder: 5,
      ),
    ];

    const cuissonGroup = ModifierGroup(
      id: 'mg-cuisson',
      nameFr: 'Cuisson',
      nameAr: 'درجة الطهي',
      nameEn: 'Cooking',
      required: false,
      multiSelect: false,
      options: [
        ModifierOption(
          id: 'opt-bien',
          nameFr: 'Bien cuit',
          nameAr: 'ناضج جداً',
          nameEn: 'Well done',
        ),
        ModifierOption(
          id: 'opt-apoint',
          nameFr: 'À point',
          nameAr: 'متوسط',
          nameEn: 'Medium',
        ),
        ModifierOption(
          id: 'opt-saignant',
          nameFr: 'Saignant',
          nameAr: 'نصف ناضج',
          nameEn: 'Medium rare',
        ),
      ],
    );

    const sideGroup = ModifierGroup(
      id: 'mg-side',
      nameFr: 'Accompagnement',
      nameAr: 'الطبق الجانبي',
      nameEn: 'Side dish',
      required: false,
      multiSelect: false,
      options: [
        ModifierOption(
          id: 'opt-frites',
          nameFr: 'Frites Maison',
          nameAr: 'بطاطس مقلية',
          nameEn: 'House Fries',
        ),
        ModifierOption(
          id: 'opt-riz',
          nameFr: 'Riz Parfumé',
          nameAr: 'أرز معطر',
          nameEn: 'Fragrant Rice',
        ),
        ModifierOption(
          id: 'opt-salade',
          nameFr: 'Salade Fraîche',
          nameAr: 'سلطة طازجة',
          nameEn: 'Fresh Salad',
        ),
      ],
    );

    const extrasGroup = ModifierGroup(
      id: 'mg-extras',
      nameFr: 'Suppléments',
      nameAr: 'إضافات',
      nameEn: 'Extras',
      required: false,
      multiSelect: true,
      options: [
        ModifierOption(
          id: 'opt-mozzarella',
          nameFr: 'Supplément Mozzarella',
          nameAr: 'إضافة جبن موزاريلا',
          nameEn: 'Extra Mozzarella',
          extraPriceMru: 60,
          bomKey: '+Mozzarella',
        ),
        ModifierOption(
          id: 'opt-double-viande',
          nameFr: 'Double Viande',
          nameAr: 'لحم مضاعف',
          nameEn: 'Double Meat',
          extraPriceMru: 120,
          bomKey: '+DoubleViande',
        ),
        ModifierOption(
          id: 'opt-sauce-alg',
          nameFr: 'Sauce Algérienne',
          nameAr: 'صلصة جزائرية',
          nameEn: 'Algerian Sauce',
          extraPriceMru: 20,
        ),
        ModifierOption(
          id: 'opt-sans-oignon',
          nameFr: 'Sans oignon',
          nameAr: 'بدون بصل',
          nameEn: 'No onion',
        ),
      ],
    );

    menuItems = [
      const MenuItem(
        id: 'M1',
        categoryId: 'mauritanian',
        sku: 'RIM-001',
        nameFr: 'Thiéboudienne Royal',
        nameAr: 'تيبوجين ملكي',
        nameEn: 'Royal Thieboudienne',
        priceMru: 450,
        kitchenStation: 'KITCHEN',
        icon: '🍲',
        imageUrl: 'assets/images/menu/resto_thieb.jpg',
        isTop: true,
        modifiers: [sideGroup],
      ),
      const MenuItem(
        id: 'M2',
        categoryId: 'mauritanian',
        sku: 'RIM-002',
        nameFr: 'Méchoui Agneau (1/2)',
        nameAr: 'مشوي خروف (نصف)',
        nameEn: 'Half Lamb Mechoui',
        priceMru: 1400,
        kitchenStation: 'GRILL',
        icon: '🍖',
        imageUrl: 'assets/images/menu/resto_mechoui.jpg',
        isTop: true,
        modifiers: [cuissonGroup, sideGroup],
      ),
      const MenuItem(
        id: 'M3',
        categoryId: 'mauritanian',
        sku: 'RIM-003',
        nameFr: 'Couscous Viande Chameau',
        nameAr: 'كسكس بلحم الإبل',
        nameEn: 'Camel Meat Couscous',
        priceMru: 550,
        kitchenStation: 'KITCHEN',
        icon: '🥘',
        imageUrl: 'assets/images/menu/couscous.jpg',
      ),
      const MenuItem(
        id: 'M4',
        categoryId: 'mauritanian',
        sku: 'RIM-004',
        nameFr: 'Marou Laham',
        nameAr: 'مارو واللحم',
        nameEn: 'Marou & Lamb',
        priceMru: 480,
        kitchenStation: 'KITCHEN',
        icon: '🍛',
        imageUrl: 'assets/images/menu/resto_thieb.jpg',
      ),
      const MenuItem(
        id: 'M5',
        categoryId: 'grill',
        sku: 'GRL-001',
        nameFr: 'Mix Grill Oasis',
        nameAr: 'مشويات مشكلة الواحة',
        nameEn: 'Oasis Mix Grill',
        priceMru: 750,
        kitchenStation: 'GRILL',
        icon: '🥩',
        imageUrl: 'assets/images/menu/mix_grill.jpg',
        isTop: true,
        modifiers: [cuissonGroup, sideGroup, extrasGroup],
      ),
      const MenuItem(
        id: 'M6',
        categoryId: 'grill',
        sku: 'GRL-002',
        nameFr: 'Chawarma Poulet Assiette',
        nameAr: 'صحن شاورما دجاج',
        nameEn: 'Chicken Shawarma Plate',
        priceMru: 350,
        kitchenStation: 'GRILL',
        icon: '🌯',
        imageUrl: 'assets/images/menu/chawarma.jpg',
        modifiers: [sideGroup, extrasGroup],
      ),
      const MenuItem(
        id: 'M7',
        categoryId: 'grill',
        sku: 'GRL-003',
        nameFr: 'Brochettes Filet Bœuf',
        nameAr: 'أسياخ لحم بقري',
        nameEn: 'Beef Skewers',
        priceMru: 500,
        kitchenStation: 'GRILL',
        icon: '🍢',
        imageUrl: 'assets/images/menu/resto_brochettes.jpg',
        modifiers: [cuissonGroup, sideGroup, extrasGroup],
      ),
      const MenuItem(
        id: 'M8',
        categoryId: 'grill',
        sku: 'GRL-004',
        nameFr: 'Thiof Braisé Entier',
        nameAr: 'سمك تيوف مشوي',
        nameEn: 'Whole Grilled Thiof',
        priceMru: 850,
        kitchenStation: 'GRILL',
        icon: '🐟',
        imageUrl: 'assets/images/menu/poisson_braise.jpg',
        isTop: true,
        modifiers: [sideGroup],
      ),
      const MenuItem(
        id: 'M9',
        categoryId: 'starters',
        sku: 'ENT-001',
        nameFr: 'Salade Fattouch',
        nameAr: 'سلطة فتوش',
        nameEn: 'Fattoush Salad',
        priceMru: 220,
        kitchenStation: 'KITCHEN',
        icon: '🥗',
        imageUrl: 'assets/images/menu/salade_fattouch.jpg',
      ),
      const MenuItem(
        id: 'M10',
        categoryId: 'starters',
        sku: 'ENT-002',
        nameFr: 'Houmous & Pain Chaud',
        nameAr: 'حمص مع خبز ساخن',
        nameEn: 'Hummus & Warm Bread',
        priceMru: 180,
        kitchenStation: 'KITCHEN',
        icon: '🫓',
        imageUrl: 'assets/images/menu/houmous.jpg',
      ),
      const MenuItem(
        id: 'M11',
        categoryId: 'starters',
        sku: 'ENT-003',
        nameFr: 'Pastilla Poulet',
        nameAr: 'بسطيلة دجاج',
        nameEn: 'Chicken Pastilla',
        priceMru: 300,
        kitchenStation: 'KITCHEN',
        icon: '🥟',
        imageUrl: 'assets/images/menu/pastilla.jpg',
        modifiers: [extrasGroup],
      ),
      const MenuItem(
        id: 'M12',
        categoryId: 'drinks',
        sku: 'DRK-001',
        nameFr: 'Thé Ataya (Service 3 verres)',
        nameAr: 'أتاي موريتاني (3 كؤوس)',
        nameEn: 'Mauritanian Ataya Service',
        priceMru: 150,
        kitchenStation: 'BAR',
        icon: '🍵',
        imageUrl: 'assets/images/menu/resto_atay.jpg',
        isTop: true,
      ),
      const MenuItem(
        id: 'M13',
        categoryId: 'drinks',
        sku: 'DRK-002',
        nameFr: 'Jus Bissap Frais',
        nameAr: 'عصير بيساب طازج',
        nameEn: 'Fresh Bissap Juice',
        priceMru: 120,
        kitchenStation: 'BAR',
        icon: '🍹',
        imageUrl: 'assets/images/menu/jus_bissap.jpg',
      ),
      const MenuItem(
        id: 'M14',
        categoryId: 'drinks',
        sku: 'DRK-003',
        nameFr: 'Jus Bouye (Baobab)',
        nameAr: 'عصير بوي (باوباب)',
        nameEn: 'Baobab Bouye Juice',
        priceMru: 130,
        kitchenStation: 'BAR',
        icon: '🥤',
        imageUrl: 'assets/images/menu/jus_bouye.jpg',
      ),
      const MenuItem(
        id: 'M15',
        categoryId: 'drinks',
        sku: 'DRK-004',
        nameFr: 'Zrig (Lait Caillé Frais)',
        nameAr: 'ازريك طازج',
        nameEn: 'Fresh Zrig',
        priceMru: 140,
        kitchenStation: 'BAR',
        icon: '🥛',
        imageUrl: 'assets/images/menu/resto_lait.jpg',
      ),
      const MenuItem(
        id: 'M16',
        categoryId: 'drinks',
        sku: 'DRK-005',
        nameFr: 'Eau Minérale 1.5L',
        nameAr: 'ماء معدني 1.5 لتر',
        nameEn: 'Mineral Water 1.5L',
        priceMru: 60,
        kitchenStation: 'BAR',
        icon: '💧',
        imageUrl: 'assets/images/menu/eau_minerale.jpg',
      ),
      const MenuItem(
        id: 'M17',
        categoryId: 'desserts',
        sku: 'DES-001',
        nameFr: 'Dattes Tidjikja & Crème',
        nameAr: 'تمور تجكجة بالقشطة',
        nameEn: 'Tidjikja Dates & Cream',
        priceMru: 200,
        kitchenStation: 'BAR',
        icon: '🌴',
        imageUrl: 'assets/images/menu/resto_dattes.jpg',
      ),
      const MenuItem(
        id: 'M18',
        categoryId: 'desserts',
        sku: 'DES-002',
        nameFr: 'Tiramisu Maison',
        nameAr: 'تيراميسو منزلي',
        nameEn: 'Homemade Tiramisu',
        priceMru: 250,
        kitchenStation: 'BAR',
        icon: '🍰',
        imageUrl: 'assets/images/menu/tiramisu.jpg',
      ),
      const MenuItem(
        id: 'M19',
        categoryId: 'grillades',
        sku: 'CMB-001',
        nameFr: 'Menu Shawarma Royal',
        nameAr: 'وجبة شاورما ملكية',
        nameEn: 'Royal Shawarma Combo',
        priceMru: 260,
        takeawayPriceMru: 250,
        deliveryPriceMru: 290,
        vipPriceMru: 290,
        kitchenStation: 'KITCHEN',
        icon: '🍱',
        isTop: true,
        isCombo: true,
        modifiers: [
          ModifierGroup(
            id: 'cmb-plat',
            nameFr: 'Étape 1 · Plat Principal',
            nameAr: 'الخطوة 1 · الطبق الرئيسي',
            nameEn: 'Step 1 · Main Dish',
            required: true,
            multiSelect: false,
            options: [
              ModifierOption(
                id: 'opt-shaw-poulet',
                nameFr: 'Shawarma Poulet (Inclus)',
                nameAr: 'شاورما دجاج',
                nameEn: 'Chicken Shawarma',
                extraPriceMru: 0,
                kitchenStation: 'KITCHEN',
              ),
              ModifierOption(
                id: 'opt-shaw-viande',
                nameFr: 'Shawarma Viande',
                nameAr: 'شاورما لحم',
                nameEn: 'Beef Shawarma',
                extraPriceMru: 40,
                kitchenStation: 'GRILL',
              ),
            ],
          ),
          ModifierGroup(
            id: 'cmb-side',
            nameFr: 'Étape 2 · Accompagnement',
            nameAr: 'الخطوة 2 · المرافقات',
            nameEn: 'Step 2 · Side',
            required: true,
            multiSelect: false,
            options: [
              ModifierOption(
                id: 'opt-frites',
                nameFr: 'Frites Classiques (Inclus)',
                nameAr: 'بطاطس مقلية',
                nameEn: 'Classic Fries',
                extraPriceMru: 0,
                kitchenStation: 'KITCHEN',
              ),
              ModifierOption(
                id: 'opt-frites-cheddar',
                nameFr: 'Frites Cheddar',
                nameAr: 'بطاطس بالجبن',
                nameEn: 'Cheddar Fries',
                extraPriceMru: 30,
                kitchenStation: 'KITCHEN',
              ),
            ],
          ),
          ModifierGroup(
            id: 'cmb-drink',
            nameFr: 'Étape 3 · Boisson',
            nameAr: 'الخطوة 3 · المشروب',
            nameEn: 'Step 3 · Drink',
            required: true,
            multiSelect: false,
            options: [
              ModifierOption(
                id: 'opt-eau',
                nameFr: 'Eau Minérale / Coca (Inclus)',
                nameAr: 'ماء / كوكا',
                nameEn: 'Water / Cola',
                extraPriceMru: 0,
                linkedMenuItemId: 'M16',
                kitchenStation: 'BAR',
              ),
              ModifierOption(
                id: 'opt-bissap',
                nameFr: 'Jus Bissap Maison',
                nameAr: 'عصير بيساب',
                nameEn: 'Homemade Bissap',
                extraPriceMru: 20,
                kitchenStation: 'BAR',
              ),
            ],
          ),
        ],
      ),
    ];

    zones = [
      const DiningZone(
        id: 'main',
        nameFr: 'Salle Principale',
        nameAr: 'الصالة الرئيسية',
        nameEn: 'Main Hall',
        zoneType: 'SALLE',
      ),
      const DiningZone(
        id: 'terrace',
        nameFr: 'Terrasse Oasis',
        nameAr: 'شرفة الواحة',
        nameEn: 'Oasis Terrace',
        zoneType: 'TERRACE',
      ),
      const DiningZone(
        id: 'khaima',
        nameFr: 'Salon Khaima VIP',
        nameAr: 'خيمة VIP',
        nameEn: 'Khaima VIP Lounge',
        isVip: true,
        zoneType: 'VIP_KHAIMA',
        minSpendMru: 3000,
      ),
    ];

    tables = [
      const DiningTable(
        id: 'T1',
        zoneId: 'main',
        code: 'T-01',
        capacity: 4,
        shape: TableShape.round,
        x: 0.14,
        y: 0.18,
      ),
      const DiningTable(
        id: 'T2',
        zoneId: 'main',
        code: 'T-02',
        capacity: 4,
        shape: TableShape.round,
        x: 0.42,
        y: 0.18,
      ),
      const DiningTable(
        id: 'T3',
        zoneId: 'main',
        code: 'T-03',
        capacity: 6,
        shape: TableShape.square,
        x: 0.70,
        y: 0.18,
      ),
      const DiningTable(
        id: 'T4',
        zoneId: 'main',
        code: 'T-04',
        capacity: 2,
        shape: TableShape.round,
        x: 0.14,
        y: 0.52,
      ),
      const DiningTable(
        id: 'T5',
        zoneId: 'terrace',
        code: 'TER-1',
        capacity: 4,
        shape: TableShape.square,
        x: 0.42,
        y: 0.52,
      ),
      const DiningTable(
        id: 'T6',
        zoneId: 'terrace',
        code: 'TER-2',
        capacity: 6,
        shape: TableShape.square,
        x: 0.70,
        y: 0.52,
      ),
      const DiningTable(
        id: 'K1',
        zoneId: 'khaima',
        code: 'KHAIMA-1',
        capacity: 10,
        status: TableStatus.reserved,
        guests: 8,
        shape: TableShape.khaima,
        x: 0.22,
        y: 0.78,
        minSpendMru: 3000,
        arbounMru: 2000,
      ),
      const DiningTable(
        id: 'K2',
        zoneId: 'khaima',
        code: 'KHAIMA-2',
        capacity: 12,
        shape: TableShape.khaima,
        x: 0.65,
        y: 0.78,
        minSpendMru: 3500,
      ),
    ];

    reservations = [
      const VipReservation(
        id: 'RES-101',
        customerName: 'Famille Ould Ahmed',
        phone: '+222 36 12 44 90',
        zoneId: 'khaima',
        tableId: 'K1',
        guests: 8,
        timeSlot: '20:30',
        arbounMru: 2000,
        status: 'confirmed',
        note: 'Méchoui préparé à l’avance + Ataya',
      ),
      const VipReservation(
        id: 'RES-102',
        customerName: 'Cabinet Chinguetti Conseil',
        phone: '+222 44 80 15 22',
        zoneId: 'khaima',
        tableId: 'K2',
        guests: 10,
        timeSlot: '21:15',
        arbounMru: 3000,
        status: 'confirmed',
        note: 'Déjeuner d’affaires VIP',
      ),
    ];

    karniCustomers = [
      KarniCustomer(
        id: 'KAR-1',
        name: 'Mohamed Salem Ould Cheikh',
        phone: '+222 36 44 10 20',
        creditLimitMru: 15000,
        balanceDueMru: 3200,
        lastActivity: DateTime.now().subtract(const Duration(days: 2)),
      ),
      KarniCustomer(
        id: 'KAR-2',
        name: 'Société MauriTech SARL',
        phone: '+222 45 29 77 11',
        creditLimitMru: 50000,
        balanceDueMru: 12450,
        lastActivity: DateTime.now().subtract(const Duration(days: 1)),
      ),
      KarniCustomer(
        id: 'KAR-3',
        name: 'Aminetou Mint Sidi',
        phone: '+222 22 91 33 05',
        creditLimitMru: 10000,
        balanceDueMru: 850,
        lastActivity: DateTime.now().subtract(const Duration(hours: 6)),
      ),
    ];

    ingredients = [
      const Ingredient(
        id: 'ing-beef',
        sku: 'ING-BEEF',
        nameFr: 'Viande Bœuf / Hachée',
        nameAr: 'لحم بقري',
        nameEn: 'Beef',
        unit: 'kg',
        pmpCostMru: 320,
        currentStock: 25.0,
        minStock: 5.0,
      ),
      const Ingredient(
        id: 'ing-lamb',
        sku: 'ING-LAMB',
        nameFr: 'Agneau Méchoui',
        nameAr: 'لحم خروف',
        nameEn: 'Lamb',
        unit: 'kg',
        pmpCostMru: 420,
        currentStock: 18.0,
        minStock: 4.0,
      ),
      const Ingredient(
        id: 'ing-chick',
        sku: 'ING-CHICK',
        nameFr: 'Poulet Fermier',
        nameAr: 'دجاج',
        nameEn: 'Chicken',
        unit: 'kg',
        pmpCostMru: 180,
        currentStock: 20.0,
        minStock: 4.0,
      ),
      const Ingredient(
        id: 'ing-thiof',
        sku: 'ING-THIOF',
        nameFr: 'Poisson Thiof Frais',
        nameAr: 'سمك تيوف طازج',
        nameEn: 'Fresh Thiof Fish',
        unit: 'kg',
        pmpCostMru: 380,
        currentStock: 12.0,
        minStock: 3.0,
      ),
      const Ingredient(
        id: 'ing-rice',
        sku: 'ING-RICE',
        nameFr: 'Riz Parfumé',
        nameAr: 'أرز معطر',
        nameEn: 'Fragrant Rice',
        unit: 'kg',
        pmpCostMru: 45,
        currentStock: 40.0,
        minStock: 8.0,
      ),
      const Ingredient(
        id: 'ing-mint',
        sku: 'ING-MINT',
        nameFr: 'Thé Vert & Menthe',
        nameAr: 'شاي أخضر ونعناع',
        nameEn: 'Green Tea & Mint',
        unit: 'unit',
        pmpCostMru: 30,
        currentStock: 35.0,
        minStock: 8.0,
      ),
      const Ingredient(
        id: 'ing-mozz',
        sku: 'ING-MOZZ',
        nameFr: 'Mozzarella',
        nameAr: 'جبن موزاريلا',
        nameEn: 'Mozzarella',
        unit: 'kg',
        pmpCostMru: 280,
        currentStock: 6.0,
        minStock: 1.5,
      ),
      const Ingredient(
        id: 'ing-box',
        sku: 'ING-BOX',
        nameFr: 'Boîte Emballage',
        nameAr: 'علبة تغليف',
        nameEn: 'Takeaway Box',
        unit: 'unit',
        pmpCostMru: 15,
        currentStock: 120.0,
        minStock: 25.0,
      ),
      const Ingredient(
        id: 'ing-bag',
        sku: 'ING-BAG',
        nameFr: 'Sac Kraft Livraison',
        nameAr: 'كيس توصيل',
        nameEn: 'Kraft Bag',
        unit: 'unit',
        pmpCostMru: 10,
        currentStock: 150.0,
        minStock: 30.0,
      ),
    ];

    recipesBom = [
      const RecipeBomLine(
        id: 'bom-m1-thiof',
        productId: 'M1',
        productSku: 'RIM-001',
        ingredientId: 'ing-thiof',
        ingredientSku: 'ING-THIOF',
        qtyPerUnit: 0.25,
      ),
      const RecipeBomLine(
        id: 'bom-m1-rice',
        productId: 'M1',
        productSku: 'RIM-001',
        ingredientId: 'ing-rice',
        ingredientSku: 'ING-RICE',
        qtyPerUnit: 0.20,
      ),
      const RecipeBomLine(
        id: 'bom-m2-lamb',
        productId: 'M2',
        productSku: 'RIM-002',
        ingredientId: 'ing-lamb',
        ingredientSku: 'ING-LAMB',
        qtyPerUnit: 0.80,
      ),
      const RecipeBomLine(
        id: 'bom-m5-beef',
        productId: 'M5',
        productSku: 'GRL-001',
        ingredientId: 'ing-beef',
        ingredientSku: 'ING-BEEF',
        qtyPerUnit: 0.25,
      ),
      const RecipeBomLine(
        id: 'bom-m5-lamb',
        productId: 'M5',
        productSku: 'GRL-001',
        ingredientId: 'ing-lamb',
        ingredientSku: 'ING-LAMB',
        qtyPerUnit: 0.20,
      ),
      const RecipeBomLine(
        id: 'bom-m6-chick',
        productId: 'M6',
        productSku: 'GRL-002',
        ingredientId: 'ing-chick',
        ingredientSku: 'ING-CHICK',
        qtyPerUnit: 0.25,
      ),
      const RecipeBomLine(
        id: 'bom-m7-beef',
        productId: 'M7',
        productSku: 'GRL-003',
        ingredientId: 'ing-beef',
        ingredientSku: 'ING-BEEF',
        qtyPerUnit: 0.30,
      ),
      const RecipeBomLine(
        id: 'bom-m8-thiof',
        productId: 'M8',
        productSku: 'GRL-004',
        ingredientId: 'ing-thiof',
        ingredientSku: 'ING-THIOF',
        qtyPerUnit: 0.85,
      ),
      const RecipeBomLine(
        id: 'bom-m12-mint',
        productId: 'M12',
        productSku: 'DRK-001',
        ingredientId: 'ing-mint',
        ingredientSku: 'ING-MINT',
        qtyPerUnit: 1.0,
      ),
      // Conditional packaging BOM for Takeaway / Delivery
      for (final mid in ['M1', 'M2', 'M3', 'M4', 'M5', 'M6', 'M7', 'M8']) ...[
        RecipeBomLine(
          id: 'bom-$mid-box',
          productId: mid,
          ingredientId: 'ing-box',
          ingredientSku: 'ING-BOX',
          qtyPerUnit: 1.0,
          conditionChannel: 'TAKEAWAY_DELIVERY',
        ),
        RecipeBomLine(
          id: 'bom-$mid-bag',
          productId: mid,
          ingredientId: 'ing-bag',
          ingredientSku: 'ING-BAG',
          qtyPerUnit: 1.0,
          conditionChannel: 'TAKEAWAY_DELIVERY',
        ),
      ],
      // Modifier-linked BOM lines
      for (final mid in ['M5', 'M6', 'M7', 'M11']) ...[
        RecipeBomLine(
          id: 'bom-$mid-mozz',
          productId: mid,
          ingredientId: 'ing-mozz',
          ingredientSku: 'ING-MOZZ',
          qtyPerUnit: 0.06,
          modifierKey: '+Mozzarella',
        ),
        RecipeBomLine(
          id: 'bom-$mid-double-beef',
          productId: mid,
          ingredientId: 'ing-beef',
          ingredientSku: 'ING-BEEF',
          qtyPerUnit: 0.15,
          modifierKey: '+DoubleViande',
        ),
      ],
    ];
  }

  // =========================================================================
  // MULTI-CAISSES (AFFECTATION CANAUX PAR CAISSE : SALLE / EMPORTER / LIVRAISON)
  // & MENU QR CODE, COMMANDE EN LIGNE & APPELS SERVEUR
  // =========================================================================

  String registerName = 'Caisse Principale (Tous canaux)';
  bool registerHandlesDineIn = true;
  bool registerHandlesTakeaway = true;
  bool registerHandlesDelivery = true;
  bool registerIsKioskMode = false; // Poste dédié BORNE CLIENT (Kiosk tactile verrouillé)
  bool registerHandlesKioskCheckout = true; // Cette caisse peut encaisser les commandes Borne (B-xxx)

  int _kioskSeqCounter = 1;
  List<Map<String, dynamic>> incomingKioskOrders = [];

  int get incomingKioskCount =>
      registerHandlesKioskCheckout ? incomingKioskOrders.length : 0;

  bool registerAllowsServiceMode(ServiceMode mode) => switch (mode) {
        ServiceMode.dineIn => registerHandlesDineIn,
        ServiceMode.takeaway => registerHandlesTakeaway,
        ServiceMode.delivery => registerHandlesDelivery,
      };

  bool registerAllowsQrMode(String modeStr) => switch (modeStr.trim().toLowerCase()) {
        'delivery' => registerHandlesDelivery,
        'takeaway' => registerHandlesTakeaway,
        _ => registerHandlesDineIn,
      };

  List<ServiceMode> get allowedServiceModesForRegister {
    final out = <ServiceMode>[
      if (registerHandlesDineIn) ServiceMode.dineIn,
      if (registerHandlesTakeaway) ServiceMode.takeaway,
      if (registerHandlesDelivery) ServiceMode.delivery,
    ];
    return out.isNotEmpty ? out : ServiceMode.values;
  }

  void setRegisterChannelConfig({
    String? name,
    bool? dineIn,
    bool? takeaway,
    bool? delivery,
    bool? isKioskMode,
    bool? kioskCheckout,
  }) {
    if (name != null && name.trim().isNotEmpty) {
      registerName = name.trim();
    }
    if (isKioskMode != null) {
      registerIsKioskMode = isKioskMode;
    }
    if (kioskCheckout != null) {
      registerHandlesKioskCheckout = kioskCheckout;
    }
    final nextDine = dineIn ?? registerHandlesDineIn;
    final nextTake = takeaway ?? registerHandlesTakeaway;
    final nextDeliv = delivery ?? registerHandlesDelivery;
    // Prevent turning off all channels unless this is a dedicated Kiosk or Kiosk-checkout register
    if (!nextDine &&
        !nextTake &&
        !nextDeliv &&
        !registerIsKioskMode &&
        !registerHandlesKioskCheckout) {
      return;
    }
    registerHandlesDineIn = nextDine;
    registerHandlesTakeaway = nextTake;
    registerHandlesDelivery = nextDeliv;

    if (!registerAllowsServiceMode(_serviceMode)) {
      final firstAllowed = allowedServiceModesForRegister.first;
      setServiceMode(firstAllowed);
    } else {
      notifyListeners();
    }
  }

  /// Called by the Self-Order Kiosk (Borne Client) when the customer confirms their order
  /// (WITHOUT payment). Prints a big-number ticket (B-001...) and sends it to the Cashier's
  /// "Commandes Borne" queue. Does NOT launch Kitchen/KDS until paid at the cashier!
  Future<PosOrder> submitKioskOrderFromCustomer({
    required List<OrderItem> items,
    ServiceMode mode = ServiceMode.takeaway,
    String? note,
  }) async {
    final activeCodes = <String>{
      ...incomingKioskOrders
          .map((o) => '${o['orderCode'] ?? ''}'.trim().toUpperCase()),
      ..._kdsTickets.map((t) => t.orderCode.trim().toUpperCase()),
    };
    String kioskCode = 'B-${(_kioskSeqCounter++).toString().padLeft(3, '0')}';
    int guard = 0;
    while (activeCodes.contains(kioskCode.toUpperCase()) && guard < 999) {
      if (_kioskSeqCounter > 999) _kioskSeqCounter = 1;
      kioskCode = 'B-${(_kioskSeqCounter++).toString().padLeft(3, '0')}';
      guard++;
    }
    final now = DateTime.now();

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/kiosk/orders',
          headers: {
            'Authorization': 'Bearer $cloudJwtToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'serviceMode': mode == ServiceMode.dineIn ? 'dine_in' : 'takeaway',
            'notes': (note ?? '').trim(),
            'items': items
                .map((l) => {
                      'productId': int.tryParse(l.item.id),
                      'sku': l.item.sku,
                      'nameFr': l.item.nameFr,
                      'qty': l.quantity,
                      'unitPrice': l.unitPriceWithModifiers,
                      'kitchenStation': l.item.kitchenStation,
                      'note': [
                        if (l.selectedModifiers.isNotEmpty)
                          l.selectedModifiers.map((m) => m.nameFr).join(', '),
                        if ((l.kitchenNote ?? '').trim().isNotEmpty)
                          l.kitchenNote!.trim(),
                      ].join(' · '),
                    })
                .toList(),
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final remoteCode = '${data['orderCode'] ?? ''}'.trim();
          if (remoteCode.isNotEmpty) kioskCode = remoteCode;
        }
      } catch (_) {}
    }

    final created = PosOrder(
      id: 'KIOSK-${now.millisecondsSinceEpoch}',
      ticketNumber: kioskCode,
      takeawayNumber: int.tryParse(kioskCode.replaceAll(RegExp(r'[^0-9]'), '')),
      staffName: 'Borne Client',
      items: items
          .map((l) => l.copyWith(sentToKitchen: false, isTakeaway: mode == ServiceMode.takeaway))
          .toList(),
      createdAt: now,
      serviceMode: mode,
      customerName: 'Client Borne $kioskCode',
      orderComment: (note ?? '').trim().isNotEmpty
          ? 'BORNE $kioskCode · ${note!.trim()}'
          : 'BORNE $kioskCode',
      status: 'kiosk_unpaid',
    );

    incomingKioskOrders.insert(0, {
      'orderCode': kioskCode,
      'status': 'KIOSK_UNPAID',
      'serviceMode': mode == ServiceMode.dineIn ? 'dine_in' : 'takeaway',
      'totalMru': created.netTotal,
      'notes': (note ?? '').trim(),
      'createdAt': now.toIso8601String(),
      'items': items
          .map((l) => {
                'sku': l.item.sku,
                'nameFr': l.item.nameFr,
                'nameAr': l.item.nameAr,
                'qty': l.quantity,
                'unitPrice': l.unitPriceWithModifiers,
                'kitchenStation': l.item.kitchenStation,
                'kitchenNote': l.kitchenNote ?? '',
              })
          .toList(),
    });
    notifyListeners();
    return created;
  }

  Future<void> fetchIncomingKioskOrders() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    try {
      final res = await _httpRequest(
        'GET',
        '$apiBaseUrl/api/pos/kiosk/orders',
        headers: {'Authorization': 'Bearer $cloudJwtToken'},
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final remote = ((data['orders'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .where((o) => !_completedOrders.any(
                (c) => c.ticketNumber == '${o['orderCode'] ?? ''}'.trim()))
            .toList();
        // Merge remote with any local-only offline kiosk orders
        final seen = <String>{
          for (final r in remote) '${r['orderCode'] ?? ''}'.trim(),
        };
        final localOnly = incomingKioskOrders
            .where((l) => !seen.contains('${l['orderCode'] ?? ''}'.trim()))
            .toList();
        incomingKioskOrders = [...remote, ...localOnly];
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> updateCloudKioskOrderStatus(
    String orderCode,
    String status,
  ) async {
    final code = orderCode.trim();
    if (code.isEmpty || cloudJwtToken == null || cloudJwtToken!.isEmpty) return;
    try {
      await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/kiosk/orders/${Uri.encodeComponent(code)}/status',
        headers: {
          'Authorization': 'Bearer $cloudJwtToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'status': status}),
      );
    } catch (_) {}
  }

  /// Loads an unpaid Borne order (B-001...) into the Cashier's active register cart
  /// ready for immediate checkout (which will then launch Kitchen / KDS & TV Call Screen).
  PosOrder openKioskOrderForCheckout(Map<String, dynamic> kioskOrder) {
    final code = '${kioskOrder['orderCode'] ?? ''}'.trim();
    final existing = _openOrdersById.values
        .where((o) => o.ticketNumber == code)
        .firstOrNull;
    if (existing != null) {
      _activeOrderId = existing.id;
      _serviceMode = existing.serviceMode;
      notifyListeners();
      return existing;
    }

    final modeStr = '${kioskOrder['serviceMode'] ?? 'takeaway'}'.toLowerCase();
    final mode = modeStr == 'dine_in' ? ServiceMode.dineIn : ServiceMode.takeaway;
    final rawItems = (kioskOrder['items'] as List?) ?? const [];
    final builtItems = <OrderItem>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final m = raw.cast<String, dynamic>();
      final sku = '${m['sku'] ?? ''}'.trim();
      final nameFr = '${m['nameFr'] ?? 'Article'}'.trim();
      final nameAr = '${m['nameAr'] ?? nameFr}'.trim();
      final qty = (m['qty'] is num) ? (m['qty'] as num).toInt() : 1;
      final unitPrice =
          (m['unitPrice'] is num) ? (m['unitPrice'] as num).toDouble() : 0.0;
      final itemNote = '${m['kitchenNote'] ?? ''}'.trim();
      final st = '${m['kitchenStation'] ?? 'KITCHEN'}'.trim();

      final matched = menuItems.cast<MenuItem?>().firstWhere(
            (mi) =>
                mi != null &&
                ((sku.isNotEmpty && mi.sku == sku) ||
                    (nameFr.isNotEmpty &&
                        mi.nameFr.toLowerCase() == nameFr.toLowerCase())),
            orElse: () => null,
          );
      final menuItem = matched ??
          MenuItem(
            id: 'KIOSK-ITEM-${_lineCounter++}',
            categoryId: categories.isNotEmpty ? categories.first.id : 'cat-1',
            sku: sku.isNotEmpty ? sku : 'KIOSK-SKU',
            nameFr: nameFr,
            nameAr: nameAr,
            nameEn: nameFr,
            priceMru: unitPrice,
            kitchenStation: st.isNotEmpty ? st : 'KITCHEN',
          );
      builtItems.add(
        OrderItem(
          lineId: 'LN-${_lineCounter++}',
          item: unitPrice > 0 && matched != null && matched.priceMru != unitPrice
              ? menuItem.copyWith(priceMru: unitPrice)
              : menuItem,
          quantity: qty < 1 ? 1 : qty,
          kitchenNote: itemNote.isNotEmpty ? itemNote : null,
          isTakeaway: mode == ServiceMode.takeaway,
          sentToKitchen: false,
        ),
      );
    }

    final id = 'ORD-${++_ticketCounter}';
    final note = '${kioskOrder['notes'] ?? ''}'.trim();
    final created = PosOrder(
      id: id,
      ticketNumber: code,
      takeawayNumber: int.tryParse(code.replaceAll(RegExp(r'[^0-9]'), '')),
      staffName: _currentStaff?.name ?? 'Caisse',
      cashierName: _currentStaff?.name ?? 'Caisse',
      items: builtItems,
      createdAt:
          DateTime.tryParse('${kioskOrder['createdAt'] ?? ''}')?.toLocal() ??
              DateTime.now(),
      serviceMode: mode,
      customerName: 'Client Borne $code',
      orderComment: note.isNotEmpty ? 'BORNE $code · $note' : 'BORNE $code',
      status: 'kiosk_unpaid',
    );
    _openOrdersById[id] = created;
    _activeOrderId = id;
    _serviceMode = mode;
    notifyListeners();
    return created;
  }

  Future<void> cancelKioskOrder(String orderCode) async {
    final code = orderCode.trim();
    if (code.isEmpty) return;
    incomingKioskOrders.removeWhere((k) => '${k['orderCode'] ?? ''}'.trim() == code);
    _openOrdersById.removeWhere((_, o) => o.ticketNumber == code);
    await updateCloudKioskOrderStatus(code, 'CANCELLED');
    notifyListeners();
  }

  bool qrMenuEnabled = true;
  bool qrAllowOrdering = true;
  bool qrRequirePosValidation = true;
  bool qrAllowDelivery = true;
  bool qrAllowTakeaway = true;
  String qrPauseReason = '';
  int qrAutoPauseOfflineMin = 0;
  String qrWhatsappNumber = '';
  String qrWelcomeFr =
      'Bienvenue ! Scannez, choisissez et commandez en un clic.';
  String qrWelcomeAr = 'مرحباً بكم! تصفحوا القائمة واطلبوا بضغطة زر.';
  String qrLogoDataUrl = '';
  bool isLoadingQr = false;

  List<Map<String, dynamic>> incomingQrOrders = [];
  List<Map<String, dynamic>> incomingQrAlerts = [];

  List<Map<String, dynamic>> get incomingQrOrdersForRegister => incomingQrOrders
      .where((o) => registerAllowsQrMode('${o['serviceMode'] ?? 'dine_in'}'))
      .toList(growable: false);

  List<Map<String, dynamic>> get incomingQrAlertsForRegister =>
      registerHandlesDineIn ? incomingQrAlerts : const [];

  int get incomingQrTotalCount =>
      incomingQrOrdersForRegister.length + incomingQrAlertsForRegister.length;

  /// Generates the live public Menu QR URL for this restaurant (general or table-specific).
  /// Uses https://menu.full-tek.com/<CODE> in production and <apiBaseUrl>/m/<CODE> locally.
  String qrMenuUrl({String? tableCode}) {
    final base = apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final slug = tenantCode.trim().isNotEmpty ? tenantCode.trim() : 'TNT-1001';
    final root = base.contains('full-tek.com')
        ? 'https://menu.full-tek.com/${Uri.encodeComponent(slug)}'
        : '$base/m/${Uri.encodeComponent(slug)}';
    final t = tableCode?.trim() ?? '';
    if (t.isEmpty) return root;
    return '$root?table=${Uri.encodeComponent(t)}';
  }

  Future<void> fetchQrMenuSettings() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty) return;
    try {
      final res = await _httpRequest(
        'GET',
        '$apiBaseUrl/api/pos/qr/settings',
        headers: {'Authorization': 'Bearer $cloudJwtToken'},
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final s = (data['settings'] as Map?)?.cast<String, dynamic>();
        if (s != null) {
          qrMenuEnabled = s['enabled'] != false;
          qrAllowOrdering = s['allowOrdering'] != false;
          qrRequirePosValidation = s['requirePosValidation'] != false;
          qrAllowDelivery = s['allowDelivery'] != false;
          qrAllowTakeaway = s['allowTakeaway'] != false;
          qrPauseReason = '${s['pauseReason'] ?? ''}';
          qrAutoPauseOfflineMin = ((s['autoPauseOfflineMin'] ?? 0) as num).toInt();
          qrWhatsappNumber = '${s['whatsappNumber'] ?? ''}';
          qrWelcomeFr = '${s['welcomeFr'] ?? qrWelcomeFr}';
          qrWelcomeAr = '${s['welcomeAr'] ?? qrWelcomeAr}';
          final cloudQrLogo = '${s['logoDataUrl'] ?? ''}'.trim();
          if (cloudQrLogo.isNotEmpty) {
            qrLogoDataUrl = cloudQrLogo;
            if (receiptLogoDataUrl.isEmpty) {
              receiptLogoDataUrl = cloudQrLogo;
            }
          }
          if (s['aiDesign'] is Map) {
            qrMenuAiDesign = MenuAiDesignConfig.fromJson(
              Map<String, dynamic>.from(s['aiDesign'] as Map),
            );
            try {
              localStorageWrite(
                'fulltek_qr_ai_design_$tenantCode',
                jsonEncode(qrMenuAiDesign.toJson()),
              );
            } catch (_) {}
          }
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  MenuAiDesignConfig qrMenuAiDesign = const MenuAiDesignConfig();

  MenuAiDesignConfig loadLocalQrAiDesign() {
    try {
      final raw = localStorageRead('fulltek_qr_ai_design_$tenantCode');
      if (raw != null && raw.trim().isNotEmpty) {
        final map = jsonDecode(raw);
        if (map is Map) {
          qrMenuAiDesign =
              MenuAiDesignConfig.fromJson(Map<String, dynamic>.from(map));
        }
      }
    } catch (_) {}
    return qrMenuAiDesign;
  }

  /// Génère un design de menu personnalisé via l'IA Cloud (Gemini si configuré)
  /// avec repli instantané sur le moteur IA sémantique local.
  Future<MenuAiDesignConfig> generateAiMenuDesign(String prompt) async {
    final cleanPrompt = prompt.trim();
    if (cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline &&
        cleanPrompt.isNotEmpty) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/qr/ai-design',
          headers: {
            'Authorization': 'Bearer $cloudJwtToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'prompt': cleanPrompt,
            'restaurantName': tenantName,
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final data = jsonDecode(res.body);
          if (data is Map && data['design'] is Map) {
            return MenuAiDesignConfig.fromJson(
              Map<String, dynamic>.from(data['design'] as Map),
            );
          }
        }
      } catch (_) {}
    }
    return MenuAiDesignEngine.generateFromPrompt(
      prompt: cleanPrompt,
      restaurantName: tenantName.trim().isNotEmpty ? tenantName : 'Restaurant',
    );
  }

  Future<bool> saveQrMenuSettings({
    bool? enabled,
    bool? allowOrdering,
    bool? requirePosValidation,
    bool? allowDelivery,
    bool? allowTakeaway,
    String? pauseReason,
    int? autoPauseOfflineMin,
    String? whatsappNumber,
    String? welcomeFr,
    String? welcomeAr,
    String? logoDataUrl,
    MenuAiDesignConfig? aiDesign,
  }) async {
    if (enabled != null) qrMenuEnabled = enabled;
    if (allowOrdering != null) qrAllowOrdering = allowOrdering;
    if (requirePosValidation != null) {
      qrRequirePosValidation = requirePosValidation;
    }
    if (allowDelivery != null) qrAllowDelivery = allowDelivery;
    if (allowTakeaway != null) qrAllowTakeaway = allowTakeaway;
    if (pauseReason != null) qrPauseReason = pauseReason.trim();
    if (autoPauseOfflineMin != null) {
      qrAutoPauseOfflineMin = autoPauseOfflineMin.clamp(0, 120);
    }
    if (whatsappNumber != null) qrWhatsappNumber = whatsappNumber.trim();
    if (welcomeFr != null) qrWelcomeFr = welcomeFr.trim();
    if (welcomeAr != null) qrWelcomeAr = welcomeAr.trim();
    if (logoDataUrl != null) {
      qrLogoDataUrl = logoDataUrl.trim();
      receiptLogoDataUrl = qrLogoDataUrl;
    }
    if (aiDesign != null) {
      qrMenuAiDesign = aiDesign;
      try {
        localStorageWrite(
          'fulltek_qr_ai_design_$tenantCode',
          jsonEncode(qrMenuAiDesign.toJson()),
        );
      } catch (_) {}
    }
    notifyListeners();

    if (cloudJwtToken == null || cloudJwtToken!.isEmpty) return true;
    try {
      final res = await _httpRequest(
        'PUT',
        '$apiBaseUrl/api/pos/qr/settings',
        headers: {
          'Authorization': 'Bearer $cloudJwtToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'enabled': qrMenuEnabled,
          'allowOrdering': qrAllowOrdering,
          'requirePosValidation': qrRequirePosValidation,
          'allowDelivery': qrAllowDelivery,
          'allowTakeaway': qrAllowTakeaway,
          'pauseReason': qrPauseReason,
          'autoPauseOfflineMin': qrAutoPauseOfflineMin,
          'whatsappNumber': qrWhatsappNumber,
          'welcomeFr': qrWelcomeFr,
          'welcomeAr': qrWelcomeAr,
          'logoDataUrl':
              qrLogoDataUrl.isNotEmpty ? qrLogoDataUrl : receiptLogoDataUrl,
          'aiDesign': qrMenuAiDesign.toJson(),
        }),
      );
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<void> fetchIncomingQrActivity() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty) return;
    if (isLoadingQr) return;
    isLoadingQr = true;
    try {
      final res = await _httpRequest(
        'GET',
        '$apiBaseUrl/api/pos/qr/incoming',
        headers: {'Authorization': 'Bearer $cloudJwtToken'},
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawOrders = ((data['orders'] as List?) ?? const [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
        incomingQrOrders = rawOrders
            .where((o) => !_completedOrders
                .any((c) => c.ticketNumber == '${o['orderCode'] ?? ''}'.trim()))
            .toList();
        incomingQrAlerts = ((data['alerts'] as List?) ?? const [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();

        // Multi-device safety: automatically hydrate any OPEN / KDS_PREP / READY QR order
        // into _openOrdersById on this device if it isn't already open or paid locally,
        // so an order opened on a phone is never lost when switching to a PC!
        for (final qrOrder in incomingQrOrders) {
          final code = '${qrOrder['orderCode'] ?? ''}'.trim();
          final st = '${qrOrder['status'] ?? 'QR_PENDING'}'.trim().toUpperCase();
          if (code.isEmpty || st == 'QR_PENDING') continue;
          final alreadyOpen =
              _openOrdersById.values.any((o) => o.ticketNumber == code);
          if (!alreadyOpen) {
            _hydrateQrOrderIntoOpenOrders(qrOrder, makeActive: false);
          }
        }
      }
    } catch (_) {
      // keep previous list if offline
    } finally {
      isLoadingQr = false;
      notifyListeners();
    }
  }

  String _normalizeTableKey(String raw) {
    var s = raw.trim().toLowerCase();
    s = s.replaceAll(RegExp(r'^(table|طاولة|n°|no|num|#)\s*[-:]?\s*'), '');
    final mT = RegExp(r'^t[-_\s]*0*(\d+)$').firstMatch(s);
    if (mT != null) return mT.group(1)!;
    final mNum = RegExp(r'^0*(\d+)$').firstMatch(s);
    if (mNum != null) return mNum.group(1)!;
    return s.replaceAll(RegExp(r'[\s_-]+'), '');
  }

  DiningTable _resolveOrCreateTableForQr(String rawTableName) {
    final clean = rawTableName.trim().isEmpty ? '1' : rawTableName.trim();
    final key = _normalizeTableKey(clean);
    final idx = tables.indexWhere(
      (t) =>
          t.code.trim().toLowerCase() == clean.toLowerCase() ||
          _normalizeTableKey(t.code) == key,
    );
    if (idx != -1) return tables[idx];
    final zoneId = zones.isNotEmpty ? zones.first.id : 'Z-SALLE';
    final created = DiningTable(
      id: 'T-QR-${DateTime.now().millisecondsSinceEpoch}',
      zoneId: zoneId,
      code: clean,
      capacity: 4,
      shape: TableShape.square,
      x: 0.5,
      y: 0.5,
      status: TableStatus.free,
    );
    tables.add(created);
    return created;
  }

  PosOrder _bindQrOrderToTableIfNeeded(PosOrder order, String rawTableName) {
    if (order.serviceMode != ServiceMode.dineIn) return order;
    final tbl = _resolveOrCreateTableForQr(
      rawTableName.trim().isNotEmpty ? rawTableName : (order.tableCode ?? '1'),
    );
    final updatedOrder = order.copyWith(
      tableId: tbl.id,
      tableCode: tbl.code,
    );
    _openOrdersById[updatedOrder.id] = updatedOrder;
    final tIdx = tables.indexWhere((t) => t.id == tbl.id);
    if (tIdx != -1) {
      final curTbl = tables[tIdx];
      tables[tIdx] = curTbl.copyWith(
        status: TableStatus.occupied,
        activeOrderId: updatedOrder.id,
        occupiedSince: curTbl.occupiedSince ?? updatedOrder.createdAt,
        serverName: curTbl.serverName ?? updatedOrder.staffName,
      );
    }
    return updatedOrder;
  }

  PosOrder _hydrateQrOrderIntoOpenOrders(
    Map<String, dynamic> qrOrder, {
    required bool makeActive,
  }) {
    final code = '${qrOrder['orderCode'] ?? ''}'.trim();
    final tableName = '${qrOrder['tableName'] ?? ''}'.trim();
    final existing = _openOrdersById.values
        .where((o) => o.ticketNumber == code)
        .firstOrNull;
    if (existing != null) {
      final bound = _bindQrOrderToTableIfNeeded(existing, tableName);
      if (makeActive) {
        _activeOrderId = bound.id;
        _serviceMode = bound.serviceMode;
      }
      return bound;
    }

    final modeStr = '${qrOrder['serviceMode'] ?? 'dine_in'}'.toLowerCase();
    final serviceMode = modeStr == 'delivery'
        ? ServiceMode.delivery
        : (modeStr == 'takeaway' ? ServiceMode.takeaway : ServiceMode.dineIn);
    final custName = '${qrOrder['customerName'] ?? ''}'.trim();
    final custPhone = '${qrOrder['customerPhone'] ?? ''}'.trim();
    final custAddr = '${qrOrder['deliveryAddress'] ?? ''}'.trim();
    final drvName = '${qrOrder['driverName'] ?? ''}'.trim();
    final drvPhone = '${qrOrder['driverPhone'] ?? ''}'.trim();
    final dzName = '${qrOrder['deliveryZone'] ?? ''}'.trim();
    final matchedZone = serviceMode == ServiceMode.delivery
        ? deliveryZones.cast<DeliveryZone?>().firstWhere(
              (z) =>
                  z != null && z.nameFr.toLowerCase() == dzName.toLowerCase(),
              orElse: () =>
                  deliveryZones.isNotEmpty ? deliveryZones.first : null,
            )
        : null;
    final st = '${qrOrder['status'] ?? 'OPEN'}'.trim().toUpperCase();
    final isReady = st == 'READY';

    final rawItems = (qrOrder['items'] as List?) ?? const [];
    final builtItems = <OrderItem>[];
    for (final raw in rawItems) {
      final m = (raw as Map).cast<String, dynamic>();
      final sku = '${m['sku'] ?? ''}'.trim();
      final nameFr = '${m['nameFr'] ?? 'Article'}'.trim();
      final nameAr = '${m['nameAr'] ?? nameFr}'.trim();
      final qty = (m['qty'] is num) ? (m['qty'] as num).toInt() : 1;
      final unitPrice =
          (m['unitPrice'] is num) ? (m['unitPrice'] as num).toDouble() : 0.0;
      final itemNote = '${m['kitchenNote'] ?? ''}'.trim();

      final matched = menuItems.cast<MenuItem?>().firstWhere(
            (mi) =>
                mi != null &&
                ((sku.isNotEmpty && mi.sku == sku) ||
                    (nameFr.isNotEmpty &&
                        mi.nameFr.toLowerCase() == nameFr.toLowerCase())),
            orElse: () => null,
          );
      final menuItem = matched ??
          MenuItem(
            id: 'QR-ITEM-${_lineCounter++}',
            categoryId: categories.isNotEmpty ? categories.first.id : 'cat-1',
            sku: sku.isNotEmpty ? sku : 'QR-SKU',
            nameFr: nameFr,
            nameAr: nameAr,
            nameEn: nameFr,
            priceMru: unitPrice,
            kitchenStation: 'KITCHEN',
          );
      builtItems.add(
        OrderItem(
          lineId: 'LN-${_lineCounter++}',
          item: unitPrice > 0 && matched != null && matched.priceMru != unitPrice
              ? menuItem.copyWith(priceMru: unitPrice)
              : menuItem,
          quantity: qty < 1 ? 1 : qty,
          kitchenNote: itemNote.isNotEmpty ? itemNote : null,
          isTakeaway: serviceMode == ServiceMode.takeaway,
          sentToKitchen: st == 'KDS_PREP' || st == 'READY',
        ),
      );
    }

    final id = 'ORD-${++_ticketCounter}';
    final note = '${qrOrder['notes'] ?? ''}'.trim();
    final fee = (qrOrder['deliveryFeeMru'] is num)
        ? (qrOrder['deliveryFeeMru'] as num).toDouble()
        : _computeDeliveryFee(
            serviceMode,
            matchedZone,
            builtItems.fold(0.0, (s, i) => s + i.lineTotal),
          );
    final resolvedTable = serviceMode == ServiceMode.dineIn
        ? _resolveOrCreateTableForQr(tableName)
        : null;
    final created = PosOrder(
      id: id,
      ticketNumber: code,
      tableId: resolvedTable?.id,
      tableCode: resolvedTable?.code,
      staffName: _currentStaff?.name ?? 'Caisse',
      cashierName: _currentStaff?.name ?? 'Caisse',
      items: builtItems,
      createdAt:
          DateTime.tryParse('${qrOrder['createdAt'] ?? ''}')?.toLocal() ??
              DateTime.now(),
      serviceMode: serviceMode,
      deliveryZone: matchedZone,
      deliveryFeeMru: fee,
      customerName: custName.isNotEmpty ? custName : null,
      customerPhone: custPhone.isNotEmpty ? custPhone : null,
      deliveryAddress: custAddr.isNotEmpty ? custAddr : null,
      deliveryDriverName: drvName.isNotEmpty ? drvName : null,
      deliveryDriverPhone: drvPhone.isNotEmpty ? drvPhone : null,
      orderComment: note.isNotEmpty ? 'QR $code · $note' : null,
      status: isReady ? 'ready' : 'open',
    );
    _openOrdersById[id] = created;
    if (resolvedTable != null) {
      final tIdx = tables.indexWhere((t) => t.id == resolvedTable.id);
      if (tIdx != -1) {
        final curTbl = tables[tIdx];
        tables[tIdx] = curTbl.copyWith(
          status: TableStatus.occupied,
          activeOrderId: created.id,
          occupiedSince: curTbl.occupiedSince ?? created.createdAt,
          serverName: curTbl.serverName ?? created.staffName,
        );
      }
    }

    final payMethod = '${qrOrder['payMethod'] ?? 'PENDING'}'.trim();
    final payRef = '${qrOrder['paymentRef'] ?? ''}'.trim();
    final receiptUrl = '${qrOrder['paymentReceiptUrl'] ?? ''}'.trim();
    if ((payMethod.isNotEmpty && payMethod.toUpperCase() != 'PENDING') ||
        payRef.isNotEmpty ||
        receiptUrl.isNotEmpty) {
      final proof = (
        method: payMethod.toUpperCase() == 'PENDING' ? 'En ligne' : payMethod,
        ref: payRef,
        receiptDataUrl: receiptUrl,
        paidMru: created.netTotal,
        unlocked: false,
      );
      onlinePaymentProofsByKey[created.id] = proof;
      onlinePaymentProofsByKey[code] = proof;
    }

    if (makeActive) {
      _activeOrderId = created.id;
      _serviceMode = created.serviceMode;
    }
    return created;
  }

  /// Updates an order's live status on the cloud API so the customer's phone tracker
  /// advances through Reçue -> Validée (OPEN) -> Cuisine (KDS_PREP) -> Prête ! (READY) -> Payée (PAID).
  Future<void> updateCloudQrOrderStatus(
    String orderCode,
    String status, {
    String? driverName,
    String? driverPhone,
  }) async {
    final code = orderCode.trim();
    if (code.isEmpty || cloudJwtToken == null || cloudJwtToken!.isEmpty) return;
    try {
      final payload = <String, dynamic>{'status': status};
      if (driverName != null && driverName.trim().isNotEmpty) {
        payload['driverName'] = driverName.trim();
      }
      if (driverPhone != null && driverPhone.trim().isNotEmpty) {
        payload['driverPhone'] = driverPhone.trim();
      }
      await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/qr/orders/${Uri.encodeComponent(code)}/status',
        headers: {
          'Authorization': 'Bearer $cloudJwtToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(payload),
      );
    } catch (_) {}
  }

  /// Marks an open/waiting order as READY for customer pickup/delivery and notifies the customer's QR tracker.
  Future<void> markOrderReadyForPickup(String orderId) async {
    final o = _openOrdersById[orderId];
    if (o == null) return;
    _openOrdersById[orderId] = o.copyWith(status: 'ready');
    for (final k in _kdsTickets.where((t) => t.orderId == orderId).toList()) {
      await markKdsTicketReady(k.id);
    }
    final refreshed = _openOrdersById[orderId] ?? o;
    await updateCloudQrOrderStatus(
      refreshed.ticketNumber,
      'READY',
      driverName: refreshed.deliveryDriverName,
      driverPhone: refreshed.deliveryDriverPhone,
    );
    notifyListeners();
  }

  /// Accepts an incoming QR order on the cloud API AND imports it into the local POS
  /// (preserving the original QR-xxxxx ticketNumber AND customerName/customerPhone on ALL modes).
  Future<bool> acceptIncomingQrOrder(Map<String, dynamic> qrOrder) async {
    final code = '${qrOrder['orderCode'] ?? ''}'.trim();
    if (code.isEmpty) return false;

    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty) {
      try {
        await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/qr/orders/${Uri.encodeComponent(code)}/accept',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
      } catch (_) {}
    }

    _hydrateQrOrderIntoOpenOrders(qrOrder, makeActive: true);
    incomingQrOrders.removeWhere((o) => '${o['orderCode']}' == code);
    notifyListeners();
    return true;
  }

  Future<bool> rejectIncomingQrOrder(String orderCode) async {
    final code = orderCode.trim();
    if (code.isEmpty) return false;
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty) {
      try {
        await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/qr/orders/${Uri.encodeComponent(code)}/reject',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
      } catch (_) {}
    }
    incomingQrOrders.removeWhere((o) => '${o['orderCode']}' == code);
    notifyListeners();
    return true;
  }

  Future<bool> ackQrAlert(int alertId) async {
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty) {
      try {
        await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/qr/alerts/$alertId/ack',
          headers: {'Authorization': 'Bearer $cloudJwtToken'},
        );
      } catch (_) {}
    }
    incomingQrAlerts.removeWhere((a) => (a['id'] as num?)?.toInt() == alertId);
    notifyListeners();
    return true;
  }

  // =========================================================================
  // JOURNAL D'AUDIT CAISSE (MOUCHARD) & FACTURATION TICKETS
  // =========================================================================

  final Map<
      String,
      ({
        String method,
        String ref,
        String receiptDataUrl,
        double paidMru,
        bool unlocked,
      })> onlinePaymentProofsByKey = {};

  /// Returns the online payment proof for [order] if present.
  ({
    String method,
    String ref,
    String receiptDataUrl,
    double paidMru,
    bool unlocked,
  })? paymentProofForOrder(PosOrder? order) {
    if (order == null) return null;
    return onlinePaymentProofsByKey[order.id] ??
        onlinePaymentProofsByKey[order.ticketNumber];
  }

  /// True when the active order was already paid online (with proof/receipt)
  /// and hasn't been explicitly unlocked for supplement addition.
  bool get isActiveOrderLockedOnlinePaid {
    final proof = paymentProofForOrder(activeOrder);
    return proof != null && !proof.unlocked;
  }

  /// Unlocks an online-paid order so the cashier can add extra items requested by the customer,
  /// while keeping track of [proof.paidMru] already paid online.
  void unlockOnlinePaidOrder(PosOrder order) {
    final proof = paymentProofForOrder(order);
    if (proof == null) return;
    final next = (
      method: proof.method,
      ref: proof.ref,
      receiptDataUrl: proof.receiptDataUrl,
      paidMru: proof.paidMru > 0 ? proof.paidMru : order.netTotal,
      unlocked: true,
    );
    onlinePaymentProofsByKey[order.id] = next;
    onlinePaymentProofsByKey[order.ticketNumber] = next;
    logAuditEvent(
      action: 'MODIF COMMANDE PAYÉE',
      ticketNumber: order.ticketNumber,
      comment:
          'Déverrouillage commande payée en ligne (${proof.method} · ${next.paidMru.toStringAsFixed(0)} MRU) pour ajout supplément',
    );
    notifyListeners();
  }

  /// Attaches or updates a payment receipt screenshot / proof on an order (Stockage règlement).
  void saveOrderPaymentProof(
    PosOrder order, {
    required String method,
    required String ref,
    required String receiptDataUrl,
    double? paidMru,
    bool unlocked = true,
  }) {
    final proof = (
      method: method.trim().isEmpty ? 'En ligne' : method.trim(),
      ref: ref.trim(),
      receiptDataUrl: receiptDataUrl.trim(),
      paidMru: paidMru ?? order.netTotal,
      unlocked: unlocked,
    );
    onlinePaymentProofsByKey[order.id] = proof;
    onlinePaymentProofsByKey[order.ticketNumber] = proof;
    notifyListeners();
  }

  final List<({
    DateTime timestamp,
    String action, // VENTE | MISE EN ATTENTE | EDITION NOTE | OUVERTURE TIROIR | ANNULATION | OFFERT | REMISE | TRANSFERT TABLE
    String staffName,
    String ticketNumber,
    String comment,
  })> auditEvents = [];

  final Map<String, String> invoicedTicketsByOrderId = {};
  int _ticketInvoiceCounter = 1001;

  void logAuditEvent({
    required String action,
    String ticketNumber = '',
    String comment = '',
    String? staffName,
  }) {
    auditEvents.insert(0, (
      timestamp: DateTime.now(),
      action: action,
      staffName: staffName ?? _currentStaff?.name ?? 'Caisse',
      ticketNumber: ticketNumber,
      comment: comment,
    ));
    if (auditEvents.length > 500) {
      auditEvents.removeRange(500, auditEvents.length);
    }
  }

  void recordCashDrawerOpen({String reason = 'Ouverture manuelle tiroir'}) {
    logAuditEvent(
      action: 'OUVERTURE TIROIR',
      comment: reason,
    );
    notifyListeners();
  }

  /// Marks one or more paid POS tickets as officially invoiced (generates FAC-YYYY-NNNN).
  String createInvoiceNumberForOrders(List<PosOrder> orders) {
    final now = DateTime.now();
    final invNo = 'FAC-${now.year}-${_ticketInvoiceCounter++}';
    for (final o in orders) {
      invoicedTicketsByOrderId[o.id] = invNo;
    }
    logAuditEvent(
      action: 'FACTURATION',
      ticketNumber: orders.map((o) => o.ticketNumber).join(', '),
      comment: 'Facture $invNo (${orders.length} ticket(s))',
    );
    notifyListeners();
    return invNo;
  }

  PosOrder _parseOrderFromPayload(
    Map<String, dynamic> p, {
    String? fallbackId,
    DateTime? fallbackCreatedAt,
  }) {
    final orderId = '${p['id'] ?? fallbackId ?? 'ORD-${++_ticketCounter}'}';
    final ticketNumber =
        '${p['ticket_number'] ?? p['order_code'] ?? orderId}'.trim();
    final rawPays = (p['payments'] as List?) ?? const [];
    var restoredPays = rawPays.whereType<Map>().map((pm) {
      final rawMethod = '${pm['method'] ?? 'cash'}';
      final rawWallet = pm['wallet_label'] as String?;
      final method = MauritanianWallets.methodForWallet(rawWallet ?? rawMethod);
      return PaymentEntry(
        method: method,
        walletLabel: rawWallet ??
            (method == PaymentMethod.otherWallet ? rawMethod : null),
        amountMru: ((pm['amount_mru'] ?? pm['amountMru'] ?? 0) as num).toDouble(),
        reference: pm['reference'] as String?,
        karniCustomerId: pm['karni_customer_id'] as String?,
      );
    }).toList();

    final totalMru = ((p['total_mru'] ?? p['totalMru'] ?? 0) as num).toDouble();
    if (restoredPays.isEmpty) {
      final rawMethod = '${p['pay_method'] ?? p['payMethod'] ?? 'Cash'}';
      final method = MauritanianWallets.methodForWallet(rawMethod);
      restoredPays = [
        PaymentEntry(
          method: method,
          walletLabel: method == PaymentMethod.otherWallet ? rawMethod : null,
          amountMru: totalMru,
        ),
      ];
    }

    final rawLines = (p['items'] as List?) ?? const [];
    final restoredLines = rawLines.whereType<Map>().map((lm) {
      final pid = '${lm['product_id'] ?? ''}'.trim();
      final sku = '${lm['sku'] ?? ''}'.trim();
      final nameFr = '${lm['name_fr'] ?? lm['name'] ?? 'Article'}'.trim();
      final matchedMenu = menuItems.cast<MenuItem?>().firstWhere(
            (mi) =>
                mi != null &&
                ((pid.isNotEmpty && mi.id == pid) ||
                    (sku.isNotEmpty && mi.sku == sku) ||
                    mi.nameFr.trim().toLowerCase() == nameFr.toLowerCase()),
            orElse: () => null,
          );
      final rawCatId = '${lm['category_id'] ?? ''}'.trim();
      final catId = rawCatId.isNotEmpty
          ? rawCatId
          : (matchedMenu?.categoryId ??
              (categories.isNotEmpty ? categories.first.id : ''));
      final price =
          ((lm['unit_price'] ?? lm['base_price'] ?? matchedMenu?.priceMru ?? 0)
                  as num)
              .toDouble();
      return OrderItem(
        lineId: 'LN-R-${_lineCounter++}',
        item: MenuItem(
          id: pid.isNotEmpty ? pid : (matchedMenu?.id ?? ''),
          sku: sku.isNotEmpty ? sku : (matchedMenu?.sku ?? ''),
          categoryId: catId,
          nameFr: nameFr,
          nameAr: '${lm['name_ar'] ?? matchedMenu?.nameAr ?? nameFr}',
          nameEn: '${lm['name_en'] ?? matchedMenu?.nameEn ?? nameFr}',
          priceMru: price,
          kitchenStation:
              '${lm['kitchen_station'] ?? matchedMenu?.kitchenStation ?? 'KITCHEN'}',
          icon: matchedMenu?.icon ?? '🍽',
        ),
        quantity: ((lm['qty'] ?? 1) as num).toInt(),
        isComp: lm['is_comp'] == true,
        isTakeaway: lm['is_takeaway'] == true,
        kitchenNote: '${lm['kitchen_note'] ?? ''}'.trim().isEmpty
            ? null
            : '${lm['kitchen_note']}'.trim(),
        sentToKitchen: true,
      );
    }).toList();

    final rawPaidAt = DateTime.tryParse('${p['paid_at'] ?? ''}');
    final rawCreatedAt = DateTime.tryParse('${p['created_at'] ?? ''}');
    final paidAt = (rawPaidAt ?? rawCreatedAt ?? fallbackCreatedAt ?? DateTime.now()).toLocal();
    final createdAt = (rawCreatedAt ?? paidAt).toLocal();

    final serviceMode = ServiceMode.fromString(
      '${p['service_mode'] ?? p['channel'] ?? 'DINE_IN'}',
    );
    final rawDzName = '${p['delivery_zone'] ?? ''}'.trim();
    DeliveryZone? dz;
    if (rawDzName.isNotEmpty) {
      dz = deliveryZones.cast<DeliveryZone?>().firstWhere(
            (z) =>
                z != null &&
                (z.id == rawDzName ||
                    z.nameFr.toLowerCase() == rawDzName.toLowerCase()),
            orElse: () => DeliveryZone(
              id: rawDzName,
              nameFr: rawDzName,
              nameAr: rawDzName,
              nameEn: rawDzName,
              feeMru: ((p['delivery_fee_mru'] ?? 0) as num).toDouble(),
            ),
          );
    }

    final rawTableCode = '${p['table_code'] ?? ''}'.trim();
    final tableCode = (rawTableCode.isEmpty ||
            rawTableCode.toUpperCase() == 'COMPTOIR' ||
            serviceMode != ServiceMode.dineIn)
        ? null
        : rawTableCode;

    final rawStaffName =
        '${p['cashier_name'] ?? p['server_name'] ?? p['staff_name'] ?? 'Caisse'}'
            .trim();
    final staffName = rawStaffName.isEmpty ? 'Caisse' : rawStaffName;
    final cashierName = '${p['cashier_name'] ?? staffName}'.trim();
    final serverName = '${p['server_name'] ?? ''}'.trim();

    final receiptImg =
        '${p['payment_receipt_url'] ?? p['paymentReceiptUrl'] ?? ''}'.trim();
    final receiptRef = '${p['payment_ref'] ?? p['paymentRef'] ?? ''}'.trim();
    final onlineMethod =
        '${p['online_pay_method'] ?? p['pay_method'] ?? ''}'.trim();
    if (receiptImg.isNotEmpty || receiptRef.isNotEmpty) {
      final proof = (
        method: onlineMethod.isNotEmpty ? onlineMethod : 'En ligne',
        ref: receiptRef,
        receiptDataUrl: receiptImg,
        paidMru: totalMru,
        unlocked: true,
      );
      onlinePaymentProofsByKey[orderId] = proof;
      onlinePaymentProofsByKey[ticketNumber] = proof;
    }

    return PosOrder(
      id: orderId,
      ticketNumber: ticketNumber,
      tableId: p['table_id'] as String?,
      tableCode: tableCode,
      staffName: staffName,
      cashierName: cashierName.isEmpty ? staffName : cashierName,
      serverName: serverName.isEmpty ? null : serverName,
      items: restoredLines,
      discountPercent: ((p['discount_percent'] ?? 0) as num).toDouble(),
      discountAmountFixedMru:
          ((p['discount_fixed_mru'] ?? 0) as num).toDouble(),
      arbounDepositMru:
          ((p['arboun_deposit_mru'] ?? p['arboun_mru'] ?? 0) as num).toDouble(),
      serviceMode: serviceMode,
      deliveryZone: dz,
      deliveryFeeMru: ((p['delivery_fee_mru'] ?? 0) as num).toDouble(),
      customerName: '${p['customer_name'] ?? ''}'.trim().isEmpty
          ? null
          : '${p['customer_name']}'.trim(),
      customerPhone: '${p['customer_phone'] ?? ''}'.trim().isEmpty
          ? null
          : '${p['customer_phone']}'.trim(),
      deliveryAddress: '${p['delivery_address'] ?? ''}'.trim().isEmpty
          ? null
          : '${p['delivery_address']}'.trim(),
      deliveryDriverName: '${p['delivery_driver'] ?? ''}'.trim().isEmpty
          ? null
          : '${p['delivery_driver']}'.trim(),
      deliveryDriverPhone: '${p['delivery_driver_phone'] ?? ''}'.trim().isEmpty
          ? null
          : '${p['delivery_driver_phone']}'.trim(),
      privilegeCardCode: '${p['privilege_card_code'] ?? ''}'.trim().isEmpty
          ? null
          : '${p['privilege_card_code']}'.trim(),
      orderComment: '${p['notes'] ?? ''}'.trim().isEmpty
          ? null
          : '${p['notes']}'.trim(),
      payments: restoredPays,
      status: 'paid',
      createdAt: createdAt,
      paidAt: paidAt,
      isTraining: p['is_training'] == true,
    );
  }

  /// Mise à zéro rapide de tout le stock (ingrédients à 0 + réactivation des plats 86).
  Future<String?> resetAllStockToZero() async {
    return purgeDatabaseWithOptions(zeroStock: true);
  }

  /// Applique localement un ensemble d'options de Mise à zéro (exécuté sur PC1 ET sur tout PC2/PC3 recevant un PurgeEvent).
  void _applyLocalPurgeOptions(
    Map<String, dynamic> opts, {
    int? cutoffAtMs,
  }) {
    final purgeSales = opts['purgeSales'] == true;
    final zeroStock = opts['zeroStock'] == true;
    final purgePurchasesExpenses = opts['purgePurchasesExpenses'] == true;
    final purgeTreasury = opts['purgeTreasury'] == true;
    final purgePayroll = opts['purgePayroll'] == true;
    final purgeEmployees = opts['purgeEmployees'] == true;
    final purgeAccounting = opts['purgeAccounting'] == true;
    final purgeParkingKids = opts['purgeParkingKids'] == true;
    final purgeClients = opts['purgeClients'] == true;
    final purgeSuppliers = opts['purgeSuppliers'] == true;
    final purgeCatalog = opts['purgeCatalog'] == true;

    if (purgeSales) {
      _openOrdersById.clear();
      _completedOrders.clear();
      _trainingOrders.clear();
      _remakeRecords.clear();
      _closingsZ.clear();
      _closedOrderIdsInZ.clear();
      _closedRemakeIdsInZ.clear();
      _zBreakdownsById.clear();
      _zSettlementsById.clear();
      _kdsTickets.clear();
      _lanClosedOrderIds.clear();
      _syncQueue.removeWhere((q) {
        final isSaleQ = q.entityType == 'order' ||
            q.entityType == 'remake' ||
            q.entityType == 'closing_z';
        if (!isSaleQ) return false;
        if (cutoffAtMs == null) return true;
        return q.createdAt.millisecondsSinceEpoch <= cutoffAtMs + 15000;
      });
      auditEvents.clear();
      invoicedTicketsByOrderId.clear();
      onlinePaymentProofsByKey.clear();
      incomingQrOrders.clear();
      incomingQrAlerts.clear();
      _orderFoodCostById.clear();
      _todayRemakeWasteMru = 0.0;
      _lastZClosedAt = null;
      tables = tables
          .map((t) => t.copyWith(
                status: TableStatus.free,
                guests: 0,
                clearOrder: true,
                clearOccupied: true,
                clearServer: true,
                waitAlert: false,
                arbounMru: 0,
              ))
          .toList();
      startCounterOrder();
    }
    if (zeroStock) {
      ingredients =
          ingredients.map((i) => i.copyWith(currentStock: 0)).toList();
      menuItems =
          menuItems.map((m) => m.copyWith(available: true)).toList();
    }
    if (purgePurchasesExpenses) {
      restoPurchases.clear();
      restoExpenses.clear();
      restoInvoices.clear();
      final tc = tenantCode.trim();
      localStorageWrite(
          tc.isNotEmpty
              ? 'fulltek_bo_drafts_v1_$tc'
              : 'fulltek_bo_drafts_v1',
          '');
      if (!purgeSuppliers) {
        restoSuppliers = restoSuppliers
            .map((s) => RestoSupplier(
                  id: s.id,
                  name: s.name,
                  phone: s.phone,
                  category: s.category,
                  nif: s.nif,
                  address: s.address,
                  balanceDueMru: 0,
                  notes: s.notes,
                ))
            .toList();
        _saveRestoSuppliers();
      }
      _saveBackOfficeLedgers();
    }
    if (purgeClients) {
      karniCustomers.clear();
      _saveKarniCustomers();
      reservations.clear();
      privilegeCards.clear();
    } else if (purgeSales || purgeTreasury) {
      // Keep client profiles intact, but reset their financial balances to 0
      karniCustomers = karniCustomers
          .map((c) => c.copyWith(balanceDueMru: 0, prepaidBalanceMru: 0))
          .toList();
      _saveKarniCustomers();
    }
    if (purgeSuppliers) {
      restoSuppliers.clear();
      _saveRestoSuppliers();
    }
    if (purgeTreasury) {
      treasuryMovements.clear();
      _saveTreasuryMovements();
      thirdPartySettlements.clear();
      _saveThirdPartySettlements();
    }
    if (purgeEmployees) {
      payrollEmployees.clear();
      payrollTransactions.clear();
      _savePayrollEmployees();
      _savePayrollTransactions();
    } else if (purgePayroll) {
      payrollTransactions.clear();
      _savePayrollTransactions();
      for (int i = 0; i < payrollEmployees.length; i++) {
        payrollEmployees[i] = payrollEmployees[i].copyWith(
          monthlyBonusMru: 0,
          monthlyDeductionMru: 0,
          currentMonthAdvancesMru: 0,
          activeLoanBalanceMru: 0,
          monthlyLoanInstallmentMru: 0,
          parallelLoans: const [],
          lastPaidMonth: '',
        );
      }
      _savePayrollEmployees();
    }
    if (purgeAccounting) {
      capitalSocialMru = 0;
      fixedAssets.clear();
      customAssetCategories.clear();
      final tc = tenantCode.trim();
      localStorageWrite(
          tc.isNotEmpty
              ? 'fulltek_accounting_capital_v1_$tc'
              : 'fulltek_accounting_capital_v1',
          '');
      localStorageWrite(
          tc.isNotEmpty
              ? 'fulltek_supplier_returns_v1_$tc'
              : 'fulltek_supplier_returns_v1',
          '');
    }
    if (purgeParkingKids) {
      localStorageWrite('fulltek_parking_kids_v1', '');
    }
    if (purgeCatalog) {
      menuItems.clear();
      categories.clear();
      recipesBom.clear();
    }
    market.purgeMarketData(
      purgeSales: purgeSales,
      zeroStock: zeroStock,
      purgePurchasesExpenses: purgePurchasesExpenses,
      purgeCatalog: purgeCatalog,
    );
    _saveOfflineCatalogCacheFromState();
    _saveToStorage();
  }

  /// Reçoit et applique immédiatement tout événement de Mise à zéro provenant du Cloud ou d'un autre poste sur le LAN.
  bool _ingestRemotePurgeEvents(
    dynamic rawList, {
    bool pushLanAfter = true,
  }) {
    if (rawList is! List || rawList.isEmpty) return false;
    final parsed = <Map<String, dynamic>>[];
    for (final item in rawList.whereType<Map>()) {
      final m = Map<String, dynamic>.from(item);
      final id = '${m['id'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      parsed.add(m);
    }
    if (parsed.isEmpty) return false;
    parsed.sort((a, b) =>
        ((a['atMs'] as num?)?.toInt() ?? 0)
            .compareTo((b['atMs'] as num?)?.toInt() ?? 0));

    bool appliedAny = false;
    bool listChanged = false;
    final knownIds = _purgeEvents.map((e) => '${e['id'] ?? ''}').toSet();

    for (final ev in parsed) {
      final id = '${ev['id']}'.trim();
      if (knownIds.add(id)) {
        _purgeEvents.insert(0, ev);
        listChanged = true;
      }
      if (!_appliedPurgeIds.contains(id)) {
        final opts = ev['options'] is Map
            ? Map<String, dynamic>.from(ev['options'] as Map)
            : <String, dynamic>{};
        final atMs = (ev['atMs'] as num?)?.toInt();
        _applyLocalPurgeOptions(opts, cutoffAtMs: atMs);
        _appliedPurgeIds.add(id);
        appliedAny = true;
        listChanged = true;
      }
    }

    if (listChanged) {
      _purgeEvents.sort((a, b) =>
          ((b['atMs'] as num?)?.toInt() ?? 0)
              .compareTo((a['atMs'] as num?)?.toInt() ?? 0));
      if (_purgeEvents.length > 30) {
        _purgeEvents = _purgeEvents.take(30).toList();
      }
      _savePurgeEvents();
    }
    if (appliedAny) {
      _marketCloudDirty = false;
      _erpFinancialDirty = false;
      if (pushLanAfter && lanRelayEnabled) {
        unawaited(pushLanRelayState());
      }
    }
    return appliedAny;
  }

  /// Purge totale ou sélective (avec options) de la base de données locale, LAN & Cloud.
  Future<String?> purgeDatabaseWithOptions({
    bool purgeSales = false,
    bool zeroStock = false,
    bool purgePurchasesExpenses = false,
    bool purgeTreasury = false,
    bool purgePayroll = false,
    bool purgeEmployees = false,
    bool purgeAccounting = false,
    bool purgeParkingKids = false,
    bool purgeClients = false,
    bool purgeSuppliers = false,
    bool purgeCatalog = false,
  }) async {
    if (!purgeSales &&
        !zeroStock &&
        !purgePurchasesExpenses &&
        !purgeTreasury &&
        !purgePayroll &&
        !purgeEmployees &&
        !purgeAccounting &&
        !purgeParkingKids &&
        !purgeClients &&
        !purgeSuppliers &&
        !purgeCatalog) {
      return 'Sélectionnez au moins une option à purger.';
    }

    final purgeAtMs = DateTime.now().millisecondsSinceEpoch;
    final purgeId = 'PURGE-$purgeAtMs-$lanDeviceId';
    final opts = <String, dynamic>{
      'purgeSales': purgeSales,
      'zeroStock': zeroStock,
      'purgePurchasesExpenses': purgePurchasesExpenses,
      'purgeTreasury': purgeTreasury,
      'purgePayroll': purgePayroll,
      'purgeEmployees': purgeEmployees,
      'purgeAccounting': purgeAccounting,
      'purgeParkingKids': purgeParkingKids,
      'purgeClients': purgeClients,
      'purgeSuppliers': purgeSuppliers,
      'purgeCatalog': purgeCatalog,
    };

    bool cloudSynced = false;
    if (cloudJwtToken != null && cloudJwtToken!.isNotEmpty && !accountOffline) {
      try {
        final res = await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/backoffice/purge',
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $cloudJwtToken',
          },
          body: jsonEncode({
            'purgeId': purgeId,
            'atMs': purgeAtMs,
            'byDeviceId': lanDeviceId,
            'byTerminal': posTerminalName,
            ...opts,
          }),
        );
        if (res.statusCode >= 400) {
          return 'Erreur serveur lors de la purge (HTTP ${res.statusCode}).';
        }
        cloudSynced = res.statusCode >= 200 && res.statusCode < 300;
      } catch (_) {}
    }

    // Enregistrer l'événement de Mise à zéro (Purge Epoch) pour propagation Cloud + LAN vers tous les autres postes
    final purgeEvent = <String, dynamic>{
      'id': purgeId,
      'atMs': purgeAtMs,
      'atIso': DateTime.fromMillisecondsSinceEpoch(purgeAtMs).toIso8601String(),
      'byDeviceId': lanDeviceId,
      'byTerminal': posTerminalName,
      'cloudSynced': cloudSynced,
      'options': opts,
    };
    _purgeEvents.removeWhere((e) => '${e['id']}' == purgeId);
    _purgeEvents.insert(0, purgeEvent);
    if (_purgeEvents.length > 30) {
      _purgeEvents = _purgeEvents.take(30).toList();
    }
    _appliedPurgeIds.add(purgeId);
    _savePurgeEvents();

    // Appliquer localement toutes les options sélectionnées
    _applyLocalPurgeOptions(opts);
    _marketCloudDirty = false;
    _erpFinancialDirty = false;

    // Réinitialiser le Relais LAN (efface les anciennes enveloppes des autres postes) PUIS diffuser immédiatement notre état propre + purgeEvents !
    if (lanRelayEnabled && _cleanLanRelayBase.isNotEmpty) {
      try {
        await _lanHttpRequest(
          'POST',
          '$_cleanLanRelayBase/lan/reset',
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'tenantCode': tenantCode}),
        );
        _lanRelayRev = -1;
      } catch (_) {}
      unawaited(pushLanRelayState());
    }

    logAuditEvent(
      action: 'PURGE BASE',
      comment: [
        if (purgeSales) 'Ventes/Z/Audit',
        if (zeroStock) 'Stock à zéro',
        if (purgePurchasesExpenses) 'Achats/Charges/B2B',
        if (purgeTreasury) 'Trésorerie/Portefeuilles/Règlements',
        if (purgePayroll) 'Paie/Avances/Prêts (421)',
        if (purgeEmployees) 'Fiches Employés (421)',
        if (purgeAccounting) 'Comptabilité (Capital/Amort.)',
        if (purgeParkingKids) 'Parking & Attractions',
        if (purgeClients) 'Clients/Karni',
        if (purgeSuppliers) 'Fournisseurs',
        if (purgeCatalog) 'Catalogue',
      ].join(' + '),
    );
    notifyListeners();
    return null;
  }

  /// Supprime les doublons de tickets dans _completedOrders (même ticketNumber reçu via Cloud + LAN)
  /// et retire tout ticket Market déjà annulé (SALE_REFUND dans market.voidLogs).
  bool _dedupeAndPruneRefundedOrders() {
    final refunded = market.voidLogs
        .where((v) => v.type.toUpperCase() == 'SALE_REFUND')
        .map((v) => v.refDoc.trim().toUpperCase())
        .where((s) => s.isNotEmpty)
        .toSet();
    final before = _completedOrders.length;
    final seenIds = <String>{};
    final seenTickets = <String>{};
    final cleaned = <PosOrder>[];
    for (final ord in _completedOrders) {
      final tk = ord.ticketNumber.trim().toUpperCase();
      if (tk.isNotEmpty && refunded.contains(tk)) continue;
      if (!seenIds.add(ord.id)) continue;
      if (tk.isNotEmpty && !seenTickets.add(tk)) continue;
      cleaned.add(ord);
    }
    if (cleaned.length != before) {
      _completedOrders
        ..clear()
        ..addAll(cleaned);
      return true;
    }
    return false;
  }

  /// Synchronise l'annulation d'un ticket Market (Annul. [F9]) avec _completedOrders
  /// pour qu'il disparaisse immédiatement d'Aperçu Ventes, Clôture Z et CA Caisse.
  void markMarketTicketRefundedInOrders(String ticketNumber) {
    final norm = ticketNumber.trim().toUpperCase();
    if (norm.isEmpty) return;
    final before = _completedOrders.length;
    _completedOrders
        .removeWhere((o) => o.ticketNumber.trim().toUpperCase() == norm);
    final pruned = _dedupeAndPruneRefundedOrders();
    if (_completedOrders.length != before || pruned) {
      _saveOfflineCatalogCacheFromState();
      unawaited(pushLanRelayState());
      notifyListeners();
    }
  }

  void _mergeCloudOrdersAndRemakes(Map<String, dynamic> data) {
    final rawOrders = data['orders'];
    if (rawOrders is List && rawOrders.isNotEmpty) {
      final refunded = market.voidLogs
          .where((v) => v.type.toUpperCase() == 'SALE_REFUND')
          .map((v) => v.refDoc.trim().toUpperCase())
          .where((s) => s.isNotEmpty)
          .toSet();
      for (final raw in rawOrders.whereType<Map>()) {
        final m = raw.cast<String, dynamic>();
        final ord = _parseOrderFromPayload(m);
        if (ord.items.isEmpty) continue;
        final normTk = ord.ticketNumber.trim().toUpperCase();
        if (normTk.isNotEmpty && refunded.contains(normTk)) continue;
        final existingIdx = _completedOrders.indexWhere(
          (o) =>
              o.id == ord.id ||
              (normTk.isNotEmpty &&
                  o.ticketNumber.trim().toUpperCase() == normTk),
        );
        if (existingIdx == -1) {
          _completedOrders.add(ord);
        } else {
          final prev = _completedOrders[existingIdx];
          final hasMissingCategories =
              prev.items.any((l) => l.item.categoryId.isEmpty);
          if (hasMissingCategories) {
            _completedOrders[existingIdx] = ord.copyWith(
              ticketNumber: prev.ticketNumber,
            );
          }
        }
      }
      _dedupeAndPruneRefundedOrders();
      _completedOrders.sort(
        (a, b) => (b.paidAt ?? b.createdAt).compareTo(a.paidAt ?? a.createdAt),
      );
    } else {
      _dedupeAndPruneRefundedOrders();
    }

    final rawRemakes = data['remakes'];
    if (rawRemakes is List && rawRemakes.isNotEmpty) {
      for (final raw in rawRemakes.whereType<Map>()) {
        final m = raw.cast<String, dynamic>();
        final id = '${m['id'] ?? ''}';
        final ticket = '${m['orderTicket'] ?? m['ticket'] ?? '-'}';
        final type = '${m['type'] ?? 'remake'}'.toLowerCase();
        final itemName = '${m['itemName'] ?? m['item'] ?? 'Article'}';
        final qty = ((m['quantity'] ?? m['qty'] ?? 1) as num).toInt();
        final amt = ((m['amountMru'] ?? m['amount_mru'] ?? 0) as num).toDouble();
        final rawTs = '${m['createdAt'] ?? m['created_at'] ?? ''}'.trim();
        DateTime createdAt;
        if (RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$').hasMatch(rawTs)) {
          createdAt = (DateTime.tryParse('${rawTs.replaceFirst(' ', 'T')}Z') ??
                  DateTime.fromMillisecondsSinceEpoch(0))
              .toLocal();
        } else {
          createdAt = (DateTime.tryParse(rawTs) ??
                  DateTime.fromMillisecondsSinceEpoch(0))
              .toLocal();
        }

        final exists = _remakeRecords.any(
          (r) =>
              (id.isNotEmpty && r.id == id) ||
              (r.orderTicket == ticket &&
                  r.type == type &&
                  r.itemName == itemName &&
                  (r.amountMru - amt).abs() < 0.01),
        );
        if (!exists) {
          _remakeRecords.add(
            ReturnRemakeCompRecord(
              id: id.isNotEmpty
                  ? id
                  : 'RRC-${createdAt.millisecondsSinceEpoch}',
              type: type,
              orderTicket: ticket,
              itemName: itemName,
              quantity: qty,
              amountMru: amt,
              reason: '${m['reason'] ?? ''}',
              staffName: '${m['staffName'] ?? 'Caisse'}',
              approvedBy: '${m['approvedBy'] ?? m['approved_by'] ?? 'Caisse'}',
              createdAt: createdAt,
            ),
          );
        }
      }
      _remakeRecords.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
  }

  /// Full audit timeline combining live [auditEvents] + historical [remakeRecords] & [completedOrders].
  List<({
    DateTime timestamp,
    String action,
    String staffName,
    String ticketNumber,
    String comment,
  })> get fullAuditTimeline {
    final out = List.of(auditEvents);
    final existingKeys = <String>{
      for (final e in out) '${e.action}|${e.ticketNumber}',
    };
    for (final o in completedOrders) {
      if (o.isTraining) continue;
      final dt = (o.paidAt ?? o.createdAt).toLocal();
      final k = 'VENTE|${o.id}|${o.ticketNumber}';
      if (existingKeys.add(k)) {
        out.add((
          timestamp: dt,
          action: 'VENTE',
          staffName: o.cashierName ?? o.staffName,
          ticketNumber: o.ticketNumber,
          comment:
              '${o.tableCode != null ? 'Table N°${o.tableCode}, ' : (o.customerName?.isNotEmpty == true ? '${o.customerName}, ' : '')}Montant : ${o.netTotal.toStringAsFixed(0)} MRU',
        ));
      }
    }
    for (final r in _remakeRecords) {
      final act = switch (r.type) {
        'comp' => 'OFFERT',
        'return' || 'void_kitchen' => 'ANNULATION',
        _ => 'REMAKE',
      };
      final k = '$act|${r.orderTicket}|${r.itemName}';
      if (existingKeys.add(k)) {
        out.add((
          timestamp: r.createdAt.toLocal(),
          action: act,
          staffName: r.staffName,
          ticketNumber: r.orderTicket,
          comment:
              '${r.quantity}x ${r.itemName} (-${r.amountMru.toStringAsFixed(0)} MRU) · ${r.reason} (Validé: ${r.approvedBy})',
        ));
      }
    }
    out.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return out;
  }

  // =========================================================================
  // 📡 RELAIS LAN MULTI-CAISSES / TABLETTES / KDS (SANS INTERNET · WI-FI LOCAL)
  // =========================================================================

  String get _cleanLanRelayBase =>
      lanRelayUrl.trim().replaceAll(RegExp(r'/+$'), '');

  void _startLanRelayPolling() {
    _lanPollTimer?.cancel();
    if (!lanRelayEnabled || _cleanLanRelayBase.isEmpty) return;
    Future.microtask(pullLanRelayState);
    _lanPollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (lanRelayEnabled) {
        pullLanRelayState();
      }
    });
  }

  void _stopLanRelayPolling() {
    _lanPollTimer?.cancel();
    _lanPollTimer = null;
  }

  static String normalizeLanRelayUrl(String raw) {
    var clean = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty) return '';
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
      clean = 'http://$clean';
    }
    final uri = Uri.tryParse(clean);
    if (uri != null && !uri.hasPort && uri.host.isNotEmpty) {
      clean = '${uri.scheme}://${uri.host}:19100';
    }
    return clean;
  }

  void _saveLanRelayConfigDedicated() {
    if (!_enablePersistence) return;
    try {
      localStorageWrite(
          'fulltek_lan_relay_enabled_v2', lanRelayEnabled ? '1' : '0');
      final clean = normalizeLanRelayUrl(lanRelayUrl);
      if (clean.isNotEmpty) {
        localStorageWrite('fulltek_lan_relay_url_v2', clean);
      }
    } catch (_) {}
  }

  void _restoreLanRelayConfigDedicated({String? fallbackSnapshotUrl}) {
    try {
      final savedEnabled = localStorageRead('fulltek_lan_relay_enabled_v2');
      // Activé par défaut en permanence (ne se désactive que si l'utilisateur le coupe explicitement)
      lanRelayEnabled = savedEnabled == '0' ? false : true;
      final savedUrl = localStorageRead('fulltek_lan_relay_url_v2');
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        final clean = normalizeLanRelayUrl(savedUrl);
        if (clean.isNotEmpty) lanRelayUrl = clean;
      } else if (fallbackSnapshotUrl != null &&
          fallbackSnapshotUrl.trim().isNotEmpty) {
        final clean = normalizeLanRelayUrl(fallbackSnapshotUrl);
        if (clean.isNotEmpty) {
          lanRelayUrl = clean;
          if (!clean.contains('127.0.0.1') && !clean.contains('localhost')) {
            localStorageWrite('fulltek_lan_relay_url_v2', clean);
          }
        }
      }
      if (lanRelayEnabled) {
        _startLanRelayPolling();
      }
    } catch (_) {}
  }

  /// Active/désactive et configure l'URL du Relais LAN (PC Caisse Maître : `http://127.0.0.1:19100`,
  /// Tablettes / Caisses secondaires / KDS : `http://192.168.x.x:19100`).
  Future<bool> configureLanRelay({
    required bool enabled,
    required String url,
  }) async {
    lanRelayEnabled = enabled;
    final clean = normalizeLanRelayUrl(url);
    if (clean.isNotEmpty) {
      lanRelayUrl = clean;
    }
    _lanRelayRev = -1;
    lanRelayLastError = null;
    if (lanRelayEnabled) {
      _startLanRelayPolling();
    } else {
      _stopLanRelayPolling();
      lanRelayConnected = false;
    }
    _saveLanRelayConfigDedicated();
    _saveToStorage();
    notifyListeners();
    if (lanRelayEnabled) {
      return await testLanRelayConnection();
    }
    return true;
  }

  /// Teste la connexion au Relais LAN (`GET /health`), récupère les IP Wi-Fi locales
  /// du PC Caisse Maître, puis effectue une synchronisation immédiate.
  Future<bool> testLanRelayConnection() async {
    final base = _cleanLanRelayBase;
    if (base.isEmpty) {
      lanRelayConnected = false;
      lanRelayLastError = 'URL Relais LAN vide.';
      notifyListeners();
      return false;
    }
    try {
      final resp = await _lanHttpRequest('GET', '$base/health');
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        lanRelayConnected = data['ok'] == true;
        final ips = data['lanIps'];
        if (ips is List) {
          lanRelayHostIps = ips.map((e) => '$e').where((s) => s.isNotEmpty).toList();
        }
        lanRelayPosWebAvailable = data['posWebAvailable'] == true;
        lanRelayLastError = null;
        notifyListeners();
        if (lanRelayConnected && lanRelayEnabled) {
          await syncLanRelayNow();
        }
        return lanRelayConnected;
      }
      String apiErr = '';
      try {
        final errBody = jsonDecode(resp.body);
        if (errBody is Map && errBody['error'] != null) {
          apiErr = ' · ${errBody['error']}';
        }
      } catch (_) {}
      lanRelayConnected = false;
      lanRelayLastError =
          'HTTP ${resp.statusCode} sur $base$apiErr';
      notifyListeners();
      return false;
    } catch (e) {
      lanRelayConnected = false;
      lanRelayLastError =
          'Relais LAN injoignable sur $base — mettez à jour Print Bridge (v2.7.0+) sur les 2 PC';
      notifyListeners();
      return false;
    }
  }

  Future<bool> syncLanRelayNow() async {
    if (!lanRelayEnabled) return false;
    _lanRelayRev = -1;
    final okPush = await pushLanRelayState();
    final okPull = await pullLanRelayState();
    return okPush || okPull;
  }

  Map<String, dynamic> _serializeOrderForLan(PosOrder o) => {
        'id': o.id,
        'ticketNumber': o.ticketNumber,
        'tableId': o.tableId,
        'tableCode': o.tableCode,
        'staffName': o.staffName,
        'serverName': o.serverName,
        'cashierName': o.cashierName,
        'status': o.status,
        'serviceMode': o.serviceMode.name,
        'createdAt': o.createdAt.toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
        'discountPercent': o.discountPercent,
        'discountAmountFixedMru': o.discountAmountFixedMru,
        'arbounDepositMru': o.arbounDepositMru,
        'deliveryFeeMru': o.deliveryFeeMru,
        'customerName': o.customerName,
        'customerPhone': o.customerPhone,
        'deliveryAddress': o.deliveryAddress,
        'orderComment': o.orderComment,
        'isTraining': o.isTraining,
        'takeawayNumber': o.takeawayNumber,
        'paidAt': o.paidAt?.toIso8601String(),
        'payments': o.payments
            .map((p) => {
                  'method': p.method.name,
                  'amountMru': p.amountMru,
                  'walletLabel': p.walletLabel,
                  'reference': p.reference,
                  'karniCustomerId': p.karniCustomerId,
                })
            .toList(),
        'items': o.items
            .map((it) => {
                  'lineId': it.lineId,
                  'itemId': it.item.id,
                  'sku': it.item.sku,
                  'categoryId': it.item.categoryId,
                  'nameFr': it.item.nameFr,
                  'nameAr': it.item.nameAr,
                  'nameEn': it.item.nameEn,
                  'priceMru': it.item.priceMru,
                  'kitchenStation': it.item.kitchenStation,
                  'quantity': it.quantity,
                  'kitchenNote': it.kitchenNote,
                  'sentToKitchen': it.sentToKitchen,
                  'isComp': it.isComp,
                  'isTakeaway': it.isTakeaway,
                  'lineDiscountMru': it.lineDiscountMru,
                  'selectedModifiers':
                      it.selectedModifiers.map((m) => m.toJson()).toList(),
                })
            .toList(),
      };

  PosOrder? _deserializeOrderFromLan(Map<String, dynamic> j) {
    final id = (j['id'] ?? '').toString();
    if (id.isEmpty) return null;
    final rawItems = j['items'] is List ? j['items'] as List : const [];
    final items = <OrderItem>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final m = raw.cast<String, dynamic>();
      final itemId = (m['itemId'] ?? '').toString();
      final catalogMatch = menuItems
          .cast<MenuItem?>()
          .firstWhere((mi) => mi?.id == itemId, orElse: () => null);
      final menuItem = catalogMatch ??
          MenuItem(
            id: itemId.isNotEmpty ? itemId : 'lan-item',
            sku: (m['sku'] ?? 'LAN').toString(),
            categoryId: (m['categoryId'] ?? '').toString(),
            nameFr: (m['nameFr'] ?? 'Article').toString(),
            nameAr: (m['nameAr'] ?? m['nameFr'] ?? 'Article').toString(),
            nameEn: (m['nameEn'] ?? m['nameFr'] ?? 'Article').toString(),
            priceMru: ((m['priceMru'] ?? 0) as num).toDouble(),
            kitchenStation: (m['kitchenStation'] ?? 'KITCHEN').toString(),
          );
      final mods = (m['selectedModifiers'] is List
              ? m['selectedModifiers'] as List
              : const [])
          .whereType<Map>()
          .map((mm) => SelectedModifier.fromJson(mm.cast<String, dynamic>()))
          .toList();
      items.add(
        OrderItem(
          lineId: (m['lineId'] ?? 'LN-LAN-${items.length + 1}').toString(),
          item: menuItem,
          quantity: ((m['quantity'] ?? 1) as num).toInt().clamp(1, 999),
          kitchenNote: m['kitchenNote']?.toString(),
          sentToKitchen: m['sentToKitchen'] == true,
          isComp: m['isComp'] == true,
          isTakeaway: m['isTakeaway'] == true,
          lineDiscountMru: ((m['lineDiscountMru'] ?? 0) as num).toDouble(),
          selectedModifiers: mods,
        ),
      );
    }
    final modeStr = (j['serviceMode'] ?? 'dineIn').toString();
    final mode = ServiceMode.values.firstWhere(
      (sm) => sm.name == modeStr,
      orElse: () => ServiceMode.dineIn,
    );
    final rawPays = j['payments'] is List ? j['payments'] as List : const [];
    final payments = <PaymentEntry>[];
    for (final rp in rawPays) {
      if (rp is! Map) continue;
      final pm = PaymentMethod.fromString('${rp['method'] ?? 'cash'}');
      payments.add(
        PaymentEntry(
          method: pm,
          amountMru: ((rp['amountMru'] ?? 0) as num).toDouble(),
          walletLabel: rp['walletLabel']?.toString(),
          reference: rp['reference']?.toString(),
          karniCustomerId: rp['karniCustomerId']?.toString(),
        ),
      );
    }
    return PosOrder(
      id: id,
      ticketNumber: (j['ticketNumber'] ?? id).toString(),
      tableId: j['tableId']?.toString(),
      tableCode: j['tableCode']?.toString(),
      staffName: (j['staffName'] ?? 'Serveur').toString(),
      serverName: j['serverName']?.toString(),
      cashierName: j['cashierName']?.toString(),
      items: items,
      payments: payments,
      discountPercent: ((j['discountPercent'] ?? 0) as num).toDouble(),
      discountAmountFixedMru:
          ((j['discountAmountFixedMru'] ?? 0) as num).toDouble(),
      arbounDepositMru: ((j['arbounDepositMru'] ?? 0) as num).toDouble(),
      deliveryFeeMru: ((j['deliveryFeeMru'] ?? 0) as num).toDouble(),
      status: (j['status'] ?? 'open').toString(),
      createdAt:
          DateTime.tryParse((j['createdAt'] ?? '').toString()) ?? DateTime.now(),
      paidAt: j['paidAt'] != null
          ? DateTime.tryParse('${j['paidAt']}')
          : null,
      serviceMode: mode,
      customerName: j['customerName']?.toString(),
      customerPhone: j['customerPhone']?.toString(),
      deliveryAddress: j['deliveryAddress']?.toString(),
      orderComment: j['orderComment']?.toString(),
      isTraining: j['isTraining'] == true,
      takeawayNumber:
          j['takeawayNumber'] is num ? (j['takeawayNumber'] as num).toInt() : null,
    );
  }

  Map<String, dynamic> _serializeKdsForLan(KdsTicket k) => {
        'id': k.id,
        'orderId': k.orderId,
        'orderCode': k.orderCode,
        'tableOrTargetLabel': k.tableOrTargetLabel,
        'tableCode': k.tableCode,
        'serviceMode': k.serviceMode.name,
        'deliveryZoneName': k.deliveryZoneName,
        'takeawayNumber': k.takeawayNumber,
        'staffName': k.staffName,
        'orderComment': k.orderComment,
        'isTraining': k.isTraining,
        'sentAt': k.sentAt.toIso8601String(),
        'readyAt': k.readyAt?.toIso8601String(),
        'status': k.status,
        'items': k.items
            .map((it) => {
                  'lineId': it.lineId,
                  'productId': it.productId,
                  'sku': it.sku,
                  'nameFr': it.nameFr,
                  'nameAr': it.nameAr,
                  'nameEn': it.nameEn,
                  'quantity': it.quantity,
                  'kitchenStation': it.kitchenStation,
                  'kitchenNote': it.kitchenNote,
                  'ready': it.ready,
                  'selectedModifiers':
                      it.selectedModifiers.map((m) => m.toJson()).toList(),
                })
            .toList(),
      };

  KdsTicket? _deserializeKdsFromLan(Map<String, dynamic> j) {
    final id = (j['id'] ?? '').toString();
    if (id.isEmpty) return null;
    final rawItems = j['items'] is List ? j['items'] as List : const [];
    final items = <KdsTicketItem>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final m = raw.cast<String, dynamic>();
      final mods = (m['selectedModifiers'] is List
              ? m['selectedModifiers'] as List
              : const [])
          .whereType<Map>()
          .map((mm) => SelectedModifier.fromJson(mm.cast<String, dynamic>()))
          .toList();
      items.add(
        KdsTicketItem(
          lineId: (m['lineId'] ?? '').toString(),
          productId: (m['productId'] ?? '').toString(),
          sku: (m['sku'] ?? '').toString(),
          nameFr: (m['nameFr'] ?? 'Article').toString(),
          nameAr: (m['nameAr'] ?? m['nameFr'] ?? 'Article').toString(),
          nameEn: (m['nameEn'] ?? m['nameFr'] ?? 'Article').toString(),
          quantity: ((m['quantity'] ?? 1) as num).toInt().clamp(1, 999),
          kitchenStation: (m['kitchenStation'] ?? 'KITCHEN').toString(),
          kitchenNote: m['kitchenNote']?.toString(),
          ready: m['ready'] == true,
          selectedModifiers: mods,
        ),
      );
    }
    final modeStr = (j['serviceMode'] ?? 'dineIn').toString();
    final mode = ServiceMode.values.firstWhere(
      (sm) => sm.name == modeStr,
      orElse: () => ServiceMode.dineIn,
    );
    return KdsTicket(
      id: id,
      orderId: (j['orderId'] ?? '').toString(),
      orderCode: (j['orderCode'] ?? id).toString(),
      tableOrTargetLabel: j['tableOrTargetLabel']?.toString(),
      tableCode: j['tableCode']?.toString(),
      serviceMode: mode,
      deliveryZoneName: j['deliveryZoneName']?.toString(),
      takeawayNumber:
          j['takeawayNumber'] is num ? (j['takeawayNumber'] as num).toInt() : null,
      staffName: (j['staffName'] ?? '').toString(),
      orderComment: j['orderComment']?.toString(),
      isTraining: j['isTraining'] == true,
      sentAt: DateTime.tryParse((j['sentAt'] ?? '').toString()) ?? DateTime.now(),
      readyAt: j['readyAt'] != null ? DateTime.tryParse('${j['readyAt']}') : null,
      status: (j['status'] ?? 'preparing').toString(),
      items: items,
    );
  }

  void _applyRemoteLanState(
    Map<String, dynamic> data, {
    bool fromCloud = false,
  }) {
    bool changed = false;
    final rev = data['rev'];
    if (rev is num) {
      if (fromCloud) {
        _cloudLiveRev = rev.toInt();
      } else {
        _lanRelayRev = rev.toInt();
      }
    }

    final closedRaw = data['closedOrderIds'];
    if (closedRaw is List) {
      for (final cid in closedRaw) {
        final id = '$cid';
        if (id.isEmpty) continue;
        _lanClosedOrderIds.add(id);
        if (_openOrdersById.remove(id) != null) {
          changed = true;
          if (_activeOrderId == id) _activeOrderId = null;
        }
      }
    }

    final rawOrders = data['openOrders'];
    if (rawOrders is List) {
      for (final raw in rawOrders) {
        if (raw is! Map) continue;
        final ord = _deserializeOrderFromLan(raw.cast<String, dynamic>());
        if (ord == null || ord.items.isEmpty) continue;
        if (_lanClosedOrderIds.contains(ord.id)) continue;
        final existing = _openOrdersById[ord.id];
        // Never overwrite a local active counter draft on this terminal
        if (existing != null &&
            ord.id == _activeOrderId &&
            existing.tableId == null) {
          continue;
        }
        // Avoid overwriting a locally edited active draft that has MORE items
        if (existing == null ||
            ord.items.length > existing.items.length ||
            ord.id != _activeOrderId) {
          _openOrdersById[ord.id] = ord;
          changed = true;
        }
      }
    }

    // Reconcile table statuses from merged _openOrdersById (by tableId OR tableCode)
    final orderByTableId = <String, PosOrder>{};
    final orderByTableCode = <String, PosOrder>{};
    for (final o in _openOrdersById.values) {
      if (o.items.isEmpty) continue;
      if (o.tableId != null && o.tableId!.isNotEmpty) {
        orderByTableId[o.tableId!] = o;
      }
      if (o.tableCode != null && o.tableCode!.trim().isNotEmpty) {
        orderByTableCode[o.tableCode!.trim().toLowerCase()] = o;
      }
    }
    for (var i = 0; i < tables.length; i++) {
      final t = tables[i];
      final activeOrd =
          orderByTableId[t.id] ?? orderByTableCode[t.code.trim().toLowerCase()];
      if (activeOrd != null) {
        if (t.status != TableStatus.occupied || t.activeOrderId != activeOrd.id) {
          tables[i] = t.copyWith(
            status: TableStatus.occupied,
            activeOrderId: activeOrd.id,
            occupiedSince: t.occupiedSince ?? activeOrd.createdAt,
            serverName: activeOrd.serverName ?? activeOrd.staffName,
          );
          changed = true;
        }
      } else if (t.activeOrderId != null &&
          _lanClosedOrderIds.contains(t.activeOrderId)) {
        tables[i] = t.copyWith(
          status: TableStatus.free,
          clearOrder: true,
          clearOccupied: true,
          clearServer: true,
        );
        changed = true;
      }
    }

    final rawKds = data['kdsTickets'];
    if (rawKds is List) {
      const rank = {'pending': 0, 'preparing': 1, 'ready': 2, 'served': 3, 'cancelled': 4};
      for (final raw in rawKds) {
        if (raw is! Map) continue;
        final kt = _deserializeKdsFromLan(raw.cast<String, dynamic>());
        if (kt == null) continue;
        final idx = _kdsTickets.indexWhere((x) => x.id == kt.id);
        if (idx == -1) {
          _kdsTickets.insert(0, kt);
          changed = true;
        } else {
          final curRank = rank[_kdsTickets[idx].status] ?? 1;
          final newRank = rank[kt.status] ?? 1;
          if (newRank > curRank ||
              kt.items.where((i) => i.ready).length >
                  _kdsTickets[idx].items.where((i) => i.ready).length) {
            _kdsTickets[idx] = kt;
            changed = true;
          }
        }
      }
    }

    // ── Full·Tek Offline LAN Ledger Merge (Market + Resto + Trésorerie + 411/401/421) ──
    bool lanPurgeApplied = false;
    if (!fromCloud) {
      final rawTables = data['tables'];
      if (rawTables is List) {
        final isMarket = tenantModule == 'market' ||
            Uri.base.host.toLowerCase().contains('market.');

        // Passe 1 : Collecter tous les pairs et appliquer d'ABORD tout événement de Mise à zéro (Purge Epoch) !
        final peerEnvelopes = <Map<String, dynamic>>[];
        for (final rawT in rawTables) {
          if (rawT is! Map) continue;
          final tid = '${rawT['id'] ?? ''}';
          if (!tid.startsWith('__ft_lan_node_')) continue;
          final pJson = '${rawT['payloadJson'] ?? ''}'.trim();
          if (pJson.isEmpty) continue;
          try {
            final peer = jsonDecode(pJson);
            if (peer is! Map) continue;
            final peerMap = Map<String, dynamic>.from(peer);
            final peerDev = '${peerMap['deviceId'] ?? ''}';
            if (peerDev == lanDeviceId) continue;
            if (_ingestRemotePurgeEvents(peerMap['purgeEvents'],
                pushLanAfter: false)) {
              lanPurgeApplied = true;
              changed = true;
            }
            peerEnvelopes.add(peerMap);
          } catch (_) {}
        }

        // Passe 2 : Fusionner chaque pair en ignorant strictement tout domaine non encore purgé par ce pair !
        for (final peer in peerEnvelopes) {
          try {
            final peerAck = ((peer['appliedPurgeIds'] as List?) ?? const [])
                .map((e) => '$e')
                .toSet();
            final unackedPurges = _purgeEvents
                .where((ev) =>
                    '${ev['id'] ?? ''}'.isNotEmpty &&
                    !peerAck.contains('${ev['id']}'))
                .toList();
            bool hasUnacked(String key) => unackedPurges.any((ev) =>
                ev['options'] is Map && (ev['options'] as Map)[key] == true);
            final blockSales = hasUnacked('purgeSales');
            final blockStock = hasUnacked('zeroStock');
            final blockBackoffice = hasUnacked('purgePurchasesExpenses');
            final blockTreasury = hasUnacked('purgeTreasury');
            final blockPayroll =
                hasUnacked('purgePayroll') || hasUnacked('purgeEmployees');
            final blockAccounting = hasUnacked('purgeAccounting');
            final blockClients =
                hasUnacked('purgeClients') || blockSales || blockTreasury;
            final blockSuppliers = hasUnacked('purgeSuppliers');
            final blockCatalog = hasUnacked('purgeCatalog');

            // 1. Merge Market transactions, stock deltas, counters & offline catalog
            if (isMarket &&
                peer['market'] is Map &&
                !blockSales &&
                !blockStock &&
                !blockBackoffice &&
                !blockCatalog) {
              final mktChanged = market.mergeLanPeerSnapshot(
                Map<String, dynamic>.from(peer['market'] as Map),
                notify: false,
              );
              if (mktChanged) {
                _marketCloudDirty = true;
                changed = true;
              }
              if (_dedupeAndPruneRefundedOrders()) {
                _saveOfflineCatalogCacheFromState();
                changed = true;
              }
            }

            // 2. Merge paid completedOrders (Resto & Market + exact wallet payments)
            final peerCompleted = peer['completedOrders'];
            if (!blockSales &&
                peerCompleted is List &&
                peerCompleted.isNotEmpty) {
              final existingIds = _completedOrders.map((o) => o.id).toSet();
              final existingNums = _completedOrders
                  .map((o) => o.ticketNumber.trim().toUpperCase())
                  .where((s) => s.isNotEmpty)
                  .toSet();
              final refunded = market.voidLogs
                  .where((v) => v.type.toUpperCase() == 'SALE_REFUND')
                  .map((v) => v.refDoc.trim().toUpperCase())
                  .where((s) => s.isNotEmpty)
                  .toSet();
              bool ordAdded = false;
              for (final rawOrd in peerCompleted) {
                if (rawOrd is! Map) continue;
                final ord = _deserializeOrderFromLan(
                    Map<String, dynamic>.from(rawOrd));
                if (ord == null || ord.items.isEmpty) continue;
                final normTk = ord.ticketNumber.trim().toUpperCase();
                if (normTk.isNotEmpty && refunded.contains(normTk)) continue;
                final isNewId = existingIds.add(ord.id);
                final isNewNum = normTk.isEmpty || existingNums.add(normTk);
                if (isNewId && isNewNum) {
                  _completedOrders.add(ord);
                  ordAdded = true;
                }
              }
              final pruned = _dedupeAndPruneRefundedOrders();
              if (ordAdded || pruned) {
                _completedOrders.sort((a, b) =>
                    (b.paidAt ?? b.createdAt)
                        .compareTo(a.paidAt ?? a.createdAt));
                _saveOfflineCatalogCacheFromState();
                changed = true;
              }
            }

            // 3. Merge ERP Financial State (Virements 580, Inventaires, Règlements 411/401, Paie 421)
            if (peer['erp'] is Map &&
                !blockTreasury &&
                !blockPayroll &&
                !blockAccounting) {
              final erpChanged = _applyErpFinancialStateMap(
                peer['erp'] as Map,
                persistLocal: true,
                notify: false,
              );
              if (erpChanged) {
                _erpFinancialDirty = true;
                changed = true;
              }
            }

            // 4. Merge Karni / Client 411 profiles created offline
            final peerClients = peer['karniCustomers'];
            if (!blockClients &&
                peerClients is List &&
                peerClients.isNotEmpty) {
              final existingClientIds =
                  karniCustomers.map((c) => c.id).toSet();
              bool cliAdded = false;
              for (final rawC in peerClients) {
                if (rawC is! Map) continue;
                final kc =
                    KarniCustomer.fromJson(Map<String, dynamic>.from(rawC));
                if (kc.id.isNotEmpty && existingClientIds.add(kc.id)) {
                  karniCustomers.add(kc);
                  cliAdded = true;
                }
              }
              if (cliAdded) {
                _saveKarniCustomers();
                changed = true;
              }
            }

            // 5. Merge Back-Office Ledgers (Fournisseurs, Achats/Entrées Stock, Factures/Devis/BL/Avoirs, Dépenses)
            if (peer['backoffice'] is Map) {
              final bo = peer['backoffice'] as Map;
              bool boChanged = false;
              final rawSup = bo['suppliers'];
              if (!blockSuppliers && rawSup is List && rawSup.isNotEmpty) {
                final existingSup = restoSuppliers
                    .map((s) => s.name.trim().toLowerCase())
                    .toSet();
                for (final r in rawSup.whereType<Map>()) {
                  final s =
                      RestoSupplier.fromJson(Map<String, dynamic>.from(r));
                  if (s.name.trim().isNotEmpty &&
                      existingSup.add(s.name.trim().toLowerCase())) {
                    restoSuppliers.add(s);
                    boChanged = true;
                  }
                }
                if (boChanged) _saveRestoSuppliers();
              }
              if (!blockBackoffice) {
                final rawPur = bo['purchases'];
                if (rawPur is List && rawPur.isNotEmpty) {
                  if (_mergeRestoPurchases(rawPur
                      .whereType<Map>()
                      .map((r) =>
                          RestoPurchase.fromJson(Map<String, dynamic>.from(r)))
                      .toList())) {
                    boChanged = true;
                  }
                }
                final rawExp = bo['expenses'];
                if (rawExp is List && rawExp.isNotEmpty) {
                  if (_mergeRestoExpenses(rawExp
                      .whereType<Map>()
                      .map((r) =>
                          RestoExpense.fromJson(Map<String, dynamic>.from(r)))
                      .toList())) {
                    boChanged = true;
                  }
                }
                final rawInv = bo['invoices'];
                if (rawInv is List && rawInv.isNotEmpty) {
                  if (_mergeRestoInvoices(rawInv
                      .whereType<Map>()
                      .map((r) => RestoB2bInvoice.fromJson(
                          Map<String, dynamic>.from(r)))
                      .toList())) {
                    boChanged = true;
                  }
                }
                final rawInvMap = bo['invoicedTicketsByOrderId'];
                if (rawInvMap is Map) {
                  for (final entry in rawInvMap.entries) {
                    final k = '${entry.key}';
                    final v = '${entry.value}';
                    if (k.isNotEmpty &&
                        v.isNotEmpty &&
                        invoicedTicketsByOrderId[k] != v) {
                      invoicedTicketsByOrderId[k] = v;
                      boChanged = true;
                    }
                  }
                }
              }
              if (boChanged) {
                _saveBackOfficeLedgers();
                changed = true;
              }
            }

            // 6. Merge Resto Stock Ingrédients (niveaux de stock & PMP)
            final rawIngStock = peer['ingredientsStock'];
            if (!blockStock && rawIngStock is List && rawIngStock.isNotEmpty) {
              for (final r in rawIngStock.whereType<Map>()) {
                final id = '${r['id'] ?? ''}';
                final iIdx = ingredients.indexWhere((g) => g.id == id);
                if (iIdx != -1) {
                  final cur = ingredients[iIdx];
                  final peerQty = ((r['currentStock'] ?? cur.currentStock) as num)
                      .toDouble();
                  final peerCost =
                      ((r['pmpCostMru'] ?? cur.pmpCostMru) as num).toDouble();
                  if ((peerQty - cur.currentStock).abs() > 0.001 ||
                      (peerCost - cur.pmpCostMru).abs() > 0.01) {
                    ingredients[iIdx] = cur.copyWith(
                      currentStock: peerQty,
                      pmpCostMru: peerCost,
                    );
                    changed = true;
                  }
                }
              }
            }

            // 7. Passerelle Cloud Maître (PC2/PC3 hors-ligne -> LAN -> PC1 Maître -> Cloud -> ACK vert vers PC2/PC3)
            final peerSyncedIds = peer['syncedQueueIds'];
            if (peerSyncedIds is List && peerSyncedIds.isNotEmpty) {
              final ackSet = peerSyncedIds.map((e) => '$e').toSet();
              final nowAck = DateTime.now();
              bool ackApplied = false;
              for (int qi = 0; qi < _syncQueue.length; qi++) {
                if (_syncQueue[qi].status == 'pending' &&
                    ackSet.contains(_syncQueue[qi].id)) {
                  _syncQueue[qi] = _syncQueue[qi].copyWith(
                    status: 'synced',
                    syncedAt: nowAck,
                  );
                  ackApplied = true;
                }
              }
              if (ackApplied) {
                _saveToStorage();
                changed = true;
              }
            }

            final isLanMasterHost = _cleanLanRelayBase.contains('127.0.0.1') ||
                _cleanLanRelayBase.contains('localhost');
            final canRelayToCloud = (isLanMasterHost || cloudConnected) &&
                cloudJwtToken != null &&
                cloudJwtToken!.isNotEmpty &&
                !accountOffline;
            final peerPending = peer['pendingSyncItems'];
            if (!blockSales &&
                canRelayToCloud &&
                peerPending is List &&
                peerPending.isNotEmpty) {
              final knownIds = _syncQueue.map((q) => q.id).toSet();
              bool importedPending = false;
              for (final rawQ in peerPending.whereType<Map>()) {
                final qid = '${rawQ['id'] ?? ''}'.trim();
                final qType = '${rawQ['entityType'] ?? ''}'.trim();
                if (qid.isEmpty || qType.isEmpty || !knownIds.add(qid)) {
                  continue;
                }
                final rawPayload = rawQ['payload'];
                final payloadMap = rawPayload is Map
                    ? Map<String, dynamic>.from(rawPayload)
                    : <String, dynamic>{};
                final rawSummary = '${rawQ['summary'] ?? qid}';
                final relaySummary = rawSummary.contains('LAN')
                    ? rawSummary
                    : '$rawSummary · via LAN';
                _syncQueue.insert(
                  0,
                  SyncQueueItem(
                    id: qid,
                    entityType: qType,
                    summary: relaySummary,
                    payload: payloadMap,
                    status: 'pending',
                    createdAt: DateTime.tryParse('${rawQ['createdAt'] ?? ''}') ??
                        DateTime.now(),
                  ),
                );
                importedPending = true;
              }
              if (importedPending) {
                _saveToStorage();
                changed = true;
                Future.microtask(() => syncPendingToCloud());
              }
            }
          } catch (_) {}
        }
      }
    }

    if (!fromCloud) {
      lanRelayConnected = true;
      lanRelayLastSyncAt = DateTime.now();
      lanRelayLastError = null;
      if (lanPurgeApplied) {
        unawaited(pushLanRelayState());
      }
    }
    if (changed) notifyListeners();
  }

  /// Synchronisation temps réel Cloud (Online) : pousse tables occupées, commandes ouvertes & KDS
  /// vers `POST /api/pos/live-state` afin que PC Caisse, Téléphones Serveurs et KDS partagent tout en direct.
  Future<bool> pushCloudLiveState({
    List<String> newlyClosedOrderIds = const [],
  }) async {
    for (final cid in newlyClosedOrderIds) {
      if (cid.isNotEmpty) _lanClosedOrderIds.add(cid);
    }
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return false;
    }
    try {
      final openPayload = _openOrdersById.values
          .where((o) => o.items.isNotEmpty && !_lanClosedOrderIds.contains(o.id))
          .map(_serializeOrderForLan)
          .toList();
      final tablesPayload = tables
          .map((t) => {
                'id': t.id,
                'code': t.code,
                'status': t.status.name,
                'activeOrderId': t.activeOrderId,
                'serverName': t.serverName,
              })
          .toList();
      final kdsPayload = _kdsTickets.take(80).map(_serializeKdsForLan).toList();
      final resp = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/live-state',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $cloudJwtToken',
        },
        body: jsonEncode({
          'deviceId': lanDeviceId,
          'deviceName': posTerminalName,
          'openOrders': openPayload,
          'tables': tablesPayload,
          'kdsTickets': kdsPayload,
          'closedOrderIds': _lanClosedOrderIds.toList(),
        }),
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        if (data['ok'] == true) {
          _applyRemoteLanState(data, fromCloud: true);
          return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Récupère en temps réel les tables ouvertes, commandes en cours et KDS depuis le Cloud (`GET /api/pos/live-state`).
  Future<bool> pullCloudLiveState() async {
    if (_cloudLiveInFlight ||
        cloudJwtToken == null ||
        cloudJwtToken!.isEmpty ||
        accountOffline) {
      return false;
    }
    _cloudLiveInFlight = true;
    try {
      final resp = await _httpRequest(
        'GET',
        '$apiBaseUrl/api/pos/live-state?since=$_cloudLiveRev',
        headers: {
          'Authorization': 'Bearer $cloudJwtToken',
          'Accept': 'application/json',
        },
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        if (data['ok'] == true) {
          if (data['unchanged'] == true) return true;
          _applyRemoteLanState(data, fromCloud: true);
          return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      _cloudLiveInFlight = false;
    }
  }

  /// Appel HTTP vers le Relais LAN avec passerelle automatique via le Print Bridge local (`127.0.0.1:19100/lan/proxy`)
  /// lorsque le navigateur HTTPS (`https://market.full-tek.com`) bloque l'accès direct HTTP vers l'IP LAN du PC Maître.
  Future<HttpBridgeResponse> _lanHttpRequest(
    String method,
    String url, {
    Map<String, String>? headers,
    String? body,
  }) async {
    final isRemoteLan =
        !url.contains('127.0.0.1') && !url.contains('localhost');
    // Sur HTTPS (market.full-tek.com / app.full-tek.com), le navigateur bloque
    // toute requête directe vers une IP HTTP LAN (Mixed Content) : passer en priorité
    // par le Bridge local 127.0.0.1:19100/lan/proxy !
    if (isRemoteLan && Uri.base.scheme == 'https') {
      try {
        final proxied = await _httpRequest(
          'POST',
          'http://127.0.0.1:19100/lan/proxy',
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'method': method,
            'url': url,
            if (body != null) 'body': body,
          }),
        );
        if (proxied.statusCode != 0 && proxied.statusCode != 404) {
          return proxied;
        }
      } catch (_) {}
    }
    try {
      final direct =
          await _httpRequest(method, url, headers: headers, body: body);
      if (direct.statusCode != 0) return direct;
    } catch (_) {}
    if (isRemoteLan) {
      try {
        final proxied = await _httpRequest(
          'POST',
          'http://127.0.0.1:19100/lan/proxy',
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'method': method,
            'url': url,
            if (body != null) 'body': body,
          }),
        );
        if (proxied.statusCode != 0 && proxied.statusCode != 404) {
          return proxied;
        }
      } catch (_) {}
    }
    return const HttpBridgeResponse(0, '');
  }

  /// Pousse les commandes ouvertes, tables, KDS + ventes clôturées, Market (ventes/stock/catalogue) & Trésorerie vers le Relais LAN local.
  Future<bool> pushLanRelayState({
    List<String> newlyClosedOrderIds = const [],
  }) async {
    if (!lanRelayEnabled || _cleanLanRelayBase.isEmpty) return false;
    for (final cid in newlyClosedOrderIds) {
      if (cid.isNotEmpty) _lanClosedOrderIds.add(cid);
    }
    try {
      final isMarket = tenantModule == 'market' ||
          Uri.base.host.toLowerCase().contains('market.');
      final openPayload = _openOrdersById.values
          .where((o) => o.items.isNotEmpty && !_lanClosedOrderIds.contains(o.id))
          .map(_serializeOrderForLan)
          .toList();
      final nodeEnvelope = <String, dynamic>{
        'deviceId': lanDeviceId,
        'terminalCode': isMarket ? market.activeTerminal.code : posTerminalName,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
        'purgeEvents': _purgeEvents.take(30).toList(),
        'appliedPurgeIds': _appliedPurgeIds.toList(),
        if (isMarket)
          'market': {
            'catalogUpdatedAtMs': market.catalogUpdatedAtMs,
            'deletedTaxonomyIds': market.deletedTaxonomyIds.toList(),
            'deletedBrandIds': market.deletedBrandIds.toList(),
            'deletedArticleIds': market.deletedArticleIds.toList(),
            'deletedPromoIds': market.deletedPromoIds.toList(),
            'saleRecords':
                market.saleRecords.take(400).map((e) => e.toJson()).toList(),
            'movements':
                market.movements.take(250).map((e) => e.toJson()).toList(),
            'receipts':
                market.receipts.take(100).map((e) => e.toJson()).toList(),
            'lots': market.lots.take(200).map((e) => e.toJson()).toList(),
            'inventorySessions': market.inventorySessions
                .take(50)
                .map((e) => e.toJson())
                .toList(),
            'draftOrders':
                market.draftOrders.take(100).map((e) => e.toJson()).toList(),
            'parkedTickets':
                market.parkedTickets.take(50).map((e) => e.toJson()).toList(),
            'voidLogs':
                market.voidLogs.take(100).map((e) => e.toJson()).toList(),
            'terminals': market.terminals.map((e) => e.toJson()).toList(),
            // Pour les catalogues massifs (> 2 000 articles, ex. 15 000–150 000),
            // on n'embarque pas tout le catalogue dans chaque ping LAN 3s/15s,
            // MAIS on envoie les derniers articles modifiés individuellement (`updatedArticles` ≤ 100)
            // pour propager instantanément tout changement de code-barres, prix, désignation ou PLU en LAN !
            if (market.articles.length <= 2000)
              'articles': market.articles.map((e) => e.toJson()).toList(),
            if (market.recentLanEditedArticleIds.isNotEmpty)
              'updatedArticles': market.articles
                  .where((a) => market.recentLanEditedArticleIds.contains(a.id))
                  .take(100)
                  .map((e) => e.toJson())
                  .toList(),
            'taxonomy': market.taxonomy.map((e) => e.toJson()).toList(),
            'brands': market.brands.map((e) => e.toJson()).toList(),
            'promotions': market.promotions.map((e) => e.toJson()).toList(),
          },
        'completedOrders': _completedOrders
            .where((o) => !o.isTraining)
            .take(180)
            .map(_serializeOrderForLan)
            .toList(),
        'erp': {
          'treasuryMovements':
              treasuryMovements.take(150).map((m) => m.toJson()).toList(),
          'thirdPartySettlements':
              thirdPartySettlements.take(150).map((s) => s.toJson()).toList(),
          'payrollEmployees':
              payrollEmployees.map((e) => e.toJson()).toList(),
          'payrollTransactions':
              payrollTransactions.take(150).map((p) => p.toJson()).toList(),
          'deliveryDrivers':
              deliveryDrivers.map((d) => d.toJson()).toList(),
          'capitalSocialMru': capitalSocialMru,
          if (capitalSocialUpdatedAt != null)
            'capitalSocialUpdatedAt': capitalSocialUpdatedAt,
          'fixedAssets': fixedAssets,
          'customAssetCategories': customAssetCategories,
          'waiterOrdersRequireCashierApproval':
              waiterOrdersRequireCashierApproval,
          if (waiterApprovalUpdatedAt != null)
            'waiterApprovalUpdatedAt': waiterApprovalUpdatedAt,
          if (_lastZClosedAt != null)
            'lastZClosedAt': _lastZClosedAt!.toIso8601String(),
          if (_closedOrderIdsInZ.isNotEmpty)
            'closedOrderIdsInZ': _closedOrderIdsInZ.take(500).toList(),
          if (_closingsZ.isNotEmpty)
            'closingsZ': _closingsZ.take(60).map((z) => z.toSyncJson()).toList(),
        },
        'backoffice': {
          'suppliers': restoSuppliers.map((s) => s.toJson()).toList(),
          'purchases':
              restoPurchases.take(150).map((p) => p.toJson()).toList(),
          'expenses': restoExpenses.take(150).map((e) => e.toJson()).toList(),
          'invoices': restoInvoices.take(150).map((i) => i.toJson()).toList(),
          'invoicedTicketsByOrderId': invoicedTicketsByOrderId,
        },
        if (!isMarket)
          'ingredientsStock': ingredients
              .map((g) => {
                    'id': g.id,
                    'currentStock': g.currentStock,
                    'pmpCostMru': g.pmpCostMru,
                  })
              .toList(),
        'karniCustomers': karniCustomers.map((c) => c.toJson()).toList(),
        'pendingSyncItems': _syncQueue
            .where((q) => q.status == 'pending')
            .take(80)
            .map((q) => {
                  'id': q.id,
                  'entityType': q.entityType,
                  'summary': q.summary,
                  'payload': q.payload,
                  'createdAt': q.createdAt.toIso8601String(),
                })
            .toList(),
        'syncedQueueIds': _syncQueue
            .where((q) => q.status == 'synced')
            .take(300)
            .map((q) => q.id)
            .toList(),
      };
      final tablesPayload = [
        ...tables.map((t) => <String, dynamic>{
              'id': t.id,
              'code': t.code,
              'status': t.status.name,
              'activeOrderId': t.activeOrderId,
              'serverName': t.serverName,
            }),
        <String, dynamic>{
          'id': '__ft_lan_node_$lanDeviceId',
          'kind': 'FT_LAN_LEDGER_V1',
          'payloadJson': jsonEncode(nodeEnvelope),
        },
      ];
      final kdsPayload = _kdsTickets.take(80).map(_serializeKdsForLan).toList();
      final resp = await _lanHttpRequest(
        'POST',
        '$_cleanLanRelayBase/lan/push',
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'tenantCode': tenantCode,
          'deviceId': lanDeviceId,
          'deviceName': posTerminalName,
          'openOrders': openPayload,
          'tables': tablesPayload,
          'kdsTickets': kdsPayload,
          'closedOrderIds': _lanClosedOrderIds.toList(),
        }),
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        if (data['ok'] == true) {
          _lanConsecutiveFailures = 0;
          _applyRemoteLanState(data);
          return true;
        }
      }
      _lanConsecutiveFailures++;
      if (_lanConsecutiveFailures >= 3) {
        lanRelayConnected = false;
        lanRelayLastError = 'Push LAN HTTP ${resp.statusCode}';
        notifyListeners();
      }
      return false;
    } catch (_) {
      _lanConsecutiveFailures++;
      if (_lanConsecutiveFailures >= 3) {
        lanRelayConnected = false;
        lanRelayLastError = 'Relais LAN hors ligne';
        notifyListeners();
      }
      return false;
    }
  }

  /// Récupère les nouvelles commandes / tables / KDS depuis le Relais LAN local.
  Future<bool> pullLanRelayState() async {
    if (!lanRelayEnabled || _cleanLanRelayBase.isEmpty || _lanSyncInFlight) {
      return false;
    }
    _lanSyncInFlight = true;
    try {
      final resp = await _lanHttpRequest(
        'GET',
        '$_cleanLanRelayBase/lan/state?tenant=${Uri.encodeComponent(tenantCode)}&since=$_lanRelayRev',
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        if (data['ok'] == true) {
          _lanConsecutiveFailures = 0;
          if (data['unchanged'] == true) {
            final wasDisconnected = !lanRelayConnected;
            lanRelayConnected = true;
            lanRelayLastSyncAt = DateTime.now();
            lanRelayLastError = null;
            if (wasDisconnected) notifyListeners();
            return true;
          }
          _applyRemoteLanState(data);
          return true;
        }
      }
      _lanConsecutiveFailures++;
      if (lanRelayConnected && _lanConsecutiveFailures >= 3) {
        lanRelayConnected = false;
        lanRelayLastError = 'Pull LAN HTTP ${resp.statusCode}';
        notifyListeners();
      }
      return false;
    } catch (_) {
      _lanConsecutiveFailures++;
      if (lanRelayConnected && _lanConsecutiveFailures >= 3) {
        lanRelayConnected = false;
        lanRelayLastError = 'Relais LAN hors ligne';
        notifyListeners();
      }
      return false;
    } finally {
      _lanSyncInFlight = false;
    }
  }

  // =========================================================================
  // 🔔 NOTIFICATIONS SUPER-ADMIN -> PROPRIÉTAIRE (CAISSE & BACK-OFFICE)
  // =========================================================================

  bool get isCurrentStaffOwnerOrManager {
    final role = _currentStaff?.role;
    return role == PosRole.owner ||
        role == PosRole.adminSite ||
        role == PosRole.manager;
  }

  // =========================================================================
  // 🔒 SÉCURITÉ ZERO-TRUST — PARC D'APPAREILS AUTORISÉS (MAC / HWID / DEVICE ID)
  // =========================================================================

  String localBridgeHwid = localStorageRead('fulltek_hw_hwid_v1') ?? '';
  String localBridgeMac = localStorageRead('fulltek_hw_mac_v1') ?? '';
  String localBridgeMachineName = localStorageRead('fulltek_hw_name_v1') ?? '';
  bool deviceLockEnabled = false;
  int maxAuthorizedDevices = 15;
  List<Map<String, dynamic>> authorizedDevices = [];
  bool isLoadingAuthorizedDevices = false;

  Map<String, String> _securityHeaders({bool withAuth = true}) => {
        'Content-Type': 'application/json',
        if (withAuth && cloudJwtToken != null && cloudJwtToken!.isNotEmpty)
          'Authorization': 'Bearer $cloudJwtToken',
        'X-FullTek-Device-Id': sessionDeviceId,
        if (localBridgeHwid.isNotEmpty) 'X-FullTek-Hwid': localBridgeHwid,
        if (localBridgeMac.isNotEmpty) 'X-FullTek-Mac': localBridgeMac,
        'X-FullTek-Device-Name': localBridgeMachineName.isNotEmpty
            ? localBridgeMachineName
            : posTerminalName,
      };

  String _extractJsonError(String body) {
    try {
      final d = jsonDecode(body);
      if (d is Map) {
        final msg = '${d['error'] ?? d['message'] ?? ''}'.trim();
        if (msg.isNotEmpty) return msg;
      }
    } catch (_) {}
    return '';
  }

  Future<void> fetchAuthorizedDevices() async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return;
    }
    isLoadingAuthorizedDevices = true;
    notifyListeners();
    try {
      final res = await _httpRequest(
        'GET',
        '$apiBaseUrl/api/pos/security/devices',
        headers: _securityHeaders(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        deviceLockEnabled = data['deviceLockEnabled'] == true;
        maxAuthorizedDevices =
            ((data['maxAuthorizedDevices'] ?? 15) as num).toInt();
        authorizedDevices = ((data['devices'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
    } catch (_) {
    } finally {
      isLoadingAuthorizedDevices = false;
      notifyListeners();
    }
  }

  Future<String?> setDeviceLockEnabled(bool enabled) async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return 'Connexion Cloud requise pour modifier le verrouillage du parc.';
    }
    try {
      final res = await _httpRequest(
        'PUT',
        '$apiBaseUrl/api/pos/security/settings',
        headers: _securityHeaders(),
        body: jsonEncode({
          'deviceLockEnabled': enabled,
          'currentDeviceLabel': localBridgeMachineName.isNotEmpty
              ? '$localBridgeMachineName ($posTerminalName)'
              : posTerminalName,
        }),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        deviceLockEnabled = enabled;
        await fetchAuthorizedDevices();
        return null;
      }
      final err = _extractJsonError(res.body);
      return err.isNotEmpty ? err : 'Erreur HTTP ${res.statusCode}';
    } catch (_) {
      return 'Serveur Cloud injoignable.';
    }
  }

  Future<String?> addManualAuthorizedDevice({
    required String label,
    String macAddress = '',
    String hwid = '',
  }) async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return 'Connexion Cloud requise.';
    }
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/security/devices',
        headers: _securityHeaders(),
        body: jsonEncode({
          'label': label.trim(),
          'macAddress': macAddress.trim(),
          'hwid': hwid.trim(),
        }),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await fetchAuthorizedDevices();
        return null;
      }
      final err = _extractJsonError(res.body);
      return err.isNotEmpty ? err : 'Erreur HTTP ${res.statusCode}';
    } catch (_) {
      return 'Serveur Cloud injoignable.';
    }
  }

  Future<String?> approveAuthorizedDevice(int id) async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return 'Connexion Cloud requise.';
    }
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/security/devices/$id/approve',
        headers: _securityHeaders(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await fetchAuthorizedDevices();
        return null;
      }
      final err = _extractJsonError(res.body);
      return err.isNotEmpty ? err : 'Erreur HTTP ${res.statusCode}';
    } catch (_) {
      return 'Serveur Cloud injoignable.';
    }
  }

  Future<String?> revokeAuthorizedDevice(int id) async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return 'Connexion Cloud requise.';
    }
    try {
      final res = await _httpRequest(
        'POST',
        '$apiBaseUrl/api/pos/security/devices/$id/revoke',
        headers: _securityHeaders(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await fetchAuthorizedDevices();
        return null;
      }
      final err = _extractJsonError(res.body);
      return err.isNotEmpty ? err : 'Erreur HTTP ${res.statusCode}';
    } catch (_) {
      return 'Serveur Cloud injoignable.';
    }
  }

  Future<String?> deleteAuthorizedDevice(int id) async {
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) {
      return 'Connexion Cloud requise.';
    }
    try {
      final res = await _httpRequest(
        'DELETE',
        '$apiBaseUrl/api/pos/security/devices/$id',
        headers: _securityHeaders(),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        await fetchAuthorizedDevices();
        return null;
      }
      final err = _extractJsonError(res.body);
      return err.isNotEmpty ? err : 'Erreur HTTP ${res.statusCode}';
    } catch (_) {
      return 'Serveur Cloud injoignable.';
    }
  }

  List<Map<String, dynamic>> get visibleOwnerNotifications {
    final isMgr = isCurrentStaffOwnerOrManager;
    return ownerNotifications.where((n) {
      final aud = '${n['targetAudience'] ?? 'owner'}';
      return aud == 'all' || isMgr;
    }).toList(growable: false);
  }

  bool isOwnerNotificationRead(Map<String, dynamic> n) {
    final id = '${n['id'] ?? ''}';
    return n['isRead'] == true || _readNotificationIds.contains(id);
  }

  int get unreadOwnerNotificationsCount =>
      visibleOwnerNotifications.where((n) => !isOwnerNotificationRead(n)).length;

  Map<String, dynamic>? get topUnreadOwnerNotification {
    final unread =
        visibleOwnerNotifications.where((n) => !isOwnerNotificationRead(n)).toList();
    if (unread.isEmpty) return null;
    const prio = {'urgent': 3, 'warning': 2, 'success': 1, 'info': 0};
    unread.sort((a, b) =>
        (prio['${b['severity'] ?? 'info'}'] ?? 0)
            .compareTo(prio['${a['severity'] ?? 'info'}'] ?? 0));
    return unread.first;
  }

  Future<void> fetchOwnerNotifications() async {
    if (_fetchingNotifications) return;
    if (cloudJwtToken == null || cloudJwtToken!.isEmpty || accountOffline) return;
    _fetchingNotifications = true;
    try {
      final resp = await _httpRequest(
        'GET',
        '$apiBaseUrl/api/pos/notifications',
        headers: {
          'Authorization': 'Bearer $cloudJwtToken',
          'Accept': 'application/json',
        },
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data is Map && data['notifications'] is List) {
          ownerNotifications = (data['notifications'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
          notifyListeners();
        }
      }
    } catch (_) {
      // Offline-safe: keep previously fetched notifications
    } finally {
      _fetchingNotifications = false;
    }
  }

  Future<void> markOwnerNotificationRead(String id) async {
    if (id.isEmpty) return;
    _readNotificationIds.add(id);
    for (var i = 0; i < ownerNotifications.length; i++) {
      if ('${ownerNotifications[i]['id']}' == id) {
        ownerNotifications[i] = {
          ...ownerNotifications[i],
          'isRead': true,
        };
      }
    }
    notifyListeners();
    if (cloudJwtToken != null &&
        cloudJwtToken!.isNotEmpty &&
        !accountOffline &&
        RegExp(r'^\d+$').hasMatch(id)) {
      try {
        await _httpRequest(
          'POST',
          '$apiBaseUrl/api/pos/notifications/$id/read',
          headers: {
            'Authorization': 'Bearer $cloudJwtToken',
            'Content-Type': 'application/json',
          },
          body: '{}',
        );
      } catch (_) {}
    }
  }

  Future<void> markAllOwnerNotificationsRead() async {
    final ids = visibleOwnerNotifications
        .where((n) => !isOwnerNotificationRead(n))
        .map((n) => '${n['id'] ?? ''}')
        .where((id) => id.isNotEmpty)
        .toList();
    for (final id in ids) {
      await markOwnerNotificationRead(id);
    }
  }

  @override
  void dispose() {
    _sessionHeartbeatTimer?.cancel();
    _marketCloudPushDebounce?.cancel();
    _lanLedgerPushDebounce?.cancel();
    _stopLanRelayPolling();
    _livePushDebounceTimer?.cancel();
    _cloudAutoSyncTimer?.cancel();
    _cloudLivePollTimer?.cancel();
    super.dispose();
  }
}
