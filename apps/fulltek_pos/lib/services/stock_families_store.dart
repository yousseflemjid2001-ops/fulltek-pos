import 'dart:convert';
import 'package:flutter/material.dart';
import '../state/pos_store.dart';
import 'local_storage.dart';

/// Famille de Marchandises (Stock) — Code Famille + Désignation.
class StockFamily {
  final String code;
  final String name;

  const StockFamily({
    required this.code,
    required this.name,
  });

  String get displayLabel => '$code — $name';

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
      };

  factory StockFamily.fromJson(Map<String, dynamic> j) => StockFamily(
        code: '${j['code'] ?? ''}'.trim().toUpperCase(),
        name: '${j['name'] ?? ''}'.trim(),
      );
}

class StockFamiliesStore {
  static String _famKey(String tenantCode) => tenantCode.trim().isNotEmpty
      ? 'fulltek_stock_families_v1_${tenantCode.trim()}'
      : 'fulltek_stock_families_v1';

  static String _mapKey(String tenantCode) => tenantCode.trim().isNotEmpty
      ? 'fulltek_stock_family_map_v1_${tenantCode.trim()}'
      : 'fulltek_stock_family_map_v1';

  static List<StockFamily> loadFamilies(String tenantCode) {
    final raw = localStorageRead(_famKey(tenantCode));
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final list = decoded
          .whereType<Map>()
          .map((m) => StockFamily.fromJson(Map<String, dynamic>.from(m)))
          .where((f) => f.code.isNotEmpty && f.name.isNotEmpty)
          .toList()
        ..sort((a, b) => a.code.compareTo(b.code));
      return list;
    } catch (_) {
      return [];
    }
  }

  static void saveFamilies(String tenantCode, List<StockFamily> families) {
    final sorted = List<StockFamily>.from(families)
      ..sort((a, b) => a.code.compareTo(b.code));
    localStorageWrite(
      _famKey(tenantCode),
      jsonEncode(sorted.map((f) => f.toJson()).toList()),
    );
  }

  static String nextFamilyCode(String tenantCode) {
    final families = loadFamilies(tenantCode);
    int maxSeq = families.length;
    for (final f in families) {
      final m = RegExp(r'(\d+)$').firstMatch(f.code);
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxSeq) maxSeq = n;
      }
    }
    return 'FAM-${(maxSeq + 1).toString().padLeft(3, '0')}';
  }

  static void upsertFamily(
    String tenantCode, {
    required String code,
    required String name,
    String? previousCode,
  }) {
    final cleanCode = code.trim().toUpperCase();
    final cleanName = name.trim();
    if (cleanCode.isEmpty || cleanName.isEmpty) return;

    final families = loadFamilies(tenantCode);
    families.removeWhere(
      (f) =>
          f.code == cleanCode ||
          (previousCode != null && f.code == previousCode.trim().toUpperCase()),
    );
    families.add(StockFamily(code: cleanCode, name: cleanName));
    saveFamilies(tenantCode, families);

    if (previousCode != null &&
        previousCode.trim().isNotEmpty &&
        previousCode.trim().toUpperCase() != cleanCode) {
      final oldC = previousCode.trim().toUpperCase();
      final map = loadAssignments(tenantCode);
      bool changed = false;
      map.updateAll((k, v) {
        if (v == oldC) {
          changed = true;
          return cleanCode;
        }
        return v;
      });
      if (changed) saveAssignments(tenantCode, map);
    }
  }

  static void deleteFamily(String tenantCode, String code) {
    final cleanCode = code.trim().toUpperCase();
    final families = loadFamilies(tenantCode)
      ..removeWhere((f) => f.code == cleanCode);
    saveFamilies(tenantCode, families);

    final map = loadAssignments(tenantCode);
    map.removeWhere((_, v) => v == cleanCode);
    saveAssignments(tenantCode, map);
  }

  static Map<String, String> loadAssignments(String tenantCode) {
    final raw = localStorageRead(_mapKey(tenantCode));
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map(
        (k, v) => MapEntry(k.toString(), v.toString().trim().toUpperCase()),
      );
    } catch (_) {
      return {};
    }
  }

  static void saveAssignments(String tenantCode, Map<String, String> map) {
    localStorageWrite(_mapKey(tenantCode), jsonEncode(map));
  }

  static void assignIngredient(
    String tenantCode, {
    required String ingredientId,
    String? sku,
    String? familyCode,
  }) {
    final map = loadAssignments(tenantCode);
    final code = (familyCode ?? '').trim().toUpperCase();
    if (code.isEmpty) {
      map.remove(ingredientId);
      if (sku != null && sku.trim().isNotEmpty) {
        map.remove('sku:${sku.trim().toUpperCase()}');
      }
    } else {
      map[ingredientId] = code;
      if (sku != null && sku.trim().isNotEmpty) {
        map['sku:${sku.trim().toUpperCase()}'] = code;
      }
    }
    saveAssignments(tenantCode, map);
  }

  static String? familyCodeFor(
    String tenantCode, {
    required String ingredientId,
    String sku = '',
    Map<String, String>? cachedMap,
  }) {
    final map = cachedMap ?? loadAssignments(tenantCode);
    final byId = map[ingredientId];
    if (byId != null && byId.isNotEmpty) return byId;
    if (sku.trim().isNotEmpty) {
      final bySku = map['sku:${sku.trim().toUpperCase()}'];
      if (bySku != null && bySku.isNotEmpty) return bySku;
    }
    return null;
  }

  static StockFamily? familyFor(
    String tenantCode, {
    required String ingredientId,
    String sku = '',
    List<StockFamily>? cachedFamilies,
    Map<String, String>? cachedMap,
  }) {
    final code = familyCodeFor(
      tenantCode,
      ingredientId: ingredientId,
      sku: sku,
      cachedMap: cachedMap,
    );
    if (code == null) return null;
    final list = cachedFamilies ?? loadFamilies(tenantCode);
    for (final f in list) {
      if (f.code == code) return f;
    }
    return StockFamily(code: code, name: code);
  }
}

