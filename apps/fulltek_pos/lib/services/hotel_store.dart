import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/hotel_models.dart';
import '../state/pos_store.dart';
import 'http_bridge.dart';
import 'local_storage.dart';
import 'shared_doc_service.dart';

/// Offline-First + Cloud-Synced PMS Store for Full·Tek Hotel.
/// Shared across HotelPmsView, CheckoutDialog (POS Room Charge),
/// ParkingKidsView (Room Charge), and Night Audit.
class HotelStore extends ChangeNotifier {
  static final Map<String, HotelStore> _instances = {};

  static HotelStore forTenant(String tenantCode, {String? jwtToken}) {
    final key = tenantCode.trim().isEmpty ? 'default' : tenantCode.trim();
    final existing = _instances[key];
    if (existing != null) {
      if (jwtToken != null && jwtToken.isNotEmpty) {
        existing._jwtToken = jwtToken;
      }
      return existing;
    }
    final created = HotelStore._(key, jwtToken: jwtToken);
    _instances[key] = created;
    return created;
  }

  static HotelStore forStore(PosStore store) => forTenant(
        store.tenantCode,
        jwtToken: store.cloudJwtToken,
      );

  final String tenantCode;
  String? _jwtToken;

  List<HotelRoomType> roomTypes = [];
  List<HotelRoom> rooms = [];
  List<HotelRatePlan> ratePlans = [];
  List<HotelReservation> reservations = [];
  List<HotelGroupBlock> groupBlocks = [];
  List<HotelNightAuditRecord> nightAudits = [];
  double cityTaxPerNightMru = 0;
  String businessDate = _todayYmd();
  int _resCounter = 1;
  int _groupCounter = 1;
  bool _cloudHydrated = false;

  HotelStore._(this.tenantCode, {String? jwtToken}) : _jwtToken = jwtToken {
    _loadLocal();
    if (roomTypes.isEmpty && rooms.isEmpty) {
      _seedDefaultHotelSetup();
    }
  }

  String get _storageKey => 'fulltek_hotel_pms_v1_$tenantCode';

  static String _todayYmd([DateTime? d]) {
    final dt = (d ?? DateTime.now()).toLocal();
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  String fmtYmd(DateTime d) => _todayYmd(d);

  void _seedDefaultHotelSetup() {
    roomTypes = [
      const HotelRoomType(
        id: 'RT-STD',
        name: 'Chambre Standard',
        capacityAdults: 2,
        capacityChildren: 1,
        baseRateMru: 15000,
        weekendRateMru: 17000,
        colorValue: 0xFF0D9488,
      ),
      const HotelRoomType(
        id: 'RT-DLX',
        name: 'Chambre Deluxe',
        capacityAdults: 2,
        capacityChildren: 2,
        baseRateMru: 22000,
        weekendRateMru: 25000,
        colorValue: 0xFF2563EB,
      ),
      const HotelRoomType(
        id: 'RT-SUI',
        name: 'Suite VIP',
        capacityAdults: 4,
        capacityChildren: 2,
        baseRateMru: 38000,
        weekendRateMru: 42000,
        colorValue: 0xFF7C3AED,
      ),
    ];
    rooms = [
      const HotelRoom(id: 'RM-101', number: '101', floor: '1er Étage', roomTypeId: 'RT-STD'),
      const HotelRoom(id: 'RM-102', number: '102', floor: '1er Étage', roomTypeId: 'RT-STD'),
      const HotelRoom(id: 'RM-103', number: '103', floor: '1er Étage', roomTypeId: 'RT-STD'),
      const HotelRoom(id: 'RM-104', number: '104', floor: '1er Étage', roomTypeId: 'RT-STD', housekeepingStatus: 'SALE'),
      const HotelRoom(id: 'RM-201', number: '201', floor: '2e Étage', roomTypeId: 'RT-DLX'),
      const HotelRoom(id: 'RM-202', number: '202', floor: '2e Étage', roomTypeId: 'RT-DLX'),
      const HotelRoom(id: 'RM-203', number: '203', floor: '2e Étage', roomTypeId: 'RT-DLX'),
      const HotelRoom(id: 'RM-301', number: '301', floor: '3e Étage', roomTypeId: 'RT-SUI'),
    ];
    ratePlans = [
      const HotelRatePlan(code: 'RO', name: 'Chambre Seule (RO)', supplementPerNightMru: 0),
      const HotelRatePlan(code: 'BB', name: 'Petit-Déjeuner inclus (BB)', supplementPerNightMru: 1500),
      const HotelRatePlan(code: 'HB', name: 'Demi-Pension (HB)', supplementPerNightMru: 4500),
      const HotelRatePlan(code: 'FB', name: 'Pension Complète (FB)', supplementPerNightMru: 7500),
      const HotelRatePlan(code: 'CORP', name: 'Tarif Entreprise / ONG', supplementPerNightMru: 0),
    ];

    final now = DateTime.now();
    final today = _todayYmd(now);
    final plus2 = _todayYmd(now.add(const Duration(days: 2)));
    final plus3 = _todayYmd(now.add(const Duration(days: 3)));
    final plus1 = _todayYmd(now.add(const Duration(days: 1)));

    reservations = [
      HotelReservation(
        id: 'RES-DEMO-1',
        code: 'RES-0001',
        guestName: 'M. Ahmed Ould Salem',
        guestPhone: '36322225',
        idNumber: 'NNI-1988041200',
        nationality: 'Mauritanie',
        companyName: 'SNIM Corporate',
        roomId: 'RM-201',
        ratePlanCode: 'BB',
        checkInDate: today,
        checkOutDate: plus2,
        adults: 1,
        nightlyRateMru: 23500,
        status: 'IN_HOUSE',
        autoRouteExtrasToFolioB: true,
        depositMru: 20000,
        folioLines: [
          HotelFolioLine(
            id: 'FL-1',
            date: today,
            folioCode: 'A',
            kind: 'NIGHT',
            label: 'Nuitée Ch. 201 (BB) · $today',
            amountMru: 23500,
          ),
          HotelFolioLine(
            id: 'FL-2',
            date: today,
            folioCode: 'A',
            kind: 'DEPOSIT',
            label: 'Arrhes / Acompte Réservation (4191)',
            amountMru: 20000,
            payMethod: 'Bankily',
          ),
        ],
      ),
      HotelReservation(
        id: 'RES-DEMO-2',
        code: 'RES-0002',
        guestName: 'Mme Mariem Mint Sidi',
        guestPhone: '46112233',
        nationality: 'Mauritanie',
        roomId: 'RM-301',
        ratePlanCode: 'HB',
        checkInDate: plus1,
        checkOutDate: plus3,
        adults: 2,
        nightlyRateMru: 42500,
        status: 'CONFIRMED',
      ),
    ];
    _resCounter = 3;
    businessDate = today;
    _saveLocal();
  }

  void _loadLocal() {
    final raw = localStorageRead(_storageKey);
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return;
      _applyStateMap(Map<String, dynamic>.from(m));
    } catch (_) {}
  }

