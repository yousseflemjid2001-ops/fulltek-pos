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
  List<HotelGuestProfile> guestProfiles = [];
  List<HotelCorporateAccount> corporateAccounts = [];
  List<HotelSeasonRule> seasonRules = [];
  List<HotelYieldRule> yieldRules = [];
  List<HotelPromoCode> promoCodes = [];
  List<HotelCurrencyRate> currencyRates = [];
  List<HotelAuditLogEntry> auditTrail = [];
  List<HotelMonthlyBudget> monthlyBudgets = [];
  List<HotelOtaCommission> otaCommissions = [];
  List<HotelGuestPortalRequest> guestPortalRequests = [];
  List<HotelMaintenanceTicket> maintenanceTickets = [];
  List<HotelLostFoundItem> lostFoundItems = [];
  HotelDirectBookingSettings directBookingSettings =
      const HotelDirectBookingSettings();
  List<HotelNightAuditRecord> nightAudits = [];
  List<HotelOtaChannel> otaChannels = [];
  List<HotelOtaRoomMapping> otaRoomMappings = [];
  List<HotelChannelSyncLog> channelSyncLogs = [];
  List<HotelSpaAppointment> spaAppointments = [];
  List<HotelConciergeTransfer> conciergeTransfers = [];
  List<HotelMiceEvent> miceEvents = [];
  HotelAiConciergeConfig aiConciergeConfig = const HotelAiConciergeConfig();
  List<HotelSmartPricingRec> smartPricingRecs = [];
  List<HotelFraudAlert> fraudAlerts = [];
  List<HotelGroupProperty> groupProperties = [];
  List<HotelRfidKeyCard> rfidKeyCards = [];
  double cityTaxPerNightMru = 0;
  double tptPerNightMru = 0;
  double vatRatePct = 16.0;
  bool cityTaxPerAdult = true;
  bool cityTaxExemptChildren = true;
  String businessDate = _todayYmd();
  int _resCounter = 1;
  int _groupCounter = 1;
  int _corpCounter = 1;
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
    _corpCounter = 3;
    guestProfiles = [
      HotelGuestProfile(
        id: 'GST-DEMO-1',
        fullName: 'M. Ahmed Ould Salem',
        phone: '36322225',
        nationality: 'Mauritanie',
        idDocType: 'NNI',
        idNumber: 'NNI-1988041200',
        companyName: 'SNIM Corporate',
        vipTier: 'VIP',
        preferences: 'Étage calme, Lit King, Presse matinale',
        createdAt: today,
      ),
      HotelGuestProfile(
        id: 'GST-DEMO-2',
        fullName: 'Mme Mariem Mint Sidi',
        phone: '46112233',
        nationality: 'Mauritanie',
        vipTier: 'FIDELE',
        preferences: 'Vue piscine, Oreiller ferme',
        createdAt: today,
      ),
    ];
    corporateAccounts = [
      HotelCorporateAccount(
        id: 'CORP-DEMO-1',
        code: 'CORP-001',
        name: 'SNIM Corporate',
        category: 'ENTREPRISE',
        contactName: 'Direction Achats SNIM',
        contactPhone: '36322225',
        nif: '01234567',
        rc: 'NKC-2020-B-441',
        negotiatedDiscountPct: 15,
        creditLimitMru: 1500000,
        paymentTermsDays: 30,
        vatExempt: false,
        createdAt: today,
      ),
      HotelCorporateAccount(
        id: 'CORP-DEMO-2',
        code: 'CORP-002',
        name: 'Mission PNUD / ONU',
        category: 'ONG',
        contactName: 'Service Logistique PNUD',
        contactPhone: '45250000',
        negotiatedDiscountPct: 10,
        creditLimitMru: 2000000,
        paymentTermsDays: 30,
        vatExempt: true,
        notes: 'Exonération TVA diplomatique / ONG sur présentation attestation',
        createdAt: today,
      ),
    ];
    _ensureDefaultRevenueSetup(today);
    businessDate = today;
    _saveLocal();
  }

  void _ensureDefaultRevenueSetup(String today) {
    if (yieldRules.isEmpty) {
      yieldRules = [
        const HotelYieldRule(
          id: 'YLD-1',
          name: 'Forte Demande (Occupation 70% - 84%)',
          minOccupancyPct: 70,
          maxOccupancyPct: 84.99,
          adjustmentPct: 10,
        ),
        const HotelYieldRule(
          id: 'YLD-2',
          name: 'Dernières Chambres (Occupation ≥ 85%)',
          minOccupancyPct: 85,
          maxOccupancyPct: 100,
          adjustmentPct: 20,
        ),
        const HotelYieldRule(
          id: 'YLD-3',
          name: 'Last-Minute J-0 (Occupation < 40%)',
          minOccupancyPct: 0,
          maxOccupancyPct: 39.99,
          lastMinuteOnly: true,
          adjustmentPct: -15,
        ),
      ];
    }
    if (seasonRules.isEmpty) {
      seasonRules = [
        const HotelSeasonRule(
          id: 'SEA-1',
          name: 'Haute Saison Hiver (Nov - Fév)',
          startDate: '2026-11-01',
          endDate: '2027-02-28',
          priceMultiplierPct: 15,
          minLos: 1,
        ),
        const HotelSeasonRule(
          id: 'SEA-2',
          name: 'Congrès / Sommet Nouakchott',
          startDate: '2026-12-20',
          endDate: '2026-12-26',
          priceMultiplierPct: 25,
          minLos: 2,
        ),
      ];
    }
    if (promoCodes.isEmpty) {
      promoCodes = [
        const HotelPromoCode(
          id: 'PRM-1',
          code: 'VIP15',
          label: 'Remise VIP Directe (-15%)',
          discountPct: 15,
        ),
        const HotelPromoCode(
          id: 'PRM-2',
          code: 'STAY4PAY3',
          label: 'Long Séjour : 3 nuits payées = 4e offerte',
          freeNightsThreshold: 4,
        ),
      ];
    }
    if (currencyRates.isEmpty) {
      currencyRates = [
        HotelCurrencyRate(code: 'MRU', symbol: 'MRU', rateToMru: 1.0, updatedAt: today),
        HotelCurrencyRate(code: 'EUR', symbol: '€', rateToMru: 43.5, updatedAt: today),
        HotelCurrencyRate(code: 'USD', symbol: '\$', rateToMru: 40.0, updatedAt: today),
        HotelCurrencyRate(code: 'MAD', symbol: 'DH', rateToMru: 4.0, updatedAt: today),
        HotelCurrencyRate(code: 'XOF', symbol: 'FCFA', rateToMru: 0.066, updatedAt: today),
      ];
    }
    if (otaChannels.isEmpty) {
      otaChannels = [
        HotelOtaChannel(
          code: 'BOOKING',
          name: 'Booking.com',
          status: 'CONNECTED',
          apiMode: 'OTA_API_REALTIME',
          commissionPct: 15.0,
          rateMarkupPct: 15.0,
          propertyId: 'BK-${tenantCode.toUpperCase()}',
          autoSyncMinutes: 5,
          lastSyncAt: '$today 08:00',
        ),
        HotelOtaChannel(
          code: 'EXPEDIA',
          name: 'Expedia Group',
          status: 'CONNECTED',
          apiMode: 'OTA_API_REALTIME',
          commissionPct: 18.0,
          rateMarkupPct: 18.0,
          propertyId: 'EX-${tenantCode.toUpperCase()}',
          autoSyncMinutes: 10,
          lastSyncAt: '$today 08:00',
        ),
        HotelOtaChannel(
          code: 'AIRBNB',
          name: 'Airbnb',
          status: 'CONNECTED',
          apiMode: 'ICAL_2WAY',
          commissionPct: 3.0,
          rateMarkupPct: 8.0,
          propertyId: 'AB-${tenantCode.toUpperCase()}',
          autoSyncMinutes: 15,
          lastSyncAt: '$today 08:00',
        ),
        HotelOtaChannel(
          code: 'AGODA',
          name: 'Agoda',
          status: 'PAUSED',
          apiMode: 'CHANNEX_GATEWAY',
          commissionPct: 15.0,
          rateMarkupPct: 15.0,
          autoSyncMinutes: 15,
        ),
      ];
    }
    if (otaRoomMappings.isEmpty && rooms.isNotEmpty) {
      final firstStd = rooms.first;
      otaRoomMappings = [
        HotelOtaRoomMapping(
          id: 'MAP-BK-${firstStd.number}',
          channelCode: 'BOOKING',
          roomId: firstStd.id,
          roomTypeId: firstStd.roomTypeId,
          externalRoomId: 'BK-RM-${firstStd.number}',
          externalRatePlanId: 'BAR-FLEX',
          allotment: 1,
        ),
        HotelOtaRoomMapping(
          id: 'MAP-AB-${firstStd.number}',
          channelCode: 'AIRBNB',
          roomId: firstStd.id,
          roomTypeId: firstStd.roomTypeId,
          externalRoomId: 'AIRBNB-LISTING-${firstStd.number}',
          externalRatePlanId: 'STD-NIGHT',
          allotment: 1,
        ),
      ];
    }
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
    final gp = (m['guestProfiles'] as List?) ?? const [];
    guestProfiles = gp
        .whereType<Map>()
        .map((e) => HotelGuestProfile.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final ca = (m['corporateAccounts'] as List?) ?? const [];
    corporateAccounts = ca
        .whereType<Map>()
        .map((e) => HotelCorporateAccount.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final sr = (m['seasonRules'] as List?) ?? const [];
    seasonRules = sr
        .whereType<Map>()
        .map((e) => HotelSeasonRule.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final yr = (m['yieldRules'] as List?) ?? const [];
    yieldRules = yr
        .whereType<Map>()
        .map((e) => HotelYieldRule.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final pc = (m['promoCodes'] as List?) ?? const [];
    promoCodes = pc
        .whereType<Map>()
        .map((e) => HotelPromoCode.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final cr = (m['currencyRates'] as List?) ?? const [];
    currencyRates = cr
        .whereType<Map>()
        .map((e) => HotelCurrencyRate.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final at = (m['auditTrail'] as List?) ?? const [];
    auditTrail = at
        .whereType<Map>()
        .map((e) => HotelAuditLogEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final mb = (m['monthlyBudgets'] as List?) ?? const [];
    monthlyBudgets = mb
        .whereType<Map>()
        .map((e) => HotelMonthlyBudget.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final oc = (m['otaCommissions'] as List?) ?? const [];
    otaCommissions = oc
        .whereType<Map>()
        .map((e) => HotelOtaCommission.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final gpr = (m['guestPortalRequests'] as List?) ?? const [];
    guestPortalRequests = gpr
        .whereType<Map>()
        .map((e) =>
            HotelGuestPortalRequest.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final mt = (m['maintenanceTickets'] as List?) ?? const [];
    maintenanceTickets = mt
        .whereType<Map>()
        .map((e) =>
            HotelMaintenanceTicket.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final lf = (m['lostFoundItems'] as List?) ?? const [];
    lostFoundItems = lf
        .whereType<Map>()
        .map((e) => HotelLostFoundItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final och = (m['otaChannels'] as List?) ?? const [];
    otaChannels = och
        .whereType<Map>()
        .map((e) => HotelOtaChannel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final orm = (m['otaRoomMappings'] as List?) ?? const [];
    otaRoomMappings = orm
        .whereType<Map>()
        .map((e) => HotelOtaRoomMapping.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final csl = (m['channelSyncLogs'] as List?) ?? const [];
    channelSyncLogs = csl
        .whereType<Map>()
        .map((e) => HotelChannelSyncLog.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final spa = (m['spaAppointments'] as List?) ?? const [];
    spaAppointments = spa
        .whereType<Map>()
        .map((e) => HotelSpaAppointment.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final trf = (m['conciergeTransfers'] as List?) ?? const [];
    conciergeTransfers = trf
        .whereType<Map>()
        .map((e) =>
            HotelConciergeTransfer.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final mce = (m['miceEvents'] as List?) ?? const [];
    miceEvents = mce
        .whereType<Map>()
        .map((e) => HotelMiceEvent.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    if (m['aiConciergeConfig'] is Map) {
      aiConciergeConfig = HotelAiConciergeConfig.fromJson(
          Map<String, dynamic>.from(m['aiConciergeConfig'] as Map));
    }
    final spr = (m['smartPricingRecs'] as List?) ?? const [];
    smartPricingRecs = spr
        .whereType<Map>()
        .map((e) => HotelSmartPricingRec.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final fa = (m['fraudAlerts'] as List?) ?? const [];
    fraudAlerts = fa
        .whereType<Map>()
        .map((e) => HotelFraudAlert.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final gpList = (m['groupProperties'] as List?) ?? const [];
    groupProperties = gpList
        .whereType<Map>()
        .map((e) => HotelGroupProperty.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final rkc = (m['rfidKeyCards'] as List?) ?? const [];
    rfidKeyCards = rkc
        .whereType<Map>()
        .map((e) => HotelRfidKeyCard.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    if (m['directBookingSettings'] is Map) {
      directBookingSettings = HotelDirectBookingSettings.fromJson(
        Map<String, dynamic>.from(m['directBookingSettings'] as Map),
      );
    }
    final na = (m['nightAudits'] as List?) ?? const [];
    nightAudits = na
        .whereType<Map>()
        .map((e) => HotelNightAuditRecord.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    cityTaxPerNightMru = (m['cityTaxPerNightMru'] as num?)?.toDouble() ?? 0;
    tptPerNightMru = (m['tptPerNightMru'] as num?)?.toDouble() ?? 0;
    vatRatePct = (m['vatRatePct'] as num?)?.toDouble() ?? 16.0;
    cityTaxPerAdult = m['cityTaxPerAdult'] != false;
    cityTaxExemptChildren = m['cityTaxExemptChildren'] != false;
    if (m['businessDate'] is String && (m['businessDate'] as String).isNotEmpty) {
      businessDate = m['businessDate'] as String;
    }
    _ensureDefaultRevenueSetup(businessDate);
    _resCounter = (m['resCounter'] as num?)?.toInt() ?? (reservations.length + 1);
    _groupCounter =
        (m['groupCounter'] as num?)?.toInt() ?? (groupBlocks.length + 1);
    _corpCounter =
        (m['corpCounter'] as num?)?.toInt() ?? (corporateAccounts.length + 1);
  }

  Map<String, dynamic> _toStateMap() => {
        'roomTypes': roomTypes.map((e) => e.toJson()).toList(),
        'rooms': rooms.map((e) => e.toJson()).toList(),
        'ratePlans': ratePlans.map((e) => e.toJson()).toList(),
        'reservations': reservations.map((e) => e.toJson()).toList(),
        'groupBlocks': groupBlocks.map((e) => e.toJson()).toList(),
        'guestProfiles': guestProfiles.map((e) => e.toJson()).toList(),
        'corporateAccounts': corporateAccounts.map((e) => e.toJson()).toList(),
        'seasonRules': seasonRules.map((e) => e.toJson()).toList(),
        'yieldRules': yieldRules.map((e) => e.toJson()).toList(),
        'promoCodes': promoCodes.map((e) => e.toJson()).toList(),
        'currencyRates': currencyRates.map((e) => e.toJson()).toList(),
        'auditTrail': auditTrail.take(300).map((e) => e.toJson()).toList(),
        'monthlyBudgets': monthlyBudgets.map((e) => e.toJson()).toList(),
        'otaCommissions': otaCommissions.map((e) => e.toJson()).toList(),
        'guestPortalRequests':
            guestPortalRequests.take(200).map((e) => e.toJson()).toList(),
        'maintenanceTickets':
            maintenanceTickets.take(200).map((e) => e.toJson()).toList(),
        'lostFoundItems':
            lostFoundItems.take(200).map((e) => e.toJson()).toList(),
        'otaChannels': otaChannels.map((e) => e.toJson()).toList(),
        'otaRoomMappings': otaRoomMappings.map((e) => e.toJson()).toList(),
        'channelSyncLogs':
            channelSyncLogs.take(200).map((e) => e.toJson()).toList(),
        'spaAppointments':
            spaAppointments.take(250).map((e) => e.toJson()).toList(),
        'conciergeTransfers':
            conciergeTransfers.take(250).map((e) => e.toJson()).toList(),
        'miceEvents': miceEvents.take(150).map((e) => e.toJson()).toList(),
        'aiConciergeConfig': aiConciergeConfig.toJson(),
        'smartPricingRecs':
            smartPricingRecs.take(100).map((e) => e.toJson()).toList(),
        'fraudAlerts': fraudAlerts.take(150).map((e) => e.toJson()).toList(),
        'groupProperties': groupProperties.map((e) => e.toJson()).toList(),
        'rfidKeyCards': rfidKeyCards.take(200).map((e) => e.toJson()).toList(),
        'directBookingSettings': directBookingSettings.toJson(),
        'nightAudits': nightAudits.take(90).map((e) => e.toJson()).toList(),
        'cityTaxPerNightMru': cityTaxPerNightMru,
        'tptPerNightMru': tptPerNightMru,
        'vatRatePct': vatRatePct,
        'cityTaxPerAdult': cityTaxPerAdult,
        'cityTaxExemptChildren': cityTaxExemptChildren,
        'businessDate': businessDate,
        'resCounter': _resCounter,
        'groupCounter': _groupCounter,
        'corpCounter': _corpCounter,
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
    _syncGuestProfileFromReservation(res);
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
    // Auto-deactivate any active RFID / Mobile Keys for this reservation
    for (var i = 0; i < rfidKeyCards.length; i++) {
      if (rfidKeyCards[i].reservationId == reservationId &&
          rfidKeyCards[i].status == 'ACTIVE') {
        rfidKeyCards[i] = rfidKeyCards[i].copyWith(status: 'EXPIRED');
      }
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

  // ==================== SPRINT 4 : CRM 360°, CORPORATE B2B & WHATSAPP JOURNEY ====================

  void _syncGuestProfileFromReservation(HotelReservation res) {
    final cleanName = res.guestName.trim();
    if (cleanName.isEmpty) return;
    final cleanPhone = res.guestPhone.replaceAll(RegExp(r'\D'), '');
    final idx = guestProfiles.indexWhere((g) {
      final gp = g.phone.replaceAll(RegExp(r'\D'), '');
      if (cleanPhone.isNotEmpty && gp.isNotEmpty && gp == cleanPhone) return true;
      return g.fullName.trim().toLowerCase() == cleanName.toLowerCase();
    });
    if (idx >= 0) {
      final g = guestProfiles[idx];
      guestProfiles[idx] = g.copyWith(
        phone: res.guestPhone.isNotEmpty ? res.guestPhone : g.phone,
        nationality:
            res.nationality.isNotEmpty ? res.nationality : g.nationality,
        idDocType: res.idDocType.isNotEmpty ? res.idDocType : g.idDocType,
        idNumber: res.idNumber.isNotEmpty ? res.idNumber : g.idNumber,
        companyName:
            res.companyName.isNotEmpty ? res.companyName : g.companyName,
      );
    } else {
      guestProfiles.insert(
        0,
        HotelGuestProfile(
          id: 'GST-${DateTime.now().microsecondsSinceEpoch}',
          fullName: cleanName,
          phone: res.guestPhone.trim(),
          nationality: res.nationality.trim(),
          idDocType: res.idDocType,
          idNumber: res.idNumber.trim(),
          companyName: res.companyName.trim(),
          createdAt: businessDate,
        ),
      );
    }
  }

  HotelGuestProfile? findGuestProfile({String name = '', String phone = ''}) {
    final cleanName = name.trim().toLowerCase();
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanName.isEmpty && cleanPhone.isEmpty) return null;
    for (final g in guestProfiles) {
      final gp = g.phone.replaceAll(RegExp(r'\D'), '');
      if (cleanPhone.length >= 6 && gp.isNotEmpty && gp.endsWith(cleanPhone)) {
        return g;
      }
      if (cleanName.length >= 3 &&
          g.fullName.trim().toLowerCase() == cleanName) {
        return g;
      }
    }
    return null;
  }

  void upsertGuestProfile(HotelGuestProfile profile) {
    final idx = guestProfiles.indexWhere((g) => g.id == profile.id);
    if (idx >= 0) {
      guestProfiles[idx] = profile;
    } else {
      guestProfiles.insert(0, profile);
    }
    _persist();
  }

  void deleteGuestProfile(String id) {
    guestProfiles.removeWhere((g) => g.id == id);
    _persist();
  }

  /// Merges [duplicateId] into [keepId], combining preferences/notes and reassigning reservations.
  void mergeGuestProfiles(String keepId, String duplicateId) {
    if (keepId == duplicateId) return;
    final kIdx = guestProfiles.indexWhere((g) => g.id == keepId);
    final dIdx = guestProfiles.indexWhere((g) => g.id == duplicateId);
    if (kIdx < 0 || dIdx < 0) return;
    final keep = guestProfiles[kIdx];
    final dup = guestProfiles[dIdx];
    final mergedPrefs = [
      if (keep.preferences.trim().isNotEmpty) keep.preferences.trim(),
      if (dup.preferences.trim().isNotEmpty &&
          !keep.preferences.contains(dup.preferences.trim()))
        dup.preferences.trim(),
    ].join(', ');
    guestProfiles[kIdx] = keep.copyWith(
      phone: keep.phone.isNotEmpty ? keep.phone : dup.phone,
      email: keep.email.isNotEmpty ? keep.email : dup.email,
      idNumber: keep.idNumber.isNotEmpty ? keep.idNumber : dup.idNumber,
      companyName:
          keep.companyName.isNotEmpty ? keep.companyName : dup.companyName,
      preferences: mergedPrefs,
    );
    // Re-point matching reservations from dup name to keep name
    for (int i = 0; i < reservations.length; i++) {
      final r = reservations[i];
      if (r.guestName.trim().toLowerCase() ==
          dup.fullName.trim().toLowerCase()) {
        reservations[i] = r.copyWith(
          guestName: keep.fullName,
          guestPhone: keep.phone.isNotEmpty ? keep.phone : r.guestPhone,
        );
      }
    }
    guestProfiles.removeAt(dIdx > kIdx ? dIdx : dIdx);
    _persist();
  }

  ({
    int staysCount,
    int totalNights,
    double totalRevenueMru,
    double roomRevenueMru,
    double fbRevenueMru,
    double balanceDueMru,
    String lastStayDate,
  }) guestStats(HotelGuestProfile g) {
    final gp = g.phone.replaceAll(RegExp(r'\D'), '');
    final gn = g.fullName.trim().toLowerCase();
    final matched = reservations.where((r) {
      if (r.status == 'CANCELLED') return false;
      final rp = r.guestPhone.replaceAll(RegExp(r'\D'), '');
      if (gp.isNotEmpty && rp.isNotEmpty && gp == rp) return true;
      return r.guestName.trim().toLowerCase() == gn;
    }).toList();

    int nights = 0;
    double roomRev = 0;
    double fbRev = 0;
    double totalRev = 0;
    double bal = 0;
    String lastDate = '';

    for (final r in matched) {
      nights += r.nightsCount;
      bal += r.balanceDueMru;
      if (r.checkInDate.compareTo(lastDate) > 0) lastDate = r.checkInDate;
      for (final l in r.folioLines) {
        if (l.isCredit) continue;
        totalRev += l.amountMru;
        if (l.kind == 'NIGHT' || l.kind == 'CITY_TAX') {
          roomRev += l.amountMru;
        } else if (l.kind == 'POS_RESTO' || l.kind == 'MINIBAR') {
          fbRev += l.amountMru;
        }
      }
    }
    return (
      staysCount: matched.length,
      totalNights: nights,
      totalRevenueMru: totalRev,
      roomRevenueMru: roomRev,
      fbRevenueMru: fbRev,
      balanceDueMru: bal,
      lastStayDate: lastDate,
    );
  }

  HotelCorporateAccount upsertCorporateAccount(HotelCorporateAccount acc) {
    final idx = corporateAccounts.indexWhere((c) => c.id == acc.id);
    if (idx >= 0) {
      corporateAccounts[idx] = acc;
      _persist();
      return acc;
    }
    final code = acc.code.isNotEmpty
        ? acc.code
        : 'CORP-${_corpCounter.toString().padLeft(3, '0')}';
    _corpCounter++;
    final created = HotelCorporateAccount(
      id: acc.id.isNotEmpty
          ? acc.id
          : 'CORP-${DateTime.now().microsecondsSinceEpoch}',
      code: code,
      name: acc.name.trim(),
      category: acc.category,
      contactName: acc.contactName.trim(),
      contactPhone: acc.contactPhone.trim(),
      contactEmail: acc.contactEmail.trim(),
      nif: acc.nif.trim(),
      rc: acc.rc.trim(),
      address: acc.address.trim(),
      negotiatedDiscountPct: acc.negotiatedDiscountPct,
      creditLimitMru: acc.creditLimitMru,
      paymentTermsDays: acc.paymentTermsDays,
      vatExempt: acc.vatExempt,
      notes: acc.notes.trim(),
      createdAt: acc.createdAt.isNotEmpty ? acc.createdAt : businessDate,
    );
    corporateAccounts.insert(0, created);
    _persist();
    return created;
  }

  void deleteCorporateAccount(String id) {
    corporateAccounts.removeWhere((c) => c.id == id);
    _persist();
  }

  /// Computes live City Ledger Aging Balance (0-30j / 31-60j / +60j) for a Corporate Account.
  ({
    double totalBilledMru,
    double totalPaidMru,
    double balanceDueMru,
    double bucket0_30,
    double bucket31_60,
    double bucket60Plus,
    List<HotelReservation> reservationsList,
  }) corporateAging(HotelCorporateAccount c) {
    final key = c.name.trim().toLowerCase();
    final matched = reservations
        .where((r) =>
            r.companyName.trim().toLowerCase() == key ||
            r.groupName.trim().toLowerCase() == key)
        .toList();
    final refDt = DateTime.tryParse(businessDate) ?? DateTime.now();

    double billed = 0;
    double paid = 0;
    double b0 = 0;
    double b31 = 0;
    double b60 = 0;

    for (final r in matched) {
      billed += r.totalChargesMru;
      paid += r.totalCreditsMru;
      final due = r.balanceDueMru;
      if (due > 0.01) {
        final outDt = DateTime.tryParse(r.checkOutDate) ?? refDt;
        final ageDays = refDt.difference(outDt).inDays;
        if (ageDays > 60) {
          b60 += due;
        } else if (ageDays > 30) {
          b31 += due;
        } else {
          b0 += due;
        }
      }
    }
    final netDue = billed - paid;
    return (
      totalBilledMru: billed,
      totalPaidMru: paid,
      balanceDueMru: netDue > 0 ? netDue : 0,
      bucket0_30: b0,
      bucket31_60: b31,
      bucket60Plus: b60,
      reservationsList: matched,
    );
  }

  /// Generates localized (FR / AR / EN) WhatsApp Guest Journey messages for all 4 stages.
  String buildWhatsAppJourneyMessage({
    required String stage, // CONFIRMATION | PRE_ARRIVAL_UPSELL | WELCOME_INHOUSE | POST_STAY_REVIEW
    required HotelReservation res,
    required String hotelName,
    String hotelAddress = '',
    String wifiCode = 'FullTek-VIP',
    String lang = 'fr',
  }) {
    final rm = roomNumberFor(res.roomId);
    if (lang == 'ar') {
      switch (stage) {
        case 'CONFIRMATION':
          return 'مرحباً ${res.guestName}،\nتم تأكيد حجزكم في *$hotelName* (${res.code}).\nالغرفة: $rm · الدخول: ${res.checkInDate} · المغادرة: ${res.checkOutDate}\nالسعر: ${res.nightlyRateMru.toStringAsFixed(0)} أوقية/ليلة.\nالعنوان: $hotelAddress\nنتشرف باستقبالكم قريباً!';
        case 'PRE_ARRIVAL_UPSELL':
          return 'مرحباً ${res.guestName}،\nننتظركم غداً في *$hotelName* (${res.checkInDate}).\nهل ترغبون في حجز:\n- توصيل من المطار\n- ترقية إلى جناح VIP\n- عشاء ترحيبي؟\nأخبرونا بوقت وصولكم المتوقع!';
        case 'WELCOME_INHOUSE':
          return 'أهلاً بكم في *$hotelName* (الغرفة $rm)!\nكلمة سر الواي فاي: *$wifiCode*\nالإفطار: 06:30 - 10:30\nلطلب خدمة الغرف أو المناشف أو أي مساعدة، أرسلوا لنا رسالة هنا مباشرة.';
        default:
          return 'شكراً لإقامتكم في *$hotelName*، ${res.guestName}!\nسعدنا بخدمتكم (الحجز ${res.code}).\nيسعدنا تقييمكم لتجربتكم معنا، ونتطلع لاستقبالكم مجدداً.';
      }
    }
    if (lang == 'en') {
      switch (stage) {
        case 'CONFIRMATION':
          return 'Hello ${res.guestName},\nYour booking *${res.code}* at *$hotelName* is confirmed!\nRoom: $rm · Check-in: ${res.checkInDate} · Check-out: ${res.checkOutDate}\nRate: ${res.nightlyRateMru.toStringAsFixed(0)} MRU/night.\nLocation: $hotelAddress\nWe look forward to welcoming you!';
        case 'PRE_ARRIVAL_UPSELL':
          return 'Hello ${res.guestName},\nWe look forward to welcoming you tomorrow at *$hotelName* (${res.checkInDate}).\nWould you like to add:\n- Airport Transfer\n- VIP Suite Upgrade\n- Welcome Dinner?\nReply with your estimated arrival time!';
        case 'WELCOME_INHOUSE':
          return 'Welcome to *$hotelName* (Room $rm)!\nWi-Fi password: *$wifiCode*\nBreakfast: 06:30 - 10:30\nFor Room Service, extra towels, or concierge assistance, simply reply to this WhatsApp message.';
        default:
          return 'Thank you for staying with us at *$hotelName*, ${res.guestName}!\nWe hope you had a wonderful stay (${res.code}).\nWe would love your feedback — safe travels and see you again soon!';
      }
    }
    // Default FR
    switch (stage) {
      case 'CONFIRMATION':
        return 'Bonjour ${res.guestName},\nVotre réservation *${res.code}* à *$hotelName* est confirmée !\nChambre : $rm · Arrivée : ${res.checkInDate} · Départ : ${res.checkOutDate}\nTarif : ${res.nightlyRateMru.toStringAsFixed(0)} MRU/nuit (${res.ratePlanCode}).\nAdresse : $hotelAddress\nAu plaisir de vous accueillir !';
      case 'PRE_ARRIVAL_UPSELL':
        return 'Bonjour ${res.guestName},\nNous sommes ravis de vous accueillir demain à *$hotelName* (${res.checkInDate}).\nSouhaitez-vous préparer votre arrivée ?\n- Transfert Aéroport VIP\n- Surclassement en Suite\n- Dîner d\'accueil au restaurant\nRépondez-nous avec votre heure d\'arrivée prévue !';
      case 'WELCOME_INHOUSE':
        return 'Bienvenue à *$hotelName* (Chambre $rm) !\nCode Wi-Fi : *$wifiCode*\nPetit-déjeuner : 06h30 - 10h30\nBesoin d\'un Room Service, de serviettes ou d\'un voiturier ? Répondez simplement à ce message WhatsApp.';
      default:
        return 'Merci pour votre séjour à *$hotelName*, ${res.guestName} !\nNous espérons que votre expérience (${res.code}) a été parfaite.\nN\'hésitez pas à nous laisser un avis — bon retour et à très bientôt !';
    }
  }

  // ==================== SPRINT 5 : YIELD MANAGEMENT, SAISONS, PROMOS, DEVISES & TAXES ====================

  void upsertSeasonRule(HotelSeasonRule rule) {
    final idx = seasonRules.indexWhere((r) => r.id == rule.id);
    if (idx >= 0) {
      seasonRules[idx] = rule;
    } else {
      seasonRules.insert(0, rule);
    }
    _persist();
  }

  void deleteSeasonRule(String id) {
    seasonRules.removeWhere((r) => r.id == id);
    _persist();
  }

  void upsertYieldRule(HotelYieldRule rule) {
    final idx = yieldRules.indexWhere((r) => r.id == rule.id);
    if (idx >= 0) {
      yieldRules[idx] = rule;
    } else {
      yieldRules.insert(0, rule);
    }
    _persist();
  }

  void deleteYieldRule(String id) {
    yieldRules.removeWhere((r) => r.id == id);
    _persist();
  }

  void upsertPromoCode(HotelPromoCode promo) {
    final idx = promoCodes.indexWhere((p) => p.id == promo.id);
    if (idx >= 0) {
      promoCodes[idx] = promo;
    } else {
      promoCodes.insert(0, promo);
    }
    _persist();
  }

  void deletePromoCode(String id) {
    promoCodes.removeWhere((p) => p.id == id);
    _persist();
  }

  void updateCurrencyRate(String code, double rateToMru) {
    if (rateToMru <= 0) return;
    final idx = currencyRates.indexWhere((c) => c.code == code);
    if (idx < 0) return;
    currencyRates[idx] = currencyRates[idx].copyWith(
      rateToMru: rateToMru,
      updatedAt: businessDate,
    );
    _persist();
  }

  HotelCurrencyRate currencyByCode(String code) {
    for (final c in currencyRates) {
      if (c.code == code) return c;
    }
    return const HotelCurrencyRate(code: 'MRU', symbol: 'MRU', rateToMru: 1.0);
  }

  double convertFromMru(double mru, String currencyCode) {
    final c = currencyByCode(currencyCode);
    return c.rateToMru > 0 ? (mru / c.rateToMru) : mru;
  }

  double convertToMru(double foreignAmount, String currencyCode) {
    final c = currencyByCode(currencyCode);
    return foreignAmount * c.rateToMru;
  }

  void updateFiscalSettings({
    required double cityTaxMru,
    required double tptMru,
    required double vatPct,
    required bool perAdult,
    required bool exemptChildren,
  }) {
    cityTaxPerNightMru = cityTaxMru < 0 ? 0 : cityTaxMru;
    tptPerNightMru = tptMru < 0 ? 0 : tptMru;
    vatRatePct = vatPct < 0 ? 0 : vatPct;
    cityTaxPerAdult = perAdult;
    cityTaxExemptChildren = exemptChildren;
    _persist();
  }

  /// Dynamic Revenue Management (Yield / RMS) Quote Engine.
  /// Applies Season multipliers, Restrictions (Stop-Sell, CTA, CTD, MinLOS, MaxLOS),
  /// Occupancy Yield rules, Rate Plan supplement, Promo Code, City Tax & Foreign Currency conversion.
  ({
    double baseNightlyMru,
    double seasonAdjMru,
    double yieldAdjMru,
    double planSupplementMru,
    double finalNightlyMru,
    double staySubtotalMru,
    double promoDiscountMru,
    double cityTaxTotalMru,
    double tptTotalMru,
    double grandTotalMru,
    double grandTotalForeign,
    String currencySymbol,
    double occupancyPctUsed,
    String appliedSeasonName,
    String appliedYieldName,
    String? restrictionBlock,
  }) quoteDynamicRate({
    required String roomTypeId,
    required String ratePlanCode,
    required String checkInDate,
    required String checkOutDate,
    int adults = 1,
    String promoCode = '',
    String currencyCode = 'MRU',
    double? overrideOccupancyPct,
  }) {
    final rt = roomTypeById(roomTypeId);
    final base = rt?.baseRateMru ?? 15000;
    final inDt = DateTime.tryParse(checkInDate) ?? DateTime.now();
    final outDt = DateTime.tryParse(checkOutDate) ??
        inDt.add(const Duration(days: 1));
    final nights = outDt.difference(inDt).inDays < 1
        ? 1
        : outDt.difference(inDt).inDays;

    // 1. Season & Restrictions check (evaluates all matching active seasons;
    //    strictest restriction wins & shorter/more-specific event period overrides broad season)
    double seasonAdj = 0;
    String seasonName = 'Tarif Standard';
    String? block;
    int bestSpanDays = 999999;
    for (final s in seasonRules) {
      if (!s.active) continue;
      if (s.roomTypeId != 'ALL' && s.roomTypeId != roomTypeId) continue;
      if (checkInDate.compareTo(s.startDate) >= 0 &&
          checkInDate.compareTo(s.endDate) <= 0) {
        if (s.stopSell) {
          block = 'STOP-SELL actif sur "${s.name}" (${s.startDate} → ${s.endDate}).';
        } else if (s.cta && block == null) {
          block = 'CTA (Fermé à l\'arrivée) sur "${s.name}".';
        } else if (s.minLos > 1 && nights < s.minLos && block == null) {
          block = 'MinLOS : séjour minimum de ${s.minLos} nuit(s) requis sur "${s.name}".';
        } else if (s.maxLos > 0 && nights > s.maxLos && block == null) {
          block = 'MaxLOS : séjour maximum de ${s.maxLos} nuit(s) sur "${s.name}".';
        }
        final sStart = DateTime.tryParse(s.startDate);
        final sEnd = DateTime.tryParse(s.endDate);
        final span = (sStart != null && sEnd != null)
            ? sEnd.difference(sStart).inDays.abs()
            : 365;
        if (span <= bestSpanDays) {
          bestSpanDays = span;
          seasonName = s.name;
          if (s.fixedOverrideMru > 0) {
            seasonAdj = s.fixedOverrideMru - base;
          } else {
            seasonAdj = base * (s.priceMultiplierPct / 100.0);
          }
        }
      }
    }

    // 2. Occupancy Yield Rule
    final occ = overrideOccupancyPct ?? occupancyPctForDate(checkInDate);
    final isLastMin = checkInDate == businessDate;
    double yieldAdj = 0;
    String yieldName = 'Aucune règle Yield';
    for (final y in yieldRules) {
      if (!y.active) continue;
      if (y.lastMinuteOnly && !isLastMin) continue;
      if (occ >= y.minOccupancyPct && occ <= y.maxOccupancyPct) {
        yieldAdj = (base + seasonAdj) * (y.adjustmentPct / 100.0);
        yieldName = '${y.name} (${y.adjustmentPct >= 0 ? "+" : ""}${y.adjustmentPct.toStringAsFixed(0)}%)';
        break;
      }
    }

    // 3. Rate Plan supplement
    final planSup = ratePlans
            .where((p) => p.code == ratePlanCode)
            .map((p) => p.supplementPerNightMru)
            .firstOrNull ??
        0.0;

    final nightly = (base + seasonAdj + yieldAdj + planSup).clamp(0.0, double.infinity);
    final subtotal = nightly * nights;

    // 4. Promo Code / Package
    double promoDisc = 0;
    final cleanCode = promoCode.trim().toUpperCase();
    if (cleanCode.isNotEmpty) {
      final pr = promoCodes
          .where((p) => p.active && p.code.toUpperCase() == cleanCode)
          .firstOrNull;
      if (pr != null) {
        if (pr.discountPct > 0) {
          promoDisc += subtotal * (pr.discountPct / 100.0);
        }
        if (pr.freeNightsThreshold > 0 && nights >= pr.freeNightsThreshold) {
          final freeNights = nights ~/ pr.freeNightsThreshold;
          promoDisc += freeNights * nightly;
        }
      }
    }

    // 5. City Tax & TPT
    final taxMultiplier = cityTaxPerAdult ? (adults < 1 ? 1 : adults) : 1;
    final cityTaxTotal = cityTaxPerNightMru * nights * taxMultiplier;
    final tptTotal = tptPerNightMru * nights * taxMultiplier;
    final grandMru =
        (subtotal - promoDisc).clamp(0.0, double.infinity) + cityTaxTotal + tptTotal;
    final cur = currencyByCode(currencyCode);
    final grandForeign = convertFromMru(grandMru, currencyCode);

    return (
      baseNightlyMru: base,
      seasonAdjMru: seasonAdj,
      yieldAdjMru: yieldAdj,
      planSupplementMru: planSup,
      finalNightlyMru: nightly,
      staySubtotalMru: subtotal,
      promoDiscountMru: promoDisc,
      cityTaxTotalMru: cityTaxTotal,
      tptTotalMru: tptTotal,
      grandTotalMru: grandMru,
      grandTotalForeign: grandForeign,
      currencySymbol: cur.symbol,
      occupancyPctUsed: occ,
      appliedSeasonName: seasonName,
      appliedYieldName: yieldName,
      restrictionBlock: block,
    );
  }

  /// Computes municipal City Tax & TPT declaration summary across active/past stays.
  ({
    int totalNights,
    int totalTaxableAdultNights,
    double totalCityTaxMru,
    double totalTptMru,
    double totalTaxableRoomRevMru,
    double estimatedVatMru,
  }) computeCityTaxDeclaration({String? monthPrefix}) {
    int nights = 0;
    int adultNights = 0;
    double cityTax = 0;
    double tpt = 0;
    double roomRev = 0;

    for (final r in reservations) {
      if (r.status == 'CANCELLED' || r.status == 'NO_SHOW') continue;
      if (monthPrefix != null &&
          monthPrefix.isNotEmpty &&
          !r.checkInDate.startsWith(monthPrefix)) {
        continue;
      }
      final n = r.nightsCount;
      final a = r.adults < 1 ? 1 : r.adults;
      nights += n;
      adultNights += n * a;
      final mult = cityTaxPerAdult ? a : 1;
      cityTax += cityTaxPerNightMru * n * mult;
      tpt += tptPerNightMru * n * mult;
      roomRev += r.nightlyRateMru * n;
    }
    final vat = roomRev * (vatRatePct / (100.0 + vatRatePct));
    return (
      totalNights: nights,
      totalTaxableAdultNights: adultNights,
      totalCityTaxMru: cityTax,
      totalTptMru: tpt,
      totalTaxableRoomRevMru: roomRev,
      estimatedVatMru: vat,
    );
  }

  // ==================== SPRINT 6 : AUDIT TRAIL, PRE-AUDIT 5 ÉTAPES, FORECAST & BUDGET USALI ====================

  void logAudit({
    required String actor,
    required String action,
    String roomNumber = '',
    String reservationCode = '',
    required String summary,
    String reason = '',
    String severity = 'INFO',
    bool persistNow = true,
  }) {
    final now = DateTime.now();
    final ts =
        '${businessDate} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    auditTrail.insert(
      0,
      HotelAuditLogEntry(
        id: 'AUD-${now.microsecondsSinceEpoch}-${auditTrail.length}',
        timestamp: ts,
        actor: actor.trim().isEmpty ? 'Réception' : actor.trim(),
        action: action,
        roomNumber: roomNumber,
        reservationCode: reservationCode,
        summary: summary,
        reason: reason,
        severity: severity,
      ),
    );
    if (auditTrail.length > 300) {
      auditTrail = auditTrail.take(300).toList();
    }
    if (persistNow) _persist();
  }

  /// Pre-Night Audit 5-step Health Check summary.
  ({
    int pendingArrivalsCount,
    int overdueDeparturesCount,
    int unpostedNightsCount,
    double guestLedgerMru,
    double deposits4191Mru,
    double heldCautionsMru,
    bool isCleanToClose,
  }) runPreNightAuditCheck() {
    final pendArr = arrivalsToday.length;
    final overDep = departuresToday.length;
    int unposted = 0;
    double guestLedg = 0;
    double dep4191 = 0;

    for (final r in reservations) {
      if (r.isInHouse) {
        final posted = r.folioLines
            .any((l) => l.kind == 'NIGHT' && l.date == businessDate);
        if (!posted) unposted++;
        if (r.balanceDueMru > 0) guestLedg += r.balanceDueMru;
      } else if ((r.status == 'CONFIRMED' || r.status == 'OPTION') &&
          r.depositMru > 0) {
        dep4191 += r.depositMru;
      }
    }

    return (
      pendingArrivalsCount: pendArr,
      overdueDeparturesCount: overDep,
      unpostedNightsCount: unposted,
      guestLedgerMru: guestLedg,
      deposits4191Mru: dep4191,
      heldCautionsMru: totalHeldDepositsMru,
      isCleanToClose: pendArr == 0 && overDep == 0,
    );
  }

  /// Computes Forward Forecast & Pick-Up over the next [horizonDays] (7 / 30 / 60 / 90 days).
  ({
    int horizonDays,
    int totalCapacityRoomNights,
    int bookedRoomNights,
    double projectedOccupancyPct,
    double projectedRoomRevenueMru,
    double projectedAdrMru,
    List<({String date, int occupied, int free, double occPct, double revenueMru})>
        dailyBreakdown,
  }) computeForecast(int horizonDays) {
    final start = DateTime.tryParse(businessDate) ?? DateTime.now();
    final avail = availableRoomsCount > 0 ? availableRoomsCount : 1;
    final totalCap = avail * horizonDays;
    int booked = 0;
    double rev = 0;
    final daily =
        <({String date, int occupied, int free, double occPct, double revenueMru})>[];

    for (int i = 0; i < horizonDays; i++) {
      final ymd = _todayYmd(start.add(Duration(days: i)));
      int occ = 0;
      double dayRev = 0;
      for (final r in reservations) {
        if (!r.isActiveOnRack) continue;
        final covers = r.isDayUse
            ? (ymd == r.checkInDate)
            : (ymd.compareTo(r.checkInDate) >= 0 &&
                ymd.compareTo(r.checkOutDate) < 0);
        if (covers) {
          occ++;
          dayRev += r.nightlyRateMru;
        }
      }
      booked += occ;
      rev += dayRev;
      final free = (avail - occ).clamp(0, avail);
      daily.add((
        date: ymd,
        occupied: occ,
        free: free,
        occPct: (occ / avail) * 100.0,
        revenueMru: dayRev,
      ));
    }

    return (
      horizonDays: horizonDays,
      totalCapacityRoomNights: totalCap,
      bookedRoomNights: booked,
      projectedOccupancyPct: totalCap > 0 ? (booked / totalCap) * 100.0 : 0,
      projectedRoomRevenueMru: rev,
      projectedAdrMru: booked > 0 ? (rev / booked) : 0,
      dailyBreakdown: daily,
    );
  }

  HotelMonthlyBudget budgetForMonth(String monthKey) {
    for (final b in monthlyBudgets) {
      if (b.monthKey == monthKey) return b;
    }
    return HotelMonthlyBudget(monthKey: monthKey);
  }

  void upsertMonthlyBudget(HotelMonthlyBudget budget) {
    final idx = monthlyBudgets.indexWhere((b) => b.monthKey == budget.monthKey);
    if (idx >= 0) {
      monthlyBudgets[idx] = budget;
    } else {
      monthlyBudgets.insert(0, budget);
    }
    _persist();
  }

  void addOtaCommission({
    required String channel,
    required String reservationCode,
    required double grossAmountMru,
    required double commissionPct,
  }) {
    otaCommissions.insert(
      0,
      HotelOtaCommission(
        id: 'OTA-${DateTime.now().microsecondsSinceEpoch}',
        date: businessDate,
        channel: channel,
        reservationCode: reservationCode.trim(),
        grossAmountMru: grossAmountMru,
        commissionPct: commissionPct,
      ),
    );
    _persist();
  }

  void toggleOtaReconciled(String id) {
    final idx = otaCommissions.indexWhere((o) => o.id == id);
    if (idx < 0) return;
    otaCommissions[idx] =
        otaCommissions[idx].copyWith(reconciled: !otaCommissions[idx].reconciled);
    _persist();
  }

  // ==================== SPRINT 7 : BOOKING ENGINE DIRECT & PORTAIL CLIENT QR ====================

  String get directBookingPublicUrl =>
      '${kSharedDocApiBase.replaceAll(RegExp(r'/+$'), '')}/book/${Uri.encodeComponent(tenantCode)}';

  String guestPortalRoomUrl(String roomNumber) =>
      '${kSharedDocApiBase.replaceAll(RegExp(r'/+$'), '')}/guest/${Uri.encodeComponent(tenantCode)}/${Uri.encodeComponent(roomNumber)}';

  int get pendingGuestRequestsCount =>
      guestPortalRequests.where((r) => r.status != 'DONE').length;

  void updateDirectBookingSettings(HotelDirectBookingSettings next) {
    directBookingSettings = next;
    _persist();
  }

  HotelGuestPortalRequest addGuestPortalRequest({
    required String roomNumber,
    String reservationId = '',
    String guestName = '',
    required String category,
    required String title,
    String details = '',
    double amountMru = 0,
  }) {
    final now = DateTime.now();
    final ts =
        '$businessDate ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final req = HotelGuestPortalRequest(
      id: 'GQR-${now.microsecondsSinceEpoch}',
      createdAt: ts,
      roomNumber: roomNumber.trim(),
      reservationId: reservationId,
      guestName: guestName.trim(),
      category: category,
      title: title.trim(),
      details: details.trim(),
      amountMru: amountMru,
      status: 'NEW',
    );
    guestPortalRequests.insert(0, req);
    _persist();
    return req;
  }

  void updateGuestRequestStatus(
    String id,
    String status, {
    String handledBy = '',
  }) {
    final idx = guestPortalRequests.indexWhere((r) => r.id == id);
    if (idx < 0) return;
    guestPortalRequests[idx] = guestPortalRequests[idx].copyWith(
      status: status,
      handledBy: handledBy.isNotEmpty
          ? handledBy
          : guestPortalRequests[idx].handledBy,
    );
    _persist();
  }

  /// Forces a fresh cloud pull (e.g. to fetch new Direct Web Bookings & QR Guest Requests).
  Future<bool> syncFromCloudForce() async {
    if (_jwtToken == null || _jwtToken!.isEmpty) return false;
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
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  // ==================== SPRINT 3 : HOUSEKEEPING PRO, MAINTENANCE GMAO (OOO/OOS) & LOST & FOUND ====================

  int get openMaintenanceCount =>
      maintenanceTickets.where((t) => t.status != 'RESOLVED').length;

  void assignHousekeeper(
    String roomId, {
    String? housekeeper,
    bool? doNotDisturb,
  }) {
    final idx = rooms.indexWhere((r) => r.id == roomId);
    if (idx < 0) return;
    rooms[idx] = rooms[idx].copyWith(
      assignedHousekeeper: housekeeper ?? rooms[idx].assignedHousekeeper,
      doNotDisturb: doNotDisturb ?? rooms[idx].doNotDisturb,
    );
    _persist();
  }

  /// Auto-distributes dirty / in-progress rooms evenly across housekeepers.
  int bulkAutoAssignHousekeeping(List<String> attendants) {
    final cleanList =
        attendants.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (cleanList.isEmpty) return 0;
    int assigned = 0;
    for (int i = 0; i < rooms.length; i++) {
      final r = rooms[i];
      if (r.isOutOfOrder || r.doNotDisturb) continue;
      if (r.housekeepingStatus == 'SALE' ||
          r.housekeepingStatus == 'EN_COURS' ||
          r.housekeepingStatus == 'A_INSPECTER') {
        rooms[i] = r.copyWith(
          assignedHousekeeper: cleanList[assigned % cleanList.length],
        );
        assigned++;
      }
    }
    if (assigned > 0) _persist();
    return assigned;
  }

  /// Posts a Minibar item consumed in a room directly from the Housekeeping screen onto the guest's Folio.
  String? postRoomMinibarFromHousekeeping({
    required String roomId,
    required String itemLabel,
    required double amountMru,
  }) {
    final inHouse = reservations
        .where((r) => r.isInHouse && r.roomId == roomId)
        .firstOrNull;
    if (inHouse == null) {
      return 'Aucun client en séjour dans cette chambre.';
    }
    return postRoomCharge(
      reservationId: inHouse.id,
      kind: 'MINIBAR',
      label: 'Minibar · $itemLabel',
      amountMru: amountMru,
      detail: 'Déclaré par Gouvernance (Ch. ${roomNumberFor(roomId)})',
    );
  }

  HotelMaintenanceTicket createMaintenanceTicket({
    required String roomId,
    required String category,
    String priority = 'NORMALE',
    required String description,
    String photoDataUrl = '',
    String assignedTech = '',
    String blockMode = 'NONE', // NONE | OOS | OOO
  }) {
    final code =
        'MNT-${(maintenanceTickets.length + 1).toString().padLeft(3, '0')}';
    final rmNum = roomNumberFor(roomId);
    final t = HotelMaintenanceTicket(
      id: 'MNT-${DateTime.now().microsecondsSinceEpoch}',
      code: code,
      roomId: roomId,
      roomNumber: rmNum,
      category: category,
      priority: priority,
      description: description.trim(),
      photoDataUrl: photoDataUrl,
      assignedTech: assignedTech.trim(),
      blockMode: blockMode,
      status: 'OPEN',
      createdAt: businessDate,
    );
    maintenanceTickets.insert(0, t);
    if (blockMode == 'OOO') {
      final rIdx = rooms.indexWhere((r) => r.id == roomId);
      if (rIdx >= 0) {
        rooms[rIdx] = rooms[rIdx].copyWith(
          housekeepingStatus: 'OOO',
          note: 'OOO Maintenance $code : ${description.trim()}',
        );
      }
    }
    _persist();
    return t;
  }

  void updateMaintenanceTicketStatus(String ticketId, String status) {
    final idx = maintenanceTickets.indexWhere((t) => t.id == ticketId);
    if (idx < 0) return;
    final cur = maintenanceTickets[idx];
    maintenanceTickets[idx] = cur.copyWith(
      status: status,
      resolvedAt: status == 'RESOLVED' ? businessDate : cur.resolvedAt,
    );
    // When resolved, automatically release OOO room back to SALE for Housekeeping inspection
    if (status == 'RESOLVED' && cur.blockMode == 'OOO') {
      final otherOpenOoo = maintenanceTickets.any((t) =>
          t.id != ticketId &&
          t.roomId == cur.roomId &&
          t.blockMode == 'OOO' &&
          t.status != 'RESOLVED');
      if (!otherOpenOoo) {
        final rIdx = rooms.indexWhere((r) => r.id == cur.roomId);
        if (rIdx >= 0 && rooms[rIdx].housekeepingStatus == 'OOO') {
          rooms[rIdx] = rooms[rIdx].copyWith(
            housekeepingStatus: 'SALE',
            note: 'Maintenance résolue (${cur.code}) — à nettoyer/inspecter',
          );
        }
      }
    }
    _persist();
  }

  HotelLostFoundItem addLostFoundItem({
    required String roomNumber,
    required String description,
    String foundBy = '',
    String guestName = '',
    String guestPhone = '',
    String photoDataUrl = '',
    String storageLocation = 'Coffre Réception',
    String notes = '',
  }) {
    String gName = guestName.trim();
    String gPhone = guestPhone.trim();
    if (gName.isEmpty) {
      final rm = rooms
          .where((r) => r.number.toLowerCase() == roomNumber.trim().toLowerCase())
          .firstOrNull;
      if (rm != null) {
        final lastRes =
            reservations.where((r) => r.roomId == rm.id).firstOrNull;
        if (lastRes != null) {
          gName = lastRes.guestName;
          gPhone = lastRes.guestPhone;
        }
      }
    }
    final code = 'LF-${(lostFoundItems.length + 1).toString().padLeft(3, '0')}';
    final item = HotelLostFoundItem(
      id: 'LF-${DateTime.now().microsecondsSinceEpoch}',
      code: code,
      date: businessDate,
      roomNumber: roomNumber.trim(),
      description: description.trim(),
      foundBy: foundBy.trim(),
      guestName: gName,
      guestPhone: gPhone,
      photoDataUrl: photoDataUrl,
      storageLocation: storageLocation.trim(),
      status: 'TROUVE',
      notes: notes.trim(),
    );
    lostFoundItems.insert(0, item);
    _persist();
    return item;
  }

  void updateLostFoundStatus(String id, String status, {String? notes}) {
    final idx = lostFoundItems.indexWhere((x) => x.id == id);
    if (idx < 0) return;
    lostFoundItems[idx] = lostFoundItems[idx].copyWith(
      status: status,
      notes: notes ?? lostFoundItems[idx].notes,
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
    logAudit(
      actor: 'Réception',
      action: 'CREDIT_NOTE',
      roomNumber: roomNumberFor(r.roomId),
      reservationCode: r.code,
      summary:
          'Avoir -${amountMru.toStringAsFixed(0)} MRU sur Folio $folioCode (${r.guestName})',
      reason: reason.trim(),
      severity: amountMru >= 10000 ? 'ALERT' : 'WARN',
      persistNow: false,
    );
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
    logAudit(
      actor: auditedBy,
      action: 'NIGHT_AUDIT',
      summary:
          'Clôture Night Audit $currentDay · TO ${occPct.toStringAsFixed(0)}% · RevPAR ${revPar.toStringAsFixed(0)} MRU · $postedNights nuitée(s) postée(s)',
      severity: 'INFO',
      persistNow: false,
    );

    // 3. Roll businessDate to next calendar day
    final curDt = DateTime.tryParse(currentDay) ?? DateTime.now();
    businessDate = _todayYmd(curDt.add(const Duration(days: 1)));

    _persist();
    return rec;
  }

  // ==================== SPRINT 8 : CHANNEL MANAGER (iCal 2-VOIES & API OTA) ====================

  String icalExportUrl({String? roomNumber}) {
    final base = kSharedDocApiBase.replaceAll(RegExp(r'/+$'), '');
    final key = (roomNumber == null || roomNumber.trim().isEmpty)
        ? 'all'
        : Uri.encodeComponent(roomNumber.trim());
    return '$base/public/hotel/${Uri.encodeComponent(tenantCode)}/ical/$key.ics';
  }

  String otaWebhookUrl() {
    final base = kSharedDocApiBase.replaceAll(RegExp(r'/+$'), '');
    return '$base/public/hotel/${Uri.encodeComponent(tenantCode)}/ota-webhook';
  }

  HotelOtaChannel? channelByCode(String code) {
    final up = code.trim().toUpperCase();
    for (final c in otaChannels) {
      if (c.code.toUpperCase() == up) return c;
    }
    return null;
  }

  void upsertOtaChannel(HotelOtaChannel channel) {
    final idx = otaChannels.indexWhere((c) => c.code == channel.code);
    if (idx >= 0) {
      otaChannels[idx] = channel;
    } else {
      otaChannels.add(channel);
    }
    _persist();
  }

  void toggleChannelStopSell(String channelCode, bool stopSell) {
    final idx = otaChannels.indexWhere((c) => c.code == channelCode);
    if (idx < 0) return;
    final ch = otaChannels[idx];
    final now = DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ');
    otaChannels[idx] = ch.copyWith(stopSellGlobal: stopSell, lastSyncAt: now);
    _addChannelLog(
      channelCode: channelCode,
      direction: 'PUSH_ARI',
      status: 'OK',
      summary: stopSell
          ? 'Stop-Sell GLOBAL activé sur ${ch.name} (ventes fermées)'
          : 'Stop-Sell GLOBAL levé sur ${ch.name} (ventes rouvertes)',
      affectedCount: rooms.length,
    );
    _persist();
  }

  void upsertOtaRoomMapping(HotelOtaRoomMapping mapping) {
    final idx = otaRoomMappings.indexWhere((m) => m.id == mapping.id);
    if (idx >= 0) {
      otaRoomMappings[idx] = mapping;
    } else {
      otaRoomMappings.insert(0, mapping);
    }
    _persist();
  }

  void deleteOtaRoomMapping(String mappingId) {
    otaRoomMappings.removeWhere((m) => m.id == mappingId);
    _persist();
  }

  void toggleMappingStopSell(String mappingId, bool stopSell) {
    final idx = otaRoomMappings.indexWhere((m) => m.id == mappingId);
    if (idx < 0) return;
    final mp = otaRoomMappings[idx];
    otaRoomMappings[idx] = mp.copyWith(stopSell: stopSell);
    _addChannelLog(
      channelCode: mp.channelCode,
      direction: 'PUSH_ARI',
      status: 'OK',
      summary:
          '${stopSell ? "Stop-Sell" : "Réouverture"} Ch. ${roomNumberFor(mp.roomId)} sur ${mp.channelCode}',
      affectedCount: 1,
    );
    _persist();
  }

  void _addChannelLog({
    required String channelCode,
    required String direction,
    required String status,
    required String summary,
    int affectedCount = 0,
  }) {
    final now = DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ');
    channelSyncLogs.insert(
      0,
      HotelChannelSyncLog(
        id: 'CSL-${DateTime.now().microsecondsSinceEpoch}',
        at: now,
        channelCode: channelCode,
        direction: direction,
        status: status,
        summary: summary,
        affectedCount: affectedCount,
      ),
    );
    if (channelSyncLogs.length > 200) {
      channelSyncLogs = channelSyncLogs.take(200).toList();
    }
  }

  /// Generates a valid RFC 5545 iCalendar (.ics) feed for one room or the whole hotel.
  String exportIcalForRoom({String? roomId}) {
    final stamp =
        '${DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[-:]'), '').substring(0, 15)}Z';
    String toIcsDate(String ymd) => ymd.replaceAll('-', '').padRight(8, '0').substring(0, 8);
    String esc(String s) => s
        .replaceAll('\\', '\\\\')
        .replaceAll(',', '\\,')
        .replaceAll(';', '\\;')
        .replaceAll('\n', '\\n');

    final active = reservations.where((r) {
      if (r.status != 'CONFIRMED' && r.status != 'OPTION' && r.status != 'IN_HOUSE') {
        return false;
      }
      if (roomId != null && roomId.isNotEmpty && r.roomId != roomId) return false;
      return true;
    }).toList();

    final buf = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//Full-Tek Hotel PMS//Channel Manager iCal 1.0//FR')
      ..writeln('CALSCALE:GREGORIAN')
      ..writeln('METHOD:PUBLISH')
      ..writeln(
          'X-WR-CALNAME:${esc(roomId == null ? "Full-Tek Hotel - Toutes Chambres" : "Full-Tek Hotel - Ch. ${roomNumberFor(roomId)}")}');

    for (final r in active) {
      final dtStart = toIcsDate(r.checkInDate);
      final dtEnd = toIcsDate(r.checkOutDate);
      final srcLabel = r.companyName.isNotEmpty ? r.companyName : 'DIRECT';
      buf
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:${esc(r.id)}@hotel.full-tek.com')
        ..writeln('DTSTAMP:$stamp')
        ..writeln('DTSTART;VALUE=DATE:$dtStart')
        ..writeln('DTEND;VALUE=DATE:$dtEnd')
        ..writeln('SUMMARY:${esc("Reserve Ch. ${roomNumberFor(r.roomId)} ($srcLabel)")}')
        ..writeln('DESCRIPTION:${esc("Ref: ${r.code} | Statut: ${r.status}")}')
        ..writeln('STATUS:CONFIRMED')
        ..writeln('END:VEVENT');
    }
    buf.writeln('END:VCALENDAR');
    return buf.toString();
  }

  /// Parses an RFC 5545 iCal (.ics) string and imports external OTA bookings with
  /// UID deduplication and automatic Anti-Overbooking reassignment / conflict alerting.
  ({int imported, int skippedDuplicates, int reassigned, int conflicts, String message})
      importIcalContent({
    required String icsContent,
    required String channelCode,
    required String roomId,
    String? mappingId,
  }) {
    final unfolded = icsContent
        .replaceAll('\r\n ', '')
        .replaceAll('\r\n\t', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final lines = unfolded.split('\n');
    final events = <Map<String, String>>[];
    Map<String, String>? current;

    for (final raw in lines) {
      final line = raw.trim();
      if (line == 'BEGIN:VEVENT') {
        current = {};
      } else if (line == 'END:VEVENT' && current != null) {
        events.add(current);
        current = null;
      } else if (current != null && line.contains(':')) {
        final sep = line.indexOf(':');
        final keyPart = line.substring(0, sep).split(';').first.toUpperCase();
        final valPart = line.substring(sep + 1).trim();
        current[keyPart] = valPart;
      }
    }

    String? parseIcsYmd(String? raw) {
      if (raw == null || raw.isEmpty) return null;
      final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length < 8) return null;
      return '${digits.substring(0, 4)}-${digits.substring(4, 6)}-${digits.substring(6, 8)}';
    }

    int imported = 0;
    int skipped = 0;
    int reassigned = 0;
    int conflicts = 0;
    final targetRoom = roomById(roomId) ?? (rooms.isNotEmpty ? rooms.first : null);
    if (targetRoom == null) {
      return (
        imported: 0,
        skippedDuplicates: 0,
        reassigned: 0,
        conflicts: 0,
        message: 'Aucune chambre disponible dans le PMS.',
      );
    }

    final ch = channelByCode(channelCode);
    final commPct = ch?.commissionPct ?? 15.0;
    final markupPct = ch?.rateMarkupPct ?? 0.0;

    for (final ev in events) {
      final checkIn = parseIcsYmd(ev['DTSTART']);
      var checkOut = parseIcsYmd(ev['DTEND']);
      if (checkIn == null) continue;
      if (checkOut == null || checkOut.compareTo(checkIn) <= 0) {
        final dt = DateTime.tryParse(checkIn) ?? DateTime.now();
        checkOut = _todayYmd(dt.add(const Duration(days: 1)));
      }
      final uid = (ev['UID'] ?? '$channelCode-$checkIn-$checkOut').trim();
      final summary = (ev['SUMMARY'] ?? 'Client $channelCode').trim();
      if (uid.endsWith('@hotel.full-tek.com')) {
        skipped++;
        continue;
      }
      if (reservations.any((r) => r.notes.contains('iCal UID: $uid'))) {
        skipped++;
        continue;
      }

      // Check availability on target room, else anti-overbooking auto-reassign in same category
      String? chosenRoomId;
      if (isRoomAvailable(targetRoom.id, checkIn, checkOut)) {
        chosenRoomId = targetRoom.id;
      } else {
        for (final alt in rooms.where(
            (x) => x.roomTypeId == targetRoom.roomTypeId && x.id != targetRoom.id)) {
          if (isRoomAvailable(alt.id, checkIn, checkOut)) {
            chosenRoomId = alt.id;
            reassigned++;
            break;
          }
        }
      }

      if (chosenRoomId == null) {
        conflicts++;
        _addChannelLog(
          channelCode: channelCode,
          direction: 'CONFLICT',
          status: 'CONFLICT',
          summary:
              'ALERTE OVERBOOKING évitée : $summary ($checkIn -> $checkOut) · Ch. ${targetRoom.number} déjà occupée (UID $uid)',
          affectedCount: 1,
        );
        logAudit(
          actor: 'Channel Manager',
          action: 'OTA_OVERBOOKING_ALERT',
          roomNumber: targetRoom.number,
          summary:
              'Conflit iCal $channelCode sur Ch. ${targetRoom.number} ($checkIn -> $checkOut) — action manuelle requise',
          severity: 'ALERT',
          persistNow: false,
        );
        continue;
      }

      final rt = roomTypeById(roomById(chosenRoomId)!.roomTypeId);
      final baseRate = (rt?.baseRateMru ?? 15000) * (1 + markupPct / 100.0);
      final guestLabel = summary
          .replaceAll(RegExp(r'^(Reserved|Not available|CLOSED)\s*[-:]?\s*', caseSensitive: false), '')
          .trim();

      createReservation(
        roomId: chosenRoomId,
        guestName: guestLabel.isEmpty ? 'Client $channelCode' : guestLabel,
        companyName: channelCode.toUpperCase(),
        checkInDate: checkIn,
        checkOutDate: checkOut,
        nightlyRateMru: baseRate.roundToDouble(),
        notes:
            'Import iCal $channelCode · iCal UID: $uid · Comm. ${commPct.toStringAsFixed(1)}%${chosenRoomId != targetRoom.id ? " · Réassigné auto anti-overbooking" : ""}',
      );
      imported++;
    }

    final now = DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ');
    if (mappingId != null) {
      final mIdx = otaRoomMappings.indexWhere((m) => m.id == mappingId);
      if (mIdx >= 0) {
        otaRoomMappings[mIdx] = otaRoomMappings[mIdx].copyWith(
          lastImportAt: now,
          lastImportedCount: imported,
        );
      }
    }
    final cIdx = otaChannels.indexWhere((c) => c.code == channelCode);
    if (cIdx >= 0) {
      otaChannels[cIdx] = otaChannels[cIdx].copyWith(
        lastSyncAt: now,
        totalSyncedBookings: otaChannels[cIdx].totalSyncedBookings + imported,
        lastError: conflicts > 0 ? '$conflicts conflit(s) détecté(s)' : '',
      );
    }

    final msg =
        'Sync iCal $channelCode : $imported importée(s), $skipped doublon(s), $reassigned réassignée(s), $conflicts conflit(s).';
    _addChannelLog(
      channelCode: channelCode,
      direction: 'IMPORT_ICAL',
      status: conflicts > 0 ? 'CONFLICT' : 'OK',
      summary: msg,
      affectedCount: imported,
    );
    _persist();
    return (
      imported: imported,
      skippedDuplicates: skipped,
      reassigned: reassigned,
      conflicts: conflicts,
      message: msg,
    );
  }

  /// Fetches a remote .ics URL via the CORS-safe Full-Tek Cloud proxy and imports events.
  Future<({bool ok, String message})> syncMappingFromRemoteIcal(
      String mappingId) async {
    final idx = otaRoomMappings.indexWhere((m) => m.id == mappingId);
    if (idx < 0) return (ok: false, message: 'Mapping introuvable.');
    final mp = otaRoomMappings[idx];
    if (mp.importIcalUrl.trim().isEmpty) {
      return (ok: false, message: 'Aucune URL iCal d\'import configurée.');
    }
    try {
      final base = kSharedDocApiBase.replaceAll(RegExp(r'/+$'), '');
      final resp = await httpBridgeRequest(
        'POST',
        '$base/public/hotel/${Uri.encodeComponent(tenantCode)}/ical-proxy',
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'url': mp.importIcalUrl.trim()}),
      );
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        String err = 'HTTP ${resp.statusCode}';
        try {
          final j = jsonDecode(resp.body);
          if (j is Map && j['error'] != null) err = '${j['error']}';
        } catch (_) {}
        _addChannelLog(
          channelCode: mp.channelCode,
          direction: 'IMPORT_ICAL',
          status: 'ERROR',
          summary: 'Échec import iCal Ch. ${roomNumberFor(mp.roomId)} : $err',
        );
        _persist();
        return (ok: false, message: err);
      }
      final data = jsonDecode(resp.body);
      final ics = data is Map ? '${data['ics'] ?? ''}' : '';
      final res = importIcalContent(
        icsContent: ics,
        channelCode: mp.channelCode,
        roomId: mp.roomId,
        mappingId: mp.id,
      );
      return (ok: true, message: res.message);
    } catch (e) {
      return (ok: false, message: 'Erreur réseau iCal : $e');
    }
  }

  /// Computes the ARI (Availability, Rates, Inventory) & Rate Parity grid for a RoomType over N days.
  List<Map<String, dynamic>> computeAriParityGrid({
    required String roomTypeId,
    int days = 7,
  }) {
    final startDt = DateTime.tryParse(businessDate) ?? DateTime.now();
    final rtRooms = rooms.where((r) => r.roomTypeId == roomTypeId).toList();
    final out = <Map<String, dynamic>>[];

    for (var i = 0; i < days; i++) {
      final d = startDt.add(Duration(days: i));
      final ymd = _todayYmd(d);
      final nextYmd = _todayYmd(d.add(const Duration(days: 1)));
      int freeCount = 0;
      for (final rm in rtRooms) {
        if (rm.housekeepingStatus != 'OOO' && isRoomAvailable(rm.id, ymd, nextYmd)) {
          freeCount++;
        }
      }
      final quote = quoteDynamicRate(
        roomTypeId: roomTypeId,
        checkInDate: ymd,
        checkOutDate: nextYmd,
        ratePlanCode: 'RO',
      );
      final directRate = quote.finalNightlyMru;
      final isAllowed = quote.restrictionBlock == null;
      int minLos = 1;
      for (final s in seasonRules.where((x) => x.active)) {
        if (ymd.compareTo(s.startDate) >= 0 && ymd.compareTo(s.endDate) <= 0) {
          if (s.minLos > minLos) minLos = s.minLos;
        }
      }
      final channelRates = <String, double>{};
      final channelStopSell = <String, bool>{};
      for (final ch in otaChannels) {
        channelRates[ch.code] =
            (directRate * (1 + ch.rateMarkupPct / 100.0)).roundToDouble();
        final anyMapStop = otaRoomMappings.any(
            (m) => m.channelCode == ch.code && m.roomTypeId == roomTypeId && m.stopSell);
        channelStopSell[ch.code] =
            ch.stopSellGlobal || anyMapStop || !isAllowed || freeCount == 0;
      }
      out.add({
        'date': ymd,
        'totalRooms': rtRooms.length,
        'available': freeCount,
        'directRateMru': directRate,
        'minLos': minLos,
        'stopSellDirect': !isAllowed,
        'channelRates': channelRates,
        'channelStopSell': channelStopSell,
      });
    }
    return out;
  }

  /// Pushes Availability, Rates & Restrictions (ARI) to connected OTA channels.
  int pushAriToChannels({String? channelCode, int days = 14}) {
    final targets = otaChannels.where((c) {
      if (channelCode != null && channelCode.isNotEmpty) {
        return c.code == channelCode;
      }
      return c.status == 'CONNECTED';
    }).toList();
    final now = DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ');
    int updates = 0;
    for (final ch in targets) {
      final idx = otaChannels.indexWhere((x) => x.code == ch.code);
      if (idx >= 0) {
        otaChannels[idx] = ch.copyWith(lastSyncAt: now, lastError: '');
      }
      final cells = roomTypes.length * days;
      updates += cells;
      _addChannelLog(
        channelCode: ch.code,
        direction: 'PUSH_ARI',
        status: 'OK',
        summary:
            'Push ARI ${ch.name} ($days j × ${roomTypes.length} cat.) · Markup +${ch.rateMarkupPct.toStringAsFixed(0)}%${ch.stopSellGlobal ? " · STOP-SELL ACTIF" : ""}',
        affectedCount: cells,
      );
    }
    _persist();
    return updates;
  }

  /// Injects a real-time OTA reservation (Booking.com / Expedia / Airbnb) with automatic
  /// commission calculation and Virtual Credit Card (VCC) tracking.
  ({HotelReservation? reservation, String? error}) pullOtaReservation({
    required String channelCode,
    required String guestName,
    String guestPhone = '',
    required String roomTypeId,
    required String checkIn,
    required String checkOut,
    String? externalBookingId,
    String vccLast4 = '',
    bool prepaidByVcc = false,
  }) {
    final ch = channelByCode(channelCode);
    if (ch != null && ch.stopSellGlobal) {
      return (
        reservation: null,
        error: 'Stop-Sell Global actif sur ${ch.name} — réservation rejetée.'
      );
    }
    HotelRoom? chosen;
    for (final rm in rooms.where((r) => r.roomTypeId == roomTypeId)) {
      if (rm.housekeepingStatus != 'OOO' && isRoomAvailable(rm.id, checkIn, checkOut)) {
        chosen = rm;
        break;
      }
    }
    if (chosen == null) {
      _addChannelLog(
        channelCode: channelCode,
        direction: 'CONFLICT',
        status: 'CONFLICT',
        summary:
            'Surbooking bloqué ($channelCode) : aucune chambre libre en $roomTypeId du $checkIn au $checkOut',
        affectedCount: 1,
      );
      _persist();
      return (
        reservation: null,
        error: 'Aucune chambre disponible sur cette catégorie (Overbooking évité).'
      );
    }
    final quote = quoteDynamicRate(
      roomTypeId: roomTypeId,
      checkInDate: checkIn,
      checkOutDate: checkOut,
      ratePlanCode: 'RO',
    );
    final markup = ch?.rateMarkupPct ?? 12.0;
    final commPct = ch?.commissionPct ?? 15.0;
    final otaRate = (quote.finalNightlyMru * (1 + markup / 100.0)).roundToDouble();
    final extRef = (externalBookingId == null || externalBookingId.trim().isEmpty)
        ? '${channelCode.substring(0, 2)}-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}'
        : externalBookingId.trim();
    final nights = HotelReservation(
      id: '',
      code: '',
      roomId: chosen.id,
      guestName: guestName,
      checkInDate: checkIn,
      checkOutDate: checkOut,
      nightlyRateMru: otaRate,
    ).nightsCount;
    final totalStay = otaRate * nights;
    final commMru = (totalStay * commPct / 100.0).roundToDouble();

    final created = createReservation(
      roomId: chosen.id,
      guestName: guestName,
      guestPhone: guestPhone,
      companyName: channelCode.toUpperCase(),
      checkInDate: checkIn,
      checkOutDate: checkOut,
      nightlyRateMru: otaRate,
      depositMru: prepaidByVcc ? totalStay : 0,
      depositPayMethod: prepaidByVcc ? 'Carte VCC OTA' : 'Espèces',
      notes:
          'Ref OTA: $extRef | Comm. ${commPct.toStringAsFixed(1)}% (${commMru.toStringAsFixed(0)} MRU)${vccLast4.isNotEmpty ? " | VCC ****$vccLast4" : ""}',
    );
    final now = DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ');
    final cIdx = otaChannels.indexWhere((c) => c.code == channelCode);
    if (cIdx >= 0) {
      otaChannels[cIdx] = otaChannels[cIdx].copyWith(
        lastSyncAt: now,
        totalSyncedBookings: otaChannels[cIdx].totalSyncedBookings + 1,
      );
    }
    _addChannelLog(
      channelCode: channelCode,
      direction: 'PULL_WEBHOOK',
      status: 'OK',
      summary:
          'Résa $channelCode ${created.code} ($guestName) · Ch. ${chosen.number} · ${totalStay.toStringAsFixed(0)} MRU (Comm. ${commMru.toStringAsFixed(0)} MRU)${vccLast4.isNotEmpty ? " · VCC ****$vccLast4" : ""}',
      affectedCount: 1,
    );
    _persist();
    return (reservation: created, error: null);
  }

  // ==================== SPRINT 9 : SPA/PISCINE, CONCIERGERIE & MICE BEO ====================

  ({HotelSpaAppointment? appointment, String? error}) createSpaAppointment({
    required String date,
    required String timeSlot,
    required String serviceType,
    required String serviceName,
    required String cabinOrZone,
    String therapistName = '',
    required String guestName,
    String guestPhone = '',
    String roomId = '',
    String reservationId = '',
    required double amountMru,
  }) {
    // Prevent double-booking a closed cabin at the same date & timeSlot
    final isSharedZone = cabinOrZone.toLowerCase().contains('piscine') ||
        cabinOrZone.toLowerCase().contains('fitness') ||
        cabinOrZone.toLowerCase().contains('gym');
    if (!isSharedZone) {
      final clash = spaAppointments.any((a) =>
          a.status != 'ANNULE' &&
          a.date == date &&
          a.timeSlot == timeSlot &&
          a.cabinOrZone == cabinOrZone);
      if (clash) {
        return (
          appointment: null,
          error: '$cabinOrZone est déjà réservée le $date à $timeSlot.'
        );
      }
    }
    final code = 'SPA-${(spaAppointments.length + 1).toString().padLeft(3, '0')}';
    final item = HotelSpaAppointment(
      id: 'SPA-${DateTime.now().microsecondsSinceEpoch}',
      code: code,
      date: date,
      timeSlot: timeSlot,
      serviceType: serviceType,
      serviceName: serviceName,
      cabinOrZone: cabinOrZone,
      therapistName: therapistName,
      guestName: guestName,
      guestPhone: guestPhone,
      roomId: roomId,
      reservationId: reservationId,
      amountMru: amountMru,
    );
    spaAppointments.insert(0, item);
    _persist();
    return (appointment: item, error: null);
  }

  void updateSpaAppointmentStatus(String id, String status) {
    final idx = spaAppointments.indexWhere((a) => a.id == id);
    if (idx < 0) return;
    spaAppointments[idx] = spaAppointments[idx].copyWith(status: status);
    _persist();
  }

  String? billSpaToRoomFolio(String appointmentId) {
    final idx = spaAppointments.indexWhere((a) => a.id == appointmentId);
    if (idx < 0) return 'Rendez-vous Spa introuvable.';
    final ap = spaAppointments[idx];
    if (ap.billedToFolio) return 'Déjà reporté sur le Folio chambre.';
    String targetResId = ap.reservationId;
    if (targetResId.isEmpty && ap.roomId.isNotEmpty) {
      final active = inHouseReservations.where((r) => r.roomId == ap.roomId);
      if (active.isNotEmpty) targetResId = active.first.id;
    }
    if (targetResId.isEmpty) {
      return 'Aucune chambre occupée liée à ce client Spa (utilisez Encaisser Direct).';
    }
    final err = postRoomCharge(
      reservationId: targetResId,
      kind: 'SPA',
      label: 'Spa & Bien-Être · ${ap.serviceName} (${ap.code})',
      amountMru: ap.amountMru,
      detail: '${ap.date} ${ap.timeSlot} · ${ap.cabinOrZone}',
    );
    if (err != null) return err;
    spaAppointments[idx] = ap.copyWith(
      billedToFolio: true,
      status: ap.status == 'PLANIFIE' ? 'TERMINE' : ap.status,
    );
    _persist();
    return null;
  }

  void paySpaDirect(String appointmentId, String payMethod) {
    final idx = spaAppointments.indexWhere((a) => a.id == appointmentId);
    if (idx < 0) return;
    spaAppointments[idx] = spaAppointments[idx].copyWith(
      paidMethod: payMethod,
      status: 'TERMINE',
    );
    _persist();
  }

  double get totalSpaRevenueMru => spaAppointments
      .where((a) => a.status != 'ANNULE')
      .fold(0.0, (s, a) => s + a.amountMru);

  HotelConciergeTransfer createConciergeTransfer({
    required String kind,
    required String date,
    required String time,
    String flightNumber = '',
    required String guestName,
    String guestPhone = '',
    String roomNumber = '',
    String reservationId = '',
    required String pickupLocation,
    required String dropoffLocation,
    String driverOrVendor = '',
    String vehicleInfo = '',
    String signBoardText = '',
    required double priceMru,
    double hotelCommissionPct = 15,
  }) {
    final code =
        'TRF-${(conciergeTransfers.length + 1).toString().padLeft(3, '0')}';
    final item = HotelConciergeTransfer(
      id: 'TRF-${DateTime.now().microsecondsSinceEpoch}',
      code: code,
      kind: kind,
      date: date,
      time: time,
      flightNumber: flightNumber.trim().toUpperCase(),
      guestName: guestName.trim(),
      guestPhone: guestPhone.trim(),
      roomNumber: roomNumber.trim(),
      reservationId: reservationId,
      pickupLocation: pickupLocation.trim(),
      dropoffLocation: dropoffLocation.trim(),
      driverOrVendor: driverOrVendor.trim(),
      vehicleInfo: vehicleInfo.trim(),
      signBoardText: signBoardText.trim().isEmpty
          ? guestName.trim().toUpperCase()
          : signBoardText.trim(),
      priceMru: priceMru,
      hotelCommissionPct: hotelCommissionPct,
    );
    conciergeTransfers.insert(0, item);
    _persist();
    return item;
  }

  void updateConciergeTransferStatus(String id, String status) {
    final idx = conciergeTransfers.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    conciergeTransfers[idx] = conciergeTransfers[idx].copyWith(status: status);
    _persist();
  }

  String? billTransferToRoomFolio(String transferId) {
    final idx = conciergeTransfers.indexWhere((t) => t.id == transferId);
    if (idx < 0) return 'Prestation conciergerie introuvable.';
    final tr = conciergeTransfers[idx];
    if (tr.billedToFolio) return 'Déjà reporté sur le Folio chambre.';
    String targetResId = tr.reservationId;
    if (targetResId.isEmpty && tr.roomNumber.isNotEmpty) {
      final rm = rooms.where((r) => r.number == tr.roomNumber);
      if (rm.isNotEmpty) {
        final active =
            inHouseReservations.where((r) => r.roomId == rm.first.id);
        if (active.isNotEmpty) targetResId = active.first.id;
      }
    }
    if (targetResId.isEmpty) {
      return 'Aucune chambre occupée trouvée pour ce client.';
    }
    final err = postRoomCharge(
      reservationId: targetResId,
      kind: 'CONCIERGE',
      label: 'Conciergerie · ${tr.kind} (${tr.code})',
      amountMru: tr.priceMru,
      detail:
          '${tr.pickupLocation} -> ${tr.dropoffLocation}${tr.flightNumber.isNotEmpty ? " · Vol ${tr.flightNumber}" : ""}',
    );
    if (err != null) return err;
    conciergeTransfers[idx] = tr.copyWith(billedToFolio: true);
    _persist();
    return null;
  }

  double get totalConciergeCommissionMru => conciergeTransfers
      .where((t) => t.status != 'ANNULE')
      .fold(0.0, (s, t) => s + t.hotelCommissionMru);

  bool isMiceHallAvailable(String hallName, String eventDate, String slot) {
    return !miceEvents.any((e) {
      if (e.status == 'ANNULE') return false;
      if (e.hallName != hallName || e.eventDate != eventDate) return false;
      if (e.slot == 'JOURNEE_COMPLETE' || slot == 'JOURNEE_COMPLETE') {
        return true;
      }
      return e.slot == slot;
    });
  }

  ({HotelMiceEvent? event, String? error}) createMiceEvent({
    required String title,
    required String clientName,
    String clientPhone = '',
    String companyName = '',
    required String hallName,
    required String eventDate,
    required String slot,
    required int paxCount,
    required String layoutStyle,
    String cateringNotes = '',
    String avTechNotes = '',
    String setupNotes = '',
    required double totalAmountMru,
    double depositMru = 0,
    String status = 'CONFIRME',
  }) {
    if (!isMiceHallAvailable(hallName, eventDate, slot)) {
      return (
        event: null,
        error:
            '$hallName est déjà occupée le $eventDate sur le créneau $slot.'
      );
    }
    final code = 'BEO-${(miceEvents.length + 1).toString().padLeft(3, '0')}';
    final ev = HotelMiceEvent(
      id: 'MICE-${DateTime.now().microsecondsSinceEpoch}',
      code: code,
      title: title.trim(),
      clientName: clientName.trim(),
      clientPhone: clientPhone.trim(),
      companyName: companyName.trim(),
      hallName: hallName,
      eventDate: eventDate,
      slot: slot,
      paxCount: paxCount,
      layoutStyle: layoutStyle,
      cateringNotes: cateringNotes.trim(),
      avTechNotes: avTechNotes.trim(),
      setupNotes: setupNotes.trim(),
      totalAmountMru: totalAmountMru,
      depositMru: depositMru,
      status: status,
    );
    miceEvents.insert(0, ev);
    _persist();
    return (event: ev, error: null);
  }

  void updateMiceEventStatus(String id, String status, {double? depositMru}) {
    final idx = miceEvents.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    miceEvents[idx] = miceEvents[idx].copyWith(
      status: status,
      depositMru: depositMru,
    );
    _persist();
  }

  // ==================== SPRINT 10 : INTELLIGENCE (CONCIERGE, YIELD, ANTI-FRAUDE), MULTI-HÔTELS & RFID ====================

  void updateAiConciergeConfig(HotelAiConciergeConfig cfg) {
    aiConciergeConfig = cfg;
    _persist();
  }

  /// Concierge WhatsApp 24/7 (FR/AR/EN): queries real PMS availability, dynamic rates,
  /// Wi-Fi / check-in info, and can auto-create a Housekeeping / Guest request.
  ({String reply, bool ticketCreated}) simulateConciergeReply(
    String incomingMessage, {
    String lang = 'FR',
    String roomNumber = '',
    String guestName = 'Client WhatsApp',
  }) {
    final msg = incomingMessage.toLowerCase();
    final freeNow = rooms.where((r) {
      if (r.isOutOfOrder) return false;
      final next = _todayYmd(
          (DateTime.tryParse(businessDate) ?? DateTime.now())
              .add(const Duration(days: 1)));
      return isRoomAvailable(r.id, businessDate, next);
    }).length;
    final minRate = roomTypes.isEmpty
        ? 15000.0
        : roomTypes
            .map((e) => e.baseRateMru)
            .reduce((a, b) => a < b ? a : b);

    // 1. Housekeeping / Room request detection
    final asksHk = msg.contains('serviette') ||
        msg.contains('ménage') ||
        msg.contains('menage') ||
        msg.contains('towel') ||
        msg.contains('clean') ||
        msg.contains('مناشف') ||
        msg.contains('تنظيف');
    if (asksHk) {
      bool created = false;
      if (aiConciergeConfig.autoCreateHousekeepingTicket) {
        guestPortalRequests.insert(
          0,
          HotelGuestPortalRequest(
            id: 'GQR-AI-${DateTime.now().microsecondsSinceEpoch}',
            createdAt: DateTime.now()
                .toIso8601String()
                .substring(0, 16)
                .replaceAll('T', ' '),
            roomNumber: roomNumber.isEmpty ? 'Réception' : roomNumber,
            guestName: guestName,
            category: 'HOUSEKEEPING',
            title: 'Demande WhatsApp Concierge',
            details: incomingMessage.trim(),
            status: 'NEW',
          ),
        );
        created = true;
        _persist();
      }
      if (lang == 'AR') {
        return (
          reply:
              'تم تسجيل طلبكم بنجاح وإرساله فوراً إلى فريق التدبير المنزلي${roomNumber.isNotEmpty ? " للغرفة $roomNumber" : ""}. سنكون عندكم خلال دقائق.',
          ticketCreated: created,
        );
      }
      if (lang == 'EN') {
        return (
          reply:
              'Your request has been logged and sent directly to our Housekeeping team${roomNumber.isNotEmpty ? " for Room $roomNumber" : ""}. We will assist you shortly.',
          ticketCreated: created,
        );
      }
      return (
        reply:
            'Votre demande a bien été transmise en temps réel à notre équipe Gouvernance${roomNumber.isNotEmpty ? " pour la chambre $roomNumber" : ""}. Un membre de l\'équipe intervient rapidement.',
        ticketCreated: created,
      );
    }

    // 2. Availability / Price / Booking inquiry
    final asksAvail = msg.contains('dispo') ||
        msg.contains('prix') ||
        msg.contains('tarif') ||
        msg.contains('chambre') ||
        msg.contains('réserv') ||
        msg.contains('price') ||
        msg.contains('room') ||
        msg.contains('book') ||
        msg.contains('غرفة') ||
        msg.contains('سعر') ||
        msg.contains('حجز');
    if (asksAvail) {
      final url =
          '${kSharedDocApiBase.replaceAll(RegExp(r'/+$'), '')}/book/${Uri.encodeComponent(tenantCode)}';
      if (lang == 'AR') {
        return (
          reply:
              'مرحباً بكم. لدينا حالياً $freeNow غرفة متاحة لليوم ابتداءً من ${minRate.toStringAsFixed(0)} أوقية/ليلة. يمكنكم الحجز المباشر بدون عمولة عبر الرابط: $url',
          ticketCreated: false,
        );
      }
      if (lang == 'EN') {
        return (
          reply:
              'Welcome. We currently have $freeNow room(s) available for tonight starting from ${minRate.toStringAsFixed(0)} MRU/night. Book direct (0% commission) here: $url',
          ticketCreated: false,
        );
      }
      return (
        reply:
            'Bonjour. Nous disposons actuellement de $freeNow chambre(s) libre(s) pour ce soir à partir de ${minRate.toStringAsFixed(0)} MRU/nuit. Réservez en direct (0 % commission) : $url',
        ticketCreated: false,
      );
    }

    // 3. Wi-Fi / Check-in / Check-out info
    if (lang == 'AR') {
      return (
        reply:
            'مرحباً بكم في فندقنا. تسجيل الدخول من الساعة ${aiConciergeConfig.checkInTime} والمغادرة حتى ${aiConciergeConfig.checkOutTime}. شبكة الواي فاي: ${aiConciergeConfig.wifiDetails}. كيف يمكننا مساعدتكم؟',
        ticketCreated: false,
      );
    }
    if (lang == 'EN') {
      return (
        reply:
            'Welcome. Check-in is from ${aiConciergeConfig.checkInTime} and Check-out until ${aiConciergeConfig.checkOutTime}. Wi-Fi network: ${aiConciergeConfig.wifiDetails}. How may we assist you?',
        ticketCreated: false,
      );
    }
    return (
      reply:
          'Bonjour. Le Check-In est ouvert à partir de ${aiConciergeConfig.checkInTime} et le Check-Out jusqu\'à ${aiConciergeConfig.checkOutTime}. Réseau Wi-Fi : ${aiConciergeConfig.wifiDetails}. Comment pouvons-nous vous aider ?',
      ticketCreated: false,
    );
  }

  /// Smart Pricing (Yield Analysis): evaluates 7-day occupancy & pickup per room type
  /// and proposes actionable rate adjustments.
  List<HotelSmartPricingRec> generateSmartPricingRecommendations({int days = 7}) {
    final startDt = DateTime.tryParse(businessDate) ?? DateTime.now();
    final recs = <HotelSmartPricingRec>[];
    for (var i = 0; i < days; i++) {
      final d = startDt.add(Duration(days: i));
      final ymd = _todayYmd(d);
      final nextYmd = _todayYmd(d.add(const Duration(days: 1)));
      for (final rt in roomTypes) {
        final rtRooms = rooms.where((r) => r.roomTypeId == rt.id && !r.isOutOfOrder).toList();
        if (rtRooms.isEmpty) continue;
        int occupied = 0;
        for (final rm in rtRooms) {
          if (!isRoomAvailable(rm.id, ymd, nextYmd)) occupied++;
        }
        final occPct = (occupied / rtRooms.length) * 100.0;
        final q = quoteDynamicRate(
          roomTypeId: rt.id,
          ratePlanCode: 'RO',
          checkInDate: ymd,
          checkOutDate: nextYmd,
        );
        final curRate = q.finalNightlyMru;

        double delta = 0;
        String reason = '';
        if (occPct >= 75) {
          delta = occPct >= 90 ? 25 : 15;
          reason =
              'Forte tension (${occPct.toStringAsFixed(0)}% occupé) — hausse tarifaire recommandée pour maximiser l\'ADR.';
        } else if (i <= 1 && occPct < 35) {
          delta = -12;
          reason =
              'Sous-occupation J+$i (${occPct.toStringAsFixed(0)}%) — offre flash Last-Minute pour capter le remplissage.';
        } else if (d.weekday == DateTime.friday || d.weekday == DateTime.saturday) {
          delta = 10;
          reason = 'Demande Week-End — ajustement préventif +10% sur le tarif de base.';
        }
        if (delta != 0) {
          final recRate = (curRate * (1 + delta / 100.0)).roundToDouble();
          recs.add(HotelSmartPricingRec(
            id: 'SPR-$ymd-${rt.id}',
            date: ymd,
            roomTypeId: rt.id,
            roomTypeName: rt.name,
            currentRateMru: curRate,
            recommendedRateMru: recRate,
            deltaPct: delta,
            projectedOccupancyPct: occPct,
            reason: reason,
          ));
        }
      }
    }
    smartPricingRecs = recs;
    _persist();
    return recs;
  }

  /// Applies a Smart Pricing recommendation by creating a targeted 1-day Season Rule.
  bool applySmartPricingRecommendation(String recId) {
    final idx = smartPricingRecs.indexWhere((r) => r.id == recId);
    if (idx < 0) return false;
    final rec = smartPricingRecs[idx];
    if (rec.applied) return true;
    seasonRules.insert(
      0,
      HotelSeasonRule(
        id: 'SEA-AI-${DateTime.now().microsecondsSinceEpoch}',
        name: 'Smart Pricing ${rec.roomTypeName} (${rec.date})',
        startDate: rec.date,
        endDate: rec.date,
        priceMultiplierPct: rec.deltaPct,
        minLos: 1,
        active: true,
      ),
    );
    smartPricingRecs[idx] = rec.copyWith(applied: true);
    logAudit(
      actor: 'Smart Pricing',
      action: 'YIELD_APPLIED',
      summary:
          'Tarif ${rec.roomTypeName} le ${rec.date} ajusté de ${rec.deltaPct > 0 ? "+" : ""}${rec.deltaPct.toStringAsFixed(0)}% (${rec.currentRateMru.toStringAsFixed(0)} -> ${rec.recommendedRateMru.toStringAsFixed(0)} MRU)',
      severity: 'INFO',
      persistNow: false,
    );
    _persist();
    return true;
  }

  /// Anti-Fraud Audit Scan: detects occupied rooms without night charge, high credit notes,
  /// excessive unpaid balances, and active blacklisted guests.
  List<HotelFraudAlert> runAntiFraudScan() {
    final now = DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ');
    final found = <HotelFraudAlert>[];
    int seq = 1;

    for (final r in reservations) {
      final rmNum = roomNumberFor(r.roomId);
      // 1. Occupied room with no NIGHT line posted for businessDate
      if (r.isInHouse) {
        final hasNight = r.folioLines
            .any((l) => l.kind == 'NIGHT' && l.date == businessDate);
        if (!hasNight) {
          found.add(HotelFraudAlert(
            id: 'FRD-NONIGHT-${r.id}',
            code: 'FRD-${(seq++).toString().padLeft(3, '0')}',
            detectedAt: now,
            category: 'OCCUPIED_NO_NIGHT',
            severity: 'CRITIQUE',
            roomNumber: rmNum,
            reservationCode: r.code,
            summary:
                'Ch. $rmNum occupée (${r.guestName}) sans nuitée postée au $businessDate — risque d\'oubli de facturation.',
          ));
        }
      }

      // 2. High credit notes / avoirs (>= 10 000 MRU)
      for (final l in r.folioLines.where((x) => x.kind == 'CREDIT_NOTE')) {
        if (l.amountMru >= 10000) {
          found.add(HotelFraudAlert(
            id: 'FRD-AV-${l.id}',
            code: 'FRD-${(seq++).toString().padLeft(3, '0')}',
            detectedAt: now,
            category: 'HIGH_CREDIT_NOTE',
            severity: 'HAUTE',
            roomNumber: rmNum,
            reservationCode: r.code,
            summary:
                'Avoir élevé -${l.amountMru.toStringAsFixed(0)} MRU sur ${r.code} (Ch. $rmNum) · ${l.detail}',
          ));
        }
      }

      // 3. Excessive unpaid balance (exceeds creditLimit or > 150 000 MRU)
      if ((r.isInHouse || r.status == 'CHECKED_OUT') &&
          ((r.creditLimitMru > 0 && r.balanceDueMru > r.creditLimitMru) ||
              r.balanceDueMru > 150000)) {
        found.add(HotelFraudAlert(
          id: 'FRD-BAL-${r.id}',
          code: 'FRD-${(seq++).toString().padLeft(3, '0')}',
          detectedAt: now,
          category: 'HIGH_UNPAID_BALANCE',
          severity: 'HAUTE',
          roomNumber: rmNum,
          reservationCode: r.code,
          summary:
              'Solde impayé élevé (${r.balanceDueMru.toStringAsFixed(0)} MRU) sur ${r.code} (${r.guestName}, Ch. $rmNum).',
        ));
      }

      // 4. Active reservation for a Blacklisted guest
      if (r.isInHouse || r.status == 'CONFIRMED') {
        final matchBl = guestProfiles.any((g) =>
            g.vipTier == 'BLACKLIST' &&
            (g.fullName.toLowerCase() == r.guestName.toLowerCase() ||
                (g.phone.isNotEmpty && g.phone == r.guestPhone)));
        if (matchBl) {
          found.add(HotelFraudAlert(
            id: 'FRD-BL-${r.id}',
            code: 'FRD-${(seq++).toString().padLeft(3, '0')}',
            detectedAt: now,
            category: 'BLACKLIST_ACTIVE',
            severity: 'CRITIQUE',
            roomNumber: rmNum,
            reservationCode: r.code,
            summary:
                'Alerte Sécurité : client sur liste noire (${r.guestName}) actif sur ${r.code} (Ch. $rmNum).',
          ));
        }
      }
    }

    // Preserve previously resolved states
    final resolvedIds =
        fraudAlerts.where((a) => a.resolved).map((a) => a.id).toSet();
    fraudAlerts = found
        .map((a) => resolvedIds.contains(a.id) ? a.copyWith(resolved: true) : a)
        .toList();
    _persist();
    return fraudAlerts;
  }

  void resolveFraudAlert(String alertId) {
    final idx = fraudAlerts.indexWhere((a) => a.id == alertId);
    if (idx < 0) return;
    fraudAlerts[idx] = fraudAlerts[idx].copyWith(resolved: true);
    _persist();
  }

  // --- Multi-Hôtels (Chaînes & Groupes) ---

  HotelGroupProperty currentPropertySnapshot(String hotelName) {
    final avail = availableRoomsCount;
    final occ = inHouseReservations.length;
    final todayRev = inHouseReservations.fold(
        0.0, (s, r) => s + r.nightlyRateMru);
    final adr = occ > 0 ? todayRev / occ : 0.0;
    final monthRev = nightAudits.take(30).fold(
            0.0, (s, a) => s + a.roomRevenueMru + a.fbRevenueMru + a.otherRevenueMru) +
        todayRev;
    return HotelGroupProperty(
      id: 'PROP-CURRENT',
      code: tenantCode.toUpperCase(),
      name: hotelName.isEmpty ? 'Établissement Principal' : hotelName,
      city: 'Nouakchott',
      totalRooms: avail,
      occupiedRooms: occ,
      adrMru: adr,
      todayRevenueMru: todayRev,
      monthlyRevenueMru: monthRev,
      shareVipBlacklist: true,
      shareCorporateAccounts: true,
    );
  }

  void upsertGroupProperty(HotelGroupProperty prop) {
    final idx = groupProperties.indexWhere((p) => p.id == prop.id);
    if (idx >= 0) {
      groupProperties[idx] = prop;
    } else {
      groupProperties.add(prop);
    }
    _persist();
  }

  void deleteGroupProperty(String id) {
    groupProperties.removeWhere((p) => p.id == id);
    _persist();
  }

  ({
    int propertiesCount,
    int totalRooms,
    int occupiedRooms,
    double consolidatedOccupancyPct,
    double consolidatedAdrMru,
    double consolidatedRevParMru,
    double consolidatedTodayRevMru,
    double consolidatedMonthRevMru,
  }) consolidatedGroupKpis(String currentHotelName) {
    final all = [currentPropertySnapshot(currentHotelName), ...groupProperties];
    final totR = all.fold(0, (s, p) => s + p.totalRooms);
    final occR = all.fold(0, (s, p) => s + p.occupiedRooms);
    final revDay = all.fold(0.0, (s, p) => s + p.todayRevenueMru);
    final revMonth = all.fold(0.0, (s, p) => s + p.monthlyRevenueMru);
    final occPct = totR <= 0 ? 0.0 : (occR / totR) * 100.0;
    final adr = occR <= 0 ? 0.0 : revDay / occR;
    final revPar = totR <= 0 ? 0.0 : revDay / totR;
    return (
      propertiesCount: all.length,
      totalRooms: totR,
      occupiedRooms: occR,
      consolidatedOccupancyPct: occPct,
      consolidatedAdrMru: adr,
      consolidatedRevParMru: revPar,
      consolidatedTodayRevMru: revDay,
      consolidatedMonthRevMru: revMonth,
    );
  }

  // --- Hardware Serrures Connectées RFID / Mobile Key ---

  ({HotelRfidKeyCard? card, String? error}) encodeRfidKeyCard({
    required String reservationId,
    String provider = 'TTLOCK',
    bool generateMobilePin = true,
    String encodedBy = 'Réception',
  }) {
    final idx = reservations.indexWhere((r) => r.id == reservationId);
    if (idx < 0) return (card: null, error: 'Réservation introuvable.');
    final r = reservations[idx];
    final rmNum = roomNumberFor(r.roomId);
    final ms = DateTime.now().microsecondsSinceEpoch;
    final uidHex = ms.toRadixString(16).toUpperCase().padLeft(8, '0');
    final uid =
        '${uidHex.substring(uidHex.length - 8, uidHex.length - 6)}:${uidHex.substring(uidHex.length - 6, uidHex.length - 4)}:${uidHex.substring(uidHex.length - 4, uidHex.length - 2)}:${uidHex.substring(uidHex.length - 2)}';
    final pin = generateMobilePin
        ? '${(100000 + (ms % 899999))}'
        : '';
    final now =
        DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ');
    final card = HotelRfidKeyCard(
      id: 'KEY-$ms',
      cardUid: uid,
      provider: provider,
      roomId: r.roomId,
      roomNumber: rmNum,
      reservationId: r.id,
      guestName: r.guestName,
      validFrom: '${r.checkInDate} ${aiConciergeConfig.checkInTime}',
      validUntil: '${r.checkOutDate} ${aiConciergeConfig.checkOutTime}',
      mobileKeyPin: pin,
      status: 'ACTIVE',
      encodedAt: now,
      encodedBy: encodedBy,
    );
    rfidKeyCards.insert(0, card);
    logAudit(
      actor: encodedBy,
      action: 'RFID_KEY_ENCODED',
      roomNumber: rmNum,
      reservationCode: r.code,
      summary:
          'Carte RFID $provider encodée ($uid) pour Ch. $rmNum (${r.guestName}) · Valide jusqu\'au ${r.checkOutDate}',
      severity: 'INFO',
      persistNow: false,
    );
    _persist();
    return (card: card, error: null);
  }

  void revokeRfidKeyCard(String cardId, {String actor = 'Réception'}) {
    final idx = rfidKeyCards.indexWhere((c) => c.id == cardId);
    if (idx < 0) return;
    final c = rfidKeyCards[idx];
    rfidKeyCards[idx] = c.copyWith(status: 'REVOKED');
    logAudit(
      actor: actor,
      action: 'RFID_KEY_REVOKED',
      roomNumber: c.roomNumber,
      summary:
          'Carte RFID ${c.cardUid} (Ch. ${c.roomNumber} · ${c.guestName}) désactivée.',
      severity: 'WARN',
      persistNow: false,
    );
    _persist();
  }

  int revokeAllKeysForReservation(String reservationId) {
    int count = 0;
    for (var i = 0; i < rfidKeyCards.length; i++) {
      if (rfidKeyCards[i].reservationId == reservationId &&
          rfidKeyCards[i].status == 'ACTIVE') {
        rfidKeyCards[i] = rfidKeyCards[i].copyWith(status: 'EXPIRED');
        count++;
      }
    }
    if (count > 0) _persist();
    return count;
  }
}
