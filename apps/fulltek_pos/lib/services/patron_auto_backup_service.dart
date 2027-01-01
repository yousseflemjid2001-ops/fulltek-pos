import 'dart:async';
import 'dart:async';
import 'dart:convert';
import '../state/pos_store.dart';
import 'daily_backup_service.dart';
import 'export_helper.dart';
import 'local_storage.dart';

class PatronAutoBackupEntry {
  final String timestampIso;
  final String trigger; // 'AUTO' | 'MANUEL'
  final String postLabel;
  final List<String> files;

  const PatronAutoBackupEntry({
    required this.timestampIso,
    required this.trigger,
    required this.postLabel,
    required this.files,
  });

  Map<String, dynamic> toJson() => {
        'timestampIso': timestampIso,
        'trigger': trigger,
        'postLabel': postLabel,
        'files': files,
      };

  factory PatronAutoBackupEntry.fromJson(Map<String, dynamic> j) =>
      PatronAutoBackupEntry(
        timestampIso: '${j['timestampIso'] ?? ''}',
        trigger: '${j['trigger'] ?? 'AUTO'}',
        postLabel: '${j['postLabel'] ?? 'Poste Patron'}',
        files: ((j['files'] as List?) ?? const []).map((e) => '$e').toList(),
      );
}

class PatronAutoBackupConfig {
  final bool enabled;
  final String postLabel;
  final int frequencyPerDay; // 1 | 2
  final String time1; // HH:mm ex: 14:00
  final String time2; // HH:mm ex: 23:00
  final bool includeDatabaseJson;
  final bool includeReportsPack;
  final String lastSlotKey;
  final List<PatronAutoBackupEntry> history;

  const PatronAutoBackupConfig({
    this.enabled = false,
    this.postLabel = 'Poste Patron · Bureau Direction',
    this.frequencyPerDay = 2,
    this.time1 = '14:00',
    this.time2 = '23:00',
    this.includeDatabaseJson = true,
    this.includeReportsPack = true,
    this.lastSlotKey = '',
    this.history = const [],
  });

  PatronAutoBackupConfig copyWith({
    bool? enabled,
    String? postLabel,
    int? frequencyPerDay,
    String? time1,
    String? time2,
    bool? includeDatabaseJson,
    bool? includeReportsPack,
    String? lastSlotKey,
    List<PatronAutoBackupEntry>? history,
  }) =>
      PatronAutoBackupConfig(
        enabled: enabled ?? this.enabled,
        postLabel: postLabel ?? this.postLabel,
        frequencyPerDay: frequencyPerDay ?? this.frequencyPerDay,
        time1: time1 ?? this.time1,
        time2: time2 ?? this.time2,
        includeDatabaseJson: includeDatabaseJson ?? this.includeDatabaseJson,
        includeReportsPack: includeReportsPack ?? this.includeReportsPack,
        lastSlotKey: lastSlotKey ?? this.lastSlotKey,
        history: history ?? this.history,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'postLabel': postLabel,
        'frequencyPerDay': frequencyPerDay,
        'time1': time1,
        'time2': time2,
        'includeDatabaseJson': includeDatabaseJson,
        'includeReportsPack': includeReportsPack,
        'lastSlotKey': lastSlotKey,
        'history': history.take(12).map((e) => e.toJson()).toList(),
      };

  factory PatronAutoBackupConfig.fromJson(Map<String, dynamic> j) =>
      PatronAutoBackupConfig(
        enabled: j['enabled'] == true,
        postLabel: '${j['postLabel'] ?? 'Poste Patron · Bureau Direction'}',
        frequencyPerDay: ((j['frequencyPerDay'] ?? 2) as num).toInt().clamp(1, 2),
        time1: '${j['time1'] ?? '14:00'}',
        time2: '${j['time2'] ?? '23:00'}',
        includeDatabaseJson: j['includeDatabaseJson'] != false,
        includeReportsPack: j['includeReportsPack'] != false,
        lastSlotKey: '${j['lastSlotKey'] ?? ''}',
        history: ((j['history'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) =>
                PatronAutoBackupEntry.fromJson(m.cast<String, dynamic>()))
            .toList(),
      );
}

/// Service de Sauvegarde Automatique locale réservé au Poste Propriétaire (ou Poste désigné).
/// Enregistre 1 ou 2 fois/jour :
/// 1. La base de données complète restaurable (.fulltek.json)
/// 2. Le Pack Rapports ERP Complet (.html consultable hors-ligne)
class PatronAutoBackupService {
  PatronAutoBackupService._();
  static final PatronAutoBackupService instance = PatronAutoBackupService._();

