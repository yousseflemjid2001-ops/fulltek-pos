/// Full·Tek Hotel PMS — Data Models (Phase 1 Core PMS + Folio Split + Night Audit USALI)

class HotelRoomType {
  final String id;
  final String name;
  final int capacityAdults;
  final int capacityChildren;
  final double baseRateMru;
  final double weekendRateMru;
  final int colorValue;

  const HotelRoomType({
    required this.id,
    required this.name,
    this.capacityAdults = 2,
    this.capacityChildren = 1,
    required this.baseRateMru,
    double? weekendRateMru,
    this.colorValue = 0xFF0D9488,
  }) : weekendRateMru = weekendRateMru ?? baseRateMru;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'capacityAdults': capacityAdults,
        'capacityChildren': capacityChildren,
        'baseRateMru': baseRateMru,
        'weekendRateMru': weekendRateMru,
        'colorValue': colorValue,
      };

  factory HotelRoomType.fromJson(Map<String, dynamic> j) => HotelRoomType(
        id: '${j['id'] ?? 'RT-1'}',
        name: '${j['name'] ?? 'Standard'}',
        capacityAdults: (j['capacityAdults'] as num?)?.toInt() ?? 2,
        capacityChildren: (j['capacityChildren'] as num?)?.toInt() ?? 1,
        baseRateMru: (j['baseRateMru'] as num?)?.toDouble() ?? 15000,
        weekendRateMru: (j['weekendRateMru'] as num?)?.toDouble(),
        colorValue: (j['colorValue'] as num?)?.toInt() ?? 0xFF0D9488,
      );
}

class HotelRoom {
  final String id;
  final String number;
  final String floor;
  final String roomTypeId;
  /// PROPRE | SALE | EN_COURS | A_INSPECTER | OOO
  final String housekeepingStatus;
  final String note;
  final String assignedHousekeeper;
  final bool doNotDisturb;

  const HotelRoom({
    required this.id,
    required this.number,
    required this.floor,
    required this.roomTypeId,
    this.housekeepingStatus = 'PROPRE',
    this.note = '',
    this.assignedHousekeeper = '',
    this.doNotDisturb = false,
  });

  bool get isOutOfOrder => housekeepingStatus == 'OOO';

  HotelRoom copyWith({
    String? number,
    String? floor,
    String? roomTypeId,
    String? housekeepingStatus,
    String? note,
    String? assignedHousekeeper,
    bool? doNotDisturb,
  }) =>
      HotelRoom(
        id: id,
        number: number ?? this.number,
        floor: floor ?? this.floor,
        roomTypeId: roomTypeId ?? this.roomTypeId,
        housekeepingStatus: housekeepingStatus ?? this.housekeepingStatus,
        note: note ?? this.note,
        assignedHousekeeper: assignedHousekeeper ?? this.assignedHousekeeper,
        doNotDisturb: doNotDisturb ?? this.doNotDisturb,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'floor': floor,
        'roomTypeId': roomTypeId,
        'housekeepingStatus': housekeepingStatus,
        'note': note,
        'assignedHousekeeper': assignedHousekeeper,
        'doNotDisturb': doNotDisturb,
      };

  factory HotelRoom.fromJson(Map<String, dynamic> j) => HotelRoom(
        id: '${j['id'] ?? 'RM-101'}',
        number: '${j['number'] ?? '101'}',
        floor: '${j['floor'] ?? '1er Étage'}',
        roomTypeId: '${j['roomTypeId'] ?? 'RT-STD'}',
        housekeepingStatus: '${j['housekeepingStatus'] ?? 'PROPRE'}',
        note: '${j['note'] ?? ''}',
        assignedHousekeeper: '${j['assignedHousekeeper'] ?? ''}',
        doNotDisturb: j['doNotDisturb'] == true,
      );
}

class HotelRatePlan {
  final String code; // RO | BB | HB | FB | CORP
  final String name;
  final double supplementPerNightMru;

  const HotelRatePlan({
    required this.code,
    required this.name,
    this.supplementPerNightMru = 0,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'supplementPerNightMru': supplementPerNightMru,
      };

  factory HotelRatePlan.fromJson(Map<String, dynamic> j) => HotelRatePlan(
        code: '${j['code'] ?? 'RO'}',
        name: '${j['name'] ?? 'Chambre Seule (RO)'}',
        supplementPerNightMru:
            (j['supplementPerNightMru'] as num?)?.toDouble() ?? 0,
      );
}

class HotelFolioLine {
  final String id;
  final String date; // YYYY-MM-DD
  final String folioCode; // 'A' (Principal / Entreprise) | 'B' (Extras / Personnel)
  /// NIGHT | POS_RESTO | PARKING | ATTRACTIONS | MINIBAR | LAUNDRY | SPA | CITY_TAX | DEPOSIT | PAYMENT
  final String kind;
  final String label;
  final double amountMru; // positive = charge, negative or PAYMENT/DEPOSIT = credit
  final String detail;
  final String payMethod;
  final String refId;

  const HotelFolioLine({
    required this.id,
    required this.date,
    this.folioCode = 'A',
    required this.kind,
    required this.label,
    required this.amountMru,
    this.detail = '',
    this.payMethod = '',
    this.refId = '',
  });

  bool get isCredit =>
      kind == 'PAYMENT' || kind == 'DEPOSIT' || kind == 'CREDIT_NOTE';

  HotelFolioLine copyWith({
    String? folioCode,
    double? amountMru,
    String? label,
    String? detail,
  }) =>
      HotelFolioLine(
        id: id,
        date: date,
        folioCode: folioCode ?? this.folioCode,
        kind: kind,
        label: label ?? this.label,
        amountMru: amountMru ?? this.amountMru,
        detail: detail ?? this.detail,
        payMethod: payMethod,
        refId: refId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'folioCode': folioCode,
        'kind': kind,
        'label': label,
        'amountMru': amountMru,
        'detail': detail,
        'payMethod': payMethod,
        'refId': refId,
      };

  factory HotelFolioLine.fromJson(Map<String, dynamic> j) => HotelFolioLine(
        id: '${j['id'] ?? ''}',
        date: '${j['date'] ?? ''}',
        folioCode: '${j['folioCode'] ?? 'A'}',
        kind: '${j['kind'] ?? 'NIGHT'}',
        label: '${j['label'] ?? ''}',
        amountMru: (j['amountMru'] as num?)?.toDouble() ?? 0,
        detail: '${j['detail'] ?? ''}',
        payMethod: '${j['payMethod'] ?? ''}',
        refId: '${j['refId'] ?? ''}',
      );
}

class HotelReservation {
  final String id;
  final String code; // RES-0001
  final String guestName;
  final String guestPhone;
  final String idNumber; // Passeport / CNI / NNIE
  final String nationality;
  final String companyName;
  final String roomId;
  final String ratePlanCode;
  final String checkInDate; // YYYY-MM-DD
  final String checkOutDate; // YYYY-MM-DD
  final int adults;
  final int children;
  final double nightlyRateMru;
  /// OPTION | CONFIRMED | IN_HOUSE | CHECKED_OUT | NO_SHOW | CANCELLED
  final String status;
  final bool noPost; // Block POS Room Charges
  final double creditLimitMru; // 0 = illimité
  final bool autoRouteExtrasToFolioB;
  final double depositMru;
  final String notes;
  final List<HotelFolioLine> folioLines;
  // --- Sprint 2: Groupes/Blocs, Day-Use, Upgrades, No-Show ---
  final String groupId;
  final String groupName;
  final bool isGroupMaster;
  final bool isDayUse;
  final String dayUseSlot; // e.g. '09:00 - 18:00'
  final String upgradedFromRoomTypeId;
  final bool upgradeComplimentary;
  final double upgradeSupplementMru;
  final double noShowPenaltyMru;
  final String cancelReason;
  // --- Pilier 2: Fiche de Police Officielle, Scan Passeport OCR/MRZ, Signature & Cautions ---
  final String idDocType; // PASSEPORT | CNI | NNI | TITRE_SEJOUR | PERMIS
  final String idIssueDate;
  final String idIssuePlace;
  final String birthDate;
  final String birthPlace;
  final String profession;
  final String comingFrom;
  final String goingTo;
  final String vehiclePlate;
  final String idScanDataUrl;
  final String idMrzRaw;
  final String signatureDataUrl;
  final String policeSignedAt;
  final double securityDepositMru;
  final String securityDepositMethod;
  /// NONE | HELD | REFUNDED | RETAINED | PARTIAL_RETAINED
  final String securityDepositStatus;
  final double securityDepositRetainedMru;
  final String securityDepositNote;
  final String securityDepositDate;
  // --- Pilier 3: Multi-Folios (A/B/C), Payeurs & Routage Auto par Catégorie ---
  final Map<String, String> folioPayers;
  final Map<String, String> routingRules;

  const HotelReservation({
    required this.id,
    required this.code,
    required this.guestName,
    this.guestPhone = '',
    this.idNumber = '',
    this.nationality = 'Mauritanie',
    this.companyName = '',
    required this.roomId,
    this.ratePlanCode = 'BB',
    required this.checkInDate,
    required this.checkOutDate,
    this.adults = 1,
    this.children = 0,
    required this.nightlyRateMru,
    this.status = 'CONFIRMED',
    this.noPost = false,
    this.creditLimitMru = 0,
    this.autoRouteExtrasToFolioB = false,
    this.depositMru = 0,
    this.notes = '',
    this.folioLines = const [],
    this.groupId = '',
    this.groupName = '',
    this.isGroupMaster = false,
    this.isDayUse = false,
    this.dayUseSlot = '09:00 - 18:00',
    this.upgradedFromRoomTypeId = '',
    this.upgradeComplimentary = false,
    this.upgradeSupplementMru = 0,
    this.noShowPenaltyMru = 0,
    this.cancelReason = '',
    this.idDocType = 'PASSEPORT',
    this.idIssueDate = '',
    this.idIssuePlace = '',
    this.birthDate = '',
    this.birthPlace = '',
    this.profession = '',
    this.comingFrom = '',
    this.goingTo = '',
    this.vehiclePlate = '',
    this.idScanDataUrl = '',
    this.idMrzRaw = '',
    this.signatureDataUrl = '',
    this.policeSignedAt = '',
    this.securityDepositMru = 0,
    this.securityDepositMethod = 'Espèces',
    this.securityDepositStatus = 'NONE',
    this.securityDepositRetainedMru = 0,
    this.securityDepositNote = '',
    this.securityDepositDate = '',
    this.folioPayers = const {},
    this.routingRules = const {},
  });

  bool get isGroupBooking => groupId.isNotEmpty;
  bool get isUpgraded => upgradedFromRoomTypeId.isNotEmpty;
  bool get isPoliceComplete =>
      idNumber.trim().isNotEmpty &&
      (birthDate.trim().isNotEmpty ||
          signatureDataUrl.isNotEmpty ||
          policeSignedAt.isNotEmpty);
  bool get hasHeldDeposit =>
      securityDepositStatus == 'HELD' && securityDepositMru > 0;
  double get securityDepositRefundedMru {
    if (securityDepositStatus == 'REFUNDED') return securityDepositMru;
    if (securityDepositStatus == 'PARTIAL_RETAINED') {
      final rem = securityDepositMru - securityDepositRetainedMru;
      return rem > 0 ? rem : 0;
    }
    return 0;
  }