  void _applyStateMap(Map<String, dynamic> m) {
    final rt = (m['roomTypes'] as List?) ?? const [];
    if (rt.isNotEmpty) {
      roomTypes = rt
          .whereType<Map>()
          .map((e) => HotelRoomType.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    final rm = (m['rooms'] as List?) ?? const [];
    if (rm.isNotEmpty) {
      rooms = rm
          .whereType<Map>()
          .map((e) => HotelRoom.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    final rp = (m['ratePlans'] as List?) ?? const [];
    if (rp.isNotEmpty) {
      ratePlans = rp
          .whereType<Map>()
          .map((e) => HotelRatePlan.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    final rs = (m['reservations'] as List?) ?? const [];
    reservations = rs
        .whereType<Map>()
        .map((e) => HotelReservation.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final gb = (m['groupBlocks'] as List?) ?? const [];
    groupBlocks = gb
        .whereType<Map>()
        .map((e) => HotelGroupBlock.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final na = (m['nightAudits'] as List?) ?? const [];
    nightAudits = na
        .whereType<Map>()
        .map((e) => HotelNightAuditRecord.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    cityTaxPerNightMru = (m['cityTaxPerNightMru'] as num?)?.toDouble() ?? 0;
    if (m['businessDate'] is String && (m['businessDate'] as String).isNotEmpty) {
      businessDate = m['businessDate'] as String;
    }
    _resCounter = (m['resCounter'] as num?)?.toInt() ?? (reservations.length + 1);
    _groupCounter =
        (m['groupCounter'] as num?)?.toInt() ?? (groupBlocks.length + 1);
  }

  Map<String, dynamic> _toStateMap() => {
        'roomTypes': roomTypes.map((e) => e.toJson()).toList(),
        'rooms': rooms.map((e) => e.toJson()).toList(),
        'ratePlans': ratePlans.map((e) => e.toJson()).toList(),
        'reservations': reservations.map((e) => e.toJson()).toList(),
        'groupBlocks': groupBlocks.map((e) => e.toJson()).toList(),
        'nightAudits': nightAudits.take(90).map((e) => e.toJson()).toList(),
        'cityTaxPerNightMru': cityTaxPerNightMru,
        'businessDate': businessDate,
        'resCounter': _resCounter,
        'groupCounter': _groupCounter,
      };

  void _saveLocal() {
    localStorageWrite(_storageKey, jsonEncode(_toStateMap()));
  }

  void _persist() {
    _saveLocal();
    notifyListeners();
    _pushCloudState();
  }

  Future<void> syncFromCloudIfNeeded() async {
    if (_cloudHydrated || _jwtToken == null || _jwtToken!.isEmpty) return;
    _cloudHydrated = true;
    try {
      final base = kSharedDocApiBase.replaceAll(RegExp(r'/+$'), '');
      final resp = await httpBridgeRequest(
        'GET',
        '$base/api/hotel/state',
        headers: {'Authorization': 'Bearer $_jwtToken'},
      );
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map && decoded['state'] is Map) {
          _applyStateMap(Map<String, dynamic>.from(decoded['state'] as Map));
          _saveLocal();
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<void> _pushCloudState() async {
    if (_jwtToken == null || _jwtToken!.isEmpty) return;
    try {
      final base = kSharedDocApiBase.replaceAll(RegExp(r'/+$'), '');
      await httpBridgeRequest(
        'PUT',
        '$base/api/hotel/state',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_jwtToken',
        },
        body: jsonEncode({'state': _toStateMap()}),
      );
    } catch (_) {}
  }

  // ==================== LOOKUPS ====================

  HotelRoomType? roomTypeById(String id) {
    for (final rt in roomTypes) {
      if (rt.id == id) return rt;
    }
    return roomTypes.isNotEmpty ? roomTypes.first : null;
  }

  HotelRoom? roomById(String id) {
    for (final r in rooms) {
      if (r.id == id) return r;
    }
    return null;
  }

  String roomNumberFor(String roomId) => roomById(roomId)?.number ?? roomId;

  List<HotelReservation> get inHouseReservations =>
      reservations.where((r) => r.status == 'IN_HOUSE').toList()
        ..sort((a, b) => roomNumberFor(a.roomId).compareTo(roomNumberFor(b.roomId)));

  List<HotelReservation> get arrivalsToday => reservations
      .where((r) =>
          (r.status == 'CONFIRMED' || r.status == 'OPTION') &&
          r.checkInDate == businessDate)
      .toList();

  List<HotelReservation> get departuresToday => reservations
      .where((r) => r.status == 'IN_HOUSE' && r.checkOutDate == businessDate)
      .toList();

  int get availableRoomsCount => rooms.where((r) => !r.isOutOfOrder).length;

  double get currentOccupancyPct {
    final avail = availableRoomsCount;
    if (avail <= 0) return 0;
    return (inHouseReservations.length / avail) * 100.0;
  }

  /// Checks whether [roomId] has an overlapping active reservation between [inYmd] and [outYmd].
  /// Supports both multi-night stays [inYmd, outYmd) and Day-Use stays (inYmd == outYmd).
  bool isRoomAvailable(
    String roomId,
    String inYmd,
    String outYmd, {
    String? ignoreReservationId,
    bool isDayUse = false,
  }) {
    final rm = roomById(roomId);
    if (rm != null && rm.isOutOfOrder) return false;
    final effOut = isDayUse || outYmd.compareTo(inYmd) <= 0
        ? _todayYmd((DateTime.tryParse(inYmd) ?? DateTime.now())
            .add(const Duration(days: 1)))
        : outYmd;
    for (final r in reservations) {
      if (!r.isActiveOnRack) continue;
      if (ignoreReservationId != null && r.id == ignoreReservationId) continue;
      if (r.roomId != roomId) continue;
      final rOut = r.isDayUse || r.checkOutDate.compareTo(r.checkInDate) <= 0
          ? _todayYmd((DateTime.tryParse(r.checkInDate) ?? DateTime.now())
              .add(const Duration(days: 1)))
          : r.checkOutDate;
      if (inYmd.compareTo(rOut) < 0 && effOut.compareTo(r.checkInDate) > 0) {
        return false;
      }
    }
    return true;
  }

  /// Counts available (non-OOO, unoccupied) rooms for a given date [ymd].
  int freeRoomsCountForDate(String ymd) {
    final nextDay = _todayYmd(
      (DateTime.tryParse(ymd) ?? DateTime.now()).add(const Duration(days: 1)),
    );
    int free = 0;
    for (final rm in rooms) {
      if (rm.isOutOfOrder) continue;
      if (isRoomAvailable(rm.id, ymd, nextDay)) free++;
    }
    return free;
  }

  double occupancyPctForDate(String ymd) {
    final avail = availableRoomsCount;
    if (avail <= 0) return 0;
    final occ = avail - freeRoomsCountForDate(ymd);
    return (occ / avail) * 100.0;
  }

  // ==================== ROOM TYPES & ROOMS CRUD ====================

  void upsertRoomType(HotelRoomType rt) {
    final idx = roomTypes.indexWhere((x) => x.id == rt.id);
    if (idx >= 0) {
      roomTypes[idx] = rt;
    } else {
      roomTypes.add(rt);
    }
    _persist();
  }

  void deleteRoomType(String id) {
    if (roomTypes.length <= 1) return;
    roomTypes.removeWhere((x) => x.id == id);
    _persist();
  }

  void upsertRoom(HotelRoom rm) {
    final idx = rooms.indexWhere((x) => x.id == rm.id);
    if (idx >= 0) {
      rooms[idx] = rm;
    } else {
      rooms.add(rm);
    }
    rooms.sort((a, b) => a.number.compareTo(b.number));
    _persist();
  }

  void deleteRoom(String id) {
    rooms.removeWhere((x) => x.id == id);
    _persist();
  }

  void updateHousekeeping(String roomId, String status, {String? note}) {
    final idx = rooms.indexWhere((r) => r.id == roomId);
    if (idx < 0) return;
    rooms[idx] = rooms[idx].copyWith(
      housekeepingStatus: status,
      note: note ?? rooms[idx].note,
    );
    _persist();
  }

  void updateCityTax(double taxMru) {
    cityTaxPerNightMru = taxMru < 0 ? 0 : taxMru;
    _persist();
  }

  // ==================== RESERVATIONS & LIFECYCLE ====================

  HotelReservation createReservation({
    required String guestName,
    String guestPhone = '',
    String idNumber = '',
    String nationality = 'Mauritanie',
    String companyName = '',
    required String roomId,
    String ratePlanCode = 'BB',
    required String checkInDate,
    required String checkOutDate,
    int adults = 1,
    int children = 0,
    required double nightlyRateMru,
    String status = 'CONFIRMED',
    bool noPost = false,
    double creditLimitMru = 0,
    bool autoRouteExtrasToFolioB = false,
    double depositMru = 0,
    String depositPayMethod = 'Espèces',
    String notes = '',
    String groupId = '',
    String groupName = '',
    bool isGroupMaster = false,
    bool isDayUse = false,
    String dayUseSlot = '09:00 - 18:00',
  }) {
    final code = 'RES-${_resCounter.toString().padLeft(4, '0')}';
    _resCounter++;
    final lines = <HotelFolioLine>[];
    if (depositMru > 0) {
      lines.add(HotelFolioLine(
        id: 'FL-${DateTime.now().microsecondsSinceEpoch}',
        date: businessDate,
        folioCode: 'A',
        kind: 'DEPOSIT',
        label: 'Arrhes / Acompte Réservation (4191)',
        amountMru: depositMru,
        payMethod: depositPayMethod,
      ));
    }
    final res = HotelReservation(
      id: 'RES-${DateTime.now().microsecondsSinceEpoch}-${_resCounter}',
      code: code,
      guestName: guestName.trim(),
      guestPhone: guestPhone.trim(),
      idNumber: idNumber.trim(),
      nationality: nationality.trim(),
      companyName: companyName.trim(),
      roomId: roomId,
      ratePlanCode: ratePlanCode,
      checkInDate: checkInDate,
      checkOutDate: isDayUse ? checkInDate : checkOutDate,
      adults: adults,
      children: children,
      nightlyRateMru: nightlyRateMru,
      status: status,
      noPost: noPost,
      creditLimitMru: creditLimitMru,
      autoRouteExtrasToFolioB: autoRouteExtrasToFolioB,
      depositMru: depositMru,
      notes: notes.trim(),
      folioLines: lines,
      groupId: groupId,
      groupName: groupName,
      isGroupMaster: isGroupMaster,
      isDayUse: isDayUse,
      dayUseSlot: dayUseSlot,
    );
    reservations.insert(0, res);
    _persist();
    return res;
  }

  void updateReservation(HotelReservation updated) {
    final idx = reservations.indexWhere((r) => r.id == updated.id);
    if (idx < 0) return;
    reservations[idx] = updated;
    _persist();
  }

  /// Express Check-In: transitions reservation to IN_HOUSE and posts first night if not yet posted.
  void checkIn(
    String reservationId, {
    String? idNumber,
    String? nationality,
    String? guestPhone,
    bool postFirstNight = true,
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    var r = reservations[idx];
    final lines = List<HotelFolioLine>.from(r.folioLines);
    if (postFirstNight) {
      final hasTodayNight = lines.any(
        (l) => l.kind == 'NIGHT' && l.date == businessDate,
      );
      if (!hasTodayNight) {
        lines.add(HotelFolioLine(
          id: 'FL-N-${DateTime.now().microsecondsSinceEpoch}',
          date: businessDate,
          folioCode: 'A',
          kind: 'NIGHT',
          label:
              'Nuitée Ch. ${roomNumberFor(r.roomId)} (${r.ratePlanCode}) · $businessDate',
          amountMru: r.nightlyRateMru,
        ));
        if (cityTaxPerNightMru > 0) {
          lines.add(HotelFolioLine(
            id: 'FL-T-${DateTime.now().microsecondsSinceEpoch + 1}',
            date: businessDate,
            folioCode: 'A',
            kind: 'CITY_TAX',
            label: 'Taxe de séjour · $businessDate',
            amountMru: cityTaxPerNightMru,
          ));
        }
      }
    }
    r = r.copyWith(
      status: 'IN_HOUSE',
      idNumber: (idNumber != null && idNumber.trim().isNotEmpty)
          ? idNumber.trim()
          : r.idNumber,
      nationality: (nationality != null && nationality.trim().isNotEmpty)
          ? nationality.trim()
          : r.nationality,
      guestPhone: (guestPhone != null && guestPhone.trim().isNotEmpty)
          ? guestPhone.trim()
          : r.guestPhone,
      folioLines: lines,
    );
    reservations[idx] = r;
    _persist();
  }

  /// Check-Out: marks reservation CHECKED_OUT and automatically sets room to SALE for Housekeeping!
  void checkOut(String reservationId) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    final r = reservations[idx];
    reservations[idx] = r.copyWith(status: 'CHECKED_OUT');
    // Auto-flag room as SALE for Housekeeping
    final rmIdx = rooms.indexWhere((rm) => rm.id == r.roomId);
    if (rmIdx >= 0 && !rooms[rmIdx].isOutOfOrder) {
      rooms[rmIdx] = rooms[rmIdx].copyWith(housekeepingStatus: 'SALE');
    }
    _persist();
  }

  void cancelReservation(
    String reservationId, {
    bool noShow = false,
    double penaltyMru = 0,
    String reason = '',
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    final r = reservations[idx];
    final lines = List<HotelFolioLine>.from(r.folioLines);
    if (noShow && penaltyMru > 0) {
      lines.add(HotelFolioLine(
        id: 'FL-NS-${DateTime.now().microsecondsSinceEpoch}',
        date: businessDate,
        folioCode: 'A',
        kind: 'NIGHT',
        label: 'Pénalité No-Show · Ch. ${roomNumberFor(r.roomId)}',
        amountMru: penaltyMru,
        detail: reason.trim(),
      ));
    }
    reservations[idx] = r.copyWith(
      status: noShow ? 'NO_SHOW' : 'CANCELLED',
      noShowPenaltyMru: noShow ? penaltyMru : r.noShowPenaltyMru,
      cancelReason: reason.trim(),
      folioLines: lines,
    );
    _persist();
  }

  // ==================== DRAG & DROP RACK, RESIZE, UPGRADE & GROUP BLOCKS ====================

  /// Moves a reservation on the Tape Chart (Drag & Drop) to [newRoomId] and/or [newCheckInDate].
  /// Preserves stay duration, validates conflicts/OOO, and flags old room SALE if moving while IN_HOUSE.
  String? moveReservationOnRack(
    String reservationId, {
    required String newRoomId,
    required String newCheckInDate,
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return 'Réservation introuvable.';
    final r = reservations[idx];
    final rm = roomById(newRoomId);
    if (rm == null) return 'Chambre cible introuvable.';
    if (rm.isOutOfOrder) {
      return 'Chambre ${rm.number} est Hors-Service (OOO).';
    }
    final inDt = DateTime.tryParse(newCheckInDate);
    if (inDt == null) return 'Date invalide.';
    final newOut = r.isDayUse
        ? newCheckInDate
        : _todayYmd(inDt.add(Duration(days: r.nightsCount)));
    if (!isRoomAvailable(
      newRoomId,
      newCheckInDate,
      newOut,
      ignoreReservationId: reservationId,
      isDayUse: r.isDayUse,
    )) {
      return 'Conflit : Ch. ${rm.number} déjà occupée sur $newCheckInDate → $newOut.';
    }
    final oldRoomId = r.roomId;
    reservations[idx] = r.copyWith(
      roomId: newRoomId,
      checkInDate: newCheckInDate,
      checkOutDate: newOut,
    );
    if (r.isInHouse && oldRoomId != newRoomId) {
      final oldIdx = rooms.indexWhere((x) => x.id == oldRoomId);
      if (oldIdx >= 0 && !rooms[oldIdx].isOutOfOrder) {
        rooms[oldIdx] = rooms[oldIdx].copyWith(housekeepingStatus: 'SALE');
      }
    }
    _persist();
    return null;
  }

  /// Extends (+1) or shortens (-1) a reservation's checkout date directly from the Rack.
  String? resizeReservationOnRack(String reservationId, int deltaDays) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return 'Réservation introuvable.';
    final r = reservations[idx];
    if (r.isDayUse) return 'Impossible de prolonger un Day-Use (convertissez en séjour).';
    final inDt = DateTime.tryParse(r.checkInDate);
    final outDt = DateTime.tryParse(r.checkOutDate);
    if (inDt == null || outDt == null) return 'Dates invalides.';
    final nextOutDt = outDt.add(Duration(days: deltaDays));
    if (!nextOutDt.isAfter(inDt)) {
      return 'Durée minimale : 1 nuit.';
    }
    final nextOut = _todayYmd(nextOutDt);
    if (!isRoomAvailable(
      r.roomId,
      r.checkInDate,
      nextOut,
      ignoreReservationId: reservationId,
    )) {
      return 'Impossible de prolonger : chambre occupée après ${r.checkOutDate}.';
    }
    reservations[idx] = r.copyWith(checkOutDate: nextOut);
    _persist();
    return null;
  }

  /// Upgrades a reservation to a higher room category (Complimentary VIP or Paid Supplement).
  String? upgradeReservation(
    String reservationId, {
    required String newRoomId,
    required bool complimentary,
    double supplementPerNightMru = 0,
    String note = '',
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return 'Réservation introuvable.';
    final r = reservations[idx];
    final targetRm = roomById(newRoomId);
    if (targetRm == null) return 'Chambre cible introuvable.';
    if (targetRm.isOutOfOrder) return 'Chambre ${targetRm.number} est OOO.';
    if (!isRoomAvailable(
      newRoomId,
      r.checkInDate,
      r.checkOutDate,
      ignoreReservationId: reservationId,
      isDayUse: r.isDayUse,
    )) {
      return 'Chambre ${targetRm.number} non disponible aux dates du séjour.';
    }
    final oldRm = roomById(r.roomId);
    final oldRtId = oldRm?.roomTypeId ?? '';
    final newRt = roomTypeById(targetRm.roomTypeId);
    final added = complimentary ? 0.0 : (supplementPerNightMru < 0 ? 0.0 : supplementPerNightMru);
    final lines = List<HotelFolioLine>.from(r.folioLines);
    if (!complimentary && added > 0) {
      lines.add(HotelFolioLine(
        id: 'FL-UPG-${DateTime.now().microsecondsSinceEpoch}',
        date: businessDate,
        folioCode: 'A',
        kind: 'NIGHT',
        label:
            'Surclassement → Ch. ${targetRm.number} (${newRt?.name ?? ''}) · ${r.nightsCount} nuit(s)',
        amountMru: added * r.nightsCount,
        detail: note.trim(),
      ));
    }
    reservations[idx] = r.copyWith(
      roomId: newRoomId,
      nightlyRateMru: r.nightlyRateMru + added,
      upgradedFromRoomTypeId: oldRtId,
      upgradeComplimentary: complimentary,
      upgradeSupplementMru: added,
      folioLines: lines,
      notes: [
        if (r.notes.isNotEmpty) r.notes,
        'Upgrade ${complimentary ? "OFFERT VIP" : "+${added.toStringAsFixed(0)} MRU/nuit"} → Ch. ${targetRm.number}${note.isNotEmpty ? " ($note)" : ""}',
      ].join(' · '),
    );
    if (r.isInHouse && oldRm != null && oldRm.id != newRoomId) {
      final oldIdx = rooms.indexWhere((x) => x.id == oldRm.id);
      if (oldIdx >= 0 && !rooms[oldIdx].isOutOfOrder) {
        rooms[oldIdx] = rooms[oldIdx].copyWith(housekeepingStatus: 'SALE');
      }
    }
    _persist();
    return null;
  }

  /// Creates a Group / Delegation Block with N linked rooms, Cutoff Date & Master Folio routing.
  HotelGroupBlock createGroupBlock({
    required String name,
    String companyName = '',
    String contactName = '',
    String contactPhone = '',
    required String checkInDate,
    required String checkOutDate,
    String cutoffDate = '',
    String ratePlanCode = 'BB',
    required List<String> roomIds,
    List<String> roomingGuestNames = const [],
    double? customNightlyRateMru,
    bool masterFolioRouting = true,
    String status = 'CONFIRMED',
    String notes = '',
  }) {
    final gCode = 'GRP-${_groupCounter.toString().padLeft(4, '0')}';
    _groupCounter++;
    final grp = HotelGroupBlock(
      id: 'GRP-${DateTime.now().microsecondsSinceEpoch}',
      code: gCode,
      name: name.trim(),
      companyName: companyName.trim(),
      contactName: contactName.trim(),
      contactPhone: contactPhone.trim(),
      checkInDate: checkInDate,
      checkOutDate: checkOutDate,
      cutoffDate: cutoffDate.trim(),
      ratePlanCode: ratePlanCode,
      masterFolioRouting: masterFolioRouting,
      notes: notes.trim(),
      status: status,
      createdAt: DateTime.now().toIso8601String(),
    );
    groupBlocks.insert(0, grp);

    final planSup = ratePlans
            .where((p) => p.code == ratePlanCode)
            .map((p) => p.supplementPerNightMru)
            .firstOrNull ??
        0.0;

    for (int i = 0; i < roomIds.length; i++) {
      final rId = roomIds[i];
      final rm = roomById(rId);
      final rt = rm != null ? roomTypeById(rm.roomTypeId) : null;
      final rate = customNightlyRateMru ?? ((rt?.baseRateMru ?? 15000) + planSup);
      final guestLabel = (i < roomingGuestNames.length &&
              roomingGuestNames[i].trim().isNotEmpty)
          ? roomingGuestNames[i].trim()
          : (i == 0 && contactName.trim().isNotEmpty
              ? '${contactName.trim()} (Chef Groupe)'
              : '${name.trim()} — Occupant #${i + 1}');
      createReservation(
        guestName: guestLabel,
        guestPhone: contactPhone,
        companyName: companyName.isNotEmpty ? companyName : name,
        roomId: rId,
        ratePlanCode: ratePlanCode,
        checkInDate: checkInDate,
        checkOutDate: checkOutDate,
        nightlyRateMru: rate,
        status: status,
        autoRouteExtrasToFolioB: masterFolioRouting,
        notes: 'Groupe $gCode · $name',
        groupId: grp.id,
        groupName: name.trim(),
        isGroupMaster: i == 0,
      );
    }
    _persist();
    return grp;
  }

  List<HotelReservation> groupReservations(String groupId) =>
      reservations.where((r) => r.groupId == groupId).toList();

  /// Consolidates accommodation charges (Folio A) from all child rooms onto the Group Master Folio.
  int consolidateGroupToMasterFolio(String groupId) {
    final members = groupReservations(groupId);
    if (members.length < 2) return 0;
    final master = members.firstWhere(
      (r) => r.isGroupMaster,
      orElse: () => members.first,
    );
    final masterIdx = reservations.indexWhere((r) => r.id == master.id);
    if (masterIdx < 0) return 0;

    final masterLines = List<HotelFolioLine>.from(reservations[masterIdx].folioLines);
    int transferred = 0;

    for (final child in members) {
      if (child.id == master.id) continue;
      final cIdx = reservations.indexWhere((r) => r.id == child.id);
      if (cIdx < 0) continue;
      final kept = <HotelFolioLine>[];
      for (final l in reservations[cIdx].folioLines) {
        if (!l.isCredit && l.folioCode == 'A') {
          masterLines.add(HotelFolioLine(
            id: 'FL-GRP-${DateTime.now().microsecondsSinceEpoch}-$transferred',
            date: l.date,
            folioCode: 'A',
            kind: l.kind,
            label: '[Ch. ${roomNumberFor(child.roomId)}] ${l.label}',
            amountMru: l.amountMru,
            detail: 'Transfert Master Folio (${child.guestName})',
            refId: child.code,
          ));
          transferred++;
        } else {
          kept.add(l);
        }
      }
      if (kept.length != reservations[cIdx].folioLines.length) {
        reservations[cIdx] = reservations[cIdx].copyWith(folioLines: kept);
      }
    }
    if (transferred > 0) {
      reservations[masterIdx] =
          reservations[masterIdx].copyWith(folioLines: masterLines);
      _persist();
    }
    return transferred;
  }

  /// Bulk Check-In for all confirmed/option rooms in a Group Block.
  int checkInGroup(String groupId) {
    int count = 0;
    for (final r in groupReservations(groupId)) {
      if (r.status == 'CONFIRMED' || r.status == 'OPTION') {
        checkIn(r.id);
        count++;
      }
    }
    final gIdx = groupBlocks.indexWhere((g) => g.id == groupId);
    if (gIdx >= 0 && count > 0) {
      groupBlocks[gIdx] = groupBlocks[gIdx].copyWith(status: 'IN_HOUSE');
      _persist();
    }
    return count;
  }

  /// Releases (cancels) unconfirmed OPTION rooms in a Group Block (e.g., past Cutoff Date).
  int releaseGroupOptions(String groupId) {
    int released = 0;
    for (final r in groupReservations(groupId)) {
      if (r.status == 'OPTION') {
        cancelReservation(r.id, reason: 'Cutoff Date dépassée — bloc relâché');
        released++;
      }
    }
    return released;
  }

  // ==================== FICHE DE POLICE & CAUTIONS SÉPARÉES ====================

  double get totalHeldDepositsMru => reservations
      .where((r) => r.hasHeldDeposit)
      .fold<double>(0, (s, r) => s + r.securityDepositMru);

  List<HotelReservation> get policeRegisterEntries => reservations
      .where((r) =>
          r.status == 'IN_HOUSE' ||
          r.status == 'CHECKED_OUT' ||
          (r.status == 'CONFIRMED' && r.checkInDate == businessDate))
      .toList();

  void updatePoliceFiche(
    String reservationId, {
    String? guestName,
    String? guestPhone,
    String? nationality,
    String? idDocType,
    String? idNumber,
    String? idIssueDate,
    String? idIssuePlace,
    String? birthDate,
    String? birthPlace,
    String? profession,
    String? comingFrom,
    String? goingTo,
    String? vehiclePlate,
    String? idScanDataUrl,
    String? idMrzRaw,
    String? signatureDataUrl,
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    final r = reservations[idx];
    final nextSig = signatureDataUrl ?? r.signatureDataUrl;
    final signedStamp = nextSig.isNotEmpty
        ? (r.policeSignedAt.isNotEmpty
            ? r.policeSignedAt
            : '${businessDate} ${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}')
        : r.policeSignedAt;
    reservations[idx] = r.copyWith(
      guestName: (guestName != null && guestName.trim().isNotEmpty)
          ? guestName.trim()
          : r.guestName,
      guestPhone: guestPhone != null ? guestPhone.trim() : r.guestPhone,
      nationality: nationality != null ? nationality.trim() : r.nationality,
      idDocType: idDocType ?? r.idDocType,
      idNumber: idNumber != null ? idNumber.trim() : r.idNumber,
      idIssueDate: idIssueDate != null ? idIssueDate.trim() : r.idIssueDate,
      idIssuePlace: idIssuePlace != null ? idIssuePlace.trim() : r.idIssuePlace,
      birthDate: birthDate != null ? birthDate.trim() : r.birthDate,
      birthPlace: birthPlace != null ? birthPlace.trim() : r.birthPlace,
      profession: profession != null ? profession.trim() : r.profession,
      comingFrom: comingFrom != null ? comingFrom.trim() : r.comingFrom,
      goingTo: goingTo != null ? goingTo.trim() : r.goingTo,
      vehiclePlate: vehiclePlate != null ? vehiclePlate.trim() : r.vehiclePlate,
      idScanDataUrl: idScanDataUrl ?? r.idScanDataUrl,
      idMrzRaw: idMrzRaw ?? r.idMrzRaw,
      signatureDataUrl: nextSig,
      policeSignedAt: signedStamp,
    );
    _persist();
  }

  /// Collects a separate Security Deposit (Caution) kept outside Folio revenue until Check-Out.
  void collectSecurityDeposit(
    String reservationId, {
    required double amountMru,
    required String method,
    String note = '',
  }) {
    if (amountMru <= 0) return;
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    final r = reservations[idx];
    reservations[idx] = r.copyWith(
      securityDepositMru: amountMru,
      securityDepositMethod: method,
      securityDepositStatus: 'HELD',
      securityDepositRetainedMru: 0,
      securityDepositNote: note.trim(),
      securityDepositDate: businessDate,
    );
    _persist();
  }

  /// Settles a held Security Deposit at Check-Out: full refund, partial retention, or full retention.
  /// Any retained amount is transparently posted on Folio B (Charge + Caution Payment) for clean accounting.
  void settleSecurityDeposit(
    String reservationId, {
    required double retainedMru,
    String note = '',
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    final r = reservations[idx];
    if (r.securityDepositMru <= 0) return;
    final clampedRetained = retainedMru.clamp(0.0, r.securityDepositMru).toDouble();
    final nextStatus = clampedRetained <= 0
        ? 'REFUNDED'
        : (clampedRetained >= r.securityDepositMru
            ? 'RETAINED'
            : 'PARTIAL_RETAINED');

    final lines = List<HotelFolioLine>.from(r.folioLines);
    if (clampedRetained > 0) {
      final ts = DateTime.now().microsecondsSinceEpoch;
      lines.add(HotelFolioLine(
        id: 'FL-CAUT-CHG-$ts',
        date: businessDate,
        folioCode: 'B',
        kind: 'MINIBAR',
        label:
            'Retenue sur Caution${note.trim().isNotEmpty ? " (${note.trim()})" : ""}',
        amountMru: clampedRetained,
        detail: 'Imputation dégât / minibar / clé sur dépôt de garantie',
      ));
      lines.add(HotelFolioLine(
        id: 'FL-CAUT-PAY-$ts',
        date: businessDate,
        folioCode: 'B',
        kind: 'PAYMENT',
        label: 'Règlement par Caution (${r.securityDepositMethod})',
        amountMru: clampedRetained,
        payMethod: 'Caution ${r.securityDepositMethod}',
      ));
    }

    reservations[idx] = r.copyWith(
      securityDepositStatus: nextStatus,
      securityDepositRetainedMru: clampedRetained,
      securityDepositNote:
          note.trim().isNotEmpty ? note.trim() : r.securityDepositNote,
      securityDepositDate: businessDate,
      folioLines: lines,
    );
    _persist();
  }

  // ==================== ROOM CHARGE (POS <-> PMS) & FOLIOS ====================

  /// Posts a POS / Restaurant / Parking / Attractions / Minibar / Spa charge
  /// directly onto an occupied room's Folio. Returns null on success, or an
  /// error message if blocked (No Post, not in-house, credit limit exceeded).
  String? postRoomCharge({
    required String reservationId,
    required String kind, // POS_RESTO | PARKING | ATTRACTIONS | MINIBAR | LAUNDRY | SPA | CITY_TAX
    required String label,
    required double amountMru,
    String detail = '',
    String refId = '',
    String? forceFolioCode,
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return 'Réservation introuvable.';
    final r = reservations[idx];
    if (!r.isInHouse) {
      return 'La chambre ${roomNumberFor(r.roomId)} n\'est pas en séjour (In-House).';
    }
    if (r.noPost && (kind == 'POS_RESTO' || kind == 'PARKING' || kind == 'ATTRACTIONS')) {
      return 'Blocage "No Post" actif sur la chambre ${roomNumberFor(r.roomId)} (${r.guestName}).';
    }
    if (r.creditLimitMru > 0 && (r.balanceDueMru + amountMru) > r.creditLimitMru) {
      return 'Plafond crédit chambre dépassé (${r.creditLimitMru.toStringAsFixed(0)} MRU max).';
    }
    final routedByRule = r.routingRules[kind];
    final targetFolio = forceFolioCode ??
        ((routedByRule != null && routedByRule.isNotEmpty)
            ? routedByRule
            : (r.autoRouteExtrasToFolioB && kind != 'NIGHT' && kind != 'CITY_TAX'
                ? 'B'
                : 'A'));
    final line = HotelFolioLine(
      id: 'FL-${DateTime.now().microsecondsSinceEpoch}',
      date: businessDate,
      folioCode: targetFolio,
      kind: kind,
      label: label,
      amountMru: amountMru,
      detail: detail,
      refId: refId,
    );
    final nextLines = [...r.folioLines, line];
    reservations[idx] = r.copyWith(folioLines: nextLines);
    _persist();
    return null;
  }

  void addFolioPayment({
    required String reservationId,
    required String folioCode, // 'A' | 'B'
    required double amountMru,
    required String payMethod,
    String note = '',
  }) {
    if (amountMru <= 0) return;
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    final r = reservations[idx];
    final line = HotelFolioLine(
      id: 'FL-PAY-${DateTime.now().microsecondsSinceEpoch}',
      date: businessDate,
      folioCode: folioCode,
      kind: 'PAYMENT',
      label:
          'Règlement Folio $folioCode ($payMethod)${note.isNotEmpty ? ' · $note' : ''}',
      amountMru: amountMru,
      payMethod: payMethod,
    );
    reservations[idx] = r.copyWith(folioLines: [...r.folioLines, line]);
    _persist();
  }

  void toggleFolioLineSplit(String reservationId, String lineId) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    final r = reservations[idx];
    final updatedLines = r.folioLines.map((l) {
      if (l.id != lineId) return l;
      final next = l.folioCode == 'A' ? 'B' : (l.folioCode == 'B' ? 'C' : 'A');
      return l.copyWith(folioCode: next);
    }).toList();
    reservations[idx] = r.copyWith(folioLines: updatedLines);
    _persist();
  }

  /// Moves a Folio line explicitly to Folio A, B, or C.
  void moveFolioLine(String reservationId, String lineId, String targetFolioCode) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    final r = reservations[idx];
    final updatedLines = r.folioLines
        .map((l) => l.id == lineId ? l.copyWith(folioCode: targetFolioCode) : l)
        .toList();
    reservations[idx] = r.copyWith(folioLines: updatedLines);
    _persist();
  }

  /// Splits a single Folio charge line into 2 lines across folios (e.g. 50/50 or custom MRU).
  String? splitFolioLine(
    String reservationId,
    String lineId, {
    required double splitAmountMru,
    required String targetFolioCode,
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return 'Réservation introuvable.';
    final r = reservations[idx];
    final lIdx = r.folioLines.indexWhere((l) => l.id == lineId);
    if (lIdx < 0) return 'Ligne folio introuvable.';
    final orig = r.folioLines[lIdx];
    if (orig.isCredit) return 'Impossible de fractionner un règlement ou avoir.';
    if (splitAmountMru <= 0 || splitAmountMru >= orig.amountMru) {
      return 'Montant de fractionnement invalide (doit être entre 1 et ${(orig.amountMru - 1).toStringAsFixed(0)} MRU).';
    }
    final remaining = orig.amountMru - splitAmountMru;
    final nextLines = List<HotelFolioLine>.from(r.folioLines);
    nextLines[lIdx] = orig.copyWith(
      amountMru: remaining,
      detail: [
        if (orig.detail.isNotEmpty) orig.detail,
        'Fractionné (Part 1)'
      ].join(' · '),
    );
    nextLines.insert(
      lIdx + 1,
      HotelFolioLine(
        id: 'FL-SPL-${DateTime.now().microsecondsSinceEpoch}',
        date: orig.date,
        folioCode: targetFolioCode,
        kind: orig.kind,
        label: '${orig.label} (Part 2)',
        amountMru: splitAmountMru,
        detail: 'Fractionné depuis Folio ${orig.folioCode}',
        refId: orig.id,
      ),
    );
    reservations[idx] = r.copyWith(folioLines: nextLines);
    _persist();
    return null;
  }

  /// Transfers a Folio line from one room/reservation to another active room (Inter-Room Transfer).
  String? transferFolioLineToRoom(
    String sourceResId,
    String lineId,
    String targetResId, {
    String targetFolioCode = 'A',
  }) {
    if (sourceResId == targetResId) {
      return 'Sélectionnez une chambre différente.';
    }
    final sIdx = reservations.indexWhere((r) => r.id == sourceResId);
    final tIdx = reservations.indexWhere((r) => r.id == targetResId);
    if (sIdx < 0 || tIdx < 0) return 'Réservation source ou cible introuvable.';
    final src = reservations[sIdx];
    final dst = reservations[tIdx];
    final lIdx = src.folioLines.indexWhere((l) => l.id == lineId);
    if (lIdx < 0) return 'Ligne folio introuvable.';
    final line = src.folioLines[lIdx];

    final srcLines = List<HotelFolioLine>.from(src.folioLines)..removeAt(lIdx);
    final dstLines = List<HotelFolioLine>.from(dst.folioLines)
      ..add(HotelFolioLine(
        id: 'FL-TRF-${DateTime.now().microsecondsSinceEpoch}',
        date: line.date,
        folioCode: targetFolioCode,
        kind: line.kind,
        label: '[Ch. ${roomNumberFor(src.roomId)}] ${line.label}',
        amountMru: line.amountMru,
        detail: 'Transféré depuis ${src.code} (${src.guestName})',
        payMethod: line.payMethod,
        refId: src.code,
      ));
    reservations[sIdx] = src.copyWith(folioLines: srcLines);
    reservations[tIdx] = dst.copyWith(folioLines: dstLines);
    _persist();
    return null;
  }

  /// Posts an official Credit Note (Avoir / Correction comptable) with mandatory reason.
  String? postCreditNote(
    String reservationId, {
    required String folioCode,
    required double amountMru,
    required String reason,
    String refLineLabel = '',
  }) {
    if (amountMru <= 0) return 'Le montant de l\'avoir doit être positif.';
    if (reason.trim().isEmpty) return 'Un motif comptable est obligatoire pour un Avoir.';
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return 'Réservation introuvable.';
    final r = reservations[idx];
    final line = HotelFolioLine(
      id: 'FL-AV-${DateTime.now().microsecondsSinceEpoch}',
      date: businessDate,
      folioCode: folioCode,
      kind: 'CREDIT_NOTE',
      label:
          'Avoir / Note de Crédit${refLineLabel.isNotEmpty ? " ($refLineLabel)" : ""}',
      amountMru: amountMru,
      detail: 'Motif : ${reason.trim()}',
      payMethod: 'AVOIR',
    );
    reservations[idx] = r.copyWith(folioLines: [...r.folioLines, line]);
    _persist();
    return null;
  }

  /// Updates automatic routing rules by charge category & custom payer labels for Folio A/B/C.
  void updateFolioRouting(
    String reservationId, {
    required Map<String, String> routingRules,
    required Map<String, String> folioPayers,
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    reservations[idx] = reservations[idx].copyWith(
      routingRules: Map<String, String>.from(routingRules),
      folioPayers: Map<String, String>.from(folioPayers),
    );
    _persist();
  }

  /// Updates No-Post lock and Room Credit Limit live from the Folio screen.
  void updateFolioControls(
    String reservationId, {
    required bool noPost,
    required double creditLimitMru,
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    reservations[idx] = reservations[idx].copyWith(
      noPost: noPost,
      creditLimitMru: creditLimitMru < 0 ? 0 : creditLimitMru,
    );
    _persist();
  }

  // ==================== NIGHT AUDIT (CLÔTURE JOURNALIÈRE USALI) ====================

  HotelNightAuditRecord runNightAudit({required String auditedBy}) {
    final currentDay = businessDate;
    int postedNights = 0;
    double roomRev = 0;
    double fbRev = 0;
    double otherRev = 0;

    // 1. Auto-post nightly rate + city tax for every IN_HOUSE reservation not yet posted for currentDay
    for (int i = 0; i < reservations.length; i++) {
      final r = reservations[i];
      if (!r.isInHouse) continue;
      final lines = List<HotelFolioLine>.from(r.folioLines);
      final alreadyPosted =
          lines.any((l) => l.kind == 'NIGHT' && l.date == currentDay);
      if (!alreadyPosted) {
        lines.add(HotelFolioLine(
          id: 'FL-NA-${DateTime.now().microsecondsSinceEpoch}-$i',
          date: currentDay,
          folioCode: 'A',
          kind: 'NIGHT',
          label:
              'Nuitée Ch. ${roomNumberFor(r.roomId)} (${r.ratePlanCode}) · $currentDay',
          amountMru: r.nightlyRateMru,
        ));
        if (cityTaxPerNightMru > 0) {
          lines.add(HotelFolioLine(
            id: 'FL-NAT-${DateTime.now().microsecondsSinceEpoch}-$i',
            date: currentDay,
            folioCode: 'A',
            kind: 'CITY_TAX',
            label: 'Taxe de séjour · $currentDay',
            amountMru: cityTaxPerNightMru,
          ));
        }
        reservations[i] = r.copyWith(folioLines: lines);
        postedNights++;
      }
    }

    // 2. Aggregate departmental revenues for currentDay (USALI)
    for (final r in reservations) {
      for (final l in r.folioLines) {
        if (l.date != currentDay || l.isCredit) continue;
        if (l.kind == 'NIGHT' || l.kind == 'CITY_TAX') {
          roomRev += l.amountMru;
        } else if (l.kind == 'POS_RESTO' || l.kind == 'MINIBAR') {
          fbRev += l.amountMru;
        } else {
          otherRev += l.amountMru;
        }
      }
    }

    final occRooms = inHouseReservations.length;
    final availRooms = availableRoomsCount > 0 ? availableRoomsCount : 1;
    final occPct = (occRooms / availRooms) * 100.0;
    final adr = occRooms > 0 ? (roomRev / occRooms) : 0.0;
    final revPar = roomRev / availRooms;
    final trevPar = (roomRev + fbRev + otherRev) / availRooms;

    final rec = HotelNightAuditRecord(
      businessDate: currentDay,
      auditedAt: DateTime.now().toIso8601String(),
      auditedBy: auditedBy,
      occupiedRooms: occRooms,
      availableRooms: availRooms,
      occupancyPct: occPct,
      roomRevenueMru: roomRev,
      fbRevenueMru: fbRev,
      otherRevenueMru: otherRev,
      adrMru: adr,
      revParMru: revPar,
      trevParMru: trevPar,
      nightsPostedCount: postedNights,
    );
    nightAudits.insert(0, rec);

    // 3. Roll businessDate to next calendar day
    final curDt = DateTime.tryParse(currentDay) ?? DateTime.now();
    businessDate = _todayYmd(curDt.add(const Duration(days: 1)));

    _persist();
    return rec;
  }
}
