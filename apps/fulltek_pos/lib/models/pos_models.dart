import 'dart:convert';

enum PosRole {
  owner('OWNER', 'Propriétaire', 'المالك', 'Owner'),
  adminSite('ADMIN_SITE', 'Admin Site', 'مدير الفرع', 'Site Admin'),
  manager('MANAGER', 'Gérant / Manager', 'مدير الصالة', 'Manager'),
  cashier('CASHIER', 'Caissier', 'أمين الصندوق', 'Cashier'),
  waiter('WAITER', 'Serveur', 'نادل', 'Waiter'),
  kitchen('KITCHEN', 'Cuisine / KDS', 'المطبخ', 'Kitchen'),
  stockKeeper('STOCK_KEEPER', 'Magasinier', 'أمين المخزن', 'Stock Keeper'),
  accountant('ACCOUNTANT', 'Comptable', 'محاسب', 'Accountant'),
  delivery('DELIVERY', 'Livreur', 'موصل', 'Delivery');

  final String code;
  final String fr;
  final String ar;
  final String en;
  const PosRole(this.code, this.fr, this.ar, this.en);

  String label(String lang) => lang == 'ar' ? ar : (lang == 'en' ? en : fr);
}

enum PosPermission {
  openTable,
  serveTable,
  editCovers,
  openRegister,
  takeOrders,
  checkout,
  applyDiscount,
  voidOrComp,
  splitBill,
  manageReservations,
  manageKarni,
  closeCashZ,
  viewStats,
  manageMenuStock,
  manageProfilesUsers,
  syncCloud,
  accessBackOffice,
  // Granular Back-Office ERP module permissions
  boDashboard,
  boSuppliersPurchases,
  boB2bInvoices,
  boRecipesFoodCost,
  boInventoryWaste,
  boAccounting,
  boTreasuryZ,
  boMenuStock,
  boSalesJournal,
  boKarni,
  boProfilesUsers,
  // Market-specific permissions
  boConsumablesControl,
  marketEditPrice,
  marketGoodsReceiptsLots,
  marketLabelsScales,
  marketPromosInventory,
  marketImportExportPurge,
  // Granular Security, Audit, Margins & Operations permissions (v264)
  exportLocalBackup,
  viewMarginsAndProfit,
  runDiagnosticRepair,
  printReportX,
  manageNetworkTerminals,
  issueCreditNote,
}

extension PosPermissionMeta on PosPermission {
  static const List<PosPermission> backOfficeModulePermissions = [
    PosPermission.boDashboard,
    PosPermission.boSuppliersPurchases,
    PosPermission.boB2bInvoices,
    PosPermission.boRecipesFoodCost,
    PosPermission.boInventoryWaste,
    PosPermission.boAccounting,
    PosPermission.boTreasuryZ,
    PosPermission.boMenuStock,
    PosPermission.boSalesJournal,
    PosPermission.boKarni,
    PosPermission.boProfilesUsers,
    PosPermission.boConsumablesControl,
  ];

  static const Set<PosPermission> _restoOnlyPermissions = {
    PosPermission.openTable,
    PosPermission.serveTable,
    PosPermission.editCovers,
    PosPermission.takeOrders,
    PosPermission.splitBill,
    PosPermission.manageReservations,
    PosPermission.boRecipesFoodCost,
  };

  static const Set<PosPermission> _marketOnlyPermissions = {
    PosPermission.marketEditPrice,
    PosPermission.marketGoodsReceiptsLots,
    PosPermission.marketLabelsScales,
    PosPermission.marketPromosInventory,
    PosPermission.marketImportExportPurge,
  };

  static List<PosPermission> visiblePermissions({required bool isMarket}) {
    return PosPermission.values.where((p) {
      if (isMarket && _restoOnlyPermissions.contains(p)) return false;
      if (!isMarket && _marketOnlyPermissions.contains(p)) return false;
      return true;
    }).toList();
  }

  static List<PosPermission> visibleBackOfficeModules(
      {required bool isMarket}) {
    return backOfficeModulePermissions.where((p) {
      if (isMarket && _restoOnlyPermissions.contains(p)) return false;
      if (!isMarket && _marketOnlyPermissions.contains(p)) return false;
      return true;
    }).toList();
  }