  int get nightsCount {
    if (isDayUse) return 1;
    final a = DateTime.tryParse(checkInDate);
    final b = DateTime.tryParse(checkOutDate);
    if (a == null || b == null) return 1;
    final diff = b.difference(a).inDays;
    return diff < 1 ? 1 : diff;
  }

  double totalChargesFor(String? folioCode) => folioLines
      .where((l) => !l.isCredit && (folioCode == null || l.folioCode == folioCode))
      .fold<double>(0, (s, l) => s + l.amountMru);

  double totalCreditsFor(String? folioCode) => folioLines
      .where((l) => l.isCredit && (folioCode == null || l.folioCode == folioCode))
      .fold<double>(0, (s, l) => s + l.amountMru);

  double balanceDueFor(String? folioCode) =>
      totalChargesFor(folioCode) - totalCreditsFor(folioCode);

  double get totalChargesMru => totalChargesFor(null);
  double get totalCreditsMru => totalCreditsFor(null);
  double get balanceDueMru => balanceDueFor(null);

  bool get isInHouse => status == 'IN_HOUSE';
  bool get isActiveOnRack =>
      status == 'OPTION' || status == 'CONFIRMED' || status == 'IN_HOUSE';

  HotelReservation copyWith({
    String? guestName,
    String? guestPhone,
    String? idNumber,
    String? nationality,
    String? companyName,
    String? roomId,
    String? ratePlanCode,
    String? checkInDate,
    String? checkOutDate,
    int? adults,
    int? children,
    double? nightlyRateMru,
    String? status,
    bool? noPost,
    double? creditLimitMru,
    bool? autoRouteExtrasToFolioB,
    double? depositMru,
    String? notes,
    List<HotelFolioLine>? folioLines,
    String? groupId,
    String? groupName,
    bool? isGroupMaster,
    bool? isDayUse,
    String? dayUseSlot,
    String? upgradedFromRoomTypeId,
    bool? upgradeComplimentary,
    double? upgradeSupplementMru,
    double? noShowPenaltyMru,
    String? cancelReason,
    String? idDocType,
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
    String? policeSignedAt,
    double? securityDepositMru,
    String? securityDepositMethod,
    String? securityDepositStatus,
    double? securityDepositRetainedMru,
    String? securityDepositNote,
    String? securityDepositDate,
    Map<String, String>? folioPayers,
    Map<String, String>? routingRules,
  }) =>
      HotelReservation(
        id: id,
        code: code,
        guestName: guestName ?? this.guestName,
        guestPhone: guestPhone ?? this.guestPhone,
        idNumber: idNumber ?? this.idNumber,
        nationality: nationality ?? this.nationality,
        companyName: companyName ?? this.companyName,
        roomId: roomId ?? this.roomId,
        ratePlanCode: ratePlanCode ?? this.ratePlanCode,
        checkInDate: checkInDate ?? this.checkInDate,
        checkOutDate: checkOutDate ?? this.checkOutDate,
        adults: adults ?? this.adults,
        children: children ?? this.children,
        nightlyRateMru: nightlyRateMru ?? this.nightlyRateMru,
        status: status ?? this.status,
        noPost: noPost ?? this.noPost,
        creditLimitMru: creditLimitMru ?? this.creditLimitMru,
        autoRouteExtrasToFolioB:
            autoRouteExtrasToFolioB ?? this.autoRouteExtrasToFolioB,
        depositMru: depositMru ?? this.depositMru,
        notes: notes ?? this.notes,
        folioLines: folioLines ?? this.folioLines,
        groupId: groupId ?? this.groupId,
        groupName: groupName ?? this.groupName,
        isGroupMaster: isGroupMaster ?? this.isGroupMaster,
        isDayUse: isDayUse ?? this.isDayUse,
        dayUseSlot: dayUseSlot ?? this.dayUseSlot,
        upgradedFromRoomTypeId:
            upgradedFromRoomTypeId ?? this.upgradedFromRoomTypeId,
        upgradeComplimentary: upgradeComplimentary ?? this.upgradeComplimentary,
        upgradeSupplementMru: upgradeSupplementMru ?? this.upgradeSupplementMru,
        noShowPenaltyMru: noShowPenaltyMru ?? this.noShowPenaltyMru,
        cancelReason: cancelReason ?? this.cancelReason,
        idDocType: idDocType ?? this.idDocType,
        idIssueDate: idIssueDate ?? this.idIssueDate,
        idIssuePlace: idIssuePlace ?? this.idIssuePlace,
        birthDate: birthDate ?? this.birthDate,
        birthPlace: birthPlace ?? this.birthPlace,
        profession: profession ?? this.profession,
        comingFrom: comingFrom ?? this.comingFrom,
        goingTo: goingTo ?? this.goingTo,
        vehiclePlate: vehiclePlate ?? this.vehiclePlate,
        idScanDataUrl: idScanDataUrl ?? this.idScanDataUrl,
        idMrzRaw: idMrzRaw ?? this.idMrzRaw,
        signatureDataUrl: signatureDataUrl ?? this.signatureDataUrl,
        policeSignedAt: policeSignedAt ?? this.policeSignedAt,
        securityDepositMru: securityDepositMru ?? this.securityDepositMru,
        securityDepositMethod:
            securityDepositMethod ?? this.securityDepositMethod,
        securityDepositStatus:
            securityDepositStatus ?? this.securityDepositStatus,
        securityDepositRetainedMru:
            securityDepositRetainedMru ?? this.securityDepositRetainedMru,
        securityDepositNote: securityDepositNote ?? this.securityDepositNote,
        securityDepositDate: securityDepositDate ?? this.securityDepositDate,
        folioPayers: folioPayers ?? this.folioPayers,
        routingRules: routingRules ?? this.routingRules,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'guestName': guestName,
        'guestPhone': guestPhone,
        'idNumber': idNumber,
        'nationality': nationality,
        'companyName': companyName,
        'roomId': roomId,
        'ratePlanCode': ratePlanCode,
        'checkInDate': checkInDate,
        'checkOutDate': checkOutDate,
        'adults': adults,
        'children': children,
        'nightlyRateMru': nightlyRateMru,
        'status': status,
        'noPost': noPost,
        'creditLimitMru': creditLimitMru,
        'autoRouteExtrasToFolioB': autoRouteExtrasToFolioB,
        'depositMru': depositMru,
        'notes': notes,
        'folioLines': folioLines.map((e) => e.toJson()).toList(),
        'groupId': groupId,
        'groupName': groupName,
        'isGroupMaster': isGroupMaster,
        'isDayUse': isDayUse,
        'dayUseSlot': dayUseSlot,
        'upgradedFromRoomTypeId': upgradedFromRoomTypeId,
        'upgradeComplimentary': upgradeComplimentary,
        'upgradeSupplementMru': upgradeSupplementMru,
        'noShowPenaltyMru': noShowPenaltyMru,
        'cancelReason': cancelReason,
        'idDocType': idDocType,
        'idIssueDate': idIssueDate,
        'idIssuePlace': idIssuePlace,
        'birthDate': birthDate,
        'birthPlace': birthPlace,
        'profession': profession,
        'comingFrom': comingFrom,
        'goingTo': goingTo,
        'vehiclePlate': vehiclePlate,
        'idScanDataUrl': idScanDataUrl,
        'idMrzRaw': idMrzRaw,
        'signatureDataUrl': signatureDataUrl,
        'policeSignedAt': policeSignedAt,
        'securityDepositMru': securityDepositMru,
        'securityDepositMethod': securityDepositMethod,
        'securityDepositStatus': securityDepositStatus,
        'securityDepositRetainedMru': securityDepositRetainedMru,
        'securityDepositNote': securityDepositNote,
        'securityDepositDate': securityDepositDate,
        'folioPayers': folioPayers,
        'routingRules': routingRules,
      };

