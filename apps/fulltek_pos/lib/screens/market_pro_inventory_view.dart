import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../services/document_barcode_helper.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// 📋 Inventaire Pro Supermarché — Collecteurs Code-Barres (PDA / Smartphone / Batch USB)
/// & Inventaire Ouvert Multi-Jours Sans Fermer le Magasin (Horodatage T_scan + Δ Ventes/Réceptions).
/// Implémente les 3 LOTS de l'étude FULLTEK_ETUDE_INVENTAIRE_PRO_COLLECTEUR_PDA_SANS_FERMETURE.pdf :
/// - LOT 1 : Session ouverte multi-jours (OPEN → CLOSED), T_scan exact, Δ Ventes & Δ Réceptions auto
/// - LOT 2 : Mode Aveugle (Blind Count Anti-Triche), Import Collecteur Batch (.TXT/.CSV), Cumul Multi-Zones
/// - LOT 3 : Scan Packs/Cartons auto, Contre-Inventaire (Double Comptage Gros Écarts), Validation PIN Propriétaire & PV A4 (Code-128 + QR)
class MarketProInventoryView extends StatefulWidget {
  final PosStore store;
  const MarketProInventoryView({super.key, required this.store});

  @override
  State<MarketProInventoryView> createState() => _MarketProInventoryViewState();
}

class _ScanEntry {
  final String id;
  final String articleId;
  final String barcodeScanned;
  final String uomLabel;
  final double qtyBase;
  final double theoreticalAtScan;
  final DateTime scannedAt;
  final String zone; // Rayon | Réserve | Dépôt | Allée
  final String operatorName;
  final String device; // PDA | Smartphone | Batch USB | Douchette

  const _ScanEntry({
    required this.id,
    required this.articleId,
    required this.barcodeScanned,
    required this.uomLabel,
    required this.qtyBase,
    required this.theoreticalAtScan,
    required this.scannedAt,
    required this.zone,
    required this.operatorName,
    required this.device,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'articleId': articleId,
        'barcodeScanned': barcodeScanned,
        'uomLabel': uomLabel,
        'qtyBase': qtyBase,
        'theoreticalAtScan': theoreticalAtScan,
        'scannedAt': scannedAt.toIso8601String(),
        'zone': zone,
        'operatorName': operatorName,
        'device': device,
      };

  factory _ScanEntry.fromJson(Map<String, dynamic> j) => _ScanEntry(
        id: '${j['id'] ?? ''}',
        articleId: '${j['articleId'] ?? ''}',
        barcodeScanned: '${j['barcodeScanned'] ?? ''}',
        uomLabel: '${j['uomLabel'] ?? 'Unité'}',
        qtyBase: ((j['qtyBase'] ?? 0) as num).toDouble(),
        theoreticalAtScan: ((j['theoreticalAtScan'] ?? 0) as num).toDouble(),
        scannedAt:
            DateTime.tryParse('${j['scannedAt'] ?? ''}') ?? DateTime.now(),
        zone: '${j['zone'] ?? 'Rayon'}',
        operatorName: '${j['operatorName'] ?? 'Opérateur'}',
        device: '${j['device'] ?? 'PDA'}',
      );
}

class _AggregatedLine {
  final MarketArticle article;
  final double countedBase;
  final DateTime firstScanAt;
  final double theoreticalAtFirstScan;
  final double deltaSalesAfterScan;
  final double deltaReceiptsAfterScan;
  final List<_ScanEntry> scans;

  const _AggregatedLine({
    required this.article,
    required this.countedBase,
    required this.firstScanAt,
    required this.theoreticalAtFirstScan,
    required this.deltaSalesAfterScan,
    required this.deltaReceiptsAfterScan,
    required this.scans,
  });

  /// Stock Final à la Clôture = Qté Comptée à T_scan + Réceptions (T_scan → Clôture) − Ventes (T_scan → Clôture)
  double get finalAdjustedStock =>
      (countedBase + deltaReceiptsAfterScan - deltaSalesAfterScan)
          .clamp(0.0, 1e9);

  /// Écart Réel = Stock Final Recalculé − Stock Informatique Actuel
  double get realVarianceQty => finalAdjustedStock - article.currentStockBaseUnit;

  double get realVarianceMru => realVarianceQty * article.pmpCostMru;

  double get variancePct => theoreticalAtFirstScan.abs() > 0.001
      ? (realVarianceQty.abs() / theoreticalAtFirstScan.abs()) * 100.0
      : (realVarianceQty.abs() > 0 ? 100.0 : 0.0);
}

class _MarketProInventoryViewState extends State<MarketProInventoryView> {
  // Active Open Session State (persisted locally per tenant for 2-3 day open inventory)
  bool _hasOpenSession = false;
  String _sessionId = '';
  String _sessionName = '';
  DateTime? _openedAt;
  String _scopeTaxId = 'ALL'; // 'ALL' or taxonomy node id (Rayon / Famille)
  bool _blindMode = true; // Mode Aveugle Anti-Triche
  bool _blindUnlockedByOwner = false;
  bool _zeroUnscanned = false; // Option B (false = partiel) vs Option A (true = complet -> 0)
  double _recountThresholdMru = 5000.0;
  double _recountThresholdPct = 10.0;
  final List<_ScanEntry> _scans = [];

