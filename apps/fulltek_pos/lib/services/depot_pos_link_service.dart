import 'dart:convert';
import 'local_storage.dart';

class StockDepotInfo {
  final String id;
  final String name;
  final String type; // CENTRAL | CUISINE | BAR | FROID | VENTE
  final bool isDefault;
  final bool active;

  const StockDepotInfo({
    required this.id,
    required this.name,
    required this.type,
    this.isDefault = false,
    this.active = true,
  });

  StockDepotInfo copyWith({
    String? name,
    String? type,
    bool? isDefault,
    bool? active,
  }) =>
      StockDepotInfo(
        id: id,
        name: name ?? this.name,
        type: type ?? this.type,
        isDefault: isDefault ?? this.isDefault,
        active: active ?? this.active,
      );

  String get iconEmoji => switch (type) {
        'CUISINE' => '🍳',
        'BAR' => '🥤',
        'FROID' => '❄️',
        'VENTE' => '🏪',
        _ => '🏬',
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'isDefault': isDefault,
        'active': active,
      };

  factory StockDepotInfo.fromJson(Map<String, dynamic> m) => StockDepotInfo(
        id: '${m['id'] ?? ''}',
        name: '${m['name'] ?? ''}',
        type: '${m['type'] ?? 'CENTRAL'}',
        isDefault: m['isDefault'] == true,
        active: m['active'] != false,
      );
}

class DepotTransferRecord {
  final String id;
  final String date;
  final String fromDepotId;
  final String fromDepotName;
  final String toDepotId;
  final String toDepotName;
  final String ingredientId;
  final String ingredientName;
  final String unit;
  final double qty;
  final double unitCostMru;
  final String staffName;
  final String note;

  const DepotTransferRecord({
    required this.id,
    required this.date,
    required this.fromDepotId,
    required this.fromDepotName,
    required this.toDepotId,
    required this.toDepotName,
    required this.ingredientId,
    required this.ingredientName,
    required this.unit,
    required this.qty,
    required this.unitCostMru,
    required this.staffName,
    this.note = '',
  });

  double get totalValueMru => qty * unitCostMru;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'fromDepotId': fromDepotId,
        'fromDepotName': fromDepotName,
        'toDepotId': toDepotId,
        'toDepotName': toDepotName,
        'ingredientId': ingredientId,
        'ingredientName': ingredientName,
        'unit': unit,
        'qty': qty,
        'unitCostMru': unitCostMru,
        'staffName': staffName,
        'note': note,
      };

  factory DepotTransferRecord.fromJson(Map<String, dynamic> m) =>
      DepotTransferRecord(
        id: '${m['id'] ?? ''}',
        date: '${m['date'] ?? ''}',
        fromDepotId: '${m['fromDepotId'] ?? ''}',
        fromDepotName: '${m['fromDepotName'] ?? ''}',
        toDepotId: '${m['toDepotId'] ?? ''}',
        toDepotName: '${m['toDepotName'] ?? ''}',
        ingredientId: '${m['ingredientId'] ?? ''}',
        ingredientName: '${m['ingredientName'] ?? ''}',
        unit: '${m['unit'] ?? 'u'}',
        qty: ((m['qty'] ?? 0) as num).toDouble(),
        unitCostMru: ((m['unitCostMru'] ?? 0) as num).toDouble(),
        staffName: '${m['staffName'] ?? 'Gérant'}',
        note: '${m['note'] ?? ''}',
      );
}

class DepotLedgerState {
  final List<StockDepotInfo> depots;
  final Map<String, Map<String, double>> stockByDepot;
  final List<DepotTransferRecord> transfers;
  final Map<String, String> posDepotLinks; // terminalCode -> depotId
  final String receiptDepotId; // Dépôt réception BR fournisseurs

  DepotLedgerState({
    required this.depots,
    required this.stockByDepot,
    required this.transfers,
    required this.posDepotLinks,
    required this.receiptDepotId,
  });
}

/// Service centralisé de Liaison Dépôt <-> Point de Vente (Market & Resto).
/// Stocké dans `fulltek_multi_depots_v1_<tenant>` (100% rétrocompatible avec MultiDepotPanel).
class DepotPosLinkService {
  static String storageKeyFor(String tenantCode) {
    final c = tenantCode.trim();
    return (c.isNotEmpty && c != 'default')
        ? 'fulltek_multi_depots_v1_$c'
        : 'fulltek_multi_depots_v1';
  }