  factory HotelReservation.fromJson(Map<String, dynamic> j) => HotelReservation(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? 'RES-0001'}',
        guestName: '${j['guestName'] ?? ''}',
        guestPhone: '${j['guestPhone'] ?? ''}',
        idNumber: '${j['idNumber'] ?? ''}',
        nationality: '${j['nationality'] ?? 'Mauritanie'}',
        companyName: '${j['companyName'] ?? ''}',
        roomId: '${j['roomId'] ?? ''}',
        ratePlanCode: '${j['ratePlanCode'] ?? 'BB'}',
        checkInDate: '${j['checkInDate'] ?? ''}',
        checkOutDate: '${j['checkOutDate'] ?? ''}',
        adults: (j['adults'] as num?)?.toInt() ?? 1,
        children: (j['children'] as num?)?.toInt() ?? 0,
        nightlyRateMru: (j['nightlyRateMru'] as num?)?.toDouble() ?? 15000,
        status: '${j['status'] ?? 'CONFIRMED'}',
        noPost: j['noPost'] == true,
        creditLimitMru: (j['creditLimitMru'] as num?)?.toDouble() ?? 0,
        autoRouteExtrasToFolioB: j['autoRouteExtrasToFolioB'] == true,
        depositMru: (j['depositMru'] as num?)?.toDouble() ?? 0,
        notes: '${j['notes'] ?? ''}',
        folioLines: ((j['folioLines'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => HotelFolioLine.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        groupId: '${j['groupId'] ?? ''}',
        groupName: '${j['groupName'] ?? ''}',
        isGroupMaster: j['isGroupMaster'] == true,
        isDayUse: j['isDayUse'] == true,
        dayUseSlot: '${j['dayUseSlot'] ?? '09:00 - 18:00'}',
        upgradedFromRoomTypeId: '${j['upgradedFromRoomTypeId'] ?? ''}',
        upgradeComplimentary: j['upgradeComplimentary'] == true,
        upgradeSupplementMru:
            (j['upgradeSupplementMru'] as num?)?.toDouble() ?? 0,
        noShowPenaltyMru: (j['noShowPenaltyMru'] as num?)?.toDouble() ?? 0,
        cancelReason: '${j['cancelReason'] ?? ''}',
        idDocType: '${j['idDocType'] ?? 'PASSEPORT'}',
        idIssueDate: '${j['idIssueDate'] ?? ''}',
        idIssuePlace: '${j['idIssuePlace'] ?? ''}',
        birthDate: '${j['birthDate'] ?? ''}',
        birthPlace: '${j['birthPlace'] ?? ''}',
        profession: '${j['profession'] ?? ''}',
        comingFrom: '${j['comingFrom'] ?? ''}',
        goingTo: '${j['goingTo'] ?? ''}',
        vehiclePlate: '${j['vehiclePlate'] ?? ''}',
        idScanDataUrl: '${j['idScanDataUrl'] ?? ''}',
        idMrzRaw: '${j['idMrzRaw'] ?? ''}',
        signatureDataUrl: '${j['signatureDataUrl'] ?? ''}',
        policeSignedAt: '${j['policeSignedAt'] ?? ''}',
        securityDepositMru: (j['securityDepositMru'] as num?)?.toDouble() ?? 0,
        securityDepositMethod: '${j['securityDepositMethod'] ?? 'Espèces'}',
        securityDepositStatus: '${j['securityDepositStatus'] ?? 'NONE'}',
        securityDepositRetainedMru:
            (j['securityDepositRetainedMru'] as num?)?.toDouble() ?? 0,
        securityDepositNote: '${j['securityDepositNote'] ?? ''}',
        securityDepositDate: '${j['securityDepositDate'] ?? ''}',
        folioPayers: (j['folioPayers'] is Map)
            ? (j['folioPayers'] as Map)
                .map((k, v) => MapEntry('$k', '$v'))
            : const {},
        routingRules: (j['routingRules'] is Map)
            ? (j['routingRules'] as Map)
                .map((k, v) => MapEntry('$k', '$v'))
            : const {},
      );
}

class HotelGroupBlock {
  final String id;
  final String code; // GRP-0001
  final String name; // ex: Délégation SNIM / Sommet UEMOA
  final String companyName;
  final String contactName;
  final String contactPhone;
  final String checkInDate;
  final String checkOutDate;
  final String cutoffDate;
  final String ratePlanCode;
  final bool masterFolioRouting;
  final String notes;
  /// OPTION | CONFIRMED | IN_HOUSE | CHECKED_OUT | CANCELLED
  final String status;
  final String createdAt;

  const HotelGroupBlock({
    required this.id,
    required this.code,
    required this.name,
    this.companyName = '',
    this.contactName = '',
    this.contactPhone = '',
    required this.checkInDate,
    required this.checkOutDate,
    this.cutoffDate = '',
    this.ratePlanCode = 'BB',
    this.masterFolioRouting = true,
    this.notes = '',
    this.status = 'CONFIRMED',
    this.createdAt = '',
  });

  HotelGroupBlock copyWith({
    String? name,
    String? companyName,
    String? contactName,
    String? contactPhone,
    String? checkInDate,
    String? checkOutDate,
    String? cutoffDate,
    String? ratePlanCode,
    bool? masterFolioRouting,
    String? notes,
    String? status,
  }) =>
      HotelGroupBlock(
        id: id,
        code: code,
        name: name ?? this.name,
        companyName: companyName ?? this.companyName,
        contactName: contactName ?? this.contactName,
        contactPhone: contactPhone ?? this.contactPhone,
        checkInDate: checkInDate ?? this.checkInDate,
        checkOutDate: checkOutDate ?? this.checkOutDate,
        cutoffDate: cutoffDate ?? this.cutoffDate,
        ratePlanCode: ratePlanCode ?? this.ratePlanCode,
        masterFolioRouting: masterFolioRouting ?? this.masterFolioRouting,
        notes: notes ?? this.notes,
        status: status ?? this.status,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'companyName': companyName,
        'contactName': contactName,
        'contactPhone': contactPhone,
        'checkInDate': checkInDate,
        'checkOutDate': checkOutDate,
        'cutoffDate': cutoffDate,
        'ratePlanCode': ratePlanCode,
        'masterFolioRouting': masterFolioRouting,
        'notes': notes,
        'status': status,
        'createdAt': createdAt,
      };

  factory HotelGroupBlock.fromJson(Map<String, dynamic> j) => HotelGroupBlock(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? 'GRP-0001'}',
        name: '${j['name'] ?? ''}',
        companyName: '${j['companyName'] ?? ''}',
        contactName: '${j['contactName'] ?? ''}',
        contactPhone: '${j['contactPhone'] ?? ''}',
        checkInDate: '${j['checkInDate'] ?? ''}',
        checkOutDate: '${j['checkOutDate'] ?? ''}',
        cutoffDate: '${j['cutoffDate'] ?? ''}',
        ratePlanCode: '${j['ratePlanCode'] ?? 'BB'}',
        masterFolioRouting: j['masterFolioRouting'] != false,
        notes: '${j['notes'] ?? ''}',
        status: '${j['status'] ?? 'CONFIRMED'}',
        createdAt: '${j['createdAt'] ?? ''}',
      );
}

class HotelNightAuditRecord {
  final String businessDate;
  final String auditedAt;
  final String auditedBy;
  final int occupiedRooms;
  final int availableRooms;
  final double occupancyPct;
  final double roomRevenueMru;
  final double fbRevenueMru;
  final double otherRevenueMru;
  final double adrMru;
  final double revParMru;
  final double trevParMru;
  final int nightsPostedCount;

  const HotelNightAuditRecord({
    required this.businessDate,
    required this.auditedAt,
    required this.auditedBy,
    required this.occupiedRooms,
    required this.availableRooms,
    required this.occupancyPct,
    required this.roomRevenueMru,
    required this.fbRevenueMru,
    required this.otherRevenueMru,
    required this.adrMru,
    required this.revParMru,
    required this.trevParMru,
    required this.nightsPostedCount,
  });

  double get totalRevenueMru => roomRevenueMru + fbRevenueMru + otherRevenueMru;

  Map<String, dynamic> toJson() => {
        'businessDate': businessDate,
        'auditedAt': auditedAt,
        'auditedBy': auditedBy,
        'occupiedRooms': occupiedRooms,
        'availableRooms': availableRooms,
        'occupancyPct': occupancyPct,
        'roomRevenueMru': roomRevenueMru,
        'fbRevenueMru': fbRevenueMru,
        'otherRevenueMru': otherRevenueMru,
        'adrMru': adrMru,
        'revParMru': revParMru,
        'trevParMru': trevParMru,
        'nightsPostedCount': nightsPostedCount,
      };

  factory HotelNightAuditRecord.fromJson(Map<String, dynamic> j) =>
      HotelNightAuditRecord(
        businessDate: '${j['businessDate'] ?? ''}',
        auditedAt: '${j['auditedAt'] ?? ''}',
        auditedBy: '${j['auditedBy'] ?? ''}',
        occupiedRooms: (j['occupiedRooms'] as num?)?.toInt() ?? 0,
        availableRooms: (j['availableRooms'] as num?)?.toInt() ?? 0,
        occupancyPct: (j['occupancyPct'] as num?)?.toDouble() ?? 0,
        roomRevenueMru: (j['roomRevenueMru'] as num?)?.toDouble() ?? 0,
        fbRevenueMru: (j['fbRevenueMru'] as num?)?.toDouble() ?? 0,
        otherRevenueMru: (j['otherRevenueMru'] as num?)?.toDouble() ?? 0,
        adrMru: (j['adrMru'] as num?)?.toDouble() ?? 0,
        revParMru: (j['revParMru'] as num?)?.toDouble() ?? 0,
        trevParMru: (j['trevParMru'] as num?)?.toDouble() ?? 0,
        nightsPostedCount: (j['nightsPostedCount'] as num?)?.toInt() ?? 0,
      );
}

// ==================== SPRINT 4 : CRM CLIENT 360° & COMPTES CORPORATE B2B ====================

class HotelGuestProfile {
  final String id;
  final String fullName;
  final String phone;
  final String email;
  final String nationality;
  final String idDocType;
  final String idNumber;
  final String companyName;
  /// STANDARD | FIDELE | VIP | AMBASSADE | BLACKLIST
  final String vipTier;
  final String blacklistReason;
  final String preferences;
  final String notes;
  final String createdAt;

  const HotelGuestProfile({
    required this.id,
    required this.fullName,
    this.phone = '',
    this.email = '',
    this.nationality = 'Mauritanie',
    this.idDocType = 'PASSEPORT',
    this.idNumber = '',
    this.companyName = '',
    this.vipTier = 'STANDARD',
    this.blacklistReason = '',
    this.preferences = '',
    this.notes = '',
    this.createdAt = '',
  });

  bool get isBlacklist => vipTier == 'BLACKLIST';
  bool get isVip => vipTier == 'VIP' || vipTier == 'AMBASSADE';

  HotelGuestProfile copyWith({
    String? fullName,
    String? phone,
    String? email,
    String? nationality,
    String? idDocType,
    String? idNumber,
    String? companyName,
    String? vipTier,
    String? blacklistReason,
    String? preferences,
    String? notes,
  }) =>
      HotelGuestProfile(
        id: id,
        fullName: fullName ?? this.fullName,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        nationality: nationality ?? this.nationality,
        idDocType: idDocType ?? this.idDocType,
        idNumber: idNumber ?? this.idNumber,
        companyName: companyName ?? this.companyName,
        vipTier: vipTier ?? this.vipTier,
        blacklistReason: blacklistReason ?? this.blacklistReason,
        preferences: preferences ?? this.preferences,
        notes: notes ?? this.notes,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'fullName': fullName,
        'phone': phone,
        'email': email,
        'nationality': nationality,
        'idDocType': idDocType,
        'idNumber': idNumber,
        'companyName': companyName,
        'vipTier': vipTier,
        'blacklistReason': blacklistReason,
        'preferences': preferences,
        'notes': notes,
        'createdAt': createdAt,
      };

  factory HotelGuestProfile.fromJson(Map<String, dynamic> j) =>
      HotelGuestProfile(
        id: '${j['id'] ?? ''}',
        fullName: '${j['fullName'] ?? ''}',
        phone: '${j['phone'] ?? ''}',
        email: '${j['email'] ?? ''}',
        nationality: '${j['nationality'] ?? 'Mauritanie'}',
        idDocType: '${j['idDocType'] ?? 'PASSEPORT'}',
        idNumber: '${j['idNumber'] ?? ''}',
        companyName: '${j['companyName'] ?? ''}',
        vipTier: '${j['vipTier'] ?? 'STANDARD'}',
        blacklistReason: '${j['blacklistReason'] ?? ''}',
        preferences: '${j['preferences'] ?? ''}',
        notes: '${j['notes'] ?? ''}',
        createdAt: '${j['createdAt'] ?? ''}',
      );
}

class HotelCorporateAccount {
  final String id;
  final String code; // CORP-001
  final String name;
  /// ENTREPRISE | AMBASSADE | ONG | AGENCE | MINISTERE
  final String category;
  final String contactName;
  final String contactPhone;
  final String contactEmail;
  final String nif;
  final String rc;
  final String address;
  final double negotiatedDiscountPct;
  final double creditLimitMru;
  final int paymentTermsDays; // 15 | 30 | 60
  final bool vatExempt; // Exonéré de TVA (Ambassades / ONG)
  final String notes;
  final String createdAt;

  const HotelCorporateAccount({
    required this.id,
    required this.code,
    required this.name,
    this.category = 'ENTREPRISE',
    this.contactName = '',
    this.contactPhone = '',
    this.contactEmail = '',
    this.nif = '',
    this.rc = '',
    this.address = '',
    this.negotiatedDiscountPct = 0,
    this.creditLimitMru = 500000,
    this.paymentTermsDays = 30,
    this.vatExempt = false,
    this.notes = '',
    this.createdAt = '',
  });