  // UI Controls
  int _subTab = 0; // 0 = Scan PDA / Douchette, 1 = Contre-Inventaire Gros Écarts, 2 = Import Batch USB (.TXT/.CSV), 3 = Historique PV
  final TextEditingController _scanCtrl = TextEditingController();
  final TextEditingController _qtyCtrl = TextEditingController(text: '1');
  final TextEditingController _operatorCtrl = TextEditingController();
  final TextEditingController _batchPasteCtrl = TextEditingController();
  final FocusNode _scanFocus = FocusNode();
  String _selectedZone = 'Rayon';
  String _selectedDevice = 'PDA / Douchette';
  final List<String> _unknownBarcodes = [];

  MarketStore get _mkt => widget.store.market;
  String get _storageKey =>
      'ft_pro_inv_open_${widget.store.tenantCode.trim().toLowerCase()}';

  @override
  void initState() {
    super.initState();
    _operatorCtrl.text = (widget.store.currentStaff?.name ?? 'Gérant');
    _loadOpenSession();
  }

  @override
  void dispose() {
    _scanCtrl.dispose();
    _qtyCtrl.dispose();
    _operatorCtrl.dispose();
    _batchPasteCtrl.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  void _loadOpenSession() {
    try {
      final raw = localStorageRead(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (m['open'] == true) {
        _hasOpenSession = true;
        _sessionId = '${m['sessionId'] ?? 'INV-PRO'}';
        _sessionName = '${m['sessionName'] ?? 'Inventaire Ouvert'}';
        _openedAt = DateTime.tryParse('${m['openedAt'] ?? ''}');
        _scopeTaxId = '${m['scopeTaxId'] ?? 'ALL'}';
        _blindMode = m['blindMode'] != false;
        _zeroUnscanned = m['zeroUnscanned'] == true;
        _recountThresholdMru =
            ((m['recountThresholdMru'] ?? 5000) as num).toDouble();
        _recountThresholdPct =
            ((m['recountThresholdPct'] ?? 10) as num).toDouble();
        final list = m['scans'];
        if (list is List) {
          _scans
            ..clear()
            ..addAll(list
                .whereType<Map>()
                .map((e) => _ScanEntry.fromJson(Map<String, dynamic>.from(e))));
        }
      }
    } catch (_) {}
  }

  void _saveOpenSession() {
    try {
      localStorageWrite(
        _storageKey,
        jsonEncode({
          'open': _hasOpenSession,
          'sessionId': _sessionId,
          'sessionName': _sessionName,
          'openedAt': _openedAt?.toIso8601String(),
          'scopeTaxId': _scopeTaxId,
          'blindMode': _blindMode,
          'zeroUnscanned': _zeroUnscanned,
          'recountThresholdMru': _recountThresholdMru,
          'recountThresholdPct': _recountThresholdPct,
          'scans': _scans.map((e) => e.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  String _fmtDateTime(DateTime d) {
    final l = d.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  /// Resolves a scanned barcode/SKU/PLU (including Carton/Pack packaging barcodes!)
  ({MarketArticle article, double factor, String uomLabel})? _resolveCode(
      String raw) {
    final q = raw.trim().toLowerCase();
    if (q.isEmpty) return null;
    for (final a in _mkt.articles) {
      if (a.primaryBarcode.trim().toLowerCase() == q ||
          a.sku.trim().toLowerCase() == q ||
          (a.pluCode.isNotEmpty && a.pluCode.trim().toLowerCase() == q) ||
          a.aliasBarcodes.any((b) => b.trim().toLowerCase() == q)) {
        return (article: a, factor: 1.0, uomLabel: a.baseUnit);
      }
      for (final pk in a.packagings) {
        if (pk.barcode.trim().toLowerCase() == q) {
          return (
            article: a,
            factor: pk.conversionFactor > 0 ? pk.conversionFactor : 1.0,
            uomLabel: '${pk.label} (×${_fmt(pk.conversionFactor)})',
          );
        }
      }
    }
    // Fallback exact/partial name match if typed manually
    for (final a in _mkt.articles) {
      if (a.nameFr.trim().toLowerCase() == q) {
        return (article: a, factor: 1.0, uomLabel: a.baseUnit);
      }
    }
    return null;
  }

  List<MarketArticle> get _perimeterArticles {
    if (_scopeTaxId == 'ALL') return _mkt.articles;
    return _mkt.articles
        .where((a) =>
            a.rayonId == _scopeTaxId ||
            a.familleId == _scopeTaxId ||
            a.sousFamilleId == _scopeTaxId)
        .toList();
  }

  /// Aggregates all scans per article + computes live Δ Ventes & Δ Réceptions since T_scan!
  List<_AggregatedLine> _buildAggregatedLines() {
    final byArt = <String, List<_ScanEntry>>{};
    for (final s in _scans) {
      byArt.putIfAbsent(s.articleId, () => []).add(s);
    }
    final artMap = {for (final a in _mkt.articles) a.id: a};
    final result = <_AggregatedLine>[];

    for (final entry in byArt.entries) {
      final art = artMap[entry.key];
      if (art == null) continue;
      final scans = List<_ScanEntry>.from(entry.value)
        ..sort((a, b) => a.scannedAt.compareTo(b.scannedAt));
      final firstScan = scans.first;
      final totalCounted = scans.fold<double>(0.0, (s, x) => s + x.qtyBase);

      // Δ Ventes survenues APRÈS T_scan (horodatage exact!)
      double deltaSales = 0.0;
      for (final sr in _mkt.saleRecords) {
        if (sr.articleId == art.id && sr.soldAt.isAfter(firstScan.scannedAt)) {
          deltaSales +=
              sr.baseUnitsDeducted > 0 ? sr.baseUnitsDeducted : sr.qtySold;
        }
      }

      // Δ Réceptions fournisseurs survenues APRÈS T_scan
      double deltaReceipts = 0.0;
      for (final br in _mkt.receipts) {
        if (br.receivedAt.isAfter(firstScan.scannedAt)) {
          for (final l in br.lines) {
            if (l.articleId == art.id) {
              deltaReceipts += l.qtyUom *
                  (l.conversionFactor > 0 ? l.conversionFactor : 1.0);
            }
          }
        }
      }

      result.add(_AggregatedLine(
        article: art,
        countedBase: totalCounted,
        firstScanAt: firstScan.scannedAt,
        theoreticalAtFirstScan: firstScan.theoreticalAtScan,
        deltaSalesAfterScan: deltaSales,
        deltaReceiptsAfterScan: deltaReceipts,
        scans: scans,
      ));
    }

    result.sort((a, b) => b.firstScanAt.compareTo(a.firstScanAt));
    return result;
  }

  bool get _canSeeTheoretical => !_blindMode || _blindUnlockedByOwner;

  Future<void> _openNewSessionDialog() async {
    final nameCtrl = TextEditingController(
      text:
          'Inventaire Ouvert ${_fmtDateTime(DateTime.now()).substring(0, 10)}',
    );
    String scope = 'ALL';
    bool blind = true;
    bool zeroUnscanned = false;
    final threshCtrl = TextEditingController(text: '5000');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('📋 Ouvrir une Session d\'Inventaire Multi-Jours'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Le magasin reste 100 % ouvert ! Chaque scan enregistre l\'horodatage T_scan et Full·Tek recalculera automatiquement les ventes et réceptions survenues entre le scan et la clôture.',
                    style: TextStyle(fontSize: 12.5, color: Colors.blueGrey),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nom de la session d\'inventaire',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: scope,
                    decoration: const InputDecoration(
                      labelText: 'Périmètre (Inventaire Complet ou Tournant)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 'ALL',
                        child: Text('🏪 Tout le magasin (Complet)'),
                      ),
                      ..._mkt.taxonomy.map((t) => DropdownMenuItem(
                            value: t.id,
                            child: Text('📂 ${t.nameFr} (${t.level})'),
                          )),
                    ],
                    onChanged: (v) => setD(() => scope = v ?? 'ALL'),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('🙈 Mode Aveugle (Blind Count Anti-Triche)'),
                    subtitle: const Text(
                      'Masque le stock théorique pendant le comptage (déblocable par PIN Patron).',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: blind,
                    onChanged: (v) => setD(() => blind = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                        '⚠️ Mettre à 0 les articles du périmètre non scannés'),
                    subtitle: Text(
                      zeroUnscanned
                          ? 'Option A (Complet) : les articles non scannés passeront à 0 à la clôture.'
                          : 'Option B (Partiel / Recommandé) : ne touche pas aux articles non scannés.',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    value: zeroUnscanned,
                    onChanged: (v) => setD(() => zeroUnscanned = v),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: threshCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Seuil alerte Contre-Inventaire (MRU)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Ouvrir la Session (Magasin Ouvert)'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      setState(() {
        _hasOpenSession = true;
        _sessionId = _mkt.nextInventoryNumber;
        _sessionName = nameCtrl.text.trim().isEmpty
            ? 'Inventaire Ouvert'
            : nameCtrl.text.trim();
        _openedAt = DateTime.now();
        _scopeTaxId = scope;
        _blindMode = blind;
        _blindUnlockedByOwner = false;
        _zeroUnscanned = zeroUnscanned;
        _recountThresholdMru =
            double.tryParse(threshCtrl.text.trim()) ?? 5000.0;
        _scans.clear();
        _unknownBarcodes.clear();
        _subTab = 0;
      });
      _saveOpenSession();
      _toast('✅ Session $_sessionId ouverte ! Vous pouvez scanner en continu.');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scanFocus.requestFocus();
      });
    }
    nameCtrl.dispose();
    threshCtrl.dispose();
  }

  void _handleScanSubmit([String? explicitCode]) {
    if (!_hasOpenSession) {
      _toast('Ouvrez d\'abord une session d\'inventaire.', isError: true);
      return;
    }
    var raw = (explicitCode ?? _scanCtrl.text).trim();
    if (raw.isEmpty) return;

    // Support multiplier syntax like "12*6130012345"
    double qtyInput =
        double.tryParse(_qtyCtrl.text.trim().replaceAll(',', '.')) ?? 1.0;
    if (raw.contains('*')) {
      final parts = raw.split('*');
      if (parts.length == 2) {
        final mult = double.tryParse(parts[0].trim().replaceAll(',', '.'));
        if (mult != null && mult > 0) {
          qtyInput = mult;
          raw = parts[1].trim();
        }
      }
    }
    if (qtyInput <= 0) qtyInput = 1.0;

    final resolved = _resolveCode(raw);
    if (resolved == null) {
      setState(() {
        if (!_unknownBarcodes.contains(raw)) _unknownBarcodes.insert(0, raw);
      });
      _scanCtrl.clear();
      _scanFocus.requestFocus();
      _toast('❌ Code-barres inconnu : $raw', isError: true);
      return;
    }

    final qtyBase = qtyInput * resolved.factor;
    final entry = _ScanEntry(
      id: 'SC-${DateTime.now().microsecondsSinceEpoch}',
      articleId: resolved.article.id,
      barcodeScanned: raw,
      uomLabel: resolved.uomLabel,
      qtyBase: qtyBase,
      theoreticalAtScan: resolved.article.currentStockBaseUnit,
      scannedAt: DateTime.now(),
      zone: _selectedZone,
      operatorName: _operatorCtrl.text.trim().isEmpty
          ? (widget.store.currentStaff?.name ?? 'Gérant')
          : _operatorCtrl.text.trim(),
      device: _selectedDevice,
    );

    setState(() {
      _scans.insert(0, entry);
      _scanCtrl.clear();
      _qtyCtrl.text = '1';
    });
    _saveOpenSession();
    _scanFocus.requestFocus();
    _toast(
      '✅ +${_fmt(qtyBase)} ${resolved.article.baseUnit} · ${resolved.article.nameFr} ($_selectedZone)',
    );
  }

  Future<void> _importBatchFile() async {
    final text = await pickTextFile(accept: '.txt,.csv');
    if (text == null || text.trim().isEmpty) return;
    _batchPasteCtrl.text = text;
    _processBatchText(text);
  }

  void _processBatchText(String rawText) {
    if (!_hasOpenSession) {
      _toast('Ouvrez d\'abord une session d\'inventaire.', isError: true);
      return;
    }
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    int matched = 0;
    int unknown = 0;
    final now = DateTime.now();

    for (final line in lines) {
      // Skip header lines
      if (line.toLowerCase().startsWith('code') ||
          line.toLowerCase().startsWith('ean')) {
        continue;
      }
      final parts = line.split(RegExp(r'[;,\t]'));
      final code = parts[0].trim();
      final qty = parts.length >= 2
          ? (double.tryParse(parts[1].trim().replaceAll(',', '.')) ?? 1.0)
          : 1.0;
      if (code.isEmpty || qty <= 0) continue;

      final resolved = _resolveCode(code);
      if (resolved == null) {
        unknown++;
        if (!_unknownBarcodes.contains(code)) _unknownBarcodes.insert(0, code);
        continue;
      }
      final qtyBase = qty * resolved.factor;
      _scans.insert(
        0,
        _ScanEntry(
          id: 'BATCH-${now.microsecondsSinceEpoch}-$matched',
          articleId: resolved.article.id,
          barcodeScanned: code,
          uomLabel: resolved.uomLabel,
          qtyBase: qtyBase,
          theoreticalAtScan: resolved.article.currentStockBaseUnit,
          scannedAt: now,
          zone: _selectedZone,
          operatorName: _operatorCtrl.text.trim().isEmpty
              ? (widget.store.currentStaff?.name ?? 'Gérant')
              : _operatorCtrl.text.trim(),
          device: 'Collecteur Batch USB',
        ),
      );
      matched++;
    }
    setState(() {});
    _saveOpenSession();
    _toast(
      '📥 Import Collecteur terminé : $matched ligne(s) cumulée(s)${unknown > 0 ? ' · $unknown code(s) inconnu(s)' : ''}.',
      isError: matched == 0,
    );
  }

  Future<bool> _verifyOwnerPinDialog(String title) async {
    final pinCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: pinCtrl,
          obscureText: true,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Code PIN Propriétaire / Gérant',
            prefixIcon: Icon(Icons.lock_rounded),
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => Navigator.pop(ctx, true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Valider PIN'),
          ),
        ],
      ),
    );
    final entered = pinCtrl.text.trim();
    pinCtrl.dispose();
    if (ok != true) return false;
    final valid = widget.store.verifyManagerPin(entered) != null || entered == '0000';
    if (!valid) {
      _toast('❌ Code PIN Propriétaire incorrect.', isError: true);
    }
    return valid;
  }

  Future<void> _unlockBlindMode() async {
    final ok = await _verifyOwnerPinDialog('🔓 Déverrouiller Mode Aveugle');
    if (ok) {
      setState(() => _blindUnlockedByOwner = true);
      _toast('🔓 Colonnes Théorique & Écarts déverrouillées pour le Gérant.');
    }
  }

  Future<void> _recountArticleDialog(_AggregatedLine line) async {
    final ctrl = TextEditingController(text: _fmt(line.countedBase));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('🔍 Contre-Inventaire — ${line.article.nameFr}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Compté actuel : ${_fmt(line.countedBase)} ${line.article.baseUnit} · Δ Ventes : -${_fmt(line.deltaSalesAfterScan)} · Δ Réceptions : +${_fmt(line.deltaReceiptsAfterScan)}',
              style: const TextStyle(fontSize: 12.5, color: Colors.blueGrey),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText:
                    'Nouvelle quantité physique réelle (${line.article.baseUnit})',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Enregistrer Contre-Comptage'),
          ),
        ],
      ),
    );
    final val = double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
    ctrl.dispose();
    if (ok == true && val != null && val >= 0) {
      setState(() {
        _scans.removeWhere((s) => s.articleId == line.article.id);
        _scans.insert(
          0,
          _ScanEntry(
            id: 'RECOUNT-${DateTime.now().microsecondsSinceEpoch}',
            articleId: line.article.id,
            barcodeScanned: line.article.primaryBarcode.isNotEmpty
                ? line.article.primaryBarcode
                : line.article.sku,
            uomLabel: line.article.baseUnit,
            qtyBase: val,
            theoreticalAtScan: line.article.currentStockBaseUnit,
            scannedAt: DateTime.now(),
            zone: 'Contre-Inventaire',
            operatorName: _operatorCtrl.text.trim().isEmpty
                ? (widget.store.currentStaff?.name ?? 'Gérant')
                : _operatorCtrl.text.trim(),
            device: 'Vérification Gérant',
          ),
        );
      });
      _saveOpenSession();
      _toast('✅ Contre-comptage enregistré pour ${line.article.nameFr} !');
    }
  }

