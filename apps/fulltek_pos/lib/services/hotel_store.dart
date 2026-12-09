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
  List<HotelNightAuditRecord> nightAudits = [];
  double cityTaxPerNightMru = 0;
  String businessDate = _todayYmd();
  int _resCounter = 1;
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
  }

  Map<String, dynamic> _toStateMap() => {
        'roomTypes': roomTypes.map((e) => e.toJson()).toList(),
        'rooms': rooms.map((e) => e.toJson()).toList(),
        'ratePlans': ratePlans.map((e) => e.toJson()).toList(),
        'reservations': reservations.map((e) => e.toJson()).toList(),
        'nightAudits': nightAudits.take(90).map((e) => e.toJson()).toList(),
        'cityTaxPerNightMru': cityTaxPerNightMru,
        'businessDate': businessDate,
        'resCounter': _resCounter,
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
  bool isRoomAvailable(
    String roomId,
    String inYmd,
    String outYmd, {
    String? ignoreReservationId,
  }) {
    final rm = roomById(roomId);
    if (rm != null && rm.isOutOfOrder) return false;
    for (final r in reservations) {
      if (!r.isActiveOnRack) continue;
      if (ignoreReservationId != null && r.id == ignoreReservationId) continue;
      if (r.roomId != roomId) continue;
      // Overlap check: [inYmd, outYmd) intersects [r.checkInDate, r.checkOutDate)
      if (inYmd.compareTo(r.checkOutDate) < 0 &&
          outYmd.compareTo(r.checkInDate) > 0) {
        return false;
      }
    }
    return true;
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
      id: 'RES-${DateTime.now().microsecondsSinceEpoch}',
      code: code,
      guestName: guestName.trim(),
      guestPhone: guestPhone.trim(),
      idNumber: idNumber.trim(),
      nationality: nationality.trim(),
      companyName: companyName.trim(),
      roomId: roomId,
      ratePlanCode: ratePlanCode,
      checkInDate: checkInDate,
      checkOutDate: checkOutDate,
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

  void cancelReservation(String reservationId, {bool noShow = false}) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return;
    reservations[idx] =
        reservations[idx].copyWith(status: noShow ? 'NO_SHOW' : 'CANCELLED');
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
    final targetFolio = forceFolioCode ??
        (r.autoRouteExtrasToFolioB && kind != 'NIGHT' && kind != 'CITY_TAX'
            ? 'B'
            : 'A');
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
      return l.copyWith(folioCode: l.folioCode == 'A' ? 'B' : 'A');
    }).toList();
    reservations[idx] = r.copyWith(folioLines: updatedLines);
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