  HotelCorporateAccount copyWith({
    String? name,
    String? category,
    String? contactName,
    String? contactPhone,
    String? contactEmail,
    String? nif,
    String? rc,
    String? address,
    double? negotiatedDiscountPct,
    double? creditLimitMru,
    int? paymentTermsDays,
    bool? vatExempt,
    String? notes,
  }) =>
      HotelCorporateAccount(
        id: id,
        code: code,
        name: name ?? this.name,
        category: category ?? this.category,
        contactName: contactName ?? this.contactName,
        contactPhone: contactPhone ?? this.contactPhone,
        contactEmail: contactEmail ?? this.contactEmail,
        nif: nif ?? this.nif,
        rc: rc ?? this.rc,
        address: address ?? this.address,
        negotiatedDiscountPct:
            negotiatedDiscountPct ?? this.negotiatedDiscountPct,
        creditLimitMru: creditLimitMru ?? this.creditLimitMru,
        paymentTermsDays: paymentTermsDays ?? this.paymentTermsDays,
        vatExempt: vatExempt ?? this.vatExempt,
        notes: notes ?? this.notes,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'category': category,
        'contactName': contactName,
        'contactPhone': contactPhone,
        'contactEmail': contactEmail,
        'nif': nif,
        'rc': rc,
        'address': address,
        'negotiatedDiscountPct': negotiatedDiscountPct,
        'creditLimitMru': creditLimitMru,
        'paymentTermsDays': paymentTermsDays,
        'vatExempt': vatExempt,
        'notes': notes,
        'createdAt': createdAt,
      };

  factory HotelCorporateAccount.fromJson(Map<String, dynamic> j) =>
      HotelCorporateAccount(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? 'CORP-001'}',
        name: '${j['name'] ?? ''}',
        category: '${j['category'] ?? 'ENTREPRISE'}',
        contactName: '${j['contactName'] ?? ''}',
        contactPhone: '${j['contactPhone'] ?? ''}',
        contactEmail: '${j['contactEmail'] ?? ''}',
        nif: '${j['nif'] ?? ''}',
        rc: '${j['rc'] ?? ''}',
        address: '${j['address'] ?? ''}',
        negotiatedDiscountPct:
            (j['negotiatedDiscountPct'] as num?)?.toDouble() ?? 0,
        creditLimitMru: (j['creditLimitMru'] as num?)?.toDouble() ?? 500000,
        paymentTermsDays: (j['paymentTermsDays'] as num?)?.toInt() ?? 30,
        vatExempt: j['vatExempt'] == true,
        notes: '${j['notes'] ?? ''}',
        createdAt: '${j['createdAt'] ?? ''}',
      );
}

// ==================== SPRINT 5 : YIELD MANAGEMENT, SAISONS, PROMOS & MULTI-DEVISES ====================

class HotelSeasonRule {
  final String id;
  final String name;
  final String startDate; // YYYY-MM-DD
  final String endDate; // YYYY-MM-DD
  final String roomTypeId; // 'ALL' or specific RT-*
  final double priceMultiplierPct; // +25 => +25%, -10 => -10%
  final double fixedOverrideMru; // >0 overrides base rate directly
  final int minLos; // Minimum Length of Stay (1 = no restriction)
  final int maxLos; // 0 = unlimited
  final bool cta; // Closed to Arrival
  final bool ctd; // Closed to Departure
  final bool stopSell; // Blocks sales for this period/category
  final bool active;

  const HotelSeasonRule({
    required this.id,
    required this.name,
    required this.startDate,
    required this.endDate,
    this.roomTypeId = 'ALL',
    this.priceMultiplierPct = 0,
    this.fixedOverrideMru = 0,
    this.minLos = 1,
    this.maxLos = 0,
    this.cta = false,
    this.ctd = false,
    this.stopSell = false,
    this.active = true,
  });

  HotelSeasonRule copyWith({
    String? name,
    String? startDate,
    String? endDate,
    String? roomTypeId,
    double? priceMultiplierPct,
    double? fixedOverrideMru,
    int? minLos,
    int? maxLos,
    bool? cta,
    bool? ctd,
    bool? stopSell,
    bool? active,
  }) =>
      HotelSeasonRule(
        id: id,
        name: name ?? this.name,
        startDate: startDate ?? this.startDate,
        endDate: endDate ?? this.endDate,
        roomTypeId: roomTypeId ?? this.roomTypeId,
        priceMultiplierPct: priceMultiplierPct ?? this.priceMultiplierPct,
        fixedOverrideMru: fixedOverrideMru ?? this.fixedOverrideMru,
        minLos: minLos ?? this.minLos,
        maxLos: maxLos ?? this.maxLos,
        cta: cta ?? this.cta,
        ctd: ctd ?? this.ctd,
        stopSell: stopSell ?? this.stopSell,
        active: active ?? this.active,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'startDate': startDate,
        'endDate': endDate,
        'roomTypeId': roomTypeId,
        'priceMultiplierPct': priceMultiplierPct,
        'fixedOverrideMru': fixedOverrideMru,
        'minLos': minLos,
        'maxLos': maxLos,
        'cta': cta,
        'ctd': ctd,
        'stopSell': stopSell,
        'active': active,
      };

  factory HotelSeasonRule.fromJson(Map<String, dynamic> j) => HotelSeasonRule(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        startDate: '${j['startDate'] ?? ''}',
        endDate: '${j['endDate'] ?? ''}',
        roomTypeId: '${j['roomTypeId'] ?? 'ALL'}',
        priceMultiplierPct: (j['priceMultiplierPct'] as num?)?.toDouble() ?? 0,
        fixedOverrideMru: (j['fixedOverrideMru'] as num?)?.toDouble() ?? 0,
        minLos: (j['minLos'] as num?)?.toInt() ?? 1,
        maxLos: (j['maxLos'] as num?)?.toInt() ?? 0,
        cta: j['cta'] == true,
        ctd: j['ctd'] == true,
        stopSell: j['stopSell'] == true,
        active: j['active'] != false,
      );
}

class HotelYieldRule {
  final String id;
  final String name;
  final double minOccupancyPct;
  final double maxOccupancyPct;
  final bool lastMinuteOnly;
  final double adjustmentPct; // +15 or -10
  final bool active;

  const HotelYieldRule({
    required this.id,
    required this.name,
    required this.minOccupancyPct,
    required this.maxOccupancyPct,
    this.lastMinuteOnly = false,
    required this.adjustmentPct,
    this.active = true,
  });

  HotelYieldRule copyWith({
    String? name,
    double? minOccupancyPct,
    double? maxOccupancyPct,
    bool? lastMinuteOnly,
    double? adjustmentPct,
    bool? active,
  }) =>
      HotelYieldRule(
        id: id,
        name: name ?? this.name,
        minOccupancyPct: minOccupancyPct ?? this.minOccupancyPct,
        maxOccupancyPct: maxOccupancyPct ?? this.maxOccupancyPct,
        lastMinuteOnly: lastMinuteOnly ?? this.lastMinuteOnly,
        adjustmentPct: adjustmentPct ?? this.adjustmentPct,
        active: active ?? this.active,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'minOccupancyPct': minOccupancyPct,
        'maxOccupancyPct': maxOccupancyPct,
        'lastMinuteOnly': lastMinuteOnly,
        'adjustmentPct': adjustmentPct,
        'active': active,
      };

  factory HotelYieldRule.fromJson(Map<String, dynamic> j) => HotelYieldRule(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        minOccupancyPct: (j['minOccupancyPct'] as num?)?.toDouble() ?? 0,
        maxOccupancyPct: (j['maxOccupancyPct'] as num?)?.toDouble() ?? 100,
        lastMinuteOnly: j['lastMinuteOnly'] == true,
        adjustmentPct: (j['adjustmentPct'] as num?)?.toDouble() ?? 0,
        active: j['active'] != false,
      );
}

class HotelPromoCode {
  final String id;
  final String code; // VIP15 | STAY4PAY3
  final String label;
  final double discountPct;
  final int freeNightsThreshold; // e.g., 4 => 1 free night every 4 nights
  final bool active;

  const HotelPromoCode({
    required this.id,
    required this.code,
    required this.label,
    this.discountPct = 0,
    this.freeNightsThreshold = 0,
    this.active = true,
  });

  HotelPromoCode copyWith({
    String? code,
    String? label,
    double? discountPct,
    int? freeNightsThreshold,
    bool? active,
  }) =>
      HotelPromoCode(
        id: id,
        code: code ?? this.code,
        label: label ?? this.label,
        discountPct: discountPct ?? this.discountPct,
        freeNightsThreshold: freeNightsThreshold ?? this.freeNightsThreshold,
        active: active ?? this.active,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'label': label,
        'discountPct': discountPct,
        'freeNightsThreshold': freeNightsThreshold,
        'active': active,
      };

  factory HotelPromoCode.fromJson(Map<String, dynamic> j) => HotelPromoCode(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? ''}',
        label: '${j['label'] ?? ''}',
        discountPct: (j['discountPct'] as num?)?.toDouble() ?? 0,
        freeNightsThreshold: (j['freeNightsThreshold'] as num?)?.toInt() ?? 0,
        active: j['active'] != false,
      );
}

class HotelCurrencyRate {
  final String code; // MRU | EUR | USD | MAD | XOF
  final String symbol;
  final double rateToMru; // 1 unit of currency = rateToMru MRU
  final String updatedAt;

  const HotelCurrencyRate({
    required this.code,
    required this.symbol,
    required this.rateToMru,
    this.updatedAt = '',
  });

  HotelCurrencyRate copyWith({double? rateToMru, String? updatedAt}) =>
      HotelCurrencyRate(
        code: code,
        symbol: symbol,
        rateToMru: rateToMru ?? this.rateToMru,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'code': code,
        'symbol': symbol,
        'rateToMru': rateToMru,
        'updatedAt': updatedAt,
      };

  factory HotelCurrencyRate.fromJson(Map<String, dynamic> j) =>
      HotelCurrencyRate(
        code: '${j['code'] ?? 'MRU'}',
        symbol: '${j['symbol'] ?? 'MRU'}',
        rateToMru: (j['rateToMru'] as num?)?.toDouble() ?? 1.0,
        updatedAt: '${j['updatedAt'] ?? ''}',
      );
}

// ==================== SPRINT 6 : AUDIT TRAIL ANTI-FRAUDE, BUDGET USALI & COMMISSIONS OTA ====================

class HotelAuditLogEntry {
  final String id;
  final String timestamp;
  final String actor;
  /// RATE_CHANGE | CREDIT_NOTE | NO_SHOW | UPGRADE | TRANSFER | NIGHT_AUDIT | CAUTION | ROOM_MOVE
  final String action;
  final String roomNumber;
  final String reservationCode;
  final String summary;
  final String reason;
  /// INFO | WARN | ALERT
  final String severity;

  const HotelAuditLogEntry({
    required this.id,
    required this.timestamp,
    required this.actor,
    required this.action,
    this.roomNumber = '',
    this.reservationCode = '',
    required this.summary,
    this.reason = '',
    this.severity = 'INFO',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp,
        'actor': actor,
        'action': action,
        'roomNumber': roomNumber,
        'reservationCode': reservationCode,
        'summary': summary,
        'reason': reason,
        'severity': severity,
      };

  factory HotelAuditLogEntry.fromJson(Map<String, dynamic> j) =>
      HotelAuditLogEntry(
        id: '${j['id'] ?? ''}',
        timestamp: '${j['timestamp'] ?? ''}',
        actor: '${j['actor'] ?? 'Réception'}',
        action: '${j['action'] ?? 'INFO'}',
        roomNumber: '${j['roomNumber'] ?? ''}',
        reservationCode: '${j['reservationCode'] ?? ''}',
        summary: '${j['summary'] ?? ''}',
        reason: '${j['reason'] ?? ''}',
        severity: '${j['severity'] ?? 'INFO'}',
      );
}

class HotelMonthlyBudget {
  final String monthKey; // YYYY-MM
  final double targetRoomRevMru;
  final double targetFbRevMru;
  final double targetOtherRevMru;
  final double targetOccupancyPct;

