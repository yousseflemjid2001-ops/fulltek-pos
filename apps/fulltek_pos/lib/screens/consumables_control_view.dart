import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/http_bridge.dart';
import '../services/local_storage.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/whatsapp_share_chooser.dart';

/// Full·Tek ERP — Consommables, Emballages & Contrôle Anti-Vol (Market & Resto).
/// Compare les achats & sorties dépôt réelles aux ventes caisse théoriques
/// (par ticket, par article pesé balance, par famille ou par canal Emporter/Livraison)
/// avec tolérance paramétrable, alertes 🟢/🟠/🔴, perte en MRU et exports PDF/CSV/WhatsApp.
class ConsumablesControlView extends StatefulWidget {
  final PosStore store;
  const ConsumablesControlView({super.key, required this.store});

  @override
  State<ConsumablesControlView> createState() => _ConsumablesControlViewState();
}

class _ConsumableItem {
  final String id;
  final String code;
  final String name;
  final String purchaseUnit; // Rouleau, Carton, Paquet, Bidon
  final String usageUnit; // Étiquette, Ticket, Barquette, Boîte, Sac
  final double yieldPerUnit; // ex: 800 étiquettes / rouleau
  final double unitCostMru; // Coût d'une unité d'achat (ex: 120 MRU/rouleau)
  final String linkRule; // PER_TICKET | PER_WEIGHED | PER_FAMILY | PER_TAKEAWAY_DELIVERY | MANUAL
  final String linkedFamilyName;
  final double usagePerEvent; // ex: 1.0 étiquette / pesée, 1.5 sacs / ticket
  final double tolerancePercent; // ex: 10 %
  final double currentStockUnits; // Stock actuel en unités d'achat

  const _ConsumableItem({
    required this.id,
    required this.code,
    required this.name,
    required this.purchaseUnit,
    required this.usageUnit,
    required this.yieldPerUnit,
    required this.unitCostMru,
    required this.linkRule,
    this.linkedFamilyName = '',
    this.usagePerEvent = 1.0,
    this.tolerancePercent = 10.0,
    this.currentStockUnits = 0.0,
  });

  _ConsumableItem copyWith({
    String? code,
    String? name,
    String? purchaseUnit,
    String? usageUnit,
    double? yieldPerUnit,
    double? unitCostMru,
    String? linkRule,
    String? linkedFamilyName,
    double? usagePerEvent,
    double? tolerancePercent,
    double? currentStockUnits,
  }) =>
      _ConsumableItem(
        id: id,
        code: code ?? this.code,
        name: name ?? this.name,
        purchaseUnit: purchaseUnit ?? this.purchaseUnit,
        usageUnit: usageUnit ?? this.usageUnit,
        yieldPerUnit: yieldPerUnit ?? this.yieldPerUnit,
        unitCostMru: unitCostMru ?? this.unitCostMru,
        linkRule: linkRule ?? this.linkRule,
        linkedFamilyName: linkedFamilyName ?? this.linkedFamilyName,
        usagePerEvent: usagePerEvent ?? this.usagePerEvent,
        tolerancePercent: tolerancePercent ?? this.tolerancePercent,
        currentStockUnits: currentStockUnits ?? this.currentStockUnits,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'purchaseUnit': purchaseUnit,
        'usageUnit': usageUnit,
        'yieldPerUnit': yieldPerUnit,
        'unitCostMru': unitCostMru,
        'linkRule': linkRule,
        'linkedFamilyName': linkedFamilyName,
        'usagePerEvent': usagePerEvent,
        'tolerancePercent': tolerancePercent,
        'currentStockUnits': currentStockUnits,
      };

  factory _ConsumableItem.fromJson(Map<String, dynamic> m) => _ConsumableItem(
        id: '${m['id'] ?? ''}',
        code: '${m['code'] ?? 'CONS-001'}',
        name: '${m['name'] ?? ''}',
        purchaseUnit: '${m['purchaseUnit'] ?? 'Rouleau'}',
        usageUnit: '${m['usageUnit'] ?? 'Unité'}',
        yieldPerUnit: ((m['yieldPerUnit'] as num?)?.toDouble() ?? 1.0)
            .clamp(0.01, 1000000.0),
        unitCostMru: (m['unitCostMru'] as num?)?.toDouble() ?? 0.0,
        linkRule: '${m['linkRule'] ?? 'MANUAL'}',
        linkedFamilyName: '${m['linkedFamilyName'] ?? ''}',
        usagePerEvent: (m['usagePerEvent'] as num?)?.toDouble() ?? 1.0,
        tolerancePercent: (m['tolerancePercent'] as num?)?.toDouble() ?? 10.0,
        currentStockUnits: (m['currentStockUnits'] as num?)?.toDouble() ?? 0.0,
      );
}

class _ConsumableMovement {
  final String id;
  final String consumableId;
  final String consumableName;
  final String type; // IN_PURCHASE | OUT_DEPOT
  final double qtyUnits;
  final double unitCostMru;
  final String employeeName;
  final String note;
  final DateTime createdAt;

  const _ConsumableMovement({
    required this.id,
    required this.consumableId,
    required this.consumableName,
    required this.type,
    required this.qtyUnits,
    required this.unitCostMru,
    required this.employeeName,
    required this.note,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'consumableId': consumableId,
        'consumableName': consumableName,
        'type': type,
        'qtyUnits': qtyUnits,
        'unitCostMru': unitCostMru,
        'employeeName': employeeName,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
      };

  factory _ConsumableMovement.fromJson(Map<String, dynamic> m) =>
      _ConsumableMovement(
        id: '${m['id'] ?? ''}',
        consumableId: '${m['consumableId'] ?? ''}',
        consumableName: '${m['consumableName'] ?? ''}',
        type: '${m['type'] ?? 'OUT_DEPOT'}',
        qtyUnits: (m['qtyUnits'] as num?)?.toDouble() ?? 0.0,
        unitCostMru: (m['unitCostMru'] as num?)?.toDouble() ?? 0.0,
        employeeName: '${m['employeeName'] ?? ''}',
        note: '${m['note'] ?? ''}',
        createdAt: DateTime.tryParse('${m['createdAt'] ?? ''}') ?? DateTime.now(),
      );
}

class _ControlRow {
  final _ConsumableItem item;
  final double purchasedUnits;
  final double issuedUnits;
  final double actualUsage;
  final int linkedEvents;
  final double theoreticalUsage;
  final double maxAllowedUsage;
  final double excessUsage;
  final double excessUnits;
  final double variancePct;
  final double lossMru;
  final String status; // OK | WARN | ALERT | MANUAL