  Timer? _schedulerTimer;
  PosStore? _boundStore;

  String _storageKeyFor(PosStore store) {
    final tc = store.tenantCode.trim().isEmpty
        ? 'default'
        : store.tenantCode.trim().toLowerCase();
    return 'fulltek_patron_autobackup_v1_$tc';
  }

  PatronAutoBackupConfig loadConfig(PosStore store) {
    try {
      final raw = localStorageRead(_storageKeyFor(store));
      if (raw != null && raw.trim().isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        return PatronAutoBackupConfig.fromJson(map);
      }
    } catch (_) {}
    final term = store.market.activeTerminal;
    return PatronAutoBackupConfig(
      postLabel: '${term.code} · ${term.name}',
    );
  }

  void saveConfig(PosStore store, PatronAutoBackupConfig cfg) {
    try {
      localStorageWrite(_storageKeyFor(store), jsonEncode(cfg.toJson()));
    } catch (_) {}
  }

  void ensureSchedulerRunning(PosStore store) {
    _boundStore = store;
    if (_schedulerTimer != null) return;
    _schedulerTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      final s = _boundStore;
      if (s == null || !s.accountLoggedIn) return;
      _checkScheduledSlots(s);
    });
  }

  void _checkScheduledSlots(PosStore store) {
    final cfg = loadConfig(store);
    if (!cfg.enabled) return;
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final curHm = '$hh:$mm';
    final dayKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    final slots = cfg.frequencyPerDay == 1
        ? <String>[cfg.time2]
        : <String>[cfg.time1, cfg.time2];

    for (final slot in slots) {
      if (slot == curHm) {
        final slotKey = '${dayKey}_$slot';
        if (cfg.lastSlotKey != slotKey) {
          runBackupNow(store, trigger: 'AUTO ($slot)', slotKey: slotKey);
        }
        break;
      }
    }
  }

  String _buildErpReportsPackHtml(PosStore store, DateTime now) {
    const esc = HtmlEscape();
    final mkt = store.market;
    final isMarket = store.tenantModule.toLowerCase() == 'market';
    final todayStart = DateTime(now.year, now.month, now.day);

    final todayOrders = store.completedOrders
        .where((o) => (o.paidAt ?? o.createdAt).isAfter(todayStart))
        .toList();
    final todayCaOrders =
        todayOrders.fold<double>(0, (s, o) => s + o.netTotal);
    final totalCaOrders =
        store.completedOrders.fold<double>(0, (s, o) => s + o.netTotal);

    final totalCreances411 =
        store.karniCustomers.fold<double>(0, (s, c) => s + c.balanceDueMru);
    final totalDettes401 =
        store.restoSuppliers.fold<double>(0, (s, sup) => s + sup.balanceDueMru);
    final totalPurchases =
        store.restoPurchases.fold<double>(0, (s, p) => s + p.totalTtcMru);
    final totalExpenses =
        store.restoExpenses.fold<double>(0, (s, e) => s + e.amountMru);

    final stockValue = isMarket
        ? mkt.articles.fold<double>(
            0, (s, a) => s + (a.currentStockBaseUnit * a.pmpCostMru))
        : store.ingredients.fold<double>(
            0, (s, i) => s + (i.currentStock * i.pmpCostMru));
    final stockCount = isMarket ? mkt.articles.length : store.ingredients.length;

    final topClients = List.of(store.karniCustomers)
      ..sort((a, b) => b.balanceDueMru.compareTo(a.balanceDueMru));
    final clientRows = topClients
        .where((c) => c.balanceDueMru > 0 || c.prepaidBalanceMru > 0)
        .take(40)
        .map((c) =>
            '<tr><td>${esc.convert(c.accountRef)}</td><td>${esc.convert(c.name)}</td><td>${esc.convert(c.phone)}</td><td class="num">${c.balanceDueMru.toStringAsFixed(0)} MRU</td><td class="num">${c.prepaidBalanceMru.toStringAsFixed(0)} MRU</td></tr>')
        .join('');

    final supRows = store.restoSuppliers
        .take(40)
        .map((s) =>
            '<tr><td>401-${s.id.toString().padLeft(4, '0')}</td><td>${esc.convert(s.name)}</td><td>${esc.convert(s.phone)}</td><td class="num">${s.balanceDueMru.toStringAsFixed(0)} MRU</td></tr>')
        .join('');

    final auditRows = store.auditEvents
        .take(30)
        .map((a) =>
            '<tr><td>${esc.convert(a.timestamp.toIso8601String().substring(0, 16).replaceAll('T', ' '))}</td><td>${esc.convert(a.staffName)}</td><td>${esc.convert(a.action)}</td><td>${esc.convert(a.comment)}</td></tr>')
        .join('');

    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    return '''<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8" />
<title>Pack Rapports ERP — ${esc.convert(store.tenantName)} ($dateStr)</title>
<style>
  body { font-family: 'Segoe UI', Arial, sans-serif; color: #0f172a; margin: 24px; font-size: 12px; }
  h1 { margin: 0 0 4px; font-size: 20px; }
  .meta { color: #475569; margin-bottom: 16px; }
  .grid { display: grid; grid-template-columns: repeat(4, 1fr); gap: 10px; margin-bottom: 18px; }
  .kpi { background: #f8fafc; border: 1px solid #cbd5e1; border-left: 4px solid #059669; border-radius: 8px; padding: 10px; }
  .kpi b { display: block; font-size: 16px; color: #059669; }
  h2 { background: #f1f5f9; border-left: 4px solid #0ea5e9; padding: 6px 10px; font-size: 13.5px; margin: 16px 0 8px; }
  table { width: 100%; border-collapse: collapse; margin-bottom: 12px; }
  th { background: #0f172a; color: #fff; padding: 6px 8px; text-align: left; font-size: 11px; }
  td { padding: 5px 8px; border-bottom: 1px solid #e2e8f0; }
  td.num, th.num { text-align: right; font-variant-numeric: tabular-nums; }
  tr:nth-child(even) td { background: #f8fafc; }
</style>
</head>
<body>
  <h1>📊 ${esc.convert(store.tenantName)} — Pack Rapports ERP (Sauvegarde Automatique)</h1>
  <div class="meta">Archive générée le $dateStr · Module : ${isMarket ? 'Full·Tek Market' : 'Full·Tek Resto'} · Poste : ${esc.convert(mkt.activeTerminal.code)} (${esc.convert(mkt.activeTerminal.name)})</div>

  <div class="grid">
    <div class="kpi">CA Caisse (Jour)<b>${todayCaOrders.toStringAsFixed(0)} MRU</b><span>${todayOrders.length} ticket(s)</span></div>
    <div class="kpi">CA Caisse (Cumul)<b>${totalCaOrders.toStringAsFixed(0)} MRU</b><span>${store.completedOrders.length} ticket(s)</span></div>
    <div class="kpi">Créances Clients (411)<b>${totalCreances411.toStringAsFixed(0)} MRU</b><span>${store.karniCustomers.length} compte(s)</span></div>
    <div class="kpi">Dettes Fournisseurs (401)<b>${totalDettes401.toStringAsFixed(0)} MRU</b><span>${store.restoSuppliers.length} fournisseur(s)</span></div>
    <div class="kpi">Volume Achats TTC<b>${totalPurchases.toStringAsFixed(0)} MRU</b><span>${store.restoPurchases.length} réception(s)</span></div>
    <div class="kpi">Charges / Dépenses<b>${totalExpenses.toStringAsFixed(0)} MRU</b><span>${store.restoExpenses.length} écriture(s)</span></div>
    <div class="kpi">Valeur Stock (PMP)<b>${stockValue.toStringAsFixed(0)} MRU</b><span>$stockCount article(s)</span></div>
    <div class="kpi">Événements Audit<b>${store.auditEvents.length}</b><span>Journal anti-fraude</span></div>
  </div>

  <h2>1. Balance Clients (Comptes 411)</h2>
  <table><thead><tr><th>Compte</th><th>Client</th><th>Téléphone</th><th class="num">Débit (Créance)</th><th class="num">Crédit (Avance)</th></tr></thead>
  <tbody>${clientRows.isEmpty ? '<tr><td colspan="5">Aucun solde client en cours.</td></tr>' : clientRows}</tbody></table>

  <h2>2. Balance Fournisseurs (Comptes 401)</h2>
  <table><thead><tr><th>Compte</th><th>Fournisseur</th><th>Téléphone</th><th class="num">Solde Dû (MRU)</th></tr></thead>
  <tbody>${supRows.isEmpty ? '<tr><td colspan="4">Aucun fournisseur enregistré.</td></tr>' : supRows}</tbody></table>

  <h2>3. Derniers Événements du Journal d’Audit Anti-Fraude</h2>
  <table><thead><tr><th>Date / Heure</th><th>Utilisateur</th><th>Action</th><th>Détails</th></tr></thead>
  <tbody>${auditRows.isEmpty ? '<tr><td colspan="4">Aucun événement enregistré.</td></tr>' : auditRows}</tbody></table>
</body>
</html>''';
  }

  /// Exécute immédiatement la sauvegarde (Base JSON et/ou Pack Rapports ERP HTML)
  /// et journalise l'opération dans l'historique local de ce poste.
  PatronAutoBackupEntry runBackupNow(
    PosStore store, {
    String trigger = 'MANUEL',
    String? slotKey,
  }) {
    final cfg = loadConfig(store);
    final now = DateTime.now();
    final stamp =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}h${now.minute.toString().padLeft(2, '0')}';
    final slug = store.tenantCode
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]'), '_');
    final safeSlug = slug.isEmpty ? 'fulltek' : slug;
    final generatedFiles = <String>[
      'C:\\FullTek\\Backups\\${store.tenantCode}\\${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
    ];

    // Priorité absolue : sauvegarde silencieuse dans C:\FullTek\Backups\<TENANT>\<DATE>\ via Print Bridge v2.7.9+
    // (évite de saturer Téléchargements ; fallback navigateur uniquement si le Bridge est absent).
    unawaited(
      saveDailyBackupToBridge(store).then((res) {
        if (!res.ok) {
          if (cfg.includeDatabaseJson) {
            downloadTextFile(
              'FullTek_Base_${safeSlug}_$stamp.fulltek.json',
              store.exportFullLocalBackupJson(),
              mimeType: 'application/json;charset=utf-8',
            );
          }
          if (cfg.includeReportsPack) {
            downloadTextFile(
              'FullTek_Rapports_${safeSlug}_$stamp.html',
              _buildErpReportsPackHtml(store, now),
              mimeType: 'text/html;charset=utf-8',
            );
          }
        }
      }),
    );

    final entry = PatronAutoBackupEntry(
      timestampIso: now.toIso8601String(),
      trigger: trigger,
      postLabel: cfg.postLabel,
      files: generatedFiles,
    );
    final nextHistory = [entry, ...cfg.history].take(12).toList();
    saveConfig(
      store,
      cfg.copyWith(
        lastSlotKey: slotKey ?? cfg.lastSlotKey,
        history: nextHistory,
      ),
    );
    return entry;
  }
}
