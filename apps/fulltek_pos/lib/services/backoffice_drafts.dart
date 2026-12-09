import 'dart:convert';
import 'local_storage.dart';

/// Persistent Back-Office Draft ("Mise en attente") for long multi-line
/// documents: Supplier Stock Receptions ('PURCHASE') and B2B Sales ('INVOICE').
class BackOfficeDraft {
  final String id;
  final String kind; // 'PURCHASE' | 'INVOICE'
  final String docType; // 'ACHAT' | 'DEVIS' | 'BL' | 'FACTURE'
  final String tierName;
  final int itemCount;
  final double totalMru;
  final DateTime updatedAt;
  final Map<String, dynamic> payload;

  const BackOfficeDraft({
    required this.id,
    required this.kind,
    required this.docType,
    required this.tierName,
    required this.itemCount,
    required this.totalMru,
    required this.updatedAt,
    required this.payload,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'docType': docType,
        'tierName': tierName,
        'itemCount': itemCount,
        'totalMru': totalMru,
        'updatedAt': updatedAt.toIso8601String(),
        'payload': payload,
      };

  factory BackOfficeDraft.fromJson(Map<String, dynamic> j) => BackOfficeDraft(
        id: '${j['id'] ?? ''}',
        kind: '${j['kind'] ?? 'INVOICE'}',
        docType: '${j['docType'] ?? 'FACTURE'}',
        tierName: '${j['tierName'] ?? ''}',
        itemCount: (j['itemCount'] as num?)?.toInt() ?? 0,
        totalMru: (j['totalMru'] as num?)?.toDouble() ?? 0.0,
        updatedAt:
            DateTime.tryParse('${j['updatedAt'] ?? ''}') ?? DateTime.now(),
        payload: j['payload'] is Map
            ? Map<String, dynamic>.from(j['payload'] as Map)
            : <String, dynamic>{},
      );
}

class BackOfficeDraftStore {
  static String _key(String tenantCode) =>
      tenantCode.trim().isNotEmpty
          ? 'fulltek_bo_drafts_v1_${tenantCode.trim()}'
          : 'fulltek_bo_drafts_v1';

  static List<BackOfficeDraft> load(String tenantCode, {String? kind}) {
    final raw = localStorageRead(_key(tenantCode));
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      final out = list
          .whereType<Map>()
          .map((m) => BackOfficeDraft.fromJson(Map<String, dynamic>.from(m)))
          .where((d) => kind == null || d.kind == kind)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return out;
    } catch (_) {
      return [];
    }
  }

  static void upsert(String tenantCode, BackOfficeDraft draft) {
    final all = load(tenantCode);
    all.removeWhere((d) => d.id == draft.id);
    all.insert(0, draft);
    localStorageWrite(
      _key(tenantCode),
      jsonEncode(all.take(60).map((d) => d.toJson()).toList()),
    );
  }

  static void remove(String tenantCode, String draftId) {
    final all = load(tenantCode);
    all.removeWhere((d) => d.id == draftId);
    localStorageWrite(
      _key(tenantCode),
      jsonEncode(all.map((d) => d.toJson()).toList()),
    );
  }
}