  const _ControlRow({
    required this.item,
    required this.purchasedUnits,
    required this.issuedUnits,
    required this.actualUsage,
    required this.linkedEvents,
    required this.theoreticalUsage,
    required this.maxAllowedUsage,
    required this.excessUsage,
    required this.excessUnits,
    required this.variancePct,
    required this.lossMru,
    required this.status,
  });
}

class _ConsumablesControlViewState extends State<ConsumablesControlView> {
  int _subTab = 0; // 0 = Contrôle Anti-Vol, 1 = Fiches Consommables, 2 = Journal Entrées/Sorties
  String _period = 'MONTH'; // TODAY | WEEK | MONTH | ALL
  final List<_ConsumableItem> _items = [];
  final List<_ConsumableMovement> _movements = [];

  bool get _isMarket =>
      widget.store.tenantModule == 'market' ||
      Uri.base.host.toLowerCase().contains('market.');

  String get _storageKey {
    final tc = widget.store.tenantCode.trim();
    return tc.isNotEmpty
        ? 'fulltek_consumables_v1_$tc'
        : 'fulltek_consumables_v1_default';
  }

  @override
  void initState() {
    super.initState();
    _load();
    Future.microtask(_syncFromCloud);
  }

  int _localUpdatedAtMs = 0;

  void _load() {
    _items.clear();
    _movements.clear();
    try {
      final raw = localStorageRead(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final d = jsonDecode(raw);
        if (d is Map) {
          _localUpdatedAtMs = (d['updatedAtMs'] as num?)?.toInt() ?? 0;
          final il = d['items'];
          if (il is List) {
            _items.addAll(il
                .whereType<Map>()
                .map((e) => _ConsumableItem.fromJson(Map<String, dynamic>.from(e))));
          }
          final ml = d['movements'];
          if (ml is List) {
            _movements.addAll(ml
                .whereType<Map>()
                .map((e) => _ConsumableMovement.fromJson(Map<String, dynamic>.from(e))));
          }
        }
      }
    } catch (_) {}
  }

  Map<String, dynamic> _exportJson() => {
        'items': _items.map((e) => e.toJson()).toList(),
        'movements': _movements.take(1000).map((e) => e.toJson()).toList(),
        'updatedAtMs': _localUpdatedAtMs,
      };

  Future<void> _pushToCloud() async {
    final jwt = widget.store.cloudJwtToken;
    if (jwt == null || jwt.isEmpty || widget.store.accountOffline) return;
    try {
      await httpBridgeRequest(
        'POST',
        '${widget.store.apiBaseUrl}/api/pos/consumables/state',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $jwt',
        },
        body: jsonEncode({'payload': _exportJson()}),
      );
    } catch (_) {}
  }

  Future<void> _syncFromCloud() async {
    final jwt = widget.store.cloudJwtToken;
    if (jwt == null || jwt.isEmpty || widget.store.accountOffline) return;
    try {
      final res = await httpBridgeRequest(
        'GET',
        '${widget.store.apiBaseUrl}/api/pos/consumables/state',
        headers: {'Authorization': 'Bearer $jwt'},
      );
      if (res.statusCode < 200 || res.statusCode >= 300) return;
      final d = jsonDecode(res.body);
      if (d is! Map) return;
      if (d['hasData'] == true && d['payload'] is Map) {
        final pMap = Map<String, dynamic>.from(d['payload'] as Map);
        final cloudTs = (pMap['updatedAtMs'] as num?)?.toInt() ?? 0;
        if (_localUpdatedAtMs > 0 && _localUpdatedAtMs > cloudTs) {
          await _pushToCloud();
          return;
        }
        final il = pMap['items'];
        final ml = pMap['movements'];
        if (!mounted) return;
        setState(() {
          _localUpdatedAtMs = cloudTs;
          _items.clear();
          _movements.clear();
          if (il is List) {
            _items.addAll(il
                .whereType<Map>()
                .map((e) => _ConsumableItem.fromJson(Map<String, dynamic>.from(e))));
          }
          if (ml is List) {
            _movements.addAll(ml
                .whereType<Map>()
                .map((e) => _ConsumableMovement.fromJson(Map<String, dynamic>.from(e))));
          }
        });
        localStorageWrite(_storageKey, jsonEncode(_exportJson()));
      } else if (_items.isNotEmpty || _movements.isNotEmpty) {
        await _pushToCloud();
      }
    } catch (_) {}
  }

  void _save() {
    _localUpdatedAtMs = DateTime.now().millisecondsSinceEpoch;
    try {
      localStorageWrite(_storageKey, jsonEncode(_exportJson()));
    } catch (_) {}
    Future.microtask(_pushToCloud);
  }