  const HotelMonthlyBudget({
    required this.monthKey,
    this.targetRoomRevMru = 1500000,
    this.targetFbRevMru = 450000,
    this.targetOtherRevMru = 200000,
    this.targetOccupancyPct = 75,
  });

  double get targetTotalMru =>
      targetRoomRevMru + targetFbRevMru + targetOtherRevMru;

  Map<String, dynamic> toJson() => {
        'monthKey': monthKey,
        'targetRoomRevMru': targetRoomRevMru,
        'targetFbRevMru': targetFbRevMru,
        'targetOtherRevMru': targetOtherRevMru,
        'targetOccupancyPct': targetOccupancyPct,
      };

  factory HotelMonthlyBudget.fromJson(Map<String, dynamic> j) =>
      HotelMonthlyBudget(
        monthKey: '${j['monthKey'] ?? ''}',
        targetRoomRevMru: (j['targetRoomRevMru'] as num?)?.toDouble() ?? 1500000,
        targetFbRevMru: (j['targetFbRevMru'] as num?)?.toDouble() ?? 450000,
        targetOtherRevMru: (j['targetOtherRevMru'] as num?)?.toDouble() ?? 200000,
        targetOccupancyPct: (j['targetOccupancyPct'] as num?)?.toDouble() ?? 75,
      );
}

class HotelOtaCommission {
  final String id;
  final String date;
  final String channel; // Booking.com | Expedia | Airbnb | Agoda | Agence
  final String reservationCode;
  final double grossAmountMru;
  final double commissionPct;
  final bool reconciled;

  const HotelOtaCommission({
    required this.id,
    required this.date,
    required this.channel,
    required this.reservationCode,
    required this.grossAmountMru,
    required this.commissionPct,
    this.reconciled = false,
  });

  double get commissionMru => grossAmountMru * (commissionPct / 100.0);
  double get netBankMru => grossAmountMru - commissionMru;

  HotelOtaCommission copyWith({bool? reconciled}) => HotelOtaCommission(
        id: id,
        date: date,
        channel: channel,
        reservationCode: reservationCode,
        grossAmountMru: grossAmountMru,
        commissionPct: commissionPct,
        reconciled: reconciled ?? this.reconciled,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'channel': channel,
        'reservationCode': reservationCode,
        'grossAmountMru': grossAmountMru,
        'commissionPct': commissionPct,
        'reconciled': reconciled,
      };

  factory HotelOtaCommission.fromJson(Map<String, dynamic> j) =>
      HotelOtaCommission(
        id: '${j['id'] ?? ''}',
        date: '${j['date'] ?? ''}',
        channel: '${j['channel'] ?? 'Booking.com'}',
        reservationCode: '${j['reservationCode'] ?? ''}',
        grossAmountMru: (j['grossAmountMru'] as num?)?.toDouble() ?? 0,
        commissionPct: (j['commissionPct'] as num?)?.toDouble() ?? 15,
        reconciled: j['reconciled'] == true,
      );
}

// ==================== SPRINT 7 : BOOKING ENGINE DIRECT (0%) & PORTAIL CLIENT QR ====================

class HotelDirectBookingSettings {
  final bool enabled;
  final String tagline;
  final String wifiSsid;
  final String wifiPassword;
  final String breakfastHours;
  final String whatsappNumber;
  final double depositPct; // e.g. 30%
  final String googleReviewUrl;

  const HotelDirectBookingSettings({
    this.enabled = true,
    this.tagline = 'Réservez en direct au meilleur tarif garanti (0 % commission)',
    this.wifiSsid = 'FullTek-Hotel-VIP',
    this.wifiPassword = 'Palace2026',
    this.breakfastHours = '06h30 - 10h30',
    this.whatsappNumber = '',
    this.depositPct = 30,
    this.googleReviewUrl = '',
  });

  HotelDirectBookingSettings copyWith({
    bool? enabled,
    String? tagline,
    String? wifiSsid,
    String? wifiPassword,
    String? breakfastHours,
    String? whatsappNumber,
    double? depositPct,
    String? googleReviewUrl,
  }) =>
      HotelDirectBookingSettings(
        enabled: enabled ?? this.enabled,
        tagline: tagline ?? this.tagline,
        wifiSsid: wifiSsid ?? this.wifiSsid,
        wifiPassword: wifiPassword ?? this.wifiPassword,
        breakfastHours: breakfastHours ?? this.breakfastHours,
        whatsappNumber: whatsappNumber ?? this.whatsappNumber,
        depositPct: depositPct ?? this.depositPct,
        googleReviewUrl: googleReviewUrl ?? this.googleReviewUrl,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'tagline': tagline,
        'wifiSsid': wifiSsid,
        'wifiPassword': wifiPassword,
        'breakfastHours': breakfastHours,
        'whatsappNumber': whatsappNumber,
        'depositPct': depositPct,
        'googleReviewUrl': googleReviewUrl,
      };

  factory HotelDirectBookingSettings.fromJson(Map<String, dynamic> j) =>
      HotelDirectBookingSettings(
        enabled: j['enabled'] != false,
        tagline: '${j['tagline'] ?? 'Réservez en direct au meilleur tarif garanti (0 % commission)'}',
        wifiSsid: '${j['wifiSsid'] ?? 'FullTek-Hotel-VIP'}',
        wifiPassword: '${j['wifiPassword'] ?? 'Palace2026'}',
        breakfastHours: '${j['breakfastHours'] ?? '06h30 - 10h30'}',
        whatsappNumber: '${j['whatsappNumber'] ?? ''}',
        depositPct: (j['depositPct'] as num?)?.toDouble() ?? 30,
        googleReviewUrl: '${j['googleReviewUrl'] ?? ''}',
      );
}

class HotelGuestPortalRequest {
  final String id;
  final String createdAt;
  final String roomNumber;
  final String reservationId;
  final String guestName;
  /// ROOM_SERVICE | HOUSEKEEPING | MAINTENANCE | CONCIERGE | CHECKOUT
  final String category;
  final String title;
  final String details;
  final double amountMru;
  /// NEW | IN_PROGRESS | DONE
  final String status;
  final String handledBy;

  const HotelGuestPortalRequest({
    required this.id,
    required this.createdAt,
    required this.roomNumber,
    this.reservationId = '',
    this.guestName = '',
    required this.category,
    required this.title,
    this.details = '',
    this.amountMru = 0,
    this.status = 'NEW',
    this.handledBy = '',
  });

  HotelGuestPortalRequest copyWith({String? status, String? handledBy}) =>
      HotelGuestPortalRequest(
        id: id,
        createdAt: createdAt,
        roomNumber: roomNumber,
        reservationId: reservationId,
        guestName: guestName,
        category: category,
        title: title,
        details: details,
        amountMru: amountMru,
        status: status ?? this.status,
        handledBy: handledBy ?? this.handledBy,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt,
        'roomNumber': roomNumber,
        'reservationId': reservationId,
        'guestName': guestName,
        'category': category,
        'title': title,
        'details': details,
        'amountMru': amountMru,
        'status': status,
        'handledBy': handledBy,
      };

  factory HotelGuestPortalRequest.fromJson(Map<String, dynamic> j) =>
      HotelGuestPortalRequest(
        id: '${j['id'] ?? ''}',
        createdAt: '${j['createdAt'] ?? ''}',
        roomNumber: '${j['roomNumber'] ?? ''}',
        reservationId: '${j['reservationId'] ?? ''}',
        guestName: '${j['guestName'] ?? ''}',
        category: '${j['category'] ?? 'CONCIERGE'}',
        title: '${j['title'] ?? ''}',
        details: '${j['details'] ?? ''}',
        amountMru: (j['amountMru'] as num?)?.toDouble() ?? 0,
        status: '${j['status'] ?? 'NEW'}',
        handledBy: '${j['handledBy'] ?? ''}',
      );
}

// ==================== SPRINT 3 : MAINTENANCE GMAO (OOO/OOS) & OBJETS TROUVÉS (LOST & FOUND) ====================

class HotelMaintenanceTicket {
  final String id;
  final String code; // MNT-001
  final String roomId;
  final String roomNumber;
  /// CLIMATISATION | PLOMBERIE | ELECTRICITE | TV_WIFI | SERRURE | MOBILIER
  final String category;
  /// CRITIQUE | HAUTE | NORMALE
  final String priority;
  final String description;
  final String photoDataUrl;
  final String assignedTech;
  /// NONE | OOS | OOO
  final String blockMode;
  /// OPEN | IN_PROGRESS | RESOLVED
  final String status;
  final String createdAt;
  final String resolvedAt;

  const HotelMaintenanceTicket({
    required this.id,
    required this.code,
    required this.roomId,
    required this.roomNumber,
    required this.category,
    this.priority = 'NORMALE',
    required this.description,
    this.photoDataUrl = '',
    this.assignedTech = '',
    this.blockMode = 'NONE',
    this.status = 'OPEN',
    this.createdAt = '',
    this.resolvedAt = '',
  });

  HotelMaintenanceTicket copyWith({
    String? status,
    String? assignedTech,
    String? resolvedAt,
  }) =>
      HotelMaintenanceTicket(
        id: id,
        code: code,
        roomId: roomId,
        roomNumber: roomNumber,
        category: category,
        priority: priority,
        description: description,
        photoDataUrl: photoDataUrl,
        assignedTech: assignedTech ?? this.assignedTech,
        blockMode: blockMode,
        status: status ?? this.status,
        createdAt: createdAt,
        resolvedAt: resolvedAt ?? this.resolvedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'roomId': roomId,
        'roomNumber': roomNumber,
        'category': category,
        'priority': priority,
        'description': description,
        'photoDataUrl': photoDataUrl,
        'assignedTech': assignedTech,
        'blockMode': blockMode,
        'status': status,
        'createdAt': createdAt,
        'resolvedAt': resolvedAt,
      };

  factory HotelMaintenanceTicket.fromJson(Map<String, dynamic> j) =>
      HotelMaintenanceTicket(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? 'MNT-001'}',
        roomId: '${j['roomId'] ?? ''}',
        roomNumber: '${j['roomNumber'] ?? ''}',
        category: '${j['category'] ?? 'CLIMATISATION'}',
        priority: '${j['priority'] ?? 'NORMALE'}',
        description: '${j['description'] ?? ''}',
        photoDataUrl: '${j['photoDataUrl'] ?? ''}',
        assignedTech: '${j['assignedTech'] ?? ''}',
        blockMode: '${j['blockMode'] ?? 'NONE'}',
        status: '${j['status'] ?? 'OPEN'}',
        createdAt: '${j['createdAt'] ?? ''}',
        resolvedAt: '${j['resolvedAt'] ?? ''}',
      );
}