  static List<StockDepotInfo> defaultDepots({required bool isMarket}) {
    if (isMarket) {
      return const [
        StockDepotInfo(
          id: 'DEP-CENTRAL',
          name: 'Dépôt Central / Réserve',
          type: 'CENTRAL',
          isDefault: true,
        ),
        StockDepotInfo(
          id: 'DEP-VENTE',
          name: 'Point de Vente / Magasin',
          type: 'VENTE',
          isDefault: true,
        ),
      ];
    }
    return const [
      StockDepotInfo(
        id: 'DEP-CENTRAL',
        name: 'Dépôt Central / Économat',
        type: 'CENTRAL',
        isDefault: true,
      ),
      StockDepotInfo(
        id: 'DEP-CUISINE',
        name: 'Dépôt Cuisine (Salle)',
        type: 'CUISINE',
        isDefault: true,
      ),
      StockDepotInfo(
        id: 'DEP-BAR',
        name: 'Dépôt Bar / Comptoir',
        type: 'BAR',
        isDefault: true,
      ),
    ];
  }

  static DepotLedgerState load(String tenantCode, {required bool isMarket}) {
    final defs = defaultDepots(isMarket: isMarket);
    final depots = List<StockDepotInfo>.from(defs);
    final stockByDepot = <String, Map<String, double>>{};
    final transfers = <DepotTransferRecord>[];
    final posDepotLinks = <String, String>{};
    String receiptDepotId = defs.first.id;

    try {
      final raw = localStorageRead(storageKeyFor(tenantCode));
      if (raw != null && raw.trim().isNotEmpty) {
        final m = jsonDecode(raw);
        if (m is Map) {
          final dList = m['depots'];
          if (dList is List && dList.isNotEmpty) {
            depots
              ..clear()
              ..addAll(dList.whereType<Map>().map(
                  (e) => StockDepotInfo.fromJson(Map<String, dynamic>.from(e))));
          }
          // En mode Market, s'assurer qu'un dépôt Point de Vente existe pour la liaison POS
          if (isMarket && !depots.any((d) => d.type == 'VENTE')) {
            depots.add(const StockDepotInfo(
              id: 'DEP-VENTE',
              name: 'Point de Vente / Magasin',
              type: 'VENTE',
              isDefault: true,
            ));
          }
          final sMap = m['stockByDepot'];
          if (sMap is Map) {
            for (final entry in sMap.entries) {
              if (entry.value is Map) {
                stockByDepot['${entry.key}'] = {
                  for (final inner in (entry.value as Map).entries)
                    '${inner.key}': ((inner.value ?? 0) as num).toDouble(),
                };
              }
            }
          }
          final tList = m['transfers'];
          if (tList is List) {
            transfers.addAll(tList.whereType<Map>().map((e) =>
                DepotTransferRecord.fromJson(Map<String, dynamic>.from(e))));
          }
          final pLinks = m['posDepotLinks'];
          if (pLinks is Map) {
            for (final e in pLinks.entries) {
              posDepotLinks['${e.key}'.trim().toUpperCase()] = '${e.value}';
            }
          }
          final rId = '${m['receiptDepotId'] ?? ''}'.trim();
          if (rId.isNotEmpty && depots.any((d) => d.id == rId)) {
            receiptDepotId = rId;
          }
        }
      }
    } catch (_) {}

    return DepotLedgerState(
      depots: depots,
      stockByDepot: stockByDepot,
      transfers: transfers,
      posDepotLinks: posDepotLinks,
      receiptDepotId: receiptDepotId,
    );
  }

  static void save(String tenantCode, DepotLedgerState state) {
    try {
      localStorageWrite(
        storageKeyFor(tenantCode),
        jsonEncode({
          'depots': state.depots.map((d) => d.toJson()).toList(),
          'stockByDepot': state.stockByDepot,
          'transfers': state.transfers.map((t) => t.toJson()).toList(),
          'posDepotLinks': state.posDepotLinks,
          'receiptDepotId': state.receiptDepotId,
        }),
      );
    } catch (_) {}
  }

  static StockDepotInfo linkedDepotForTerminal(
    String tenantCode,
    String terminalCode, {
    required bool isMarket,
  }) {
    final st = load(tenantCode, isMarket: isMarket);
    final activeList = st.depots.where((d) => d.active).toList();
    final pool = activeList.isNotEmpty ? activeList : st.depots;
    final key = terminalCode.trim().toUpperCase();
    final linkedId = st.posDepotLinks[key];
    if (linkedId != null) {
      for (final d in pool) {
        if (d.id == linkedId) return d;
      }
    }
    // Par défaut : si seul 1 dépôt actif (Mode Dépôt Unique), tout va sur ce dépôt !
    if (pool.length == 1) return pool.first;
    // Sinon : C3 / C4 (Compta / Back-Office) -> Dépôt Réception / Central ; Caisses POS -> Point de Vente / Cuisine
    if (key == 'C3' || key == 'C4' || key.startsWith('BO')) {
      for (final d in pool) {
        if (d.id == st.receiptDepotId) return d;
      }
      return pool.first;
    }
    if (isMarket) {
      for (final d in pool) {
        if (d.type == 'VENTE') return d;
      }
    } else {
      for (final d in pool) {
        if (d.type == 'CUISINE') return d;
      }
    }
    return pool.first;
  }