/// Dialog de gestion des Familles de Marchandises (Code Famille + Désignation)
/// avec affectation rapide des articles du stock.
Future<void> showStockFamiliesManagerDialog(
  BuildContext context,
  PosStore store, {
  VoidCallback? onChanged,
}) async {
  final codeCtrl = TextEditingController(
      text: StockFamiliesStore.nextFamilyCode(store.tenantCode));
  final nameCtrl = TextEditingController();
  String? editingOldCode;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        final families = StockFamiliesStore.loadFamilies(store.tenantCode);
        final map = StockFamiliesStore.loadAssignments(store.tenantCode);

        int countFor(String code) => store.ingredients
            .where((ing) =>
                StockFamiliesStore.familyCodeFor(
                  store.tenantCode,
                  ingredientId: ing.id,
                  sku: ing.sku,
                  cachedMap: map,
                ) ==
                code)
            .length;

        void openAssignDialog(StockFamily fam) {
          String q = '';
          showDialog<void>(
            context: ctx,
            builder: (aCtx) => StatefulBuilder(
              builder: (aCtx, setA) {
                final curMap = StockFamiliesStore.loadAssignments(store.tenantCode);
                final filtered = store.ingredients.where((ing) {
                  if (q.trim().isEmpty) return true;
                  final qq = q.trim().toLowerCase();
                  return ing.nameFr.toLowerCase().contains(qq) ||
                      ing.sku.toLowerCase().contains(qq) ||
                      ing.barcode.toLowerCase().contains(qq);
                }).toList();
                return AlertDialog(
                  title: Text('Affecter marchandises · ${fam.displayLabel}',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w900)),
                  content: SizedBox(
                    width: 480,
                    height: 380,
                    child: Column(
                      children: [
                        TextField(
                          onChanged: (v) => setA(() => q = v),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search, size: 18),
                            hintText: 'Rechercher article, SKU ou code-barres...',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: filtered.isEmpty
                              ? const Center(
                                  child: Text('Aucune marchandise trouvée.'))
                              : ListView.builder(
                                  itemCount: filtered.length,
                                  itemBuilder: (_, idx) {
                                    final ing = filtered[idx];
                                    final curCode =
                                        StockFamiliesStore.familyCodeFor(
                                      store.tenantCode,
                                      ingredientId: ing.id,
                                      sku: ing.sku,
                                      cachedMap: curMap,
                                    );
                                    final checked = curCode == fam.code;
                                    return CheckboxListTile(
                                      dense: true,
                                      value: checked,
                                      title: Text(ing.nameFr,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13)),
                                      subtitle: Text(
                                        'SKU: ${ing.sku}${ing.barcode.isNotEmpty ? ' · CB: ${ing.barcode}' : ''}${curCode != null && !checked ? ' · Actuel: [$curCode]' : ''}',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      onChanged: (v) {
                                        StockFamiliesStore.assignIngredient(
                                          store.tenantCode,
                                          ingredientId: ing.id,
                                          sku: ing.sku,
                                          familyCode:
                                              (v == true) ? fam.code : '',
                                        );
                                        setA(() {});
                                        setD(() {});
                                        onChanged?.call();
                                      },
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    FilledButton(
                      onPressed: () => Navigator.of(aCtx).pop(),
                      child: const Text('Terminé'),
                    ),
                  ],
                );
              },
            ),
          );
        }

        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.category_rounded, color: Colors.indigo, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Familles de Marchandises (Stock)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 130,
                      child: TextField(
                        controller: codeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'Réf. Famille (auto)',
                          hintText: 'FAM-001',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: nameCtrl,
                        autofocus: true,
                        decoration: const InputDecoration(
                          labelText: 'Désignation Famille *',
                          hintText: 'ex: Produits Laitiers, Boissons...',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () {
                        final n = nameCtrl.text.trim();
                        if (n.isEmpty) return;
                        final c = codeCtrl.text.trim().isEmpty
                            ? StockFamiliesStore.nextFamilyCode(
                                store.tenantCode)
                            : codeCtrl.text.trim().toUpperCase();
                        StockFamiliesStore.upsertFamily(
                          store.tenantCode,
                          code: c,
                          name: n,
                          previousCode: editingOldCode,
                        );
                        nameCtrl.clear();
                        editingOldCode = null;
                        codeCtrl.text =
                            StockFamiliesStore.nextFamilyCode(store.tenantCode);
                        setD(() {});
                        onChanged?.call();
                      },
                      icon: Icon(
                        editingOldCode != null ? Icons.save : Icons.add,
                        size: 16,
                      ),
                      label: Text(editingOldCode != null ? 'Modifier' : 'Ajouter'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 290,
                  child: families.isEmpty
                      ? const Center(
                          child: Text(
                            'Aucune famille de marchandises.\nCréez une famille avec son Code (ex: BOIS, EPIC, EMBAL) et sa Désignation.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.blueGrey),
                          ),
                        )
                      : ListView.separated(
                          itemCount: families.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final f = families[idx];
                            final cnt = countFor(f.code);
                            return ListTile(
                              dense: true,
                              leading: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.indigo.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                      color:
                                          Colors.indigo.withValues(alpha: 0.4)),
                                ),
                                child: Text(
                                  f.code,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12,
                                    color: Colors.indigo,
                                  ),
                                ),
                              ),
                              title: Text(f.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13)),
                              subtitle: Text('$cnt marchandise(s) affectée(s)',
                                  style: const TextStyle(fontSize: 11.5)),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () => openAssignDialog(f),
                                    child: const Text('Affecter',
                                        style: TextStyle(fontSize: 11.5)),
                                  ),
                                  IconButton(
                                    tooltip: 'Modifier',
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 18),
                                    onPressed: () {
                                      editingOldCode = f.code;
                                      codeCtrl.text = f.code;
                                      nameCtrl.text = f.name;
                                      setD(() {});
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Supprimer',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: Colors.redAccent),
                                    onPressed: () {
                                      StockFamiliesStore.deleteFamily(
                                          store.tenantCode, f.code);
                                      setD(() {});
                                      onChanged?.call();
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer'),
            ),
          ],
        );
      },
    ),
  );

  codeCtrl.dispose();
  nameCtrl.dispose();
}