class HotelLostFoundItem {
  final String id;
  final String code; // LF-001
  final String date;
  final String roomNumber;
  final String description;
  final String foundBy;
  final String guestName;
  final String guestPhone;
  final String photoDataUrl;
  final String storageLocation;
  /// TROUVE | CONTACTE | RESTITUE | ARCHIVE
  final String status;
  final String notes;

  const HotelLostFoundItem({
    required this.id,
    required this.code,
    required this.date,
    required this.roomNumber,
    required this.description,
    this.foundBy = '',
    this.guestName = '',
    this.guestPhone = '',
    this.photoDataUrl = '',
    this.storageLocation = 'Coffre Réception',
    this.status = 'TROUVE',
    this.notes = '',
  });

  HotelLostFoundItem copyWith({
    String? status,
    String? notes,
    String? storageLocation,
  }) =>
      HotelLostFoundItem(
        id: id,
        code: code,
        date: date,
        roomNumber: roomNumber,
        description: description,
        foundBy: foundBy,
        guestName: guestName,
        guestPhone: guestPhone,
        photoDataUrl: photoDataUrl,
        storageLocation: storageLocation ?? this.storageLocation,
        status: status ?? this.status,
        notes: notes ?? this.notes,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'date': date,
        'roomNumber': roomNumber,
        'description': description,
        'foundBy': foundBy,
        'guestName': guestName,
        'guestPhone': guestPhone,
        'photoDataUrl': photoDataUrl,
        'storageLocation': storageLocation,
        'status': status,
        'notes': notes,
      };

  factory HotelLostFoundItem.fromJson(Map<String, dynamic> j) =>
      HotelLostFoundItem(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? 'LF-001'}',
        date: '${j['date'] ?? ''}',
        roomNumber: '${j['roomNumber'] ?? ''}',
        description: '${j['description'] ?? ''}',
        foundBy: '${j['foundBy'] ?? ''}',
        guestName: '${j['guestName'] ?? ''}',
        guestPhone: '${j['guestPhone'] ?? ''}',
        photoDataUrl: '${j['photoDataUrl'] ?? ''}',
        storageLocation: '${j['storageLocation'] ?? 'Coffre Réception'}',
        status: '${j['status'] ?? 'TROUVE'}',
        notes: '${j['notes'] ?? ''}',
      );
}

// ==================== SPRINT 8 : CHANNEL MANAGER (iCal 2-VOIES & API OTA) ====================

class HotelOtaChannel {
  /// BOOKING | EXPEDIA | AIRBNB | AGODA | HOTELS_COM | GOOGLE_HOTEL
  final String code;
  final String name;

  /// CONNECTED | PAUSED | ERROR
  final String status;

  /// ICAL_2WAY | OTA_API_REALTIME | CHANNEX_GATEWAY
  final String apiMode;
  final double commissionPct;

  /// Percentage markup applied on top of Direct rate when pushing to this OTA (e.g. +15%)
  final double rateMarkupPct;
  final String propertyId;
  final String apiKeyMasked;
  final int autoSyncMinutes;
  final bool stopSellGlobal;
  final String lastSyncAt;
  final int totalSyncedBookings;
  final String lastError;

  const HotelOtaChannel({
    required this.code,
    required this.name,
    this.status = 'CONNECTED',
    this.apiMode = 'ICAL_2WAY',
    this.commissionPct = 15.0,
    this.rateMarkupPct = 12.0,
    this.propertyId = '',
    this.apiKeyMasked = '',
    this.autoSyncMinutes = 15,
    this.stopSellGlobal = false,
    this.lastSyncAt = '',
    this.totalSyncedBookings = 0,
    this.lastError = '',
  });

  HotelOtaChannel copyWith({
    String? name,
    String? status,
    String? apiMode,
    double? commissionPct,
    double? rateMarkupPct,
    String? propertyId,
    String? apiKeyMasked,
    int? autoSyncMinutes,
    bool? stopSellGlobal,
    String? lastSyncAt,
    int? totalSyncedBookings,
    String? lastError,
  }) =>
      HotelOtaChannel(
        code: code,
        name: name ?? this.name,
        status: status ?? this.status,
        apiMode: apiMode ?? this.apiMode,
        commissionPct: commissionPct ?? this.commissionPct,
        rateMarkupPct: rateMarkupPct ?? this.rateMarkupPct,
        propertyId: propertyId ?? this.propertyId,
        apiKeyMasked: apiKeyMasked ?? this.apiKeyMasked,
        autoSyncMinutes: autoSyncMinutes ?? this.autoSyncMinutes,
        stopSellGlobal: stopSellGlobal ?? this.stopSellGlobal,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        totalSyncedBookings: totalSyncedBookings ?? this.totalSyncedBookings,
        lastError: lastError ?? this.lastError,
      );

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'status': status,
        'apiMode': apiMode,
        'commissionPct': commissionPct,
        'rateMarkupPct': rateMarkupPct,
        'propertyId': propertyId,
        'apiKeyMasked': apiKeyMasked,
        'autoSyncMinutes': autoSyncMinutes,
        'stopSellGlobal': stopSellGlobal,
        'lastSyncAt': lastSyncAt,
        'totalSyncedBookings': totalSyncedBookings,
        'lastError': lastError,
      };

  factory HotelOtaChannel.fromJson(Map<String, dynamic> j) => HotelOtaChannel(
        code: '${j['code'] ?? 'BOOKING'}',
        name: '${j['name'] ?? 'Booking.com'}',
        status: '${j['status'] ?? 'CONNECTED'}',
        apiMode: '${j['apiMode'] ?? 'ICAL_2WAY'}',
        commissionPct: (j['commissionPct'] as num?)?.toDouble() ?? 15.0,
        rateMarkupPct: (j['rateMarkupPct'] as num?)?.toDouble() ?? 12.0,
        propertyId: '${j['propertyId'] ?? ''}',
        apiKeyMasked: '${j['apiKeyMasked'] ?? ''}',
        autoSyncMinutes: (j['autoSyncMinutes'] as num?)?.toInt() ?? 15,
        stopSellGlobal: j['stopSellGlobal'] == true,
        lastSyncAt: '${j['lastSyncAt'] ?? ''}',
        totalSyncedBookings: (j['totalSyncedBookings'] as num?)?.toInt() ?? 0,
        lastError: '${j['lastError'] ?? ''}',
      );
}

class HotelOtaRoomMapping {
  final String id;
  final String channelCode;
  final String roomId;
  final String roomTypeId;
  final String externalRoomId;
  final String externalRatePlanId;
  final String importIcalUrl;
  final int allotment;
  final bool stopSell;
  final String lastImportAt;
  final int lastImportedCount;

  const HotelOtaRoomMapping({
    required this.id,
    required this.channelCode,
    required this.roomId,
    this.roomTypeId = '',
    this.externalRoomId = '',
    this.externalRatePlanId = 'BAR-STANDARD',
    this.importIcalUrl = '',
    this.allotment = 1,
    this.stopSell = false,
    this.lastImportAt = '',
    this.lastImportedCount = 0,
  });

  HotelOtaRoomMapping copyWith({
    String? channelCode,
    String? roomId,
    String? roomTypeId,
    String? externalRoomId,
    String? externalRatePlanId,
    String? importIcalUrl,
    int? allotment,
    bool? stopSell,
    String? lastImportAt,
    int? lastImportedCount,
  }) =>
      HotelOtaRoomMapping(
        id: id,
        channelCode: channelCode ?? this.channelCode,
        roomId: roomId ?? this.roomId,
        roomTypeId: roomTypeId ?? this.roomTypeId,
        externalRoomId: externalRoomId ?? this.externalRoomId,
        externalRatePlanId: externalRatePlanId ?? this.externalRatePlanId,
        importIcalUrl: importIcalUrl ?? this.importIcalUrl,
        allotment: allotment ?? this.allotment,
        stopSell: stopSell ?? this.stopSell,
        lastImportAt: lastImportAt ?? this.lastImportAt,
        lastImportedCount: lastImportedCount ?? this.lastImportedCount,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'channelCode': channelCode,
        'roomId': roomId,
        'roomTypeId': roomTypeId,
        'externalRoomId': externalRoomId,
        'externalRatePlanId': externalRatePlanId,
        'importIcalUrl': importIcalUrl,
        'allotment': allotment,
        'stopSell': stopSell,
        'lastImportAt': lastImportAt,
        'lastImportedCount': lastImportedCount,
      };

  factory HotelOtaRoomMapping.fromJson(Map<String, dynamic> j) =>
      HotelOtaRoomMapping(
        id: '${j['id'] ?? ''}',
        channelCode: '${j['channelCode'] ?? 'BOOKING'}',
        roomId: '${j['roomId'] ?? ''}',
        roomTypeId: '${j['roomTypeId'] ?? ''}',
        externalRoomId: '${j['externalRoomId'] ?? ''}',
        externalRatePlanId: '${j['externalRatePlanId'] ?? 'BAR-STANDARD'}',
        importIcalUrl: '${j['importIcalUrl'] ?? ''}',
        allotment: (j['allotment'] as num?)?.toInt() ?? 1,
        stopSell: j['stopSell'] == true,
        lastImportAt: '${j['lastImportAt'] ?? ''}',
        lastImportedCount: (j['lastImportedCount'] as num?)?.toInt() ?? 0,
      );
}

class HotelChannelSyncLog {
  final String id;
  final String at;
  final String channelCode;

  /// EXPORT_ICAL | IMPORT_ICAL | PUSH_ARI | PULL_WEBHOOK | CONFLICT
  final String direction;

  /// OK | CONFLICT | ERROR
  final String status;
  final String summary;
  final int affectedCount;

  const HotelChannelSyncLog({
    required this.id,
    required this.at,
    required this.channelCode,
    required this.direction,
    this.status = 'OK',
    required this.summary,
    this.affectedCount = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'at': at,
        'channelCode': channelCode,
        'direction': direction,
        'status': status,
        'summary': summary,
        'affectedCount': affectedCount,
      };

  factory HotelChannelSyncLog.fromJson(Map<String, dynamic> j) =>
      HotelChannelSyncLog(
        id: '${j['id'] ?? ''}',
        at: '${j['at'] ?? ''}',
        channelCode: '${j['channelCode'] ?? 'ALL'}',
        direction: '${j['direction'] ?? 'PUSH_ARI'}',
        status: '${j['status'] ?? 'OK'}',
        summary: '${j['summary'] ?? ''}',
        affectedCount: (j['affectedCount'] as num?)?.toInt() ?? 0,
      );
}

// ==================== SPRINT 9 : SPA/PISCINE, CONCIERGERIE & MICE BEO ====================

class HotelSpaAppointment {
  final String id;
  final String code; // SPA-001
  final String date; // YYYY-MM-DD
  final String timeSlot; // e.g. 10:00
  /// MASSAGE | HAMMAM | PISCINE_DAYPASS | GYM_ABO | SOIN_VISAGE
  final String serviceType;
  final String serviceName;
  final String cabinOrZone;
  final String therapistName;
  final String guestName;
  final String guestPhone;
  final String roomId;
  final String reservationId;
  final double amountMru;
  /// PLANIFIE | EN_COURS | TERMINE | ANNULE
  final String status;
  final bool billedToFolio;
  final String paidMethod;