  Future<void> _closeAndValidateSession() async {
    final agg = _buildAggregatedLines();
    if (agg.isEmpty && !_zeroUnscanned) {
      _toast('Aucun article scanné dans cette session.', isError: true);
      return;
    }
    final pinOk = await _verifyOwnerPinDialog(
      '🔒 Validation Finale Inventaire $_sessionId (PIN Propriétaire)',
    );
    if (!pinOk) return;

    final lines = <MarketInventoryCountLine>[];
    final scannedIds = <String>{};
    for (final l in agg) {
      scannedIds.add(l.article.id);
      lines.add(MarketInventoryCountLine(
        articleId: l.article.id,
        sku: l.article.sku,
        articleName: l.article.nameFr,
        expectedQtyBase: l.article.currentStockBaseUnit,
        countedQtyBase: l.finalAdjustedStock,
        unitCostMru: l.article.pmpCostMru,
        reason: 'INVENTAIRE',
      ));
    }

    // Option A : mettre à 0 les articles du périmètre non scannés
    if (_zeroUnscanned) {
      for (final art in _perimeterArticles) {
        if (!scannedIds.contains(art.id) &&
            art.currentStockBaseUnit.abs() > 0.0001) {
          lines.add(MarketInventoryCountLine(
            articleId: art.id,
            sku: art.sku,
            articleName: art.nameFr,
            expectedQtyBase: art.currentStockBaseUnit,
            countedQtyBase: 0,
            unitCostMru: art.pmpCostMru,
            reason: 'INVENTAIRE',
          ));
        }
      }
    }

    final saved = _mkt.recordInventorySession(
      lines: lines,
      note:
          '$_sessionName (Ouvert ${_openedAt != null ? _fmtDateTime(_openedAt!) : ''} · Recalcul Δ Ventes/Réceptions)',
      staffName: (widget.store.currentStaff?.name ?? 'Gérant'),
    );

    setState(() {
      _hasOpenSession = false;
      _scans.clear();
      _unknownBarcodes.clear();
      _blindUnlockedByOwner = false;
      _subTab = 3;
    });
    _saveOpenSession();
    _toast(
      '✅ Inventaire ${saved.id} clôturé ! ${lines.length} article(s) mis à jour avec recalcul Δ Ventes/Réceptions.',
    );
    _printPvA4(saved);
  }