  String _nextCode() {
    int maxN = _items.length;
    for (final it in _items) {
      final m = RegExp(r'(\d+)$').firstMatch(it.code);
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxN) maxN = n;
      }
    }
    return 'CONS-${(maxN + 1).toString().padLeft(3, '0')}';
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFFDC2626) : null,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  DateTime? _periodStart() {
    final now = DateTime.now();
    switch (_period) {
      case 'TODAY':
        return DateTime(now.year, now.month, now.day);
      case 'WEEK':
        return now.subtract(const Duration(days: 7));
      case 'MONTH':
        return now.subtract(const Duration(days: 30));
      default:
        return null;
    }
  }

  String _periodLabel() => switch (_period) {
        'TODAY' => "Aujourd'hui",
        'WEEK' => '7 derniers jours',
        'MONTH' => '30 derniers jours',
        _ => 'Toute la période',
      };

  String _ruleLabel(String rule, {String fam = ''}) => switch (rule) {
        'PER_TICKET' => 'Par Ticket encaissé',
        'PER_WEIGHED' => 'Par Article Pesé (Balance)',
        'PER_FAMILY' => fam.isNotEmpty ? 'Par Famille ($fam)' : 'Par Famille',
        'PER_TAKEAWAY_DELIVERY' => 'Par Emporter / Livraison',
        _ => 'Sortie Manuelle (Dépôt)',
      };

  /// Calcule le nombre d'événements ventes caisse liés à la règle sur la période.
  int _countLinkedEvents(_ConsumableItem item, DateTime? start) {
    final store = widget.store;
    final mkt = store.market;
    final ordersInPeriod = store.completedOrders.where((o) {
      final dt = o.paidAt ?? o.createdAt;
      return start == null || !dt.isBefore(start);
    }).toList();

    final mktSalesInPeriod = mkt.saleRecords.where((r) {
      return start == null || !r.soldAt.isBefore(start);
    }).toList();

    switch (item.linkRule) {
      case 'PER_TICKET':
        final ticketNos = <String>{
          ...ordersInPeriod.map((o) => o.ticketNumber),
          ...mktSalesInPeriod.map((r) => r.ticketNumber),
        };
        return ticketNos.length;

      case 'PER_WEIGHED':
        int count = 0;
        for (final r in mktSalesInPeriod) {
          final art = mkt.articles.where((a) => a.id == r.articleId).firstOrNull;
          if (art != null &&
              (art.isWeighed ||
                  art.baseUnit.trim().toLowerCase() == 'kg' ||
                  art.baseUnit.trim().toLowerCase() == 'g')) {
            count++;
          }
        }
        return count;

      case 'PER_FAMILY':
        final famQ = item.linkedFamilyName.trim().toLowerCase();
        if (famQ.isEmpty) return 0;
        int count = 0;
        if (_isMarket) {
          for (final r in mktSalesInPeriod) {
            final art =
                mkt.articles.where((a) => a.id == r.articleId).firstOrNull;
            if (art == null) continue;
            final famNode = mkt.nodeById(art.familleId) ?? mkt.nodeById(art.rayonId);
            final famName = (famNode?.nameFr ?? '').toLowerCase();
            if (famName.contains(famQ) ||
                art.nameFr.toLowerCase().contains(famQ)) {
              count += r.qtySold.ceil().clamp(1, 9999);
            }
          }
        } else {
          for (final o in ordersInPeriod) {
            for (final l in o.items) {
              final cat = store.categories
                  .where((c) => c.id == l.item.categoryId)
                  .firstOrNull;
              final catName = (cat?.nameFr ?? '').toLowerCase();
              if (catName.contains(famQ) ||
                  l.item.nameFr.toLowerCase().contains(famQ)) {
                count += l.quantity;
              }
            }
          }
        }
        return count;

      case 'PER_TAKEAWAY_DELIVERY':
        return ordersInPeriod
            .where((o) =>
                o.serviceMode == ServiceMode.takeaway ||
                o.serviceMode == ServiceMode.delivery)
            .length;

      default:
        return 0;
    }
  }

  List<_ControlRow> _computeControlRows() {
    final start = _periodStart();
    final rows = <_ControlRow>[];
    for (final item in _items) {
      final mvPeriod = _movements.where((m) {
        if (m.consumableId != item.id) return false;
        return start == null || !m.createdAt.isBefore(start);
      });
      double purchased = 0;
      double issued = 0;
      for (final m in mvPeriod) {
        if (m.type == 'IN_PURCHASE') {
          purchased += m.qtyUnits;
        } else {
          issued += m.qtyUnits;
        }
      }
      final actualUsage = issued * item.yieldPerUnit;
      if (item.linkRule == 'MANUAL') {
        rows.add(_ControlRow(
          item: item,
          purchasedUnits: purchased,
          issuedUnits: issued,
          actualUsage: actualUsage,
          linkedEvents: 0,
          theoreticalUsage: 0,
          maxAllowedUsage: 0,
          excessUsage: 0,
          excessUnits: 0,
          variancePct: 0,
          lossMru: 0,
          status: 'MANUAL',
        ));
        continue;
      }

      final events = _countLinkedEvents(item, start);
      final theo = events * item.usagePerEvent;
      final maxAllowed = theo * (1.0 + (item.tolerancePercent / 100.0));
      final excessUsage =
          actualUsage > maxAllowed ? (actualUsage - maxAllowed) : 0.0;
      final excessUnits =
          item.yieldPerUnit > 0 ? (excessUsage / item.yieldPerUnit) : 0.0;
      final lossMru = excessUnits * item.unitCostMru;
      final variancePct = theo > 0
          ? ((actualUsage - theo) / theo) * 100.0
          : (actualUsage > 0 ? 100.0 : 0.0);

      String status = 'OK';
      if (actualUsage > maxAllowed + 0.001) {
        status = (variancePct > item.tolerancePercent + 15.0 ||
                (theo == 0 && issued > 0))
            ? 'ALERT'
            : 'WARN';
      }

      rows.add(_ControlRow(
        item: item,
        purchasedUnits: purchased,
        issuedUnits: issued,
        actualUsage: actualUsage,
        linkedEvents: events,
        theoreticalUsage: theo,
        maxAllowedUsage: maxAllowed,
        excessUsage: excessUsage,
        excessUnits: excessUnits,
        variancePct: variancePct,
        lossMru: lossMru,
        status: status,
      ));
    }
    // Sort alerts first so the owner sees fraud anomalies immediately!
    rows.sort((a, b) {
      int rank(String s) => switch (s) {
            'ALERT' => 0,
            'WARN' => 1,
            'OK' => 2,
            _ => 3,
          };
      final r = rank(a.status).compareTo(rank(b.status));
      if (r != 0) return r;
      return b.lossMru.compareTo(a.lossMru);
    });
    return rows;
  }

  void _loadPresetTemplates() {
    final presets = _isMarket
        ? [
            _ConsumableItem(
              id: 'cons-mkt-balance-${DateTime.now().millisecondsSinceEpoch}',
              code: 'CONS-001',
              name: 'Rouleau Étiquettes Balance (58×40)',
              purchaseUnit: 'Rouleau',
              usageUnit: 'Étiquette',
              yieldPerUnit: 800,
              unitCostMru: 120,
              linkRule: 'PER_WEIGHED',
              usagePerEvent: 1.0,
              tolerancePercent: 10.0,
              currentStockUnits: 0,
            ),
            _ConsumableItem(
              id: 'cons-mkt-80mm-${DateTime.now().millisecondsSinceEpoch + 1}',
              code: 'CONS-002',
              name: 'Rouleau Thermique Caisse 80 mm',
              purchaseUnit: 'Rouleau',
              usageUnit: 'Ticket',
              yieldPerUnit: 250,
              unitCostMru: 45,
              linkRule: 'PER_TICKET',
              usagePerEvent: 1.0,
              tolerancePercent: 15.0,
              currentStockUnits: 0,
            ),
            _ConsumableItem(
              id: 'cons-mkt-barq-${DateTime.now().millisecondsSinceEpoch + 2}',
              code: 'CONS-003',
              name: 'Barquettes Boucherie / Charcuterie',
              purchaseUnit: 'Carton',
              usageUnit: 'Barquette',
              yieldPerUnit: 500,
              unitCostMru: 1800,
              linkRule: 'PER_FAMILY',
              linkedFamilyName: 'Boucherie',
              usagePerEvent: 1.0,
              tolerancePercent: 10.0,
              currentStockUnits: 0,
            ),
            _ConsumableItem(
              id: 'cons-mkt-sacs-${DateTime.now().millisecondsSinceEpoch + 3}',
              code: 'CONS-004',
              name: 'Sacs Caisse Clients',
              purchaseUnit: 'Paquet',
              usageUnit: 'Sac',
              yieldPerUnit: 100,
              unitCostMru: 90,
              linkRule: 'PER_TICKET',
              usagePerEvent: 1.5,
              tolerancePercent: 20.0,
              currentStockUnits: 0,
            ),
          ]
        : [
            _ConsumableItem(
              id: 'cons-rst-pizza-${DateTime.now().millisecondsSinceEpoch}',
              code: 'CONS-001',
              name: 'Boîtes Pizza 33 cm',
              purchaseUnit: 'Paquet',
              usageUnit: 'Boîte',
              yieldPerUnit: 50,
              unitCostMru: 750,
              linkRule: 'PER_FAMILY',
              linkedFamilyName: 'Pizza',
              usagePerEvent: 1.0,
              tolerancePercent: 10.0,
              currentStockUnits: 0,
            ),
            _ConsumableItem(
              id: 'cons-rst-emp-${DateTime.now().millisecondsSinceEpoch + 1}',
              code: 'CONS-002',
              name: 'Sacs Kraft + Barquettes Emporter',
              purchaseUnit: 'Carton',
              usageUnit: 'Kit',
              yieldPerUnit: 200,
              unitCostMru: 1600,
              linkRule: 'PER_TAKEAWAY_DELIVERY',
              usagePerEvent: 1.0,
              tolerancePercent: 12.0,
              currentStockUnits: 0,
            ),
            _ConsumableItem(
              id: 'cons-rst-80mm-${DateTime.now().millisecondsSinceEpoch + 2}',
              code: 'CONS-003',
              name: 'Rouleau Thermique 80 mm (Caisse & Cuisine)',
              purchaseUnit: 'Rouleau',
              usageUnit: 'Ticket',
              yieldPerUnit: 200,
              unitCostMru: 45,
              linkRule: 'PER_TICKET',
              usagePerEvent: 2.0,
              tolerancePercent: 15.0,
              currentStockUnits: 0,
            ),
          ];

    setState(() {
      for (final pr in presets) {
        final exists = _items
            .any((x) => x.name.toLowerCase() == pr.name.toLowerCase());
        if (!exists) _items.add(pr);
      }
    });
    _save();
    _toast('✅ Modèles de consommables chargés !');
  }

  Future<void> _openConsumableDialog({_ConsumableItem? existing}) async {
    final p = FullTekThemes.paletteOf(context);
    final codeCtrl = TextEditingController(text: existing?.code ?? _nextCode());
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final purUnitCtrl =
        TextEditingController(text: existing?.purchaseUnit ?? 'Rouleau');
    final useUnitCtrl =
        TextEditingController(text: existing?.usageUnit ?? 'Étiquette');
    final yieldCtrl = TextEditingController(
        text: (existing?.yieldPerUnit ?? 800).toStringAsFixed(0));
    final costCtrl = TextEditingController(
        text: (existing?.unitCostMru ?? 120).toStringAsFixed(0));
    final perEventCtrl = TextEditingController(
        text: (existing?.usagePerEvent ?? 1.0).toString());
    final tolCtrl = TextEditingController(
        text: (existing?.tolerancePercent ?? 10.0).toStringAsFixed(0));
    final famCtrl =
        TextEditingController(text: existing?.linkedFamilyName ?? '');
    String rule = existing?.linkRule ?? (_isMarket ? 'PER_WEIGHED' : 'PER_TICKET');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Text(existing == null
              ? '➕ Nouveau Consommable / Emballage'
              : '✏️ Modifier · ${existing.code}'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 130,
                        child: TextField(
                          controller: codeCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Référence', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: nameCtrl,
                          autofocus: true,
                          decoration: const InputDecoration(
                            labelText: 'Nom du Consommable / Emballage *',
                            hintText: 'ex: Rouleau Étiquettes Balance 800u',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: purUnitCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Unité d’achat',
                            hintText: 'Rouleau / Carton',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: yieldCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Rendement / Unité *',
                            hintText: 'ex: 800',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: useUnitCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Unité d’usage',
                            hintText: 'Étiquette / Sac',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: costCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Coût d’achat unitaire (MRU) *',
                            suffixText: 'MRU',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: tolCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Tolérance casse / test (%)',
                            suffixText: '%',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: rule,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Règle de lien Ventes Caisse (Contrôle Anti-Vol)',
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'PER_TICKET',
                        child: Text('Par Ticket encaissé (ex: Rouleau 80mm, Sacs)'),
                      ),
                      DropdownMenuItem(
                        value: 'PER_WEIGHED',
                        child: Text('Par Article Pesé / Balance (ex: Étiquettes Balance)'),
                      ),
                      DropdownMenuItem(
                        value: 'PER_FAMILY',
                        child: Text('Par Famille spécifique (ex: Boucherie, Pizza)'),
                      ),
                      DropdownMenuItem(
                        value: 'PER_TAKEAWAY_DELIVERY',
                        child: Text('Par Commande Emporter / Livraison (Resto)'),
                      ),
                      DropdownMenuItem(
                        value: 'MANUAL',
                        child: Text('Manuel uniquement (Entretien, Nettoyage)'),
                      ),
                    ],
                    onChanged: (v) => setD(() => rule = v ?? 'MANUAL'),
                  ),
                  if (rule != 'MANUAL') ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: perEventCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText:
                                  'Nb d’unités (${useUnitCtrl.text.trim().isEmpty ? 'u' : useUnitCtrl.text.trim()}) par vente',
                              hintText: '1',
                              isDense: true,
                            ),
                          ),
                        ),
                        if (rule == 'PER_FAMILY') ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: famCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Nom Famille liée *',
                                hintText: 'ex: Boucherie, Pizza...',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final y = double.tryParse(
                        yieldCtrl.text.trim().replaceAll(',', '.')) ??
                    1.0;
                final cost = double.tryParse(
                        costCtrl.text.trim().replaceAll(',', '.')) ??
                    0.0;
                final perEv = double.tryParse(
                        perEventCtrl.text.trim().replaceAll(',', '.')) ??
                    1.0;
                final tol = double.tryParse(
                        tolCtrl.text.trim().replaceAll(',', '.')) ??
                    10.0;
                setState(() {
                  if (existing != null) {
                    final idx = _items.indexWhere((x) => x.id == existing.id);
                    if (idx != -1) {
                      _items[idx] = existing.copyWith(
                        code: codeCtrl.text.trim().toUpperCase(),
                        name: name,
                        purchaseUnit: purUnitCtrl.text.trim().isEmpty
                            ? 'Rouleau'
                            : purUnitCtrl.text.trim(),
                        usageUnit: useUnitCtrl.text.trim().isEmpty
                            ? 'Unité'
                            : useUnitCtrl.text.trim(),
                        yieldPerUnit: y > 0 ? y : 1.0,
                        unitCostMru: cost >= 0 ? cost : 0.0,
                        linkRule: rule,
                        linkedFamilyName: famCtrl.text.trim(),
                        usagePerEvent: perEv > 0 ? perEv : 1.0,
                        tolerancePercent: tol.clamp(0.0, 200.0),
                      );
                    }
                  } else {
                    _items.add(_ConsumableItem(
                      id: 'cons-${DateTime.now().millisecondsSinceEpoch}',
                      code: codeCtrl.text.trim().isEmpty
                          ? _nextCode()
                          : codeCtrl.text.trim().toUpperCase(),
                      name: name,
                      purchaseUnit: purUnitCtrl.text.trim().isEmpty
                          ? 'Rouleau'
                          : purUnitCtrl.text.trim(),
                      usageUnit: useUnitCtrl.text.trim().isEmpty
                          ? 'Unité'
                          : useUnitCtrl.text.trim(),
                      yieldPerUnit: y > 0 ? y : 1.0,
                      unitCostMru: cost >= 0 ? cost : 0.0,
                      linkRule: rule,
                      linkedFamilyName: famCtrl.text.trim(),
                      usagePerEvent: perEv > 0 ? perEv : 1.0,
                      tolerancePercent: tol.clamp(0.0, 200.0),
                    ));
                  }
                });
                _save();
                Navigator.of(ctx).pop();
                _toast('✅ Consommable « $name » enregistré.');
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    nameCtrl.dispose();
    purUnitCtrl.dispose();
    useUnitCtrl.dispose();
    yieldCtrl.dispose();
    costCtrl.dispose();
    perEventCtrl.dispose();
    tolCtrl.dispose();
    famCtrl.dispose();
  }

  Future<void> _openMovementDialog({required String type, _ConsumableItem? preset}) async {
    if (_items.isEmpty) {
      _toast('Créez d’abord un consommable (ou chargez les modèles).',
          isError: true);
      return;
    }
    final p = FullTekThemes.paletteOf(context);
    String selectedId = preset?.id ?? _items.first.id;
    final qtyCtrl = TextEditingController(text: type == 'IN_PURCHASE' ? '10' : '1');
    final empCtrl = TextEditingController(
      text: widget.store.currentStaff?.name ?? '',
    );
    final noteCtrl = TextEditingController();
    final isIn = type == 'IN_PURCHASE';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final item = _items.firstWhere((x) => x.id == selectedId,
              orElse: () => _items.first);
          return AlertDialog(
            backgroundColor: p.surface,
            title: Text(isIn
                ? '📥 Entrée Stock (Achat Consommable)'
                : '📤 Sortie Dépôt (Remise à un Employé)'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedId,
                    isExpanded: true,
                    isDense: true,
                    decoration: const InputDecoration(
                        labelText: 'Consommable *', isDense: true),
                    items: _items
                        .map((c) => DropdownMenuItem(
                              value: c.id,
                              child: Text(
                                '${c.code} · ${c.name} (Stock: ${c.currentStockUnits.toStringAsFixed(0)} ${c.purchaseUnit})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) => setD(() {
                      if (v != null) selectedId = v;
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: qtyCtrl,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Quantité (${item.purchaseUnit}) *',
                      helperText:
                          '1 ${item.purchaseUnit} = ${item.yieldPerUnit.toStringAsFixed(0)} ${item.usageUnit}(s) · ${item.unitCostMru.toStringAsFixed(0)} MRU',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: empCtrl,
                    decoration: InputDecoration(
                      labelText: isIn
                          ? 'Réceptionné par (Employé / Magasinier)'
                          : 'Sorti / Remis à (Nom de l’employé) *',
                      prefixIcon: const Icon(Icons.person_outline_rounded, size: 18),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: InputDecoration(
                      labelText: isIn
                          ? 'N° Facture / Fournisseur (optionnel)'
                          : 'Poste / Rayon (ex: Balance Boucherie, Caisse 2)',
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor:
                      isIn ? const Color(0xFF10B981) : const Color(0xFFEA580C),
                ),
                onPressed: () {
                  final qty = double.tryParse(
                          qtyCtrl.text.trim().replaceAll(',', '.')) ??
                      0.0;
                  if (qty <= 0) return;
                  if (!isIn && empCtrl.text.trim().isEmpty) {
                    _toast('Indiquez le nom de l’employé qui sort le consommable.',
                        isError: true);
                    return;
                  }
                  setState(() {
                    final idx = _items.indexWhere((x) => x.id == item.id);
                    if (idx != -1) {
                      final newStock = isIn
                          ? (_items[idx].currentStockUnits + qty)
                          : (_items[idx].currentStockUnits - qty)
                              .clamp(0.0, 1e12);
                      _items[idx] =
                          _items[idx].copyWith(currentStockUnits: newStock);
                    }
                    _movements.insert(
                      0,
                      _ConsumableMovement(
                        id: 'cmv-${DateTime.now().microsecondsSinceEpoch}',
                        consumableId: item.id,
                        consumableName: item.name,
                        type: type,
                        qtyUnits: qty,
                        unitCostMru: item.unitCostMru,
                        employeeName: empCtrl.text.trim().isEmpty
                            ? 'Magasin'
                            : empCtrl.text.trim(),
                        note: noteCtrl.text.trim(),
                        createdAt: DateTime.now(),
                      ),
                    );
                  });
                  _save();
                  Navigator.of(ctx).pop();
                  _toast(isIn
                      ? '✅ +${qty.toStringAsFixed(0)} ${item.purchaseUnit}(s) entré(s) en stock.'
                      : '📤 -${qty.toStringAsFixed(0)} ${item.purchaseUnit}(s) sorti(s) par ${empCtrl.text.trim()}.');
                },
                child: Text(isIn ? 'Valider Entrée' : 'Valider Sortie Dépôt'),
              ),
            ],
          );
        },
      ),
    );
    qtyCtrl.dispose();
    empCtrl.dispose();
    noteCtrl.dispose();
  }

  void _exportControlPdf(List<_ControlRow> rows) {
    final store = widget.store;
    final totalLoss = rows.fold<double>(0.0, (s, r) => s + r.lossMru);
    final alertCount = rows.where((r) => r.status == 'ALERT').length;
    final trHtml = rows.map((r) {
      final badge = switch (r.status) {
        'ALERT' => '<span style="color:#dc2626;font-weight:bold;">🔴 ALERTE VOL</span>',
        'WARN' => '<span style="color:#d97706;font-weight:bold;">🟠 SURCONSO</span>',
        'OK' => '<span style="color:#059669;font-weight:bold;">🟢 NORMAL</span>',
        _ => '<span style="color:#64748b;">📋 MANUEL</span>',
      };
      return '''
<tr>
  <td><b>${r.item.code}</b> · ${r.item.name}</td>
  <td>${_ruleLabel(r.item.linkRule, fam: r.item.linkedFamilyName)}</td>
  <td style="text-align:right;">${r.issuedUnits.toStringAsFixed(1)} ${r.item.purchaseUnit}<br><small>(${r.actualUsage.toStringAsFixed(0)} ${r.item.usageUnit})</small></td>
  <td style="text-align:right;">${r.theoreticalUsage.toStringAsFixed(0)} ${r.item.usageUnit}<br><small>(+${r.item.tolerancePercent.toStringAsFixed(0)}% tol.)</small></td>
  <td style="text-align:right;font-weight:bold;color:${r.lossMru > 0 ? '#dc2626' : '#059669'};">${r.lossMru > 0 ? '-${r.lossMru.toStringAsFixed(0)} MRU' : '0 MRU'}</td>
  <td style="text-align:center;">$badge</td>
</tr>''';
    }).join('\n');

    final html = '''<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8">
<title>Contrôle Consommables & Anti-Vol · ${store.tenantName}</title>
<style>
  body{font-family:Segoe UI,Arial,sans-serif;padding:24px;color:#0f172a;font-size:12px;}
  h1{font-size:18px;margin:0 0 4px;}
  .meta{color:#475569;margin-bottom:16px;}
  .kpis{display:flex;gap:12px;margin-bottom:16px;}
  .kpi{flex:1;border:1px solid #cbd5e1;border-radius:8px;padding:10px;}
  table{width:100%;border-collapse:collapse;}
  th,td{border:1px solid #cbd5e1;padding:7px 8px;}
  th{background:#0f172a;color:#fff;text-align:left;font-size:11px;}
</style></head><body>
<h1>🛡️ Rapport Contrôle Consommables & Anti-Vol — ${store.tenantName}</h1>
<div class="meta">Période : ${_periodLabel()} · Généré le ${DateTime.now().toString().substring(0, 16)}</div>
<div class="kpis">
  <div class="kpi"><div>Consommables suivis</div><b style="font-size:16px;">${rows.length}</b></div>
  <div class="kpi"><div>Alertes Anomalies 🔴</div><b style="font-size:16px;color:#dc2626;">$alertCount</b></div>
  <div class="kpi"><div>Perte estimée hors tolérance</div><b style="font-size:16px;color:#dc2626;">${totalLoss.toStringAsFixed(0)} MRU</b></div>
</div>
<table>
  <thead><tr><th>Consommable</th><th>Lien Caisse</th><th>Sorti Réel</th><th>Théorique Ventes</th><th>Perte Est.</th><th>Statut</th></tr></thead>
  <tbody>$trHtml</tbody>
</table>
</body></html>''';
    printReportA4Html('Controle_Consommables_${store.tenantCode}', html);
  }

  void _exportControlCsv(List<_ControlRow> rows) {
    final buf = StringBuffer(
      'Code;Consommable;Regle;Achats_Unites;Sorties_Unites;Usage_Reel;Ventes_Liees;Usage_Theorique;Tolerance_Pct;Excedent_Unites;Perte_MRU;Statut\n',
    );
    for (final r in rows) {
      buf.writeln(
        '${r.item.code};"${r.item.name}";"${_ruleLabel(r.item.linkRule, fam: r.item.linkedFamilyName)}";'
        '${r.purchasedUnits.toStringAsFixed(1)};${r.issuedUnits.toStringAsFixed(1)};'
        '${r.actualUsage.toStringAsFixed(0)};${r.linkedEvents};'
        '${r.theoreticalUsage.toStringAsFixed(0)};${r.item.tolerancePercent.toStringAsFixed(0)};'
        '${r.excessUnits.toStringAsFixed(1)};${r.lossMru.toStringAsFixed(0)};${r.status}',
      );
    }
    downloadTextFile(
      'controle_consommables_${DateTime.now().millisecondsSinceEpoch}.csv',
      buf.toString(),
    );
    _toast('✅ Export CSV téléchargé.');
  }

  void _shareControlWhatsApp(List<_ControlRow> rows) {
    final store = widget.store;
    final totalLoss = rows.fold<double>(0.0, (s, r) => s + r.lossMru);
    final alerts = rows.where((r) => r.status == 'ALERT').length;
    final sb = StringBuffer()
      ..writeln('🛡️ *Contrôle Consommables & Anti-Vol*')
      ..writeln('🏪 ${store.tenantName} · ${_periodLabel()}')
      ..writeln('━━━━━━━━━━━━━━━━━━');
    for (final r in rows) {
      final icon = switch (r.status) {
        'ALERT' => '🔴',
        'WARN' => '🟠',
        'OK' => '🟢',
        _ => '📋',
      };
      sb.writeln(
        '$icon *${r.item.name}*\n'
        '   Sorti: ${r.issuedUnits.toStringAsFixed(1)} ${r.item.purchaseUnit} (${r.actualUsage.toStringAsFixed(0)} ${r.item.usageUnit})'
        ' | Théo: ${r.theoreticalUsage.toStringAsFixed(0)}'
        '${r.lossMru > 0 ? ' | Perte: -${r.lossMru.toStringAsFixed(0)} MRU' : ''}',
      );
    }
    sb
      ..writeln('━━━━━━━━━━━━━━━━━━')
      ..writeln('⚠️ Alertes critiques : $alerts')
      ..writeln('💸 Perte estimée : ${totalLoss.toStringAsFixed(0)} MRU');
    final msg = sb.toString();
    showWhatsAppShareChooser(
      context: context,
      title: 'Contrôle Consommables (${_periodLabel()})',
      tenantCode: store.tenantCode,
      phone: store.storePhone,
      messageText: msg,
      onOpenWhatsApp: () {
        openExternalUrl('https://wa.me/?text=${Uri.encodeComponent(msg)}');
      },
      onExportPdf: () => _exportControlPdf(rows),
      onExportCsv: () => _exportControlCsv(rows),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([widget.store, widget.store.market]),
      builder: (context, _) {
        final p = FullTekThemes.paletteOf(context);
        final rows = _computeControlRows();
        final alertCount = rows.where((r) => r.status == 'ALERT').length;
        final warnCount = rows.where((r) => r.status == 'WARN').length;
        final totalLossMru = rows.fold<double>(0.0, (s, r) => s + r.lossMru);
        final totalIssuedCostMru = rows.fold<double>(
            0.0, (s, r) => s + (r.issuedUnits * r.item.unitCostMru));

        return Focus(
          onKeyEvent: (_, ev) {
            if (ev is! KeyDownEvent) return KeyEventResult.ignored;
            if (ModalRoute.of(context)?.isCurrent == false) {
              return KeyEventResult.ignored;
            }
            final primary = FocusManager.instance.primaryFocus;
            final fCtx = primary?.context;
            final editing = fCtx != null &&
                (fCtx.widget is EditableText ||
                    fCtx.findAncestorWidgetOfExactType<EditableText>() != null);
            if (editing) return KeyEventResult.ignored;
            final lk = ev.logicalKey;
            if (lk == LogicalKeyboardKey.arrowRight) {
              setState(() => _subTab = (_subTab + 1) % 3);
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.arrowLeft) {
              setState(() => _subTab = (_subTab + 2) % 3);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Bar: Tabs + Quick Actions
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          selected: _subTab == 0,
                          onSelected: (_) => setState(() => _subTab = 0),
                          label: Text(
                            '🛡️ Contrôle Anti-Vol${alertCount > 0 ? ' ($alertCount 🔴)' : ''}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                        ChoiceChip(
                          selected: _subTab == 1,
                          onSelected: (_) => setState(() => _subTab = 1),
                          label: Text(
                            '📦 Fiches Consommables (${_items.length})',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                        ChoiceChip(
                          selected: _subTab == 2,
                          onSelected: (_) => setState(() => _subTab = 2),
                          label: Text(
                            '📋 Entrées & Sorties Dépôt (${_movements.length})',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.add_box_rounded, size: 17),
                          label: const Text('Entrée Achat'),
                          onPressed: () =>
                              _openMovementDialog(type: 'IN_PURCHASE'),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFEA580C),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.outbox_rounded, size: 17),
                          label: const Text('Sortie Dépôt (Employé)'),
                          onPressed: () =>
                              _openMovementDialog(type: 'OUT_DEPOT'),
                        ),
                        FilledButton.icon(
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('Nouveau Consommable'),
                          onPressed: () => _openConsumableDialog(),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (_subTab == 0) ...[
                  // Period selector + Exports
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final entry in const [
                            ('TODAY', "Aujourd'hui"),
                            ('WEEK', '7 jours'),
                            ('MONTH', '30 jours'),
                            ('ALL', 'Tout'),
                          ])
                            ChoiceChip(
                              selected: _period == entry.$1,
                              onSelected: (_) =>
                                  setState(() => _period = entry.$1),
                              label: Text(entry.$2,
                                  style: const TextStyle(fontSize: 11.5)),
                            ),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          if (_items.isEmpty)
                            OutlinedButton.icon(
                              onPressed: _loadPresetTemplates,
                              icon: const Icon(Icons.auto_awesome_rounded,
                                  size: 16),
                              label: Text(_isMarket
                                  ? 'Charger Modèles Supermarché'
                                  : 'Charger Modèles Restaurant'),
                            ),
                          OutlinedButton.icon(
                            onPressed: rows.isEmpty
                                ? null
                                : () => _exportControlPdf(rows),
                            icon: const Icon(Icons.picture_as_pdf_rounded,
                                size: 16),
                            label: const Text('PDF A4'),
                          ),
                          OutlinedButton.icon(
                            onPressed: rows.isEmpty
                                ? null
                                : () => _exportControlCsv(rows),
                            icon: const Icon(Icons.table_chart_rounded,
                                size: 16),
                            label: const Text('CSV'),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: rows.isEmpty
                                ? null
                                : () => _shareControlWhatsApp(rows),
                            icon: const Icon(Icons.share_rounded, size: 16),
                            label: const Text('WhatsApp Propriétaire'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // KPI Cards
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _kpiCard(
                        p,
                        'Consommables suivis',
                        '${_items.length}',
                        Icons.inventory_2_rounded,
                        p.primary,
                      ),
                      _kpiCard(
                        p,
                        'Coût Sorties (${_periodLabel()})',
                        '${totalIssuedCostMru.toStringAsFixed(0)} MRU',
                        Icons.payments_rounded,
                        const Color(0xFF0284C7),
                      ),
                      _kpiCard(
                        p,
                        'Alertes Anomalies',
                        '$alertCount 🔴 · $warnCount 🟠',
                        Icons.warning_amber_rounded,
                        alertCount > 0
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF10B981),
                      ),
                      _kpiCard(
                        p,
                        'Perte Estimée Hors Tolérance',
                        '${totalLossMru.toStringAsFixed(0)} MRU',
                        Icons.trending_down_rounded,
                        totalLossMru > 0
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF10B981),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Comparative Table
                  Expanded(
                    child: rows.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.verified_user_outlined,
                                    size: 46, color: p.textMuted),
                                const SizedBox(height: 8),
                                Text(
                                  'Aucun consommable configuré.',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Créez vos consommables (Rouleaux Balance, Rouleaux 80mm, Barquettes, Boîtes Pizza, Sacs) pour détecter automatiquement les écarts et vols.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 12, color: p.textMuted),
                                ),
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: _loadPresetTemplates,
                                  icon: const Icon(Icons.auto_awesome_rounded,
                                      size: 17),
                                  label: Text(_isMarket
                                      ? 'Charger les 4 modèles Supermarché'
                                      : 'Charger les 3 modèles Restaurant'),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, i) => _buildControlRowCard(p, rows[i]),
                          ),
                  ),
                ] else if (_subTab == 1) ...[
                  Expanded(
                    child: _items.isEmpty
                        ? Center(
                            child: FilledButton.icon(
                              onPressed: _loadPresetTemplates,
                              icon: const Icon(Icons.auto_awesome_rounded),
                              label: const Text('Charger modèles recommandés'),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _items.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final it = _items[i];
                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: p.border),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color:
                                            p.primary.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        it.code,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w900,
                                          fontSize: 11.5,
                                          color: p.primary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            it.name,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13.5,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            '1 ${it.purchaseUnit} = ${it.yieldPerUnit.toStringAsFixed(0)} ${it.usageUnit}(s) · '
                                            '${it.unitCostMru.toStringAsFixed(0)} MRU/${it.purchaseUnit} · '
                                            '${_ruleLabel(it.linkRule, fam: it.linkedFamilyName)} · '
                                            'Tolérance +${it.tolerancePercent.toStringAsFixed(0)}%',
                                            style: TextStyle(
                                                fontSize: 11.5,
                                                color: p.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: p.surfaceAlt,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: p.border),
                                      ),
                                      child: Text(
                                        'Stock: ${it.currentStockUnits.toStringAsFixed(1)} ${it.purchaseUnit}',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: p.textPrimary),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    IconButton(
                                      tooltip: 'Entrée Achat',
                                      icon: const Icon(Icons.add_box_rounded,
                                          color: Color(0xFF10B981)),
                                      onPressed: () => _openMovementDialog(
                                          type: 'IN_PURCHASE', preset: it),
                                    ),
                                    IconButton(
                                      tooltip: 'Sortie Dépôt (Employé)',
                                      icon: const Icon(Icons.outbox_rounded,
                                          color: Color(0xFFEA580C)),
                                      onPressed: () => _openMovementDialog(
                                          type: 'OUT_DEPOT', preset: it),
                                    ),
                                    IconButton(
                                      tooltip: 'Modifier',
                                      icon: Icon(Icons.edit_rounded,
                                          color: p.primary),
                                      onPressed: () =>
                                          _openConsumableDialog(existing: it),
                                    ),
                                    IconButton(
                                      tooltip: 'Supprimer',
                                      icon: Icon(Icons.delete_outline_rounded,
                                          color: p.danger),
                                      onPressed: () {
                                        setState(() {
                                          _items.removeWhere(
                                              (x) => x.id == it.id);
                                        });
                                        _save();
                                      },
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ] else ...[
                  // Journal Entrées & Sorties Dépôt
                  Expanded(
                    child: _movements.isEmpty
                        ? Center(
                            child: Text(
                              'Aucune entrée ou sortie enregistrée pour le moment.',
                              style: TextStyle(color: p.textMuted),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _movements.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 6),
                            itemBuilder: (_, i) {
                              final m = _movements[i];
                              final isIn = m.type == 'IN_PURCHASE';
                              final dt =
                                  '${m.createdAt.day.toString().padLeft(2, '0')}/${m.createdAt.month.toString().padLeft(2, '0')} '
                                  '${m.createdAt.hour.toString().padLeft(2, '0')}:${m.createdAt.minute.toString().padLeft(2, '0')}';
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: p.border),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      isIn
                                          ? Icons.arrow_downward_rounded
                                          : Icons.arrow_upward_rounded,
                                      color: isIn
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFEA580C),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${isIn ? 'Entrée Achat' : 'Sortie Dépôt'} · ${m.consumableName}',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                color: p.textPrimary),
                                          ),
                                          Text(
                                            '$dt · Employé : ${m.employeeName}${m.note.isNotEmpty ? ' · ${m.note}' : ''}',
                                            style: TextStyle(
                                                fontSize: 11.5,
                                                color: p.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '${isIn ? '+' : '-'}${m.qtyUnits.toStringAsFixed(1)} u',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13.5,
                                        color: isIn
                                            ? const Color(0xFF10B981)
                                            : const Color(0xFFEA580C),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _kpiCard(
      PosPalette p, String label, String value, IconData icon, Color accent) {
    return Container(
      width: 215,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: accent, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.textMuted)),
                Text(value,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                        color: p.textPrimary)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlRowCard(PosPalette p, _ControlRow r) {
    final (badgeText, badgeColor) = switch (r.status) {
      'ALERT' => ('🔴 ALERTE VOL / ANOMALIE', const Color(0xFFDC2626)),
      'WARN' => ('🟠 SURCONSO À SURVEILLER', const Color(0xFFD97706)),
      'OK' => ('🟢 NORMAL', const Color(0xFF059669)),
      _ => ('📋 SUIVI MANUEL', const Color(0xFF64748B)),
    };

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: r.status == 'ALERT'
              ? const Color(0xFFDC2626).withValues(alpha: 0.65)
              : p.border,
          width: r.status == 'ALERT' ? 1.6 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${r.item.code} · ${r.item.name}',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13.5,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${_ruleLabel(r.item.linkRule, fam: r.item.linkedFamilyName)} · '
                  'Stock actuel : ${r.item.currentStockUnits.toStringAsFixed(1)} ${r.item.purchaseUnit}',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Sorti : ${r.issuedUnits.toStringAsFixed(1)} ${r.item.purchaseUnit}',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: p.textPrimary),
                ),
                Text(
                  '(${r.actualUsage.toStringAsFixed(0)} ${r.item.usageUnit})',
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  r.status == 'MANUAL'
                      ? '—'
                      : 'Théo : ${r.theoreticalUsage.toStringAsFixed(0)} ${r.item.usageUnit}',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: p.textPrimary),
                ),
                Text(
                  r.status == 'MANUAL'
                      ? 'Hors caisse'
                      : '${r.linkedEvents} vente(s) · tol. +${r.item.tolerancePercent.toStringAsFixed(0)}%',
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: badgeColor,
                  ),
                ),
              ),
              if (r.lossMru > 0) ...[
                const SizedBox(height: 4),
                Text(
                  'Perte : -${r.lossMru.toStringAsFixed(0)} MRU (-${r.excessUnits.toStringAsFixed(1)} ${r.item.purchaseUnit})',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