  static List<PosRole> visibleRoles({required bool isMarket}) {
    return PosRole.values.where((r) {
      if (r == PosRole.owner) return false;
      if (isMarket && (r == PosRole.waiter || r == PosRole.kitchen)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Retourne les permissions visibles regroupées par domaine métier,
  /// strictement filtrées selon le mode actif (Market vs Restaurant).
  static List<({String id, String title, List<PosPermission> permissions})>
      groupedVisiblePermissions({required bool isMarket}) {
    final visibleSet = visiblePermissions(isMarket: isMarket).toSet();
    final rawGroups = <({String id, String title, List<PosPermission> items})>[
      (
        id: 'pos',
        title: isMarket
            ? 'Caisse Market, Scan, Prix & Encaissement'
            : 'Caisse POS, Salle & Encaissement',
        items: [
          PosPermission.openTable,
          PosPermission.serveTable,
          PosPermission.editCovers,
          PosPermission.takeOrders,
          PosPermission.splitBill,
          PosPermission.manageReservations,
          PosPermission.openRegister,
          PosPermission.checkout,
          PosPermission.marketEditPrice,
          PosPermission.applyDiscount,
          PosPermission.voidOrComp,
          PosPermission.manageKarni,
        ],
      ),
      (
        id: 'xz_backup',
        title: 'Rapports X / Z, Trésorerie & Sauvegardes',
        items: [
          PosPermission.printReportX,
          PosPermission.closeCashZ,
          PosPermission.boTreasuryZ,
          PosPermission.exportLocalBackup,
        ],
      ),
      (
        id: 'stock_purchases',
        title: isMarket
            ? 'Catalogue, Stock, Achats, Lots & Inventaire'
            : 'Menu, Stock, Achats, Recettes & Inventaire',
        items: [
          PosPermission.manageMenuStock,
          PosPermission.boMenuStock,
          PosPermission.boSuppliersPurchases,
          PosPermission.marketGoodsReceiptsLots,
          PosPermission.boInventoryWaste,
          PosPermission.marketPromosInventory,
          PosPermission.marketLabelsScales,
          PosPermission.boConsumablesControl,
          PosPermission.marketImportExportPurge,
          PosPermission.boRecipesFoodCost,
        ],
      ),
      (
        id: 'sales_b2b',
        title: 'Ventes B2B, Facturation, Avoirs & Clients 411',
        items: [
          PosPermission.boB2bInvoices,
          PosPermission.issueCreditNote,
          PosPermission.boSalesJournal,
          PosPermission.boKarni,
        ],
      ),
      (
        id: 'finance_audit',
        title: 'Finances, Marges, Bénéfice Net & Diagnostic',
        items: [
          PosPermission.viewStats,
          PosPermission.boDashboard,
          PosPermission.viewMarginsAndProfit,
          PosPermission.boAccounting,
          PosPermission.runDiagnosticRepair,
        ],
      ),
      (
        id: 'admin_network',
        title: 'Back-Office, Administration & Parc Postes',
        items: [
          PosPermission.accessBackOffice,
          PosPermission.manageProfilesUsers,
          PosPermission.boProfilesUsers,
          PosPermission.manageNetworkTerminals,
          PosPermission.syncCloud,
        ],
      ),
    ];

    final result =
        <({String id, String title, List<PosPermission> permissions})>[];
    for (final g in rawGroups) {
      final filtered = g.items.where(visibleSet.contains).toList();
      if (filtered.isNotEmpty) {
        result.add((id: g.id, title: g.title, permissions: filtered));
      }
    }
    return result;
  }

  bool get isBackOfficePermission =>
      this == PosPermission.accessBackOffice ||
      backOfficeModulePermissions.contains(this);

  String labelFor({required bool isMarket}) {
    if (!isMarket) return labelFr;
    return switch (this) {
      PosPermission.voidOrComp => 'Annulation / Retour Client [F9]',
      PosPermission.manageKarni => 'Crédit Client & Transfert Compte [F10]',
      PosPermission.manageMenuStock => 'Gestion Catalogue Articles & Stock',
      PosPermission.boSuppliersPurchases =>
        'BO · Fournisseurs 401, Réceptions & Achats',
      PosPermission.boB2bInvoices =>
        'BO · Devis, Bordereaux (BL) & Factures B2B',
      PosPermission.boMenuStock =>
        'BO · Catalogue Articles Pro, Familles & Marques',
      PosPermission.boKarni => 'BO · Clients 411, Comptes & Crédit',
      PosPermission.boConsumablesControl =>
        'BO · Consommables & Contrôle Anti-Vol',
      PosPermission.marketEditPrice => 'Modifier le prix en caisse [F3]',
      PosPermission.marketGoodsReceiptsLots =>
        'Réceptions BR & Alertes Lots / DLC (FEFO)',
      PosPermission.marketLabelsScales =>
        'Étiquettes Prix / Code-Barres & Balances PLU',
      PosPermission.marketPromosInventory =>
        'Promotions Auto & Inventaire au Scan',
      PosPermission.marketImportExportPurge =>
        'Import / Export Excel & Purge Stock',
      _ => labelFr,
    };
  }

  String get labelFr => switch (this) {
        PosPermission.openTable => 'Ouverture de table',
        PosPermission.serveTable => 'Servir table / Envoi cuisine',
        PosPermission.editCovers => 'Nombre de couverts',
        PosPermission.openRegister => 'Ouverture de caisse',
        PosPermission.takeOrders => 'Prise de commande',
        PosPermission.checkout => 'Encaissement',
        PosPermission.applyDiscount => 'Remises & réductions',
        PosPermission.voidOrComp => 'Annulation / Offert (Comp)',
        PosPermission.splitBill => 'Division d\'addition',
        PosPermission.manageReservations => 'Réservations VIP & Arboun',
        PosPermission.manageKarni => 'Crédit Karni',
        PosPermission.closeCashZ => 'Clôture & impression Z',
        PosPermission.viewStats => 'Statistiques & KPIs',
        PosPermission.manageMenuStock => 'Gestion Menu & Stock',
        PosPermission.manageProfilesUsers => 'Profils, Utilisateurs & Badges',
        PosPermission.syncCloud => 'Synchronisation Cloud',
        PosPermission.accessBackOffice => 'Accès Back-Office (Gestion & Contrôle)',
        PosPermission.boDashboard => 'BO · Tableau de Bord & KPIs',
        PosPermission.boSuppliersPurchases => 'BO · Fournisseurs & Achats',
        PosPermission.boB2bInvoices => 'BO · Facturation B2B / Traiteur',
        PosPermission.boRecipesFoodCost => 'BO · Fiches Techniques & Marges',
        PosPermission.boInventoryWaste => 'BO · Inventaire & Pertes Stock',
        PosPermission.boAccounting => 'BO · Comptabilité, TVA & Grand Livre',
        PosPermission.boTreasuryZ => 'BO · Trésorerie Multi-Comptes & Z',
        PosPermission.boMenuStock => 'BO · Menu, Familles & Suppléments',
        PosPermission.boSalesJournal => 'BO · Journal des Ventes Caisse',
        PosPermission.boKarni => 'BO · Clients & Carnet Karni',
        PosPermission.boProfilesUsers => 'BO · Profils, Utilisateurs & Fiscalité',
        PosPermission.boConsumablesControl =>
          'BO · Consommables & Contrôle Anti-Vol',
        PosPermission.marketEditPrice => 'Modifier le prix en caisse [F3]',
        PosPermission.marketGoodsReceiptsLots =>
          'Réceptions BR & Alertes Lots / DLC (FEFO)',
        PosPermission.marketLabelsScales =>
          'Étiquettes Prix / Code-Barres & Balances PLU',
        PosPermission.marketPromosInventory =>
          'Promotions Auto & Inventaire au Scan',
        PosPermission.marketImportExportPurge =>
          'Import / Export Excel & Purge Stock',
        PosPermission.exportLocalBackup =>
          'Sauvegarde Locale Datée & Export Base JSON',
        PosPermission.viewMarginsAndProfit =>
          'Voir Prix d\'Achat, Marges Brutes & Bénéfice Net',
        PosPermission.runDiagnosticRepair =>
          'Diagnostic & Réparation Stock (Dry-Run) + Audit',
        PosPermission.printReportX =>
          'Imprimer Rapport X intermédiaire (Sans clôture Z)',
        PosPermission.manageNetworkTerminals =>
          'Parc Postes (+ Poste, Renommer, Démarrage Auto)',
        PosPermission.issueCreditNote =>
          'Émettre Facture d\'Avoir / Retour Client & Fournisseur',
      };
}

class PosProfile {
  final String id;
  final String name;
  final PosRole baseRole;
  final Set<PosPermission> permissions;
  final bool isMaster;

  const PosProfile({
    required this.id,
    required this.name,
    required this.baseRole,
    required this.permissions,
    this.isMaster = false,
  });

  bool can(PosPermission perm) => isMaster || permissions.contains(perm);

  PosProfile copyWith({
    String? name,
    PosRole? baseRole,
    Set<PosPermission>? permissions,
  }) {
    return PosProfile(
      id: id,
      name: name ?? this.name,
      baseRole: baseRole ?? this.baseRole,
      permissions: permissions ?? Set<PosPermission>.from(this.permissions),
      isMaster: isMaster,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseRole': baseRole.code,
        'permissions': permissions.map((e) => e.name).toList(),
        'isMaster': isMaster,
        'permsSchemaV': 2,
      };

  factory PosProfile.fromJson(Map<String, dynamic> json) {
    final roleCode = '${json['baseRole'] ?? 'CASHIER'}'.toUpperCase();
    final role = PosRole.values.firstWhere(
      (r) => r.code == roleCode,
      orElse: () => PosRole.cashier,
    );
    final permsRaw = (json['permissions'] as List?) ?? const [];
    final perms = <PosPermission>{};
    for (final p in permsRaw) {
      final found = PosPermission.values.where((e) => e.name == '$p');
      if (found.isNotEmpty) perms.add(found.first);
    }
    // Legacy compatibility: profiles saved before granular BO permissions keep all BO modules
    if (perms.contains(PosPermission.accessBackOffice) &&
        !PosPermissionMeta.backOfficeModulePermissions.any(perms.contains)) {
      perms.addAll(PosPermissionMeta.backOfficeModulePermissions);
    }
    // Legacy compatibility: profiles with Z closing permission also keep Report X reading
    if (perms.contains(PosPermission.closeCashZ)) {
      perms.add(PosPermission.printReportX);
    }
    // One-time migration for profiles saved before v264 granular permissions
    final schemaV = (json['permsSchemaV'] as num?)?.toInt() ?? 1;
    if (schemaV < 2) {
      const v264Perms = {
        PosPermission.exportLocalBackup,
        PosPermission.viewMarginsAndProfit,
        PosPermission.runDiagnosticRepair,
        PosPermission.printReportX,
        PosPermission.manageNetworkTerminals,
        PosPermission.issueCreditNote,
      };
      final roleDefaults = RbacMatrix.grants[role] ?? const <PosPermission>{};
      for (final gp in v264Perms) {
        if (roleDefaults.contains(gp)) perms.add(gp);
      }
    }
    return PosProfile(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? role.fr}',
      baseRole: role,
      permissions: perms,
      isMaster: json['isMaster'] == true || role == PosRole.owner,
    );
  }
}

class RbacMatrix {
  static const Map<PosRole, Set<PosPermission>> grants = {
    PosRole.owner: {
      PosPermission.openTable,
      PosPermission.serveTable,
      PosPermission.editCovers,
      PosPermission.openRegister,
      PosPermission.takeOrders,
      PosPermission.checkout,
      PosPermission.applyDiscount,
      PosPermission.voidOrComp,
      PosPermission.splitBill,
      PosPermission.manageReservations,
      PosPermission.manageKarni,
      PosPermission.closeCashZ,
      PosPermission.viewStats,
      PosPermission.manageMenuStock,
      PosPermission.manageProfilesUsers,
      PosPermission.syncCloud,
      PosPermission.accessBackOffice,
      PosPermission.boDashboard,
      PosPermission.boSuppliersPurchases,
      PosPermission.boB2bInvoices,
      PosPermission.boRecipesFoodCost,
      PosPermission.boInventoryWaste,
      PosPermission.boAccounting,
      PosPermission.boTreasuryZ,
      PosPermission.boMenuStock,
      PosPermission.boSalesJournal,
      PosPermission.boKarni,
      PosPermission.boProfilesUsers,
      PosPermission.exportLocalBackup,
      PosPermission.viewMarginsAndProfit,
      PosPermission.runDiagnosticRepair,
      PosPermission.printReportX,
      PosPermission.manageNetworkTerminals,
      PosPermission.issueCreditNote,
    },
    PosRole.adminSite: {
      PosPermission.openTable,
      PosPermission.serveTable,
      PosPermission.editCovers,
      PosPermission.openRegister,
      PosPermission.takeOrders,
      PosPermission.checkout,
      PosPermission.applyDiscount,
      PosPermission.voidOrComp,
      PosPermission.splitBill,
      PosPermission.manageReservations,
      PosPermission.manageKarni,
      PosPermission.closeCashZ,
      PosPermission.viewStats,
      PosPermission.manageMenuStock,
      PosPermission.manageProfilesUsers,
      PosPermission.syncCloud,
      PosPermission.accessBackOffice,
      PosPermission.boDashboard,
      PosPermission.boSuppliersPurchases,
      PosPermission.boB2bInvoices,
      PosPermission.boRecipesFoodCost,
      PosPermission.boInventoryWaste,
      PosPermission.boAccounting,
      PosPermission.boTreasuryZ,
      PosPermission.boMenuStock,
      PosPermission.boSalesJournal,
      PosPermission.boKarni,
      PosPermission.boProfilesUsers,
      PosPermission.exportLocalBackup,
      PosPermission.viewMarginsAndProfit,
      PosPermission.runDiagnosticRepair,
      PosPermission.printReportX,
      PosPermission.manageNetworkTerminals,
      PosPermission.issueCreditNote,
    },
    PosRole.manager: {
      PosPermission.openTable,
      PosPermission.serveTable,
      PosPermission.editCovers,
      PosPermission.openRegister,
      PosPermission.takeOrders,
      PosPermission.checkout,
      PosPermission.applyDiscount,
      PosPermission.voidOrComp,
      PosPermission.splitBill,
      PosPermission.manageReservations,
      PosPermission.manageKarni,
      PosPermission.closeCashZ,
      PosPermission.printReportX,
      PosPermission.viewMarginsAndProfit,
      PosPermission.issueCreditNote,
      PosPermission.viewStats,
      PosPermission.manageMenuStock,
      PosPermission.syncCloud,
      PosPermission.accessBackOffice,
      PosPermission.boDashboard,
      PosPermission.boSuppliersPurchases,
      PosPermission.boB2bInvoices,
      PosPermission.boRecipesFoodCost,
      PosPermission.boInventoryWaste,
      PosPermission.boTreasuryZ,
      PosPermission.boMenuStock,
      PosPermission.boSalesJournal,
      PosPermission.boKarni,
    },
    PosRole.cashier: {
      PosPermission.openTable,
      PosPermission.serveTable,
      PosPermission.editCovers,
      PosPermission.openRegister,
      PosPermission.takeOrders,
      PosPermission.checkout,
      PosPermission.splitBill,
      PosPermission.manageReservations,
      PosPermission.manageKarni,
      PosPermission.printReportX,
      PosPermission.closeCashZ,
      PosPermission.syncCloud,
    },
    PosRole.waiter: {
      PosPermission.openTable,
      PosPermission.serveTable,
      PosPermission.editCovers,
      PosPermission.takeOrders,
      PosPermission.splitBill,
      PosPermission.manageReservations,
    },
    PosRole.kitchen: {},
    PosRole.stockKeeper: {
      PosPermission.manageMenuStock,
      PosPermission.accessBackOffice,
      PosPermission.boDashboard,
      PosPermission.boSuppliersPurchases,
      PosPermission.boRecipesFoodCost,
      PosPermission.boInventoryWaste,
      PosPermission.boMenuStock,
    },
    PosRole.accountant: {
      PosPermission.printReportX,
      PosPermission.viewMarginsAndProfit,
      PosPermission.closeCashZ,
      PosPermission.viewStats,
      PosPermission.syncCloud,
      PosPermission.accessBackOffice,
      PosPermission.boDashboard,
      PosPermission.boB2bInvoices,
      PosPermission.boAccounting,
      PosPermission.boTreasuryZ,
      PosPermission.boSalesJournal,
      PosPermission.boKarni,
    },
    PosRole.delivery: {PosPermission.takeOrders},
  };

  static bool can(PosRole role, PosPermission perm) {
    return grants[role]?.contains(perm) ?? false;
  }
}

class StaffMember {
  final String id;
  final String name;
  final PosRole role;
  final String pinCode;
  final String? profileId;
  final String badgeUid;
  final bool isActive;

  const StaffMember({
    required this.id,
    required this.name,
    required this.role,
    required this.pinCode,
    this.profileId,
    this.badgeUid = '',
    this.isActive = true,
  });

  bool can(PosPermission perm) => RbacMatrix.can(role, perm);

  StaffMember copyWith({
    String? name,
    PosRole? role,
    String? pinCode,
    String? profileId,
    String? badgeUid,
    bool? isActive,
  }) {
    return StaffMember(
      id: id,
      name: name ?? this.name,
      role: role ?? this.role,
      pinCode: pinCode ?? this.pinCode,
      profileId: profileId ?? this.profileId,
      badgeUid: badgeUid ?? this.badgeUid,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'role': role.code,
        'pinCode': pinCode,
        'profileId': profileId,
        'badgeUid': badgeUid,
        'isActive': isActive,
      };

  factory StaffMember.fromJson(Map<String, dynamic> json) {
    final roleCode = '${json['role'] ?? 'CASHIER'}'.toUpperCase();
    final role = PosRole.values.firstWhere(
      (r) => r.code == roleCode,
      orElse: () => PosRole.cashier,
    );
    return StaffMember(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      role: role,
      pinCode: '${json['pinCode'] ?? '0000'}',
      profileId: json['profileId'] as String?,
      badgeUid: '${json['badgeUid'] ?? ''}',
      isActive: json['isActive'] != false,
    );
  }
}

enum ServiceMode {
  dineIn('DINE_IN', 'Sur place', 'في الصالة', 'Dine-in', '🍽'),
  takeaway('TAKEAWAY', 'Emporter', 'سفري', 'Takeaway', '🥡'),
  delivery('DELIVERY', 'Livraison', 'توصيل', 'Delivery', '🛵');

  final String apiValue;
  final String fr;
  final String ar;
  final String en;
  final String emoji;

  const ServiceMode(
    this.apiValue,
    this.fr,
    this.ar,
    this.en,
    this.emoji,
  );

  String label(String lang) => lang == 'ar' ? ar : (lang == 'en' ? en : fr);

  static ServiceMode fromString(String? raw) {
    final norm = (raw ?? '').trim().toUpperCase();
    return switch (norm) {
      'TAKEAWAY' || 'EMPORTER' => ServiceMode.takeaway,
      'DELIVERY' || 'LIVRAISON' => ServiceMode.delivery,
      _ => ServiceMode.dineIn,
    };
  }
}

class DeliveryZone {
  final String id;
  final String nameFr;
  final String nameAr;
  final String nameEn;
  final double feeMru;

  const DeliveryZone({
    required this.id,
    required this.nameFr,
    required this.nameAr,
    required this.nameEn,
    required this.feeMru,
  });

  static const double freeDeliveryAboveMru = 1500.0;

  static const List<DeliveryZone> nouakchottPresets = [
    DeliveryZone(
      id: 'zone-centre',
      nameFr: 'Centre / Ilot K',
      nameAr: 'المركز / إيلو ك',
      nameEn: 'Center / Ilot K',
      feeMru: 100,
    ),
    DeliveryZone(
      id: 'zone-tz',
      nameFr: 'Tevragh Zeina',
      nameAr: 'تفرغ زينة',
      nameEn: 'Tevragh Zeina',
      feeMru: 100,
    ),
    DeliveryZone(
      id: 'zone-ksar',
      nameFr: 'Ksar / Socogim',
      nameAr: 'لكصر / سوكوجيم',
      nameEn: 'Ksar / Socogim',
      feeMru: 150,
    ),
    DeliveryZone(
      id: 'zone-arafat',
      nameFr: 'Arafat / Dar Naim',
      nameAr: 'عرفات / دار النعيم',
      nameEn: 'Arafat / Dar Naim',
      feeMru: 150,
    ),
  ];

  String label(String lang) =>
      lang == 'ar' ? nameAr : (lang == 'en' ? nameEn : nameFr);

  double effectiveFeeFor(
    double subtotal, {
    double freeAboveMru = freeDeliveryAboveMru,
  }) {
    if (subtotal <= 0) return 0;
    if (freeAboveMru > 0 && subtotal >= freeAboveMru) return 0;
    return feeMru;
  }

  factory DeliveryZone.fromJson(Map<String, dynamic> json) {
    final nameFr = '${json['nameFr'] ?? json['name_fr'] ?? json['name'] ?? ''}';
    return DeliveryZone(
      id: '${json['id'] ?? ''}',
      nameFr: nameFr,
      nameAr: '${json['nameAr'] ?? json['name_ar'] ?? nameFr}',
      nameEn: '${json['nameEn'] ?? json['name_en'] ?? nameFr}',
      feeMru: ((json['feeMru'] ?? json['fee_mru'] ?? 0) as num).toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameFr': nameFr,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'feeMru': feeMru,
      };
}

class ModifierOption {
  final String id;
  final String nameFr;
  final String nameAr;
  final String nameEn;
  final double extraPriceMru;
  final String bomKey;
  final String linkedMenuItemId;
  final String kitchenStation;

  const ModifierOption({
    required this.id,
    required this.nameFr,
    required this.nameAr,
    required this.nameEn,
    this.extraPriceMru = 0,
    this.bomKey = '',
    this.linkedMenuItemId = '',
    this.kitchenStation = '',
  });

  String label(String lang) =>
      lang == 'ar' ? nameAr : (lang == 'en' ? nameEn : nameFr);

  factory ModifierOption.fromJson(Map<String, dynamic> json) {
    final nameFr = '${json['nameFr'] ?? json['name_fr'] ?? json['name'] ?? ''}';
    return ModifierOption(
      id: '${json['id'] ?? ''}',
      nameFr: nameFr,
      nameAr: '${json['nameAr'] ?? json['name_ar'] ?? nameFr}',
      nameEn: '${json['nameEn'] ?? json['name_en'] ?? nameFr}',
      extraPriceMru:
          ((json['extraPriceMru'] ?? json['extra_price_mru'] ?? 0) as num)
              .toDouble(),
      bomKey: '${json['bomKey'] ?? json['bom_key'] ?? ''}',
      linkedMenuItemId:
          '${json['linkedMenuItemId'] ?? json['linked_menu_item_id'] ?? ''}',
      kitchenStation:
          '${json['kitchenStation'] ?? json['kitchen_station'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameFr': nameFr,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'extraPriceMru': extraPriceMru,
        'bomKey': bomKey,
        if (linkedMenuItemId.isNotEmpty) 'linkedMenuItemId': linkedMenuItemId,
        if (kitchenStation.isNotEmpty) 'kitchenStation': kitchenStation,
      };
}

class ModifierGroup {
  final String id;
  final String nameFr;
  final String nameAr;
  final String nameEn;
  final bool required;
  final bool multiSelect;
  final List<ModifierOption> options;

  const ModifierGroup({
    required this.id,
    required this.nameFr,
    required this.nameAr,
    required this.nameEn,
    this.required = false,
    this.multiSelect = false,
    this.options = const [],
  });

  String label(String lang) =>
      lang == 'ar' ? nameAr : (lang == 'en' ? nameEn : nameFr);

  factory ModifierGroup.fromJson(Map<String, dynamic> json) {
    final nameFr = '${json['nameFr'] ?? json['name_fr'] ?? json['name'] ?? ''}';
    final rawOpts = json['options'] as List? ?? const [];
    return ModifierGroup(
      id: '${json['id'] ?? ''}',
      nameFr: nameFr,
      nameAr: '${json['nameAr'] ?? json['name_ar'] ?? nameFr}',
      nameEn: '${json['nameEn'] ?? json['name_en'] ?? nameFr}',
      required: json['required'] == true || json['required'] == 1,
      multiSelect: (json['multiSelect'] ?? json['multi_select']) == true ||
          (json['multiSelect'] ?? json['multi_select']) == 1,
      options: rawOpts
          .whereType<Map>()
          .map((o) => ModifierOption.fromJson(o.cast<String, dynamic>()))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nameFr': nameFr,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'required': required,
        'multiSelect': multiSelect,
        'options': options.map((o) => o.toJson()).toList(),
      };
}

class SelectedModifier {
  final String groupId;
  final String groupNameFr;
  final String groupNameAr;
  final String groupNameEn;
  final String optionId;
  final String nameFr;
  final String nameAr;
  final String nameEn;
  final double extraPriceMru;
  final String bomKey;
  final String linkedMenuItemId;
  final String kitchenStation;

  const SelectedModifier({
    required this.groupId,
    this.groupNameFr = '',
    this.groupNameAr = '',
    this.groupNameEn = '',
    required this.optionId,
    required this.nameFr,
    this.nameAr = '',
    this.nameEn = '',
    this.extraPriceMru = 0,
    this.bomKey = '',
    this.linkedMenuItemId = '',
    this.kitchenStation = '',
  });

  factory SelectedModifier.fromOption({
    required ModifierGroup group,
    required ModifierOption option,
  }) {
    return SelectedModifier(
      groupId: group.id,
      groupNameFr: group.nameFr,
      groupNameAr: group.nameAr,
      groupNameEn: group.nameEn,
      optionId: option.id,
      nameFr: option.nameFr,
      nameAr: option.nameAr,
      nameEn: option.nameEn,
      extraPriceMru: option.extraPriceMru,
      bomKey: option.bomKey,
      linkedMenuItemId: option.linkedMenuItemId,
      kitchenStation: option.kitchenStation,
    );
  }

  String label(String lang) {
    if (lang == 'ar' && nameAr.isNotEmpty) return nameAr;
    if (lang == 'en' && nameEn.isNotEmpty) return nameEn;
    return nameFr;
  }

  factory SelectedModifier.fromJson(Map<String, dynamic> json) {
    final nameFr = '${json['nameFr'] ?? json['name_fr'] ?? ''}';
    return SelectedModifier(
      groupId: '${json['groupId'] ?? json['group_id'] ?? ''}',
      groupNameFr: '${json['groupNameFr'] ?? json['group_name_fr'] ?? ''}',
      groupNameAr: '${json['groupNameAr'] ?? json['group_name_ar'] ?? ''}',
      groupNameEn: '${json['groupNameEn'] ?? json['group_name_en'] ?? ''}',
      optionId: '${json['optionId'] ?? json['option_id'] ?? ''}',
      nameFr: nameFr,
      nameAr: '${json['nameAr'] ?? json['name_ar'] ?? nameFr}',
      nameEn: '${json['nameEn'] ?? json['name_en'] ?? nameFr}',
      extraPriceMru:
          ((json['extraPriceMru'] ?? json['extra_price_mru'] ?? 0) as num)
              .toDouble(),
      bomKey: '${json['bomKey'] ?? json['bom_key'] ?? ''}',
      linkedMenuItemId:
          '${json['linkedMenuItemId'] ?? json['linked_menu_item_id'] ?? ''}',
      kitchenStation:
          '${json['kitchenStation'] ?? json['kitchen_station'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
        'groupId': groupId,
        'groupNameFr': groupNameFr,
        'groupNameAr': groupNameAr,
        'groupNameEn': groupNameEn,
        'optionId': optionId,
        'nameFr': nameFr,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'extraPriceMru': extraPriceMru,
        'bomKey': bomKey,
        if (linkedMenuItemId.isNotEmpty) 'linkedMenuItemId': linkedMenuItemId,
        if (kitchenStation.isNotEmpty) 'kitchenStation': kitchenStation,
      };

  @override
  bool operator ==(Object other) {
    return other is SelectedModifier &&
        other.groupId == groupId &&
        other.optionId == optionId &&
        other.extraPriceMru == extraPriceMru &&
        other.bomKey == bomKey &&
        other.linkedMenuItemId == linkedMenuItemId &&
        other.kitchenStation == kitchenStation;
  }

  @override
  int get hashCode => Object.hash(
      groupId, optionId, extraPriceMru, bomKey, linkedMenuItemId, kitchenStation);
}

class MenuCategory {
  final String id;
  final String nameFr;
  final String nameAr;
  final String nameEn;
  final String icon;
  final String imageUrl;
  final int sortOrder;
  final bool active;

  const MenuCategory({
    required this.id,
    required this.nameFr,
    required this.nameAr,
    required this.nameEn,
    required this.icon,
    this.imageUrl = '',
    this.sortOrder = 0,
    this.active = true,
  });

  String label(String lang) =>
      lang == 'ar' ? nameAr : (lang == 'en' ? nameEn : nameFr);
}

class MenuItem {
  final String id;
  final String categoryId;
  final String sku;
  final String nameFr;
  final String nameAr;
  final String nameEn;
  final double priceMru;
  final String kitchenStation; // KITCHEN | GRILL | BAR | POULET | PIZZA | SNACK | TRADITIONAL
  final bool available;
  final String icon;
  final String imageUrl;
  final bool manualPrice;
  final bool isTop;
  final List<ModifierGroup> modifiers;
  final bool isCombo;
  final int? remainingPortions; // Mode 86 portion counter (null = unlimited)
  final double? takeawayPriceMru;
  final double? deliveryPriceMru;
  final double? vipPriceMru;
  final String activeSchedule; // '' = all day, or '07:00-11:30', '12:00-15:30', '18:00-01:00'

  const MenuItem({
    required this.id,
    required this.categoryId,
    required this.sku,
    required this.nameFr,
    required this.nameAr,
    required this.nameEn,
    required this.priceMru,
    this.kitchenStation = 'KITCHEN',
    this.available = true,
    this.icon = '🍽',
    this.imageUrl = '',
    this.manualPrice = false,
    this.isTop = false,
    this.modifiers = const [],
    this.isCombo = false,
    this.remainingPortions,
    this.takeawayPriceMru,
    this.deliveryPriceMru,
    this.vipPriceMru,
    this.activeSchedule = '',
  });

  bool get isOutOfStock =>
      !available || (remainingPortions != null && remainingPortions! <= 0);
  bool get hasModifiers => modifiers.isNotEmpty;
  bool get hasChannelPricing =>
      takeawayPriceMru != null ||
      deliveryPriceMru != null ||
      vipPriceMru != null;

  double priceForChannel(ServiceMode mode, {bool isVip = false}) {
    if (isVip && vipPriceMru != null && vipPriceMru! > 0) {
      return vipPriceMru!;
    }
    if (mode == ServiceMode.delivery &&
        deliveryPriceMru != null &&
        deliveryPriceMru! > 0) {
      return deliveryPriceMru!;
    }
    if (mode == ServiceMode.takeaway &&
        takeawayPriceMru != null &&
        takeawayPriceMru! > 0) {
      return takeawayPriceMru!;
    }
    return priceMru;
  }

  String label(String lang) =>
      lang == 'ar' ? nameAr : (lang == 'en' ? nameEn : nameFr);

  MenuItem copyWith({
    String? categoryId,
    String? sku,
    String? nameFr,
    String? nameAr,
    String? nameEn,
    double? priceMru,
    String? kitchenStation,
    bool? available,
    bool? isOutOfStock,
    String? icon,
    String? imageUrl,
    bool? manualPrice,
    bool? isTop,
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
  }) {
    final nextPortions = clearRemainingPortions
        ? null
        : (remainingPortions ?? this.remainingPortions);
    final nextAvailable = isOutOfStock != null
        ? !isOutOfStock
        : (available ?? this.available);
    return MenuItem(
      id: id,
      categoryId: categoryId ?? this.categoryId,
      sku: sku ?? this.sku,
      nameFr: nameFr ?? this.nameFr,
      nameAr: nameAr ?? this.nameAr,
      nameEn: nameEn ?? this.nameEn,
      priceMru: priceMru ?? this.priceMru,
      kitchenStation: kitchenStation ?? this.kitchenStation,
      available: nextAvailable,
      icon: icon ?? this.icon,
      imageUrl: imageUrl ?? this.imageUrl,
      manualPrice: manualPrice ?? this.manualPrice,
      isTop: isTop ?? this.isTop,
      modifiers: modifiers ?? this.modifiers,
      isCombo: isCombo ?? this.isCombo,
      remainingPortions: nextPortions,
      takeawayPriceMru: clearTakeawayPrice
          ? null
          : (takeawayPriceMru ?? this.takeawayPriceMru),
      deliveryPriceMru: clearDeliveryPrice
          ? null
          : (deliveryPriceMru ?? this.deliveryPriceMru),
      vipPriceMru: clearVipPrice ? null : (vipPriceMru ?? this.vipPriceMru),
      activeSchedule: activeSchedule ?? this.activeSchedule,
    );
  }
}

// Keep exactly 4 statuses so untouched lib/screens/floor_plan_view.dart switches stay exhaustive.
enum TableStatus { free, occupied, reserved, billRequested }

enum TableShape {
  round,
  square,
  khaima;

  static TableShape fromString(String? raw) {
    return switch ((raw ?? '').trim().toLowerCase()) {
      'round' || 'circle' => TableShape.round,
      'khaima' || 'vip' => TableShape.khaima,
      _ => TableShape.square,
    };
  }
}

class DiningZone {
  final String id;
  final String nameFr;
  final String nameAr;
  final String nameEn;
  final bool isVip;
  final String zoneType;
  final double minSpendMru;

  const DiningZone({
    required this.id,
    required this.nameFr,
    required this.nameAr,
    required this.nameEn,
    this.isVip = false,
    this.zoneType = 'SALLE',
    this.minSpendMru = 0,
  });

  String label(String lang) =>
      lang == 'ar' ? nameAr : (lang == 'en' ? nameEn : nameFr);
}

class DiningTable {
  final String id;
  final String zoneId;
  final String code;
  final int capacity;
  final TableStatus status;
  final int guests;
  final String? activeOrderId;
  final DateTime? occupiedSince;
  final TableShape shape;
  final double x;
  final double y;
  final String? serverName;
  final bool waitAlert;
  final double minSpendMru;
  final double arbounMru;

  const DiningTable({
    required this.id,
    required this.zoneId,
    required this.code,
    int? capacity,
    int? seats,
    this.status = TableStatus.free,
    this.guests = 0,
    this.activeOrderId,
    DateTime? occupiedSince,
    DateTime? openedAt,
    this.shape = TableShape.square,
    this.x = 0.0,
    this.y = 0.0,
    this.serverName,
    this.waitAlert = false,
    this.minSpendMru = 0,
    this.arbounMru = 0,
  })  : capacity = seats ?? capacity ?? 4,
        occupiedSince = openedAt ?? occupiedSince;

  int get seats => capacity;
  DateTime? get openedAt => occupiedSince;

  bool isWaiting([DateTime? now]) {
    if (status != TableStatus.occupied) return false;
    if (waitAlert) return true;
    if (occupiedSince == null) return false;
    return (now ?? DateTime.now()).difference(occupiedSince!).inMinutes >= 20;
  }

  bool get isWaitingAlert => isWaiting();

  DiningTable copyWith({
    String? zoneId,
    String? code,
    int? capacity,
    int? seats,
    TableStatus? status,
    int? guests,
    String? activeOrderId,
    bool clearOrder = false,
    DateTime? occupiedSince,
    bool clearOccupied = false,
    TableShape? shape,
    double? x,
    double? y,
    String? serverName,
    bool clearServer = false,
    bool? waitAlert,
    double? minSpendMru,
    double? arbounMru,
  }) {
    return DiningTable(
      id: id,
      zoneId: zoneId ?? this.zoneId,
      code: code ?? this.code,
      capacity: seats ?? capacity ?? this.capacity,
      status: status ?? this.status,
      guests: guests ?? this.guests,
      activeOrderId: clearOrder ? null : (activeOrderId ?? this.activeOrderId),
      occupiedSince:
          clearOccupied ? null : (occupiedSince ?? this.occupiedSince),
      shape: shape ?? this.shape,
      x: x ?? this.x,
      y: y ?? this.y,
      serverName: clearServer ? null : (serverName ?? this.serverName),
      waitAlert: waitAlert ?? this.waitAlert,
      minSpendMru: minSpendMru ?? this.minSpendMru,
      arbounMru: arbounMru ?? this.arbounMru,
    );
  }
}

class VipReservation {
  final String id;
  final String customerName;
  final String phone;
  final String zoneId;
  final String tableId;
  final int guests;
  final String timeSlot;
  final double arbounMru;
  final String status; // confirmed | seated | cancelled
  final String? note;

  const VipReservation({
    required this.id,
    required this.customerName,
    required this.phone,
    required this.zoneId,
    required this.tableId,
    required this.guests,
    required this.timeSlot,
    required this.arbounMru,
    this.status = 'confirmed',
    this.note,
  });

  VipReservation copyWith({String? status}) {
    return VipReservation(
      id: id,
      customerName: customerName,
      phone: phone,
      zoneId: zoneId,
      tableId: tableId,
      guests: guests,
      timeSlot: timeSlot,
      arbounMru: arbounMru,
      status: status ?? this.status,
      note: note,
    );
  }
}

class OrderItem {
  final String lineId;
  final MenuItem item;
  final int quantity;
  final String? kitchenNote;
  final bool sentToKitchen;
  final bool isComp;
  final bool isTakeaway;
  final List<SelectedModifier> selectedModifiers;
  final double lineDiscountMru;

  const OrderItem({
    required this.lineId,
    required this.item,
    required this.quantity,
    this.kitchenNote,
    this.sentToKitchen = false,
    this.isComp = false,
    this.isTakeaway = false,
    this.selectedModifiers = const [],
    this.lineDiscountMru = 0,
  });

  double get modifiersTotalMru =>
      selectedModifiers.fold(0.0, (s, m) => s + m.extraPriceMru);

  double get unitPriceWithModifiers => item.priceMru + modifiersTotalMru;

  double get grossLineTotal => unitPriceWithModifiers * quantity;

  double get lineTotal {
    if (isComp) return 0;
    final v = grossLineTotal - lineDiscountMru;
    return v < 0 ? 0 : v;
  }

  OrderItem copyWith({
    int? quantity,
    String? kitchenNote,
    bool? sentToKitchen,
    bool? isComp,
    bool? isTakeaway,
    List<SelectedModifier>? selectedModifiers,
    double? lineDiscountMru,
  }) {
    return OrderItem(
      lineId: lineId,
      item: item,
      quantity: quantity ?? this.quantity,
      kitchenNote: kitchenNote ?? this.kitchenNote,
      sentToKitchen: sentToKitchen ?? this.sentToKitchen,
      isComp: isComp ?? this.isComp,
      isTakeaway: isTakeaway ?? this.isTakeaway,
      selectedModifiers: selectedModifiers ?? this.selectedModifiers,
      lineDiscountMru: lineDiscountMru ?? this.lineDiscountMru,
    );
  }

  Map<String, dynamic> toSyncJson() {
    final modsJson = selectedModifiers.map((m) => m.toJson()).toList();
    return {
      'product_id': item.id,
      'sku': item.sku,
      'name': item.nameFr,
      'qty': quantity,
      'base_price': item.priceMru,
      'modifiers_total_mru': modifiersTotalMru,
      'unit_price': unitPriceWithModifiers,
      'line_discount_mru': lineDiscountMru,
      'line_total': lineTotal,
      'is_comp': isComp,
      'is_takeaway': isTakeaway,
      'kitchen_station': item.kitchenStation,
      if (kitchenNote != null && kitchenNote!.isNotEmpty)
        'kitchen_note': kitchenNote,
      'modifiers': modsJson,
      'modifiers_json': jsonEncode(modsJson),
    };
  }
}

enum PaymentMethod {
  cash,
  bankily,
  masrivi,
  sedad,
  bimbank,
  click,
  otherWallet,
  karni;

  static PaymentMethod fromString(String? raw) {
    final norm = (raw ?? '').trim().toUpperCase();
    if (norm.isEmpty ||
        norm == 'CASH' ||
        norm == 'ESPECES' ||
        norm == 'ESPÈCES' ||
        norm.startsWith('ESPÈCES') ||
        norm.startsWith('ESPECES') ||
        norm.startsWith('CASH')) {
      return PaymentMethod.cash;
    }
    if (norm.contains('KARNI') ||
        norm.contains('CRÉDIT') ||
        norm.contains('CREDIT') ||
        norm.startsWith('COMPTE ') ||
        norm.startsWith('CLIENT ') ||
        norm.startsWith('EMPLOY') ||
        norm.contains('411') ||
        norm.contains('421')) {
      return PaymentMethod.karni;
    }
    if (norm.contains('BANKILY')) return PaymentMethod.bankily;
    if (norm.contains('MASRIVI') || norm.contains('MASRVI')) {
      return PaymentMethod.masrivi;
    }
    if (norm.contains('SEDAD')) return PaymentMethod.sedad;
    if (norm.contains('BIMBANK') ||
        norm.contains('BIM-BANK') ||
        norm.contains('BIM BANK')) {
      return PaymentMethod.bimbank;
    }
    if (norm.contains('CLICK')) return PaymentMethod.click;
    return PaymentMethod.otherWallet;
  }

  /// Parse a Market payment label (single method, custom wallet, or split "Espèces (200) + Bankily (184)")
  /// into exact PaymentEntry records so Treasury, Dashboard, X/Z & Accounting stay 100% consistent.
  static List<PaymentEntry> parseEntries(String? raw, double totalMru) {
    final clean = (raw ?? '').trim();
    if (clean.isEmpty) {
      return [PaymentEntry(method: PaymentMethod.cash, amountMru: totalMru)];
    }
    if (clean.contains(' + ') && clean.contains('(')) {
      final parts = clean.split(' + ');
      final parsed = <PaymentEntry>[];
      final rx = RegExp(r'^(.+?)\s*\(([\d.,]+)\)\s*$');
      for (final p in parts) {
        final m = rx.firstMatch(p.trim());
        if (m != null) {
          final lbl = m.group(1)!.trim();
          final amt =
              double.tryParse(m.group(2)!.replaceAll(',', '.')) ?? 0.0;
          if (amt > 0) {
            final pm = PaymentMethod.fromString(lbl);
            parsed.add(PaymentEntry(
              method: pm,
              amountMru: amt,
              walletLabel: pm == PaymentMethod.otherWallet ? lbl : null,
            ));
          }
        }
      }
      if (parsed.isNotEmpty) return parsed;
    }
    final pm = PaymentMethod.fromString(clean);
    return [
      PaymentEntry(
        method: pm,
        amountMru: totalMru,
        walletLabel: pm == PaymentMethod.otherWallet ? clean : null,
      ),
    ];
  }
}

/// Official catalog of Mauritanian electronic wallets + helpers for custom wallets.
class MauritanianWallets {
  static const List<String> official16 = [
    'Bankily',
    'Masrvi',
    'Sedad',
    'BIM-Bank',
    'BCI-Pay',
    'Click',
    'Amanty',
    'BAMIS Digital',
    'Moov Money',
    'GazaPay',
    'Mattel Money',
    'BaridCash',
    'Rassidy',
    'Chinguitty Mobile',
    'Cashily',
    'Attijari ePAY',
  ];

  static const Map<String, String> arabicNames = {
    'Bankily': 'بنكيلي',
    'Masrvi': 'مصرفي',
    'Masrivi': 'مصرفي',
    'Sedad': 'سداد',
    'BIM-Bank': 'بيم بنك',
    'Bimbank': 'بيم بنك',
    'BCI-Pay': 'بي سي آي باي',
    'Click': 'كليك',
    'Amanty': 'أمانتي',
    'BAMIS Digital': 'باميس ديجيتال',
    'Moov Money': 'موف موني',
    'GazaPay': 'غازا باي',
    'Mattel Money': 'ماتيل موني',
    'BaridCash': 'بريد كاش',
    'Rassidy': 'رصيدي',
    'Chinguitty Mobile': 'شنقيطي موبايل',
    'Cashily': 'كاشيلي',
    'Attijari ePAY': 'التجاري إي باي',
  };

  static String canonicalName(String raw) {
    final clean = raw.trim();
    final low = clean.toLowerCase();
    if (low == 'masrivi' || low == 'masrvi') return 'Masrvi';
    if (low == 'bimbank' || low == 'bim-bank') return 'BIM-Bank';
    for (final w in official16) {
      if (w.toLowerCase() == low) return w;
    }
    return clean;
  }

  static PaymentMethod methodForWallet(String raw) {
    final low = raw.trim().toLowerCase();
    return switch (low) {
      'cash' || 'especes' || 'espèces' => PaymentMethod.cash,
      'bankily' => PaymentMethod.bankily,
      'masrvi' || 'masrivi' => PaymentMethod.masrivi,
      'sedad' => PaymentMethod.sedad,
      'bim-bank' || 'bimbank' => PaymentMethod.bimbank,
      'click' => PaymentMethod.click,
      'karni' => PaymentMethod.karni,
      _ => PaymentMethod.otherWallet,
    };
  }
}

class PaymentEntry {
  final PaymentMethod method;
  final double amountMru;
  final String? reference;
  final String? karniCustomerId;
  final String? walletLabel;

  const PaymentEntry({
    required this.method,
    required this.amountMru,
    this.reference,
    this.karniCustomerId,
    this.walletLabel,
  });

  String get displayLabel {
    if (walletLabel != null && walletLabel!.trim().isNotEmpty) {
      return walletLabel!.trim();
    }
    return switch (method) {
      PaymentMethod.cash => 'Cash',
      PaymentMethod.bankily => 'Bankily',
      PaymentMethod.masrivi => 'Masrvi',
      PaymentMethod.sedad => 'Sedad',
      PaymentMethod.bimbank => 'BIM-Bank',
      PaymentMethod.click => 'Click',
      PaymentMethod.otherWallet => 'Portefeuille',
      PaymentMethod.karni => 'Karni',
    };
  }

  Map<String, dynamic> toJson() => {
        'method': (method == PaymentMethod.otherWallet &&
                walletLabel != null &&
                walletLabel!.trim().isNotEmpty)
            ? walletLabel!.trim()
            : method.name.toUpperCase(),
        if (walletLabel != null && walletLabel!.trim().isNotEmpty)
          'wallet_label': walletLabel!.trim(),
        'amount_mru': amountMru,
        if (reference != null && reference!.isNotEmpty) 'reference': reference,
        if (karniCustomerId != null) 'karni_customer_id': karniCustomerId,
      };
}

class PosOrder {
  final String id;
  final String ticketNumber;
  final String? tableId;
  final String? tableCode;
  final String staffName;
  final String? serverName;
  final String? cashierName;
  final List<OrderItem> items;
  final double discountPercent;
  final double discountAmountFixedMru;
  final double arbounDepositMru;
  final List<PaymentEntry> payments;
  final String status; // open | paid | voided
  final DateTime createdAt;
  final DateTime? paidAt;
  final ServiceMode serviceMode;
  final DeliveryZone? deliveryZone;
  final double deliveryFeeMru;
  final String? customerName;
  final String? customerPhone;
  final String? deliveryAddress;
  final String? deliveryDriverName;
  final String? deliveryDriverPhone;
  final String? privilegeCardCode;
  final String? orderComment;
  final bool isTraining;
  final int? takeawayNumber;

  const PosOrder({
    required this.id,
    required this.ticketNumber,
    this.tableId,
    this.tableCode,
    required this.staffName,
    this.serverName,
    this.cashierName,
    required this.items,
    this.discountPercent = 0,
    this.discountAmountFixedMru = 0,
    this.arbounDepositMru = 0,
    this.payments = const [],
    this.status = 'open',
    required this.createdAt,
    this.paidAt,
    this.serviceMode = ServiceMode.dineIn,
    this.deliveryZone,
    this.deliveryFeeMru = 0,
    this.customerName,
    this.customerPhone,
    this.deliveryAddress,
    this.deliveryDriverName,
    this.deliveryDriverPhone,
    this.privilegeCardCode,
    this.orderComment,
    this.isTraining = false,
    this.takeawayNumber,
  });

  double get subtotal => items.fold(0.0, (s, e) => s + e.lineTotal);
  double get lineDiscountsTotalMru =>
      items.fold(0.0, (s, e) => s + (e.isComp ? 0.0 : e.lineDiscountMru));
  double get discountAmount => discountAmountFixedMru > 0
      ? (discountAmountFixedMru > subtotal ? subtotal : discountAmountFixedMru)
      : subtotal * (discountPercent / 100.0);

  /// Full TTC consumption value before deducting any prior Arboun deposit.
  double get grossTotal {
    if (items.isEmpty) return 0;
    final v = subtotal - discountAmount + deliveryFeeMru;
    return v < 0 ? 0 : v;
  }

  /// Remaining balance due at checkout after Arboun deposit deduction.
  double get netTotal {
    if (items.isEmpty) return 0;
    final v = grossTotal - arbounDepositMru;
    return v < 0 ? 0 : v;
  }

  /// Mauritanian TTC inclusive VAT 16% on full consumption: round(TTC * 16 / 116)
  int get tvaAmountMru => grossTotal <= 0 ? 0 : (grossTotal * 16 / 116).round();

  double get subtotalHtMru => grossTotal - tvaAmountMru;

  double get totalPaid => payments.fold(0.0, (s, p) => s + p.amountMru);
  double get changeDue => totalPaid > netTotal ? totalPaid - netTotal : 0;

  static String? extractGpsMapsUrl(String? rawAddress) {
    final s = (rawAddress ?? '').trim();
    if (s.isEmpty) return null;
    final urlMatch = RegExp(
      r'https?:\/\/(?:www\.)?(?:maps\.google\.com|google\.com\/maps|goo\.gl\/maps|maps\.app\.goo\.gl)\S*',
      caseSensitive: false,
    ).firstMatch(s);
    if (urlMatch != null) return urlMatch.group(0);
    final coordsMatch = RegExp(
      r'(-?\d{1,2}\.\d{3,8})\s*,\s*(-?\d{1,3}\.\d{3,8})',
    ).firstMatch(s);
    if (coordsMatch != null) {
      return 'https://maps.google.com/?q=${coordsMatch.group(1)},${coordsMatch.group(2)}';
    }
    return null;
  }

  /// Direct Google Maps URL if the delivery address contains a GPS link or lat,lng coordinates.
  String? get gpsMapsUrl => extractGpsMapsUrl(deliveryAddress);

  /// Clean landmark/street address with the raw GPS URL stripped out for compact display.
  String get cleanDeliveryAddress {
    final raw = (deliveryAddress ?? '').trim();
    if (raw.isEmpty) return '';
    return raw
        .replaceAll(RegExp(r'\s*·?\s*📍?\s*GPS:\s*https?:\/\/\S+', caseSensitive: false), '')
        .replaceAll(RegExp(r'https?:\/\/(?:www\.)?(?:maps\.google\.com|google\.com\/maps|goo\.gl\/maps|maps\.app\.goo\.gl)\S*', caseSensitive: false), '')
        .trim();
  }

  /// Opens either the exact GPS pin or a Google Maps search for the customer's address/zone in Nouakchott.
  String get googleMapsSearchUrl {
    final exact = gpsMapsUrl;
    if (exact != null && exact.isNotEmpty) return exact;
    final q = [
      if (cleanDeliveryAddress.isNotEmpty) cleanDeliveryAddress,
      if (deliveryZone != null) deliveryZone!.nameFr,
      'Nouakchott',
    ].join(', ');
    return 'https://maps.google.com/?q=${Uri.encodeComponent(q)}';
  }

  /// WhatsApp link to send the full delivery sheet + GPS pin to the delivery driver.
  String get whatsappDriverShareUrl {
    final lines = <String>[
      '🛵 *LIVRAISON · $ticketNumber*',
      if (customerName != null && customerName!.trim().isNotEmpty)
        '👤 Client : ${customerName!.trim()}',
      if (customerPhone != null && customerPhone!.trim().isNotEmpty)
        '📞 Tél : ${customerPhone!.trim()}',
      if (deliveryZone != null) '🏘️ Zone : ${deliveryZone!.nameFr}',
      if (cleanDeliveryAddress.isNotEmpty) '🏠 Repère : $cleanDeliveryAddress',
      '📍 Position GPS : $googleMapsSearchUrl',
      '💰 Total à encaisser : ${netTotal.toStringAsFixed(0)} MRU',
    ];
    return 'https://wa.me/?text=${Uri.encodeComponent(lines.join('\n'))}';
  }

  /// WhatsApp link to send the delivery driver's name & phone directly to the customer.
  String whatsappCustomerDriverNotifyUrl(String restaurantName) {
    final digits = (customerPhone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final phoneTarget = digits.isEmpty
        ? ''
        : (digits.startsWith('222') ? digits : '222$digits');
    final drvName = (deliveryDriverName ?? '').trim().isNotEmpty
        ? deliveryDriverName!.trim()
        : 'Livreur';
    final drvPhone = (deliveryDriverPhone ?? '').trim();
    final msg = [
      '🛵 *Bonjour ${(customerName ?? '').trim().isNotEmpty ? customerName!.trim() : 'Cher client'} !*',
      'Votre commande *$ticketNumber* chez *$restaurantName* est prête / en route.',
      '🏍️ *Livreur :* $drvName',
      if (drvPhone.isNotEmpty) '📞 *Téléphone livreur :* $drvPhone',
      '💰 *Montant :* ${netTotal.toStringAsFixed(0)} MRU',
      'Merci de votre confiance !',
    ].join('\n');
    return 'https://wa.me/$phoneTarget?text=${Uri.encodeComponent(msg)}';
  }

  PosOrder copyWith({
    String? ticketNumber,
    String? tableId,
    bool clearTable = false,
    String? tableCode,
    String? serverName,
    String? cashierName,
    List<OrderItem>? items,
    double? discountPercent,
    double? discountAmountFixedMru,
    double? arbounDepositMru,
    List<PaymentEntry>? payments,
    String? status,
    DateTime? paidAt,
    ServiceMode? serviceMode,
    DeliveryZone? deliveryZone,
    bool clearDeliveryZone = false,
    double? deliveryFeeMru,
    String? customerName,
    String? customerPhone,
    String? deliveryAddress,
    String? deliveryDriverName,
    String? deliveryDriverPhone,
    bool clearDeliveryDriver = false,
    String? privilegeCardCode,
    bool clearPrivilegeCard = false,
    String? orderComment,
    bool clearOrderComment = false,
    bool? isTraining,
    int? takeawayNumber,
  }) {
    return PosOrder(
      id: id,
      ticketNumber: ticketNumber ?? this.ticketNumber,
      tableId: clearTable ? null : (tableId ?? this.tableId),
      tableCode: clearTable ? null : (tableCode ?? this.tableCode),
      staffName: staffName,
      serverName: serverName ?? this.serverName,
      cashierName: cashierName ?? this.cashierName,
      items: items ?? this.items,
      discountPercent: discountPercent ?? this.discountPercent,
      discountAmountFixedMru:
          discountAmountFixedMru ?? this.discountAmountFixedMru,
      arbounDepositMru: arbounDepositMru ?? this.arbounDepositMru,
      payments: payments ?? this.payments,
      status: status ?? this.status,
      createdAt: createdAt,
      paidAt: paidAt ?? this.paidAt,
      serviceMode: serviceMode ?? this.serviceMode,
      deliveryZone:
          clearDeliveryZone ? null : (deliveryZone ?? this.deliveryZone),
      deliveryFeeMru: deliveryFeeMru ?? this.deliveryFeeMru,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      deliveryAddress: deliveryAddress ?? this.deliveryAddress,
      deliveryDriverName: clearDeliveryDriver
          ? null
          : (deliveryDriverName ?? this.deliveryDriverName),
      deliveryDriverPhone: clearDeliveryDriver
          ? null
          : (deliveryDriverPhone ?? this.deliveryDriverPhone),
      privilegeCardCode: clearPrivilegeCard
          ? null
          : (privilegeCardCode ?? this.privilegeCardCode),
      orderComment:
          clearOrderComment ? null : (orderComment ?? this.orderComment),
      isTraining: isTraining ?? this.isTraining,
      takeawayNumber: takeawayNumber ?? this.takeawayNumber,
    );
  }

  Map<String, dynamic> toSyncJson() {
    final paymentsList = payments.map((p) => p.toJson()).toList();
    final effectiveStaff = cashierName ?? serverName ?? staffName;
    return {
      'id': id,
      'ticket_number': ticketNumber,
      'table_code': tableCode ?? 'COMPTOIR',
      'staff_name': effectiveStaff,
      if (cashierName != null && cashierName!.isNotEmpty)
        'cashier_name': cashierName,
      if (serverName != null && serverName!.isNotEmpty)
        'server_name': serverName,
      'service_mode': serviceMode.apiValue,
      'channel': serviceMode.apiValue,
      if (deliveryZone != null) 'delivery_zone': deliveryZone!.nameFr,
      if (deliveryZone != null) 'delivery_zone_id': deliveryZone!.id,
      'delivery_fee_mru': deliveryFeeMru,
      if (customerName != null) 'customer_name': customerName,
      if (customerPhone != null) 'customer_phone': customerPhone,
      if (deliveryAddress != null) 'delivery_address': deliveryAddress,
      if (deliveryDriverName != null && deliveryDriverName!.isNotEmpty)
        'delivery_driver': deliveryDriverName,
      if (deliveryDriverPhone != null && deliveryDriverPhone!.isNotEmpty)
        'delivery_driver_phone': deliveryDriverPhone,
      if (privilegeCardCode != null && privilegeCardCode!.isNotEmpty)
        'privilege_card_code': privilegeCardCode,
      if (orderComment != null && orderComment!.trim().isNotEmpty)
        'notes': orderComment!.trim(),
      if (takeawayNumber != null) 'takeaway_number': takeawayNumber,
      'is_training': isTraining,
      'subtotal_mru': subtotal,
      'subtotal_ht_mru': subtotalHtMru,
      'tva_mru': tvaAmountMru,
      'discount_percent': discountPercent,
      'discount_fixed_mru': discountAmountFixedMru,
      'discount_mru': discountAmount,
      'arboun_mru': arbounDepositMru,
      'total_mru': netTotal,
      'status': status,
      'created_at': createdAt.toIso8601String(),
      'paid_at': paidAt?.toIso8601String(),
      'items': items.map((i) => i.toSyncJson()).toList(),
      'payments': paymentsList,
      'payments_json': paymentsList,
    };
  }
}

class PrivilegeCardCustomer {
  final String id;
  final String cardCode;
  final String name;
  final String phone;
  final String tier; // Or | Platine | Privilège
  final double discountPercent;
  final int points;
  final double totalSpentMru;
  final bool isActive;

  const PrivilegeCardCustomer({
    required this.id,
    required this.cardCode,
    required this.name,
    required this.phone,
    this.tier = 'Or',
    this.discountPercent = 10.0,
    this.points = 0,
    this.totalSpentMru = 0.0,
    this.isActive = true,
  });

  PrivilegeCardCustomer copyWith({
    String? cardCode,
    String? name,
    String? phone,
    String? tier,
    double? discountPercent,
    int? points,
    double? totalSpentMru,
    bool? isActive,
  }) {
    return PrivilegeCardCustomer(
      id: id,
      cardCode: cardCode ?? this.cardCode,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      tier: tier ?? this.tier,
      discountPercent: discountPercent ?? this.discountPercent,
      points: points ?? this.points,
      totalSpentMru: totalSpentMru ?? this.totalSpentMru,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'cardCode': cardCode,
        'name': name,
        'phone': phone,
        'tier': tier,
        'discountPercent': discountPercent,
        'points': points,
        'totalSpentMru': totalSpentMru,
        'isActive': isActive,
      };

  factory PrivilegeCardCustomer.fromJson(Map<String, dynamic> m) =>
      PrivilegeCardCustomer(
        id: '${m['id'] ?? 'VIP-${DateTime.now().millisecondsSinceEpoch}'}',
        cardCode: '${m['cardCode'] ?? 'VIP-1001'}',
        name: '${m['name'] ?? ''}',
        phone: '${m['phone'] ?? ''}',
        tier: '${m['tier'] ?? 'Or'}',
        discountPercent: ((m['discountPercent'] ?? 10) as num).toDouble(),
        points: ((m['points'] ?? 0) as num).toInt(),
        totalSpentMru: ((m['totalSpentMru'] ?? 0) as num).toDouble(),
        isActive: m['isActive'] != false,
      );
}

class KarniCustomer {
  final String id;
  final String accountRef; // Compte comptable Client (Plan Comptable : 411001, 411002...)
  final String name;
  final String phone;
  final String cardCode;
  final String accountType; // 'POSTPAID' (Crédit / Karni) | 'PREPAID' (Carte Prépayée)
  final double prepaidBalanceMru;
  final int paymentTermDays; // Délai d'échéance paramétrable (ex: 30, 60 jours)
  final double creditLimitMru;
  final double balanceDueMru;
  final DateTime lastActivity;
  final String? linkedEmployeeId;
  final String? linkedSupplierId;

  const KarniCustomer({
    required this.id,
    this.accountRef = '',
    required this.name,
    required this.phone,
    this.cardCode = '',
    this.accountType = 'POSTPAID',
    this.prepaidBalanceMru = 0.0,
    this.paymentTermDays = 30,
    required this.creditLimitMru,
    required this.balanceDueMru,
    required this.lastActivity,
    this.linkedEmployeeId,
    this.linkedSupplierId,
  });

  bool get isPrepaid => accountType.toUpperCase() == 'PREPAID';

  /// Solde signé unifié du compte client :
  /// > 0 : Avance / Avoir disponible (+10 000 MRU)
  /// < 0 : Dette / Reste à payer par le client (-1 060 MRU)
  /// == 0 : Compte soldé (0 MRU)
  double get netSignedBalanceMru => prepaidBalanceMru - balanceDueMru;

  String get formattedSignedBalance {
    final net = netSignedBalanceMru;
    if (net > 0.01) return '+${net.toStringAsFixed(0)} MRU';
    if (net < -0.01) return '${net.toStringAsFixed(0)} MRU';
    return '0 MRU';
  }

  KarniCustomer copyWith({
    String? accountRef,
    double? balanceDueMru,
    DateTime? lastActivity,
    String? cardCode,
    String? accountType,
    double? prepaidBalanceMru,
    int? paymentTermDays,
    double? creditLimitMru,
    String? linkedEmployeeId,
    bool clearLinkedEmployee = false,
    String? linkedSupplierId,
    bool clearLinkedSupplier = false,
  }) {
    return KarniCustomer(
      id: id,
      accountRef: accountRef ?? this.accountRef,
      name: name,
      phone: phone,
      cardCode: cardCode ?? this.cardCode,
      accountType: accountType ?? this.accountType,
      prepaidBalanceMru: prepaidBalanceMru ?? this.prepaidBalanceMru,
      paymentTermDays: paymentTermDays ?? this.paymentTermDays,
      creditLimitMru: creditLimitMru ?? this.creditLimitMru,
      balanceDueMru: balanceDueMru ?? this.balanceDueMru,
      lastActivity: lastActivity ?? this.lastActivity,
      linkedEmployeeId: clearLinkedEmployee
          ? null
          : (linkedEmployeeId ?? this.linkedEmployeeId),
      linkedSupplierId: clearLinkedSupplier
          ? null
          : (linkedSupplierId ?? this.linkedSupplierId),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'accountRef': accountRef,
        'name': name,
        'phone': phone,
        'cardCode': cardCode,
        'accountType': accountType,
        'prepaidBalanceMru': prepaidBalanceMru,
        'paymentTermDays': paymentTermDays,
        'creditLimitMru': creditLimitMru,
        'balanceDueMru': balanceDueMru,
        'lastActivity': lastActivity.toIso8601String(),
        if (linkedEmployeeId != null) 'linkedEmployeeId': linkedEmployeeId,
        if (linkedSupplierId != null) 'linkedSupplierId': linkedSupplierId,
      };

  factory KarniCustomer.fromJson(Map<String, dynamic> j) => KarniCustomer(
        id: '${j['id'] ?? 'karni-${DateTime.now().millisecondsSinceEpoch}'}',
        accountRef: '${j['accountRef'] ?? j['account_ref'] ?? ''}',
        name: '${j['name'] ?? j['customer_name'] ?? ''}',
        phone: '${j['phone'] ?? j['phone_whatsapp'] ?? ''}',
        cardCode: '${j['cardCode'] ?? j['card_code'] ?? ''}',
        accountType: '${j['accountType'] ?? j['account_type'] ?? 'POSTPAID'}',
        prepaidBalanceMru:
            ((j['prepaidBalanceMru'] ?? j['prepaid_balance_mru']) as num?)
                    ?.toDouble() ??
                0.0,
        paymentTermDays:
            ((j['paymentTermDays'] ?? j['payment_term_days']) as num?)
                    ?.toInt() ??
                30,
        creditLimitMru:
            ((j['creditLimitMru'] ?? j['credit_limit_mru']) as num?)
                    ?.toDouble() ??
                50000.0,
        balanceDueMru:
            ((j['balanceDueMru'] ?? j['current_debt_mru']) as num?)
                    ?.toDouble() ??
                0.0,
        lastActivity: DateTime.tryParse(
                '${j['lastActivity'] ?? j['updated_at'] ?? j['created_at'] ?? ''}') ??
            DateTime.now(),
        linkedEmployeeId: j['linkedEmployeeId']?.toString(),
        linkedSupplierId: j['linkedSupplierId']?.toString(),
      );
}

class ThirdPartySettlement {
  final String id;
  final String tierType; // 'CLIENT_411' | 'SUPPLIER_401'
  final String tierRef; // ex: '411001' | '401001'
  final String tierName;
  final double amountMru;
  final String paymentMethod; // Espèces | Bankily | Masrivi | Sedad | Banque | Chèque
  final String source; // 'CAISSE' | 'BACKOFFICE'
  final String staffName;
  final String note;
  final DateTime createdAt;

  const ThirdPartySettlement({
    required this.id,
    required this.tierType,
    required this.tierRef,
    required this.tierName,
    required this.amountMru,
    required this.paymentMethod,
    required this.source,
    required this.staffName,
    this.note = '',
    required this.createdAt,
  });

  bool get isCash {
    final low = paymentMethod.trim().toLowerCase();
    if (low.contains('comp') || low.contains('cashback')) return false;
    return low.contains('cash') ||
        low.contains('esp') ||
        low.contains('tiroir');
  }
  bool get isFromCaisse => source.toUpperCase() == 'CAISSE';

  Map<String, dynamic> toJson() => {
        'id': id,
        'tierType': tierType,
        'tierRef': tierRef,
        'tierName': tierName,
        'amountMru': amountMru,
        'paymentMethod': paymentMethod,
        'source': source,
        'staffName': staffName,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
      };

  factory ThirdPartySettlement.fromJson(Map<String, dynamic> j) =>
      ThirdPartySettlement(
        id: '${j['id'] ?? ''}',
        tierType: '${j['tierType'] ?? 'CLIENT_411'}',
        tierRef: '${j['tierRef'] ?? ''}',
        tierName: '${j['tierName'] ?? ''}',
        amountMru: (j['amountMru'] as num?)?.toDouble() ?? 0.0,
        paymentMethod: '${j['paymentMethod'] ?? 'Espèces'}',
        source: '${j['source'] ?? 'CAISSE'}',
        staffName: '${j['staffName'] ?? 'Staff'}',
        note: '${j['note'] ?? ''}',
        createdAt:
            DateTime.tryParse('${j['createdAt'] ?? ''}') ?? DateTime.now(),
      );
}

class ReturnRemakeCompRecord {
  final String id;
  final String type; // remake | return | comp
  final String orderTicket;
  final String itemName;
  final int quantity;
  final double amountMru;
  final String reason;
  final String staffName;
  final String? approvedBy;
  final DateTime createdAt;

  const ReturnRemakeCompRecord({
    required this.id,
    required this.type,
    required this.orderTicket,
    required this.itemName,
    required this.quantity,
    required this.amountMru,
    required this.reason,
    required this.staffName,
    this.approvedBy,
    required this.createdAt,
  });
}

class CashClosingZ {
  final String id;
  final DateTime closedAt;
  final String cashierName;
  final double countedCashMru;
  final double expectedCashMru;
  final double? salesCashMru;
  final double clientCashInMru;
  final double supplierCashOutMru;
  final double countedBankilyMru;
  final double expectedBankilyMru;
  final double countedMasriviMru;
  final double expectedMasriviMru;
  final double countedSedadMru;
  final double expectedSedadMru;
  final double countedBimbankMru;
  final double expectedBimbankMru;
  final double countedClickMru;
  final double expectedClickMru;
  final Map<String, double> otherWalletsCounted;
  final Map<String, double> otherWalletsExpected;
  final double karniIssuedMru;
  final int ordersCount;
  final int remakesCount;
  /// Copie conforme immuable du ticket 80mm généré au moment exact de la clôture Z.
  final String frozenReceipt80mm;

  const CashClosingZ({
    required this.id,
    required this.closedAt,
    required this.cashierName,
    required this.countedCashMru,
    required this.expectedCashMru,
    this.salesCashMru,
    this.clientCashInMru = 0,
    this.supplierCashOutMru = 0,
    required this.countedBankilyMru,
    required this.expectedBankilyMru,
    required this.countedMasriviMru,
    required this.expectedMasriviMru,
    required this.countedSedadMru,
    required this.expectedSedadMru,
    this.countedBimbankMru = 0,
    this.expectedBimbankMru = 0,
    this.countedClickMru = 0,
    this.expectedClickMru = 0,
    this.otherWalletsCounted = const {},
    this.otherWalletsExpected = const {},
    required this.karniIssuedMru,
    required this.ordersCount,
    required this.remakesCount,
    this.frozenReceipt80mm = '',
  });

  double get effectiveSalesCashMru => salesCashMru ?? expectedCashMru;

  double get cashVarianceMru => countedCashMru - expectedCashMru;

  double get expectedOtherWalletsMru =>
      otherWalletsExpected.values.fold(0.0, (s, v) => s + v);

  double get countedOtherWalletsMru =>
      otherWalletsCounted.values.fold(0.0, (s, v) => s + v);

  /// Chiffre d'Affaires Ventes (hors règlements tiers 411/401 !)
  double get totalExpectedMru =>
      effectiveSalesCashMru +
      expectedBankilyMru +
      expectedMasriviMru +
      expectedSedadMru +
      expectedBimbankMru +
      expectedClickMru +
      expectedOtherWalletsMru +
      karniIssuedMru;

  Map<String, dynamic> toSyncJson() => {
        'id': id,
        'closed_at': closedAt.toIso8601String(),
        'cashier_name': cashierName,
        'counted_cash_mru': countedCashMru,
        'expected_cash_mru': expectedCashMru,
        'cash_variance_mru': cashVarianceMru,
        'counted_bankily_mru': countedBankilyMru,
        'expected_bankily_mru': expectedBankilyMru,
        'counted_masrivi_mru': countedMasriviMru,
        'expected_masrivi_mru': expectedMasriviMru,
        'counted_sedad_mru': countedSedadMru,
        'expected_sedad_mru': expectedSedadMru,
        'counted_bimbank_mru': countedBimbankMru,
        'expected_bimbank_mru': expectedBimbankMru,
        'counted_click_mru': countedClickMru,
        'expected_click_mru': expectedClickMru,
        'counted_other_wallets_mru': countedOtherWalletsMru,
        'expected_other_wallets_mru': expectedOtherWalletsMru,
        if (otherWalletsCounted.isNotEmpty)
          'other_wallets_counted': otherWalletsCounted,
        if (otherWalletsExpected.isNotEmpty)
          'other_wallets_expected': otherWalletsExpected,
        'karni_issued_mru': karniIssuedMru,
        'total_expected_mru': totalExpectedMru,
        'orders_count': ordersCount,
        'remakes_count': remakesCount,
        if (frozenReceipt80mm.isNotEmpty)
          'frozen_receipt_80mm': frozenReceipt80mm,
      };
}

class SyncQueueItem {
  final String id;
  final String entityType; // order | closing_z | karni | remake | reservation | stock_86 | kds_ready
  final String summary;
  final Map<String, dynamic> payload;
  final String status; // pending | synced | error
  final DateTime createdAt;
  final DateTime? syncedAt;

  const SyncQueueItem({
    required this.id,
    required this.entityType,
    required this.summary,
    required this.payload,
    this.status = 'pending',
    required this.createdAt,
    this.syncedAt,
  });

  SyncQueueItem copyWith({String? status, DateTime? syncedAt, String? summary}) {
    return SyncQueueItem(
      id: id,
      entityType: entityType,
      summary: summary ?? this.summary,
      payload: payload,
      status: status ?? this.status,
      createdAt: createdAt,
      syncedAt: syncedAt ?? this.syncedAt,
    );
  }
}

class OfflineLicenseInfo {
  final String tenantName;
  final String code12;
  final DateTime expiresAt;
  final bool ed25519Verified;

  const OfflineLicenseInfo({
    required this.tenantName,
    required this.code12,
    required this.expiresAt,
    required this.ed25519Verified,
  });

  int get daysRemaining {
    final diff = expiresAt.difference(DateTime.now()).inDays;
    return diff < 0 ? 0 : diff;
  }
}

enum KdsStationFilter {
  all,
  grill,
  kitchen,
  bar,
  poulet,
  pizza,
  snack,
  traditional;

  bool matchesStation(String station) {
    if (this == KdsStationFilter.all) return true;
    return station.trim().toUpperCase() == name.toUpperCase();
  }
}

enum KdsUrgency { green, orange, red }

class KdsTicketItem {
  final String lineId;
  final String productId;
  final String sku;
  final String nameFr;
  final String nameAr;
  final String nameEn;
  final int quantity;
  final String kitchenStation;
  final List<SelectedModifier> selectedModifiers;
  final String? kitchenNote;
  final bool ready;

  const KdsTicketItem({
    required this.lineId,
    required this.productId,
    required this.sku,
    required this.nameFr,
    required this.nameAr,
    required this.nameEn,
    required this.quantity,
    required this.kitchenStation,
    this.selectedModifiers = const [],
    this.kitchenNote,
    this.ready = false,
  });

  String label(String lang) =>
      lang == 'ar' ? nameAr : (lang == 'en' ? nameEn : nameFr);

  KdsTicketItem copyWith({bool? ready}) {
    return KdsTicketItem(
      lineId: lineId,
      productId: productId,
      sku: sku,
      nameFr: nameFr,
      nameAr: nameAr,
      nameEn: nameEn,
      quantity: quantity,
      kitchenStation: kitchenStation,
      selectedModifiers: selectedModifiers,
      kitchenNote: kitchenNote,
      ready: ready ?? this.ready,
    );
  }
}

class KdsTicket {
  final String id;
  final String orderId;
  final String orderCode;
  final String tableOrTargetLabel;
  final String? tableCode;
  final ServiceMode serviceMode;
  final String? deliveryZoneName;
  final int? takeawayNumber;
  final String staffName;
  final String? orderComment;
  final bool isTraining;
  final DateTime sentAt;
  final DateTime? readyAt;
  final List<KdsTicketItem> items;
  final String status; // preparing | ready

  KdsTicket({
    required this.id,
    this.orderId = '',
    String? orderCode,
    String? ticketNumber,
    String? tableOrTargetLabel,
    this.tableCode,
    this.serviceMode = ServiceMode.dineIn,
    this.deliveryZoneName,
    this.takeawayNumber,
    this.staffName = '',
    this.orderComment,
    this.isTraining = false,
    DateTime? sentAt,
    DateTime? createdAt,
    this.readyAt,
    required this.items,
    this.status = 'preparing',
  })  : orderCode = orderCode ?? ticketNumber ?? id,
        tableOrTargetLabel = tableOrTargetLabel ??
            tableCode ??
            (serviceMode == ServiceMode.takeaway
                ? 'Emporter${takeawayNumber != null ? ' N°$takeawayNumber' : ''}'
                : (serviceMode == ServiceMode.delivery
                    ? 'Livraison${deliveryZoneName != null ? ' · $deliveryZoneName' : ''}'
                    : 'Comptoir')),
        sentAt = sentAt ?? createdAt ?? DateTime.now();

  String get ticketNumber => orderCode;
  DateTime get createdAt => sentAt;

  Duration elapsed({DateTime? now}) {
    final diff = (now ?? DateTime.now()).difference(sentAt);
    return diff.isNegative ? Duration.zero : diff;
  }

  int elapsedMinutes({DateTime? now}) => elapsed(now: now).inMinutes;

  KdsUrgency urgency({DateTime? now}) {
    final secs = elapsed(now: now).inSeconds;
    if (secs < 600) return KdsUrgency.green;
    if (secs <= 1200) return KdsUrgency.orange;
    return KdsUrgency.red;
  }

  String formattedElapsed({DateTime? now}) {
    final d = elapsed(now: now);
    final mins = d.inMinutes.toString().padLeft(2, '0');
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  bool hasPendingForStation(KdsStationFilter filter) {
    if (status == 'ready' || status == 'picked_up') return false;
    if (filter == KdsStationFilter.all) {
      return items.any((i) => !i.ready);
    }
    return items.any((i) => !i.ready && filter.matchesStation(i.kitchenStation));
  }

  List<KdsTicketItem> itemsForFilter(KdsStationFilter filter) {
    if (filter == KdsStationFilter.all) return items;
    return items
        .where((i) => filter.matchesStation(i.kitchenStation))
        .toList(growable: false);
  }

  KdsTicket copyWith({
    List<KdsTicketItem>? items,
    String? status,
    DateTime? readyAt,
  }) {
    return KdsTicket(
      id: id,
      orderId: orderId,
      orderCode: orderCode,
      tableOrTargetLabel: tableOrTargetLabel,
      tableCode: tableCode,
      serviceMode: serviceMode,
      deliveryZoneName: deliveryZoneName,
      takeawayNumber: takeawayNumber,
      staffName: staffName,
      orderComment: orderComment,
      isTraining: isTraining,
      sentAt: sentAt,
      readyAt: readyAt ?? this.readyAt,
      items: items ?? this.items,
      status: status ?? this.status,
    );
  }
}

class Ingredient {
  final String id;
  final String sku;
  final String barcode;
  final String nameFr;
  final String nameAr;
  final String nameEn;
  final String unit;
  final double pmpCostMru;
  final double currentStock;
  final double minStock;

  const Ingredient({
    required this.id,
    required this.sku,
    this.barcode = '',
    required this.nameFr,
    required this.nameAr,
    this.nameEn = '',
    required this.unit,
    required this.pmpCostMru,
    required this.currentStock,
    required this.minStock,
  });

  bool get isLowStock => currentStock <= minStock;

  String label(String lang) {
    if (lang == 'ar' && nameAr.isNotEmpty) return nameAr;
    if (lang == 'en' && nameEn.isNotEmpty) return nameEn;
    return nameFr;
  }

  Ingredient copyWith({
    String? barcode,
    double? currentStock,
    double? minStock,
    double? pmpCostMru,
  }) {
    return Ingredient(
      id: id,
      sku: sku,
      barcode: barcode ?? this.barcode,
      nameFr: nameFr,
      nameAr: nameAr,
      nameEn: nameEn,
      unit: unit,
      pmpCostMru: pmpCostMru ?? this.pmpCostMru,
      currentStock: currentStock ?? this.currentStock,
      minStock: minStock ?? this.minStock,
    );
  }

  factory Ingredient.fromJson(Map<String, dynamic> json) {
    final nameFr = '${json['nameFr'] ?? json['name_fr'] ?? ''}';
    return Ingredient(
      id: '${json['id'] ?? json['sku'] ?? ''}',
      sku: '${json['sku'] ?? ''}',
      barcode: '${json['barcode'] ?? ''}',
      nameFr: nameFr,
      nameAr: '${json['nameAr'] ?? json['name_ar'] ?? nameFr}',
      nameEn: '${json['nameEn'] ?? json['name_en'] ?? nameFr}',
      unit: '${json['unit'] ?? 'unit'}',
      pmpCostMru:
          ((json['pmpCostMru'] ?? json['pmp_cost_mru'] ?? 0) as num).toDouble(),
      currentStock:
          ((json['currentStock'] ?? json['current_stock'] ?? 0) as num)
              .toDouble(),
      minStock:
          ((json['minStock'] ?? json['min_stock'] ?? 0) as num).toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sku': sku,
        if (barcode.isNotEmpty) 'barcode': barcode,
        'nameFr': nameFr,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'unit': unit,
        'pmpCostMru': pmpCostMru,
        'currentStock': currentStock,
        'minStock': minStock,
      };
}

class RecipeBomLine {
  final String id;
  final String productId;
  final String productSku;
  final String ingredientId;
  final String ingredientSku;
  final double qtyPerUnit;
  final String conditionChannel; // ALL | TAKEAWAY_DELIVERY
  final String modifierKey;

  const RecipeBomLine({
    required this.id,
    this.productId = '',
    this.productSku = '',
    this.ingredientId = '',
    this.ingredientSku = '',
    required this.qtyPerUnit,
    this.conditionChannel = 'ALL',
    this.modifierKey = '',
  });

  factory RecipeBomLine.fromJson(Map<String, dynamic> json) {
    return RecipeBomLine(
      id: '${json['id'] ?? ''}',
      productId: '${json['productId'] ?? json['product_id'] ?? ''}',
      productSku: '${json['productSku'] ?? json['product_sku'] ?? ''}',
      ingredientId: '${json['ingredientId'] ?? json['ingredient_id'] ?? ''}',
      ingredientSku:
          '${json['ingredientSku'] ?? json['ingredient_sku'] ?? ''}',
      qtyPerUnit:
          ((json['qtyPerUnit'] ?? json['qty_per_unit'] ?? 0) as num).toDouble(),
      conditionChannel:
          '${json['conditionChannel'] ?? json['condition_channel'] ?? 'ALL'}'
              .toUpperCase(),
      modifierKey: '${json['modifierKey'] ?? json['modifier_key'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'productId': productId,
        'productSku': productSku,
        'ingredientId': ingredientId,
        'ingredientSku': ingredientSku,
        'qtyPerUnit': qtyPerUnit,
        'conditionChannel': conditionChannel,
        'modifierKey': modifierKey,
      };
}

class TreasuryMovement {
  final String id;
  final String type; // 'TRANSFER_580' | 'ADJUSTMENT' | 'INVESTIGATION'
  final String fromAccount; // ex: 'Bankily' | 'Caisse Centrale' | 'Cash (Tiroir POS)'
  final String toAccount; // Pour TRANSFER_580
  final double amountMru;
  final double theoreticalMru;
  final double countedMru;
  final String status; // 'VALIDATED' | 'OPEN_INVESTIGATION' | 'RESOLVED'
  final String reason;
  final String staffName;
  final DateTime createdAt;

  const TreasuryMovement({
    required this.id,
    required this.type,
    required this.fromAccount,
    this.toAccount = '',
    required this.amountMru,
    this.theoreticalMru = 0.0,
    this.countedMru = 0.0,
    this.status = 'VALIDATED',
    this.reason = '',
    required this.staffName,
    required this.createdAt,
  });

  double get varianceMru => countedMru - theoreticalMru;

  TreasuryMovement copyWith({
    String? status,
    String? reason,
    String? type,
    double? amountMru,
  }) {
    return TreasuryMovement(
      id: id,
      type: type ?? this.type,
      fromAccount: fromAccount,
      toAccount: toAccount,
      amountMru: amountMru ?? this.amountMru,
      theoreticalMru: theoreticalMru,
      countedMru: countedMru,
      status: status ?? this.status,
      reason: reason ?? this.reason,
      staffName: staffName,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'fromAccount': fromAccount,
        'toAccount': toAccount,
        'amountMru': amountMru,
        'theoreticalMru': theoreticalMru,
        'countedMru': countedMru,
        'status': status,
        'reason': reason,
        'staffName': staffName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory TreasuryMovement.fromJson(Map<String, dynamic> j) =>
      TreasuryMovement(
        id: '${j['id'] ?? ''}',
        type: '${j['type'] ?? 'TRANSFER_580'}',
        fromAccount: '${j['fromAccount'] ?? 'Cash (Tiroir POS)'}',
        toAccount: '${j['toAccount'] ?? ''}',
        amountMru: ((j['amountMru'] ?? 0) as num).toDouble(),
        theoreticalMru: ((j['theoreticalMru'] ?? 0) as num).toDouble(),
        countedMru: ((j['countedMru'] ?? 0) as num).toDouble(),
        status: '${j['status'] ?? 'VALIDATED'}',
        reason: '${j['reason'] ?? ''}',
        staffName: '${j['staffName'] ?? 'Gérant'}',
        createdAt:
            DateTime.tryParse('${j['createdAt'] ?? ''}') ?? DateTime.now(),
      );
}

class PayrollEmployee {
  final String id;
  final String accountRef; // ex: '421001'
  final String name;
  final String roleLabel;
  final String phone;
  final double baseSalaryMru;
  final double monthlyBonusMru;
  final double monthlyDeductionMru;
  final double currentMonthAdvancesMru;
  final double activeLoanBalanceMru;
  final double monthlyLoanInstallmentMru;
  final List<Map<String, dynamic>> parallelLoans;
  final String lastPaidMonth; // ex: '2026-12'
  final double privilegeDiscountPercent; // ex: 10.0, 20.0 (% remise staff auto en caisse)
  final bool enforceSalaryCap; // true = bloquer tout dépassement de salaire (désactivable pour gérant/direction)

  const PayrollEmployee({
    required this.id,
    this.accountRef = '',
    required this.name,
    this.roleLabel = 'Employé',
    this.phone = '',
    required this.baseSalaryMru,
    this.monthlyBonusMru = 0.0,
    this.monthlyDeductionMru = 0.0,
    this.currentMonthAdvancesMru = 0.0,
    this.activeLoanBalanceMru = 0.0,
    this.monthlyLoanInstallmentMru = 0.0,
    this.parallelLoans = const [],
    this.lastPaidMonth = '',
    this.privilegeDiscountPercent = 0.0,
    this.enforceSalaryCap = true,
  });

  double get parallelMonthlyInstallmentSum => parallelLoans.fold<double>(
        0.0,
        (sum, l) {
          final rem = ((l['remainingMru'] ?? 0) as num).toDouble();
          final inst = ((l['installmentMru'] ?? 0) as num).toDouble();
          final isDeferred = l['deferred'] == true;
          if (rem <= 0) return sum;
          if (isDeferred && activeLoanBalanceMru > 0.01) return sum;
          return sum + (inst < rem ? inst : rem);
        },
      );

  double get parallelLoansRemainingSum => parallelLoans.fold<double>(
      0.0, (sum, l) => sum + ((l['remainingMru'] ?? 0) as num).toDouble());

  double get effectiveMonthlyLoanInstallmentMru {
    final mainInst = activeLoanBalanceMru <= 0
        ? 0.0
        : (monthlyLoanInstallmentMru < activeLoanBalanceMru
            ? monthlyLoanInstallmentMru
            : activeLoanBalanceMru);
    return mainInst + parallelMonthlyInstallmentSum;
  }

  double get totalOutstandingLoansMru =>
      activeLoanBalanceMru + parallelLoansRemainingSum;

  double get remainingLoanAfterMonthlyPayMru =>
      (totalOutstandingLoansMru - effectiveMonthlyLoanInstallmentMru)
          .clamp(0.0, double.infinity);

  double get remainingMonthlyAvailableMru =>
      baseSalaryMru +
      monthlyBonusMru -
      monthlyDeductionMru -
      currentMonthAdvancesMru -
      effectiveMonthlyLoanInstallmentMru;

  PayrollEmployee copyWith({
    String? accountRef,
    String? name,
    String? roleLabel,
    String? phone,
    double? baseSalaryMru,
    double? monthlyBonusMru,
    double? monthlyDeductionMru,
    double? currentMonthAdvancesMru,
    double? activeLoanBalanceMru,
    double? monthlyLoanInstallmentMru,
    List<Map<String, dynamic>>? parallelLoans,
    String? lastPaidMonth,
    double? privilegeDiscountPercent,
    bool? enforceSalaryCap,
  }) {
    return PayrollEmployee(
      id: id,
      accountRef: accountRef ?? this.accountRef,
      name: name ?? this.name,
      roleLabel: roleLabel ?? this.roleLabel,
      phone: phone ?? this.phone,
      baseSalaryMru: baseSalaryMru ?? this.baseSalaryMru,
      monthlyBonusMru: monthlyBonusMru ?? this.monthlyBonusMru,
      monthlyDeductionMru: monthlyDeductionMru ?? this.monthlyDeductionMru,
      currentMonthAdvancesMru:
          currentMonthAdvancesMru ?? this.currentMonthAdvancesMru,
      activeLoanBalanceMru: activeLoanBalanceMru ?? this.activeLoanBalanceMru,
      monthlyLoanInstallmentMru:
          monthlyLoanInstallmentMru ?? this.monthlyLoanInstallmentMru,
      parallelLoans: parallelLoans ?? this.parallelLoans,
      lastPaidMonth: lastPaidMonth ?? this.lastPaidMonth,
      privilegeDiscountPercent:
          privilegeDiscountPercent ?? this.privilegeDiscountPercent,
      enforceSalaryCap: enforceSalaryCap ?? this.enforceSalaryCap,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'accountRef': accountRef,
        'name': name,
        'roleLabel': roleLabel,
        'phone': phone,
        'baseSalaryMru': baseSalaryMru,
        'monthlyBonusMru': monthlyBonusMru,
        'monthlyDeductionMru': monthlyDeductionMru,
        'currentMonthAdvancesMru': currentMonthAdvancesMru,
        'activeLoanBalanceMru': activeLoanBalanceMru,
        'monthlyLoanInstallmentMru': monthlyLoanInstallmentMru,
        'parallelLoans': parallelLoans,
        'lastPaidMonth': lastPaidMonth,
        'privilegeDiscountPercent': privilegeDiscountPercent,
        'enforceSalaryCap': enforceSalaryCap,
      };

  factory PayrollEmployee.fromJson(Map<String, dynamic> j) => PayrollEmployee(
        id: '${j['id'] ?? ''}',
        accountRef: '${j['accountRef'] ?? ''}',
        name: '${j['name'] ?? ''}',
        roleLabel: '${j['roleLabel'] ?? 'Employé'}',
        phone: '${j['phone'] ?? ''}',
        baseSalaryMru: ((j['baseSalaryMru'] ?? 0) as num).toDouble(),
        monthlyBonusMru: ((j['monthlyBonusMru'] ?? 0) as num).toDouble(),
        monthlyDeductionMru: ((j['monthlyDeductionMru'] ?? 0) as num).toDouble(),
        currentMonthAdvancesMru:
            ((j['currentMonthAdvancesMru'] ?? 0) as num).toDouble(),
        activeLoanBalanceMru:
            ((j['activeLoanBalanceMru'] ?? 0) as num).toDouble(),
        monthlyLoanInstallmentMru:
            ((j['monthlyLoanInstallmentMru'] ?? 0) as num).toDouble(),
        parallelLoans: ((j['parallelLoans'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList(),
        lastPaidMonth: '${j['lastPaidMonth'] ?? ''}',
        privilegeDiscountPercent:
            ((j['privilegeDiscountPercent'] ?? 0) as num).toDouble(),
        enforceSalaryCap: j['enforceSalaryCap'] != false,
      );
}

class PayrollTransaction {
  final String id;
  final String employeeId;
  final String employeeRef;
  final String employeeName;
  final String
      type; // 'ADVANCE' | 'LOAN_NEW' | 'LOAN_CONSOLIDATED' | 'SALARY_PAYOUT'
  final double amountMru;
  final String treasuryAccount;
  final String note;
  final String staffName;
  final DateTime createdAt;

  const PayrollTransaction({
    required this.id,
    required this.employeeId,
    required this.employeeRef,
    required this.employeeName,
    required this.type,
    required this.amountMru,
    required this.treasuryAccount,
    this.note = '',
    required this.staffName,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'employeeId': employeeId,
        'employeeRef': employeeRef,
        'employeeName': employeeName,
        'type': type,
        'amountMru': amountMru,
        'treasuryAccount': treasuryAccount,
        'note': note,
        'staffName': staffName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory PayrollTransaction.fromJson(Map<String, dynamic> j) =>
      PayrollTransaction(
        id: '${j['id'] ?? ''}',
        employeeId: '${j['employeeId'] ?? ''}',
        employeeRef: '${j['employeeRef'] ?? ''}',
        employeeName: '${j['employeeName'] ?? ''}',
        type: '${j['type'] ?? 'ADVANCE'}',
        amountMru: ((j['amountMru'] ?? 0) as num).toDouble(),
        treasuryAccount: '${j['treasuryAccount'] ?? 'Caisse Centrale'}',
        note: '${j['note'] ?? ''}',
        staffName: '${j['staffName'] ?? 'Gérant'}',
        createdAt:
            DateTime.tryParse('${j['createdAt'] ?? ''}') ?? DateTime.now(),
      );
}


class DeliveryDriver {
  final String id;
  final String name;
  final String phone;
  final String vehicle;
  final bool isActive;

  const DeliveryDriver({
    required this.id,
    required this.name,
    this.phone = '',
    this.vehicle = 'Moto',
    this.isActive = true,
  });

  DeliveryDriver copyWith({
    String? name,
    String? phone,
    String? vehicle,
    bool? isActive,
  }) =>
      DeliveryDriver(
        id: id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        vehicle: vehicle ?? this.vehicle,
        isActive: isActive ?? this.isActive,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'vehicle': vehicle,
        'isActive': isActive,
      };

  factory DeliveryDriver.fromJson(Map<String, dynamic> j) => DeliveryDriver(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        phone: '${j['phone'] ?? ''}',
        vehicle: '${j['vehicle'] ?? 'Moto'}',
        isActive: j['isActive'] != false,
      );
}