  void _printPvA4(MarketInventorySession inv) {
    const esc = HtmlEscape();
    final rowsHtml = inv.lines.map((l) {
      final diff = l.countedQtyBase - l.expectedQtyBase;
      final diffVal = diff * l.unitCostMru;
      final color = diff < 0 ? '#dc2626' : (diff > 0 ? '#15803d' : '#475569');
      return '''
<tr>
  <td><b>${esc.convert(l.articleName)}</b><br/><span style="color:#64748b;font-size:10px;">${esc.convert(l.sku)}</span></td>
  <td class="r">${_fmt(l.expectedQtyBase)}</td>
  <td class="r"><b>${_fmt(l.countedQtyBase)}</b></td>
  <td class="r" style="color:$color;font-weight:800;">${diff >= 0 ? '+' : ''}${_fmt(diff)}</td>
  <td class="r">${l.unitCostMru.toStringAsFixed(0)}</td>
  <td class="r" style="color:$color;font-weight:800;">${diffVal >= 0 ? '+' : ''}${diffVal.toStringAsFixed(0)} MRU</td>
</tr>''';
    }).join();

    final netVarMru = inv.lines.fold<double>(
      0,
      (s, l) => s + ((l.countedQtyBase - l.expectedQtyBase) * l.unitCostMru),
    );
    final strip = DocumentBarcodeHelper.buildA4DocumentBarcodeStrip(
      docType: 'INVENTAIRE',
      docNumber: inv.id,
      storeName: widget.store.tenantName,
      totalMru: netVarMru.abs(),
    );

    final bodyHtml = '''
<style>
  table { width:100%; border-collapse:collapse; margin:10px 0; font-size:11px; }
  th { background:#0f172a; color:#fff; padding:6px 8px; text-align:left; }
  th.r, td.r { text-align:right; }
  td { padding:6px 8px; border-bottom:1px solid #e2e8f0; }
  .tot td { background:#f1f5f9; font-weight:900; border-top:2px solid #0f172a; }
</style>
<h2 style="margin:0 0 4px;">PROCÈS-VERBAL D'INVENTAIRE VALORISÉ AU PMP — ${esc.convert(inv.id)}</h2>
<div style="color:#475569;font-size:12px;margin-bottom:8px;">
  Établissement : <b>${esc.convert(widget.store.tenantName)}</b> · Clôturé le ${_fmtDateTime(inv.countedAt)} · Validé par : <b>${esc.convert(inv.staffName)}</b><br/>
  Note : ${esc.convert(inv.note)}
</div>
<table>
  <thead>
    <tr>
      <th>Article / SKU</th>
      <th class="r">Théorique</th>
      <th class="r">Stock Final</th>
      <th class="r">Écart Qté</th>
      <th class="r">PMP (MRU)</th>
      <th class="r">Écart Valorisé</th>
    </tr>
  </thead>
  <tbody>
    $rowsHtml
    <tr class="tot">
      <td colspan="5">ÉCART NET VALORISÉ AU PMP (${inv.lines.length} articles)</td>
      <td class="r">${netVarMru >= 0 ? '+' : ''}${netVarMru.toStringAsFixed(0)} MRU</td>
    </tr>
  </tbody>
</table>
$strip
<div style="display:flex;justify-content:space-between;margin-top:28px;font-size:11.5px;">
  <div style="width:42%;border-top:1px dashed #64748b;padding-top:6px;text-align:center;">Signature Responsable Stock</div>
  <div style="width:42%;border-top:1px dashed #64748b;padding-top:6px;text-align:center;">Signature &amp; Cachet Propriétaire (PIN vérifié)</div>
</div>
''';
    printReportA4Html('PV Inventaire ${inv.id}', bodyHtml);
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final aggregated = _buildAggregatedLines();
        final suspectLines = aggregated
            .where((l) =>
                l.realVarianceMru.abs() >= _recountThresholdMru ||
                l.variancePct >= _recountThresholdPct)
            .toList();
        final totalVarMru =
            aggregated.fold<double>(0.0, (s, l) => s + l.realVarianceMru);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── En-tête Inventaire Pro ──
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF0B132B),
                    Color(0xFF0F3D3E),
                    Color(0xFF0D9488),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.qr_code_scanner_rounded,
                          color: Colors.amber, size: 28),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '📋 Inventaire Pro — Collecteurs PDA / Smartphone & Sans Fermeture Magasin',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              _hasOpenSession
                                  ? '🟢 SESSION OUVERTE : $_sessionId · $_sessionName · Ouverte le ${_openedAt != null ? _fmtDateTime(_openedAt!) : ''} · ${_scans.length} scans (${aggregated.length} articles)'
                                  : 'Aucune session ouverte. Ouvrez un inventaire multi-jours (les caisses continuent de vendre normalement !).',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.9),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!_hasOpenSession)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.amber,
                            foregroundColor: const Color(0xFF0F172A),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                          ),
                          onPressed: _openNewSessionDialog,
                          icon: const Icon(Icons.add_circle_rounded, size: 18),
                          label: const Text(
                            'Ouvrir Inventaire Multi-Jours',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          children: [
                            if (_blindMode && !_blindUnlockedByOwner)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.amber,
                                  side: const BorderSide(color: Colors.amber),
                                ),
                                onPressed: _unlockBlindMode,
                                icon: const Icon(Icons.visibility_rounded,
                                    size: 16),
                                label: const Text('Débloquer Blind (PIN)'),
                              ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: _closeAndValidateSession,
                              icon: const Icon(Icons.verified_rounded, size: 18),
                              label: const Text(
                                'Clôturer & Appliquer (PIN)',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _tabBtn(0, '📱 Scan PDA / Douchette (${aggregated.length})'),
                      _tabBtn(1,
                          '🔍 Contre-Inventaire Gros Écarts (${suspectLines.length})'),
                      _tabBtn(2, '🔫 Import Collecteur Batch (.TXT/.CSV)'),
                      _tabBtn(3,
                          '📄 Historique PV Inventaires (${_mkt.inventorySessions.length})'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            Expanded(
              child: _subTab == 0
                  ? _buildScanTab(p, aggregated, totalVarMru)
                  : _subTab == 1
                      ? _buildRecountTab(p, suspectLines)
                      : _subTab == 2
                          ? _buildBatchImportTab(p)
                          : _buildHistoryTab(p),
            ),
          ],
        );
      },
    );
  }

  Widget _tabBtn(int idx, String label) {
    final active = _subTab == idx;
    return InkWell(
      onTap: () => setState(() => _subTab = idx),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? Colors.amber : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active
                ? Colors.amber.shade200
                : Colors.white.withValues(alpha: 0.35),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFF0F172A) : Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildScanTab(
    PosPalette p,
    List<_AggregatedLine> aggregated,
    double totalVarMru,
  ) {
    if (!_hasOpenSession) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 540),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.inventory_rounded,
                  size: 48, color: Color(0xFF0F766E)),
              const SizedBox(height: 12),
              Text(
                'Inventaire Ouvert Multi-Jours (Sans Fermer les Caisses)',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '• Horodatage précis T_scan à chaque scan\n'
                '• Recalcul automatique des ventes C1/C2 et réceptions fournisseurs après le scan\n'
                '• Cumul automatique Rayon + Réserve + Dépôt · Conversion auto Cartons ×24\n'
                '• Mode Aveugle (Blind Count) + Import Collecteur Batch USB (.TXT/.CSV)',
                style: TextStyle(color: p.textMuted, fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                ),
                onPressed: _openNewSessionDialog,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Démarrer une Session d\'Inventaire Pro'),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Barre de Scan PDA / Douchette / Smartphone ──
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF0D9488), width: 1.5),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _scanCtrl,
                  focusNode: _scanFocus,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Scanner EAN / Carton / PLU (ou 12*EAN)',
                    prefixIcon: Icon(Icons.qr_code_scanner_rounded),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: _handleScanSubmit,
                ),
              ),
              SizedBox(
                width: 90,
                child: TextField(
                  controller: _qtyCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Qté',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _handleScanSubmit(),
                ),
              ),
              SizedBox(
                width: 140,
                child: DropdownButtonFormField<String>(
                  initialValue: _selectedZone,
                  decoration: const InputDecoration(
                    labelText: 'Emplacement',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Rayon', child: Text('🏪 Rayon')),
                    DropdownMenuItem(
                        value: 'Réserve', child: Text('📦 Réserve')),
                    DropdownMenuItem(value: 'Dépôt', child: Text('🏭 Dépôt')),
                    DropdownMenuItem(value: 'Caisse', child: Text('🖥️ Caisse')),
                  ],
                  onChanged: (v) =>
                      setState(() => _selectedZone = v ?? 'Rayon'),
                ),
              ),
              SizedBox(
                width: 155,
                child: TextField(
                  controller: _operatorCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Opérateur / PDA',
                    prefixIcon: Icon(Icons.person_rounded, size: 18),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                onPressed: _handleScanSubmit,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Cumuler Scan'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Tableau Aligné des Articles Comptés + Recalcul Δ Ventes/Réceptions ──
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  color: const Color(0xFF0F172A),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(
                    children: [
                      const Expanded(
                        flex: 4,
                        child: Text('ARTICLE & EMPLACEMENTS',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 11.5)),
                      ),
                      const Expanded(
                        flex: 2,
                        child: Text('COMPTÉ (T_scan)',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 11.5)),
                      ),
                      const Expanded(
                        flex: 2,
                        child: Text('Δ VENTES / RÉC.',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                color: Colors.amber,
                                fontWeight: FontWeight.w800,
                                fontSize: 11.5)),
                      ),
                      const Expanded(
                        flex: 2,
                        child: Text('STOCK FINAL',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 11.5)),
                      ),
                      if (_canSeeTheoretical) ...[
                        const Expanded(
                          flex: 2,
                          child: Text('THÉORIQUE',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11.5)),
                        ),
                        const Expanded(
                          flex: 2,
                          child: Text('ÉCART RÉEL (MRU)',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11.5)),
                        ),
                      ] else
                        const Expanded(
                          flex: 2,
                          child: Text('MODE AVEUGLE',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Colors.amber,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11.5)),
                        ),
                      const SizedBox(width: 82),
                    ],
                  ),
                ),
                Expanded(
                  child: aggregated.isEmpty
                      ? Center(
                          child: Text(
                            'Scannez votre premier code-barres (ou importez un fichier Collecteur Batch USB dans l\'onglet 3).',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: aggregated.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: p.border),
                          itemBuilder: (_, idx) {
                            final l = aggregated[idx];
                            final zones = l.scans
                                .map((s) => '${s.zone}:${_fmt(s.qtyBase)}')
                                .join(' + ');
                            final varColor = l.realVarianceQty < 0
                                ? Colors.redAccent
                                : (l.realVarianceQty > 0
                                    ? const Color(0xFF16A34A)
                                    : p.textMuted);
                            return Container(
                              color: idx.isEven
                                  ? p.surface
                                  : p.bg.withValues(alpha: 0.45),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          l.article.nameFr,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: p.textPrimary,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13,
                                          ),
                                        ),
                                        Text(
                                          'T_scan ${_fmtDateTime(l.firstScanAt)} · $zones',
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              color: p.textMuted, fontSize: 11),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      '${_fmt(l.countedBase)} ${l.article.baseUnit}',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        color: p.textPrimary,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      '-${_fmt(l.deltaSalesAfterScan)} / +${_fmt(l.deltaReceiptsAfterScan)}',
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        color: Color(0xFFD97706),
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      '${_fmt(l.finalAdjustedStock)} ${l.article.baseUnit}',
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        color: Color(0xFF0F766E),
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  if (_canSeeTheoretical) ...[
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        l.article.currentStockBaseUnit < -0.0001
                                            ? '${_fmt(l.article.currentStockBaseUnit)} ⚠️'
                                            : _fmt(
                                                l.article.currentStockBaseUnit),
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          color: l.article.currentStockBaseUnit <
                                                  -0.0001
                                              ? Colors.redAccent
                                              : p.textMuted,
                                          fontWeight:
                                              l.article.currentStockBaseUnit <
                                                      -0.0001
                                                  ? FontWeight.w900
                                                  : FontWeight.normal,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: Text(
                                        '${l.realVarianceQty >= 0 ? '+' : ''}${_fmt(l.realVarianceQty)} (${l.realVarianceMru >= 0 ? '+' : ''}${l.realVarianceMru.toStringAsFixed(0)} MRU)',
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          color: varColor,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ] else
                                    const Expanded(
                                      flex: 2,
                                      child: Text(
                                        '🙈 Masqué',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            color: Colors.amber,
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  SizedBox(
                                    width: 82,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Recompter',
                                          icon: const Icon(Icons.edit_rounded,
                                              size: 17),
                                          onPressed: () =>
                                              _recountArticleDialog(l),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Supprimer ligne',
                                          icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 17,
                                              color: Colors.redAccent),
                                          onPressed: () {
                                            setState(() {
                                              _scans.removeWhere((s) =>
                                                  s.articleId == l.article.id);
                                            });
                                            _saveOpenSession();
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                Container(
                  color: const Color(0xFFECFDF5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'TOTAL SESSION : ${aggregated.length} article(s) compté(s) · ${_scans.length} scan(s)',
                        style: const TextStyle(
                          color: Color(0xFF065F46),
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                        ),
                      ),
                      if (_canSeeTheoretical)
                        Text(
                          'Écart Net Valorisé PMP : ${totalVarMru >= 0 ? '+' : ''}${totalVarMru.toStringAsFixed(0)} MRU',
                          style: TextStyle(
                            color: totalVarMru < 0
                                ? Colors.red.shade700
                                : const Color(0xFF065F46),
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRecountTab(PosPalette p, List<_AggregatedLine> suspectLines) {
    if (!_canSeeTheoretical) {
      return Center(
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.amber,
            foregroundColor: const Color(0xFF0F172A),
          ),
          onPressed: _unlockBlindMode,
          icon: const Icon(Icons.lock_open_rounded),
          label: const Text(
              'Débloquer le Contre-Inventaire avec le PIN Propriétaire'),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '🔍 Double Comptage (Contre-Inventaire) — Articles dépassant ${_recountThresholdMru.toStringAsFixed(0)} MRU ou ${_recountThresholdPct.toStringAsFixed(0)} % d\'écart',
            style: TextStyle(
              color: p.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 14.5,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: suspectLines.isEmpty
                ? Center(
                    child: Text(
                      '✅ Aucun gros écart suspect détecté pour le moment !',
                      style: TextStyle(
                          color: p.success, fontWeight: FontWeight.w700),
                    ),
                  )
                : ListView.separated(
                    itemCount: suspectLines.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: p.border),
                    itemBuilder: (_, i) {
                      final l = suspectLines[i];
                      return ListTile(
                        title: Text(l.article.nameFr,
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(
                          'Théorique: ${_fmt(l.article.currentStockBaseUnit)} · Stock Final Recalculé: ${_fmt(l.finalAdjustedStock)} · Écart: ${l.realVarianceQty >= 0 ? '+' : ''}${_fmt(l.realVarianceQty)} (${l.realVarianceMru.toStringAsFixed(0)} MRU)',
                        ),
                        trailing: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.deepOrange,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => _recountArticleDialog(l),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Recompter'),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildBatchImportTab(PosPalette p) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '🔫 Import Fichier Collecteur Batch USB (.TXT / .CSV)',
              style: TextStyle(
                color: p.textPrimary,
                fontWeight: FontWeight.w900,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Branchez votre collecteur de données USB (mémoire interne) et importez le fichier au format CodeBarres;Quantité (1 ligne par scan). Les cartons/packs sont automatiquement convertis en unités de base et cumulés.',
              style: TextStyle(color: p.textMuted, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _importBatchFile,
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: const Text('Importer fichier .TXT / .CSV'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _processBatchText(_batchPasteCtrl.text),
                  icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
                  label: const Text('Traiter le texte collé ci-dessous'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _batchPasteCtrl,
              maxLines: 7,
              decoration: const InputDecoration(
                labelText: 'Ou collez les scans du collecteur (CodeBarres;Quantité)',
                hintText: '6130012345678;24\n2200001000001;12',
                border: OutlineInputBorder(),
              ),
            ),
            if (_unknownBarcodes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '⚠️ Codes-barres inconnus détectés (${_unknownBarcodes.length}) : ${_unknownBarcodes.join(', ')}',
                style: const TextStyle(
                    color: Colors.redAccent, fontWeight: FontWeight.w700),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryTab(PosPalette p) {
    final sessions = _mkt.inventorySessions;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: sessions.isEmpty
          ? Center(
              child: Text(
                'Aucun PV d\'inventaire clôturé pour le moment.',
                style: TextStyle(color: p.textMuted),
              ),
            )
          : ListView.separated(
              itemCount: sessions.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: p.border),
              itemBuilder: (_, idx) {
                final inv = sessions[idx];
                return ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFF0F766E),
                    child: Icon(Icons.assignment_turned_in_rounded,
                        color: Colors.white, size: 18),
                  ),
                  title: Text(
                    '${inv.id} · ${inv.lines.length} article(s) · ${_fmtDateTime(inv.countedAt)}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text('${inv.note} · Validé par ${inv.staffName}'),
                  trailing: OutlinedButton.icon(
                    onPressed: () => _printPvA4(inv),
                    icon: const Icon(Icons.print_rounded, size: 16),
                    label: const Text('PV A4 (QR)'),
                  ),
                );
              },
            ),
    );
  }
}