  const HotelSpaAppointment({
    required this.id,
    required this.code,
    required this.date,
    required this.timeSlot,
    required this.serviceType,
    required this.serviceName,
    required this.cabinOrZone,
    this.therapistName = '',
    required this.guestName,
    this.guestPhone = '',
    this.roomId = '',
    this.reservationId = '',
    required this.amountMru,
    this.status = 'PLANIFIE',
    this.billedToFolio = false,
    this.paidMethod = '',
  });

  HotelSpaAppointment copyWith({
    String? status,
    bool? billedToFolio,
    String? paidMethod,
    String? therapistName,
  }) =>
      HotelSpaAppointment(
        id: id,
        code: code,
        date: date,
        timeSlot: timeSlot,
        serviceType: serviceType,
        serviceName: serviceName,
        cabinOrZone: cabinOrZone,
        therapistName: therapistName ?? this.therapistName,
        guestName: guestName,
        guestPhone: guestPhone,
        roomId: roomId,
        reservationId: reservationId,
        amountMru: amountMru,
        status: status ?? this.status,
        billedToFolio: billedToFolio ?? this.billedToFolio,
        paidMethod: paidMethod ?? this.paidMethod,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'date': date,
        'timeSlot': timeSlot,
        'serviceType': serviceType,
        'serviceName': serviceName,
        'cabinOrZone': cabinOrZone,
        'therapistName': therapistName,
        'guestName': guestName,
        'guestPhone': guestPhone,
        'roomId': roomId,
        'reservationId': reservationId,
        'amountMru': amountMru,
        'status': status,
        'billedToFolio': billedToFolio,
        'paidMethod': paidMethod,
      };

  factory HotelSpaAppointment.fromJson(Map<String, dynamic> j) =>
      HotelSpaAppointment(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? 'SPA-001'}',
        date: '${j['date'] ?? ''}',
        timeSlot: '${j['timeSlot'] ?? '10:00'}',
        serviceType: '${j['serviceType'] ?? 'MASSAGE'}',
        serviceName: '${j['serviceName'] ?? ''}',
        cabinOrZone: '${j['cabinOrZone'] ?? 'Cabine 1'}',
        therapistName: '${j['therapistName'] ?? ''}',
        guestName: '${j['guestName'] ?? ''}',
        guestPhone: '${j['guestPhone'] ?? ''}',
        roomId: '${j['roomId'] ?? ''}',
        reservationId: '${j['reservationId'] ?? ''}',
        amountMru: (j['amountMru'] as num?)?.toDouble() ?? 0,
        status: '${j['status'] ?? 'PLANIFIE'}',
        billedToFolio: j['billedToFolio'] == true,
        paidMethod: '${j['paidMethod'] ?? ''}',
      );
}

class HotelConciergeTransfer {
  final String id;
  final String code; // TRF-001
  /// ARRIVEE_AEROPORT | DEPART_AEROPORT | EXCURSION | LOCATION_VEHICULE
  final String kind;
  final String date; // YYYY-MM-DD
  final String time; // HH:mm
  final String flightNumber;
  final String guestName;
  final String guestPhone;
  final String roomNumber;
  final String reservationId;
  final String pickupLocation;
  final String dropoffLocation;
  final String driverOrVendor;
  final String vehicleInfo;
  final String signBoardText;
  final double priceMru;
  final double hotelCommissionPct;
  /// PLANIFIE | EN_ROUTE | TERMINE | ANNULE
  final String status;
  final bool billedToFolio;

  const HotelConciergeTransfer({
    required this.id,
    required this.code,
    required this.kind,
    required this.date,
    required this.time,
    this.flightNumber = '',
    required this.guestName,
    this.guestPhone = '',
    this.roomNumber = '',
    this.reservationId = '',
    this.pickupLocation = 'Aéroport International Nouakchott (NKC)',
    this.dropoffLocation = 'Hôtel',
    this.driverOrVendor = '',
    this.vehicleInfo = '',
    this.signBoardText = '',
    this.priceMru = 0,
    this.hotelCommissionPct = 15,
    this.status = 'PLANIFIE',
    this.billedToFolio = false,
  });

  double get hotelCommissionMru =>
      (priceMru * hotelCommissionPct / 100.0).roundToDouble();

  HotelConciergeTransfer copyWith({
    String? status,
    bool? billedToFolio,
    String? driverOrVendor,
  }) =>
      HotelConciergeTransfer(
        id: id,
        code: code,
        kind: kind,
        date: date,
        time: time,
        flightNumber: flightNumber,
        guestName: guestName,
        guestPhone: guestPhone,
        roomNumber: roomNumber,
        reservationId: reservationId,
        pickupLocation: pickupLocation,
        dropoffLocation: dropoffLocation,
        driverOrVendor: driverOrVendor ?? this.driverOrVendor,
        vehicleInfo: vehicleInfo,
        signBoardText: signBoardText,
        priceMru: priceMru,
        hotelCommissionPct: hotelCommissionPct,
        status: status ?? this.status,
        billedToFolio: billedToFolio ?? this.billedToFolio,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'kind': kind,
        'date': date,
        'time': time,
        'flightNumber': flightNumber,
        'guestName': guestName,
        'guestPhone': guestPhone,
        'roomNumber': roomNumber,
        'reservationId': reservationId,
        'pickupLocation': pickupLocation,
        'dropoffLocation': dropoffLocation,
        'driverOrVendor': driverOrVendor,
        'vehicleInfo': vehicleInfo,
        'signBoardText': signBoardText,
        'priceMru': priceMru,
        'hotelCommissionPct': hotelCommissionPct,
        'status': status,
        'billedToFolio': billedToFolio,
      };

  factory HotelConciergeTransfer.fromJson(Map<String, dynamic> j) =>
      HotelConciergeTransfer(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? 'TRF-001'}',
        kind: '${j['kind'] ?? 'ARRIVEE_AEROPORT'}',
        date: '${j['date'] ?? ''}',
        time: '${j['time'] ?? '12:00'}',
        flightNumber: '${j['flightNumber'] ?? ''}',
        guestName: '${j['guestName'] ?? ''}',
        guestPhone: '${j['guestPhone'] ?? ''}',
        roomNumber: '${j['roomNumber'] ?? ''}',
        reservationId: '${j['reservationId'] ?? ''}',
        pickupLocation: '${j['pickupLocation'] ?? ''}',
        dropoffLocation: '${j['dropoffLocation'] ?? ''}',
        driverOrVendor: '${j['driverOrVendor'] ?? ''}',
        vehicleInfo: '${j['vehicleInfo'] ?? ''}',
        signBoardText: '${j['signBoardText'] ?? ''}',
        priceMru: (j['priceMru'] as num?)?.toDouble() ?? 0,
        hotelCommissionPct:
            (j['hotelCommissionPct'] as num?)?.toDouble() ?? 15,
        status: '${j['status'] ?? 'PLANIFIE'}',
        billedToFolio: j['billedToFolio'] == true,
      );
}

class HotelMiceEvent {
  final String id;
  final String code; // BEO-001
  final String title;
  final String clientName;
  final String clientPhone;
  final String companyName;
  final String hallName;
  final String eventDate; // YYYY-MM-DD
  /// MATIN | APRES_MIDI | SOIREE | JOURNEE_COMPLETE
  final String slot;
  final int paxCount;
  /// THEATRE | EN_U | BANQUET | CLASSE | COCKTAIL
  final String layoutStyle;
  final String cateringNotes;
  final String avTechNotes;
  final String setupNotes;
  final double totalAmountMru;
  final double depositMru;
  /// OPTION | CONFIRME | EN_COURS | CLOTURE | ANNULE
  final String status;

  const HotelMiceEvent({
    required this.id,
    required this.code,
    required this.title,
    required this.clientName,
    this.clientPhone = '',
    this.companyName = '',
    required this.hallName,
    required this.eventDate,
    this.slot = 'JOURNEE_COMPLETE',
    this.paxCount = 40,
    this.layoutStyle = 'THEATRE',
    this.cateringNotes = '',
    this.avTechNotes = '',
    this.setupNotes = '',
    required this.totalAmountMru,
    this.depositMru = 0,
    this.status = 'CONFIRME',
  });

  double get balanceDueMru =>
      (totalAmountMru - depositMru) < 0 ? 0 : (totalAmountMru - depositMru);

  HotelMiceEvent copyWith({
    String? status,
    double? depositMru,
    String? cateringNotes,
    String? avTechNotes,
    String? setupNotes,
  }) =>
      HotelMiceEvent(
        id: id,
        code: code,
        title: title,
        clientName: clientName,
        clientPhone: clientPhone,
        companyName: companyName,
        hallName: hallName,
        eventDate: eventDate,
        slot: slot,
        paxCount: paxCount,
        layoutStyle: layoutStyle,
        cateringNotes: cateringNotes ?? this.cateringNotes,
        avTechNotes: avTechNotes ?? this.avTechNotes,
        setupNotes: setupNotes ?? this.setupNotes,
        totalAmountMru: totalAmountMru,
        depositMru: depositMru ?? this.depositMru,
        status: status ?? this.status,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'title': title,
        'clientName': clientName,
        'clientPhone': clientPhone,
        'companyName': companyName,
        'hallName': hallName,
        'eventDate': eventDate,
        'slot': slot,
        'paxCount': paxCount,
        'layoutStyle': layoutStyle,
        'cateringNotes': cateringNotes,
        'avTechNotes': avTechNotes,
        'setupNotes': setupNotes,
        'totalAmountMru': totalAmountMru,
        'depositMru': depositMru,
        'status': status,
      };

  factory HotelMiceEvent.fromJson(Map<String, dynamic> j) => HotelMiceEvent(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? 'BEO-001'}',
        title: '${j['title'] ?? ''}',
        clientName: '${j['clientName'] ?? ''}',
        clientPhone: '${j['clientPhone'] ?? ''}',
        companyName: '${j['companyName'] ?? ''}',
        hallName: '${j['hallName'] ?? 'Salle Plénière Atlas'}',
        eventDate: '${j['eventDate'] ?? ''}',
        slot: '${j['slot'] ?? 'JOURNEE_COMPLETE'}',
        paxCount: (j['paxCount'] as num?)?.toInt() ?? 40,
        layoutStyle: '${j['layoutStyle'] ?? 'THEATRE'}',
        cateringNotes: '${j['cateringNotes'] ?? ''}',
        avTechNotes: '${j['avTechNotes'] ?? ''}',
        setupNotes: '${j['setupNotes'] ?? ''}',
        totalAmountMru: (j['totalAmountMru'] as num?)?.toDouble() ?? 0,
        depositMru: (j['depositMru'] as num?)?.toDouble() ?? 0,
        status: '${j['status'] ?? 'CONFIRME'}',
      );
}

// ==================== SPRINT 10 : INTELLIGENCE (YIELD / ANTI-FRAUDE / CONCIERGE), MULTI-HÔTELS & RFID ====================

class HotelAiConciergeConfig {
  final bool enabled;
  final String whatsappBusinessNumber;
  final bool langFr;
  final bool langAr;
  final bool langEn;
  final bool autoCreateHousekeepingTicket;
  final String checkInTime;
  final String checkOutTime;
  final String wifiDetails;