  static StockDepotInfo receiptDepot(
    String tenantCode, {
    required bool isMarket,
  }) {
    final st = load(tenantCode, isMarket: isMarket);
    final activeList = st.depots.where((d) => d.active).toList();
    final pool = activeList.isNotEmpty ? activeList : st.depots;
    for (final d in pool) {
      if (d.id == st.receiptDepotId) return d;
    }
    return pool.first;
  }

  /// Met à jour automatiquement le stock du dépôt lié lors d'une vente POS ou d'une réception BR.
  static void recordAutoDepotDelta(
    String tenantCode, {
    required bool isMarket,
    required String depotId,
    required String itemId,
    required double qtyDelta,
    double? currentTotalBeforeDelta,
    bool allowNegative = false,
  }) {
    if (qtyDelta.abs() < 0.00001) return;
    final st = load(tenantCode, isMarket: isMarket);
    // Si l'article n'a jamais été réparti dans aucun dépôt, initialiser sur ce dépôt ou Central
    final totalAcross = st.depots.fold<double>(
      0.0,
      (s, d) => s + (st.stockByDepot[d.id]?[itemId] ?? 0.0),
    );
    if (totalAcross.abs() < 0.0001 &&
        currentTotalBeforeDelta != null &&
        currentTotalBeforeDelta > 0) {
      st.stockByDepot.putIfAbsent(depotId, () => <String, double>{});
      st.stockByDepot[depotId]![itemId] = currentTotalBeforeDelta;
    }
    st.stockByDepot.putIfAbsent(depotId, () => <String, double>{});
    final prev = st.stockByDepot[depotId]![itemId] ?? 0.0;
    final next = prev + qtyDelta;
    st.stockByDepot[depotId]![itemId] =
        allowNegative ? next : (next < 0 ? 0.0 : next);
    save(tenantCode, st);
  }

  /// Remet à zéro les quantités par dépôt lors d'une Mise à Zéro / Purge Stock.
  static void zeroAllDepotStocks(String tenantCode, {required bool isMarket}) {
    final st = load(tenantCode, isMarket: isMarket);
    st.stockByDepot.clear();
    save(tenantCode, st);
  }

  /// Réconcilie automatiquement les stocks par dépôt avec le stock réel du catalogue
  /// (`Articles Pro` / `État de Stock`) afin que `∑(dépôts) == currentStock` soit TOUJOURS exact.
  /// Tout écart (ex. synchro Cloud/LAN, inventaire, modification fiche article) est ajusté sur le Dépôt Central / Réception.
  static bool reconcileWithCatalog(
    String tenantCode, {
    required bool isMarket,
    required Map<String, double> catalogStockByItemId,
  }) {
    if (catalogStockByItemId.isEmpty || catalogStockByItemId.length > 4500) {
      return false;
    }
    final st = load(tenantCode, isMarket: isMarket);
    if (st.depots.isEmpty) return false;
    final centralId = st.depots.any((d) => d.id == st.receiptDepotId)
        ? st.receiptDepotId
        : st.depots.first.id;
    bool changed = false;

    for (final entry in catalogStockByItemId.entries) {
      final itemId = entry.key;
      final realTotal = entry.value;
      final sumDepots = st.depots.fold<double>(
        0.0,
        (s, d) => s + (st.stockByDepot[d.id]?[itemId] ?? 0.0),
      );
      final drift = realTotal - sumDepots;
      if (drift.abs() > 0.0001) {
        st.stockByDepot.putIfAbsent(centralId, () => <String, double>{});
        final prevCentral = st.stockByDepot[centralId]![itemId] ?? 0.0;
        st.stockByDepot[centralId]![itemId] = prevCentral + drift;
        changed = true;
      }
    }
    if (changed) {
      save(tenantCode, st);
    }
    return changed;
  }

  static Map<String, dynamic> exportJsonMap(
    String tenantCode, {
    required bool isMarket,
  }) {
    final st = load(tenantCode, isMarket: isMarket);
    return {
      'depots': st.depots.map((d) => d.toJson()).toList(),
      'stockByDepot': st.stockByDepot,
      'transfers': st.transfers.take(300).map((t) => t.toJson()).toList(),
      'posDepotLinks': st.posDepotLinks,
      'receiptDepotId': st.receiptDepotId,
    };
  }

  static void importJsonMap(String tenantCode, Map<String, dynamic> m) {
    try {
      if (m.isEmpty) return;
      localStorageWrite(storageKeyFor(tenantCode), jsonEncode(m));
    } catch (_) {}
  }
}