  const HotelAiConciergeConfig({
    this.enabled = true,
    this.whatsappBusinessNumber = '',
    this.langFr = true,
    this.langAr = true,
    this.langEn = true,
    this.autoCreateHousekeepingTicket = true,
    this.checkInTime = '14:00',
    this.checkOutTime = '12:00',
    this.wifiDetails = 'FullTek-Hotel-VIP',
  });

  HotelAiConciergeConfig copyWith({
    bool? enabled,
    String? whatsappBusinessNumber,
    bool? langFr,
    bool? langAr,
    bool? langEn,
    bool? autoCreateHousekeepingTicket,
    String? checkInTime,
    String? checkOutTime,
    String? wifiDetails,
  }) =>
      HotelAiConciergeConfig(
        enabled: enabled ?? this.enabled,
        whatsappBusinessNumber:
            whatsappBusinessNumber ?? this.whatsappBusinessNumber,
        langFr: langFr ?? this.langFr,
        langAr: langAr ?? this.langAr,
        langEn: langEn ?? this.langEn,
        autoCreateHousekeepingTicket:
            autoCreateHousekeepingTicket ?? this.autoCreateHousekeepingTicket,
        checkInTime: checkInTime ?? this.checkInTime,
        checkOutTime: checkOutTime ?? this.checkOutTime,
        wifiDetails: wifiDetails ?? this.wifiDetails,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'whatsappBusinessNumber': whatsappBusinessNumber,
        'langFr': langFr,
        'langAr': langAr,
        'langEn': langEn,
        'autoCreateHousekeepingTicket': autoCreateHousekeepingTicket,
        'checkInTime': checkInTime,
        'checkOutTime': checkOutTime,
        'wifiDetails': wifiDetails,
      };

  factory HotelAiConciergeConfig.fromJson(Map<String, dynamic> j) =>
      HotelAiConciergeConfig(
        enabled: j['enabled'] != false,
        whatsappBusinessNumber: '${j['whatsappBusinessNumber'] ?? ''}',
        langFr: j['langFr'] != false,
        langAr: j['langAr'] != false,
        langEn: j['langEn'] != false,
        autoCreateHousekeepingTicket:
            j['autoCreateHousekeepingTicket'] != false,
        checkInTime: '${j['checkInTime'] ?? '14:00'}',
        checkOutTime: '${j['checkOutTime'] ?? '12:00'}',
        wifiDetails: '${j['wifiDetails'] ?? 'FullTek-Hotel-VIP'}',
      );
}

class HotelSmartPricingRec {
  final String id;
  final String date;
  final String roomTypeId;
  final String roomTypeName;
  final double currentRateMru;
  final double recommendedRateMru;
  final double deltaPct;
  final double projectedOccupancyPct;
  final String reason;
  final bool applied;

  const HotelSmartPricingRec({
    required this.id,
    required this.date,
    required this.roomTypeId,
    required this.roomTypeName,
    required this.currentRateMru,
    required this.recommendedRateMru,
    required this.deltaPct,
    required this.projectedOccupancyPct,
    required this.reason,
    this.applied = false,
  });

  HotelSmartPricingRec copyWith({bool? applied}) => HotelSmartPricingRec(
        id: id,
        date: date,
        roomTypeId: roomTypeId,
        roomTypeName: roomTypeName,
        currentRateMru: currentRateMru,
        recommendedRateMru: recommendedRateMru,
        deltaPct: deltaPct,
        projectedOccupancyPct: projectedOccupancyPct,
        reason: reason,
        applied: applied ?? this.applied,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'roomTypeId': roomTypeId,
        'roomTypeName': roomTypeName,
        'currentRateMru': currentRateMru,
        'recommendedRateMru': recommendedRateMru,
        'deltaPct': deltaPct,
        'projectedOccupancyPct': projectedOccupancyPct,
        'reason': reason,
        'applied': applied,
      };

  factory HotelSmartPricingRec.fromJson(Map<String, dynamic> j) =>
      HotelSmartPricingRec(
        id: '${j['id'] ?? ''}',
        date: '${j['date'] ?? ''}',
        roomTypeId: '${j['roomTypeId'] ?? ''}',
        roomTypeName: '${j['roomTypeName'] ?? ''}',
        currentRateMru: (j['currentRateMru'] as num?)?.toDouble() ?? 0,
        recommendedRateMru: (j['recommendedRateMru'] as num?)?.toDouble() ?? 0,
        deltaPct: (j['deltaPct'] as num?)?.toDouble() ?? 0,
        projectedOccupancyPct:
            (j['projectedOccupancyPct'] as num?)?.toDouble() ?? 0,
        reason: '${j['reason'] ?? ''}',
        applied: j['applied'] == true,
      );
}

class HotelFraudAlert {
  final String id;
  final String code; // FRD-001
  final String detectedAt;
  /// OCCUPIED_NO_NIGHT | HIGH_CREDIT_NOTE | HIGH_UNPAID_BALANCE | BLACKLIST_ACTIVE
  final String category;
  /// CRITIQUE | HAUTE | MOYENNE
  final String severity;
  final String roomNumber;
  final String reservationCode;
  final String summary;
  final bool resolved;

  const HotelFraudAlert({
    required this.id,
    required this.code,
    required this.detectedAt,
    required this.category,
    this.severity = 'HAUTE',
    this.roomNumber = '',
    this.reservationCode = '',
    required this.summary,
    this.resolved = false,
  });

  HotelFraudAlert copyWith({bool? resolved}) => HotelFraudAlert(
        id: id,
        code: code,
        detectedAt: detectedAt,
        category: category,
        severity: severity,
        roomNumber: roomNumber,
        reservationCode: reservationCode,
        summary: summary,
        resolved: resolved ?? this.resolved,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'detectedAt': detectedAt,
        'category': category,
        'severity': severity,
        'roomNumber': roomNumber,
        'reservationCode': reservationCode,
        'summary': summary,
        'resolved': resolved,
      };

  factory HotelFraudAlert.fromJson(Map<String, dynamic> j) => HotelFraudAlert(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? 'FRD-001'}',
        detectedAt: '${j['detectedAt'] ?? ''}',
        category: '${j['category'] ?? 'OCCUPIED_NO_NIGHT'}',
        severity: '${j['severity'] ?? 'HAUTE'}',
        roomNumber: '${j['roomNumber'] ?? ''}',
        reservationCode: '${j['reservationCode'] ?? ''}',
        summary: '${j['summary'] ?? ''}',
        resolved: j['resolved'] == true,
      );
}

class HotelGroupProperty {
  final String id;
  final String code;
  final String name;
  final String city;
  final int totalRooms;
  final int occupiedRooms;
  final double adrMru;
  final double todayRevenueMru;
  final double monthlyRevenueMru;
  final bool shareVipBlacklist;
  final bool shareCorporateAccounts;

  const HotelGroupProperty({
    required this.id,
    required this.code,
    required this.name,
    required this.city,
    required this.totalRooms,
    this.occupiedRooms = 0,
    this.adrMru = 0,
    this.todayRevenueMru = 0,
    this.monthlyRevenueMru = 0,
    this.shareVipBlacklist = true,
    this.shareCorporateAccounts = true,
  });

  double get occupancyPct =>
      totalRooms <= 0 ? 0 : (occupiedRooms / totalRooms) * 100.0;
  double get revParMru =>
      totalRooms <= 0 ? 0 : (occupiedRooms * adrMru) / totalRooms;

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'city': city,
        'totalRooms': totalRooms,
        'occupiedRooms': occupiedRooms,
        'adrMru': adrMru,
        'todayRevenueMru': todayRevenueMru,
        'monthlyRevenueMru': monthlyRevenueMru,
        'shareVipBlacklist': shareVipBlacklist,
        'shareCorporateAccounts': shareCorporateAccounts,
      };

  factory HotelGroupProperty.fromJson(Map<String, dynamic> j) =>
      HotelGroupProperty(
        id: '${j['id'] ?? ''}',
        code: '${j['code'] ?? ''}',
        name: '${j['name'] ?? ''}',
        city: '${j['city'] ?? 'Nouakchott'}',
        totalRooms: (j['totalRooms'] as num?)?.toInt() ?? 20,
        occupiedRooms: (j['occupiedRooms'] as num?)?.toInt() ?? 0,
        adrMru: (j['adrMru'] as num?)?.toDouble() ?? 0,
        todayRevenueMru: (j['todayRevenueMru'] as num?)?.toDouble() ?? 0,
        monthlyRevenueMru: (j['monthlyRevenueMru'] as num?)?.toDouble() ?? 0,
        shareVipBlacklist: j['shareVipBlacklist'] != false,
        shareCorporateAccounts: j['shareCorporateAccounts'] != false,
      );
}

class HotelRfidKeyCard {
  final String id;
  final String cardUid;
  /// TTLOCK | SALTO | ASSA_ABLOY | ONITY
  final String provider;
  final String roomId;
  final String roomNumber;
  final String reservationId;
  final String guestName;
  final String validFrom;
  final String validUntil;
  final String mobileKeyPin;
  /// ACTIVE | REVOKED | EXPIRED
  final String status;
  final String encodedAt;
  final String encodedBy;

  const HotelRfidKeyCard({
    required this.id,
    required this.cardUid,
    this.provider = 'TTLOCK',
    required this.roomId,
    required this.roomNumber,
    required this.reservationId,
    required this.guestName,
    required this.validFrom,
    required this.validUntil,
    this.mobileKeyPin = '',
    this.status = 'ACTIVE',
    this.encodedAt = '',
    this.encodedBy = 'Réception',
  });

  HotelRfidKeyCard copyWith({String? status}) => HotelRfidKeyCard(
        id: id,
        cardUid: cardUid,
        provider: provider,
        roomId: roomId,
        roomNumber: roomNumber,
        reservationId: reservationId,
        guestName: guestName,
        validFrom: validFrom,
        validUntil: validUntil,
        mobileKeyPin: mobileKeyPin,
        status: status ?? this.status,
        encodedAt: encodedAt,
        encodedBy: encodedBy,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'cardUid': cardUid,
        'provider': provider,
        'roomId': roomId,
        'roomNumber': roomNumber,
        'reservationId': reservationId,
        'guestName': guestName,
        'validFrom': validFrom,
        'validUntil': validUntil,
        'mobileKeyPin': mobileKeyPin,
        'status': status,
        'encodedAt': encodedAt,
        'encodedBy': encodedBy,
      };

  factory HotelRfidKeyCard.fromJson(Map<String, dynamic> j) => HotelRfidKeyCard(
        id: '${j['id'] ?? ''}',
        cardUid: '${j['cardUid'] ?? ''}',
        provider: '${j['provider'] ?? 'TTLOCK'}',
        roomId: '${j['roomId'] ?? ''}',
        roomNumber: '${j['roomNumber'] ?? ''}',
        reservationId: '${j['reservationId'] ?? ''}',
        guestName: '${j['guestName'] ?? ''}',
        validFrom: '${j['validFrom'] ?? ''}',
        validUntil: '${j['validUntil'] ?? ''}',
        mobileKeyPin: '${j['mobileKeyPin'] ?? ''}',
        status: '${j['status'] ?? 'ACTIVE'}',
        encodedAt: '${j['encodedAt'] ?? ''}',
        encodedBy: '${j['encodedBy'] ?? 'Réception'}',
      );
}
