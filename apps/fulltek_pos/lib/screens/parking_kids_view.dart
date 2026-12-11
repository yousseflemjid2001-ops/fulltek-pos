import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../services/receipt_formatter.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _ParkingTicket {
  final String id;
  final String plate;
  final String vehicleType; // Voiture | 4x4 | Moto | Camion
  final DateTime entryAt;
  final String rateMode; // FIXED | HOURLY
  final double rateAmountMru;
  DateTime? exitAt;
  double? paidMru;
  String? paymentMethod;
  bool paidAtEntry;

  _ParkingTicket({
    required this.id,
    required this.plate,
    required this.vehicleType,
    required this.entryAt,
    required this.rateMode,
    required this.rateAmountMru,
    this.exitAt,
    this.paidMru,
    this.paymentMethod,
    this.paidAtEntry = false,
  });

  bool get isActive => exitAt == null;
  bool get isPaid => paidMru != null;

  Duration elapsed([DateTime? now]) =>
      (exitAt ?? now ?? DateTime.now()).difference(entryAt);

  double computeDueMru({int freeMinutes = 15, DateTime? now}) {
    if (paidMru != null) return 0;
    final mins = elapsed(now).inMinutes;
    if (rateMode == 'FIXED') return rateAmountMru;
    if (mins <= freeMinutes) return 0;
    final hours = ((mins - freeMinutes) / 60.0).ceil().clamp(1, 999);
    return hours * rateAmountMru;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'plate': plate,
        'vehicleType': vehicleType,
        'entryAt': entryAt.toIso8601String(),
        'rateMode': rateMode,
        'rateAmountMru': rateAmountMru,
        'exitAt': exitAt?.toIso8601String(),
        'paidMru': paidMru,
        'paymentMethod': paymentMethod,
        'paidAtEntry': paidAtEntry,
      };

  factory _ParkingTicket.fromJson(Map<String, dynamic> j) => _ParkingTicket(
        id: '${j['id'] ?? 'PK-001'}',
        plate: '${j['plate'] ?? ''}',
        vehicleType: '${j['vehicleType'] ?? 'Voiture'}',
        entryAt: DateTime.tryParse('${j['entryAt'] ?? ''}') ?? DateTime.now(),
        rateMode: '${j['rateMode'] ?? 'FIXED'}',
        rateAmountMru: (j['rateAmountMru'] as num?)?.toDouble() ?? 100.0,
        exitAt: j['exitAt'] != null ? DateTime.tryParse('${j['exitAt']}') : null,
        paidMru: (j['paidMru'] as num?)?.toDouble(),
        paymentMethod: j['paymentMethod'] as String?,
        paidAtEntry: j['paidAtEntry'] == true,
      );
}

class _KidsSession {
  final String id;
  final String childName;
  final String parentPhone;
  final int childrenCount;
  final String attractionName;
  final DateTime startAt;
  int durationMinutes; // 0 = Illimité
  double paidMru;
  final String paymentMethod;
  DateTime? endedAt;

  _KidsSession({
    required this.id,
    required this.childName,
    required this.parentPhone,
    required this.childrenCount,
    required this.attractionName,
    required this.startAt,
    required this.durationMinutes,
    required this.paidMru,
    required this.paymentMethod,
    this.endedAt,
  });

  bool get isActive => endedAt == null;

  DateTime? get expectedEndAt => durationMinutes > 0
      ? startAt.add(Duration(minutes: durationMinutes))
      : null;

  int remainingMinutes([DateTime? now]) {
    if (durationMinutes <= 0) return 9999;
    final end = expectedEndAt!;
    return end.difference(now ?? DateTime.now()).inMinutes;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'childName': childName,
        'parentPhone': parentPhone,
        'childrenCount': childrenCount,
        'attractionName': attractionName,
        'startAt': startAt.toIso8601String(),
        'durationMinutes': durationMinutes,
        'paidMru': paidMru,
        'paymentMethod': paymentMethod,
        'endedAt': endedAt?.toIso8601String(),
      };

  factory _KidsSession.fromJson(Map<String, dynamic> j) => _KidsSession(
        id: '${j['id'] ?? 'ENF-001'}',
        childName: '${j['childName'] ?? ''}',
        parentPhone: '${j['parentPhone'] ?? ''}',
        childrenCount: (j['childrenCount'] as num?)?.toInt() ?? 1,
        attractionName: '${j['attractionName'] ?? 'Aire de Jeux'}',
        startAt: DateTime.tryParse('${j['startAt'] ?? ''}') ?? DateTime.now(),
        durationMinutes: (j['durationMinutes'] as num?)?.toInt() ?? 60,
        paidMru: (j['paidMru'] as num?)?.toDouble() ?? 150.0,
        paymentMethod: '${j['paymentMethod'] ?? 'Espèces'}',
        endedAt:
            j['endedAt'] != null ? DateTime.tryParse('${j['endedAt']}') : null,
      );
}

class ParkingKidsView extends StatefulWidget {
  final PosStore store;
  const ParkingKidsView({super.key, required this.store});

  @override
  State<ParkingKidsView> createState() => _ParkingKidsViewState();
}

class _ParkingKidsViewState extends State<ParkingKidsView> {
  static const _storageKey = 'fulltek_parking_kids_v1';

  int _tab = 0; // 0 = Parking, 1 = Espace Enfants & Attractions
  Timer? _ticker;

  // Parking state
  final List<_ParkingTicket> _parkingTickets = [];
  int _pkCounter = 1;
  double _pkFixedRateMru = 100;
  double _pkHourlyRateMru = 50;
  int _pkFreeMinutes = 15;
  final List<Map<String, dynamic>> _parkingRates = [
    {'name': 'Voiture', 'mode': 'FIXED', 'price': 100.0},
    {'name': '4x4 / SUV', 'mode': 'FIXED', 'price': 150.0},
    {'name': 'Moto', 'mode': 'FIXED', 'price': 50.0},
    {'name': 'Camion', 'mode': 'FIXED', 'price': 200.0},
    {'name': 'Tarif Horaire', 'mode': 'HOURLY', 'price': 50.0},
  ];
  int _selectedRateIdx = 0;
  bool _payAtEntry = true; // Paiement à l'entrée par défaut
  String _pkPayMethod = 'Espèces';
  final _plateCtrl = TextEditingController();

  // Kids / Attractions state
  final List<_KidsSession> _kidsSessions = [];
  int _kidsCounter = 1;
  final List<Map<String, dynamic>> _attractions = [
    {'name': 'Aire de Jeux · 30 min', 'minutes': 30, 'price': 100.0},
    {'name': 'Aire de Jeux · 1 Heure', 'minutes': 60, 'price': 150.0},
    {'name': 'Pass Illimité Enfant', 'minutes': 0, 'price': 250.0},
    {'name': 'Trampoline / Manège', 'minutes': 20, 'price': 80.0},
    {'name': 'Voiturette / Karting', 'minutes': 15, 'price': 100.0},
  ];
  int _selectedAttractionIdx = 1;
  int _childrenCount = 1;
  String _kidsPayMethod = 'Espèces';
  final _childNameCtrl = TextEditingController();
  final _parentPhoneCtrl = TextEditingController();

  // Historique Sécurité (Entrées / Sorties)
  int _pkListTab = 0; // 0 = Garés actuellement, 1 = Historique Entrées/Sorties
  String _pkHistoryQuery = '';
  int _kidsListTab = 0; // 0 = En session, 1 = Historique Sécurité Enfants
  String _kidsHistoryQuery = '';

  String _fmtDateTime(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _plateCtrl.dispose();
    _childNameCtrl.dispose();
    _parentPhoneCtrl.dispose();
    super.dispose();
  }

  void _load() {
    try {
      final raw = localStorageRead(_storageKey);
      if (raw == null || raw.trim().isEmpty) return;
      final m = jsonDecode(raw);
      if (m is! Map) return;
      _pkCounter = (m['pkCounter'] as num?)?.toInt() ?? 1;
      _kidsCounter = (m['kidsCounter'] as num?)?.toInt() ?? 1;
      _pkFixedRateMru = (m['pkFixedRateMru'] as num?)?.toDouble() ?? 100;
      _pkHourlyRateMru = (m['pkHourlyRateMru'] as num?)?.toDouble() ?? 50;
      _pkFreeMinutes = (m['pkFreeMinutes'] as num?)?.toInt() ?? 15;
      if (m['payAtEntry'] is bool) _payAtEntry = m['payAtEntry'] as bool;
      final savedRates = m['parkingRates'];
      if (savedRates is List && savedRates.isNotEmpty) {
        final parsed = savedRates
            .whereType<Map>()
            .map((e) => {
                  'name': '${e['name'] ?? 'Tarif'}'.trim(),
                  'mode': '${e['mode'] ?? 'FIXED'}' == 'HOURLY'
                      ? 'HOURLY'
                      : 'FIXED',
                  'price': (e['price'] as num?)?.toDouble() ?? 100.0,
                })
            .where((e) => (e['name'] as String).isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) {
          _parkingRates
            ..clear()
            ..addAll(parsed);
          if (_selectedRateIdx >= _parkingRates.length) _selectedRateIdx = 0;
        }
      }
      final pkList = (m['parkingTickets'] as List?) ?? const [];
      _parkingTickets
        ..clear()
        ..addAll(pkList
            .whereType<Map>()
            .map((e) => _ParkingTicket.fromJson(Map<String, dynamic>.from(e))));
      final kList = (m['kidsSessions'] as List?) ?? const [];
      _kidsSessions
        ..clear()
        ..addAll(kList
            .whereType<Map>()
            .map((e) => _KidsSession.fromJson(Map<String, dynamic>.from(e))));
    } catch (_) {}
  }

  void _save() {
    try {
      localStorageWrite(
        _storageKey,
        jsonEncode({
          'pkCounter': _pkCounter,
          'kidsCounter': _kidsCounter,
          'pkFixedRateMru': _pkFixedRateMru,
          'pkHourlyRateMru': _pkHourlyRateMru,
          'pkFreeMinutes': _pkFreeMinutes,
          'payAtEntry': _payAtEntry,
          'parkingRates': _parkingRates,
          'parkingTickets': _parkingTickets.take(250).map((e) => e.toJson()).toList(),
          'kidsSessions': _kidsSessions.take(250).map((e) => e.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  String _fmtHm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  String _fmtDateHm(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${_fmtHm(dt)}';

  String _fmtDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    if (h <= 0) return '$m min';
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  Future<void> _printTicket80mm(String title, String bodyText) async {
    final store = widget.store;
    final caisseCfg = store.stationPrinters['CAISSE'];
    final hasCaisseTarget = caisseCfg != null &&
        '${caisseCfg['target'] ?? ''}'.trim().isNotEmpty;
    if (hasCaisseTarget) {
      final err = await store.sendDirectPrintJob(
        stationKey: 'CAISSE',
        text: bodyText,
      );
      if (!mounted) return;
      if (err == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('🖨️ $title imprimé directement !')),
        );
        return;
      }
    }
    // Instant browser print fallback (no dead preview modal)
    final safeText = const HtmlEscape().convert(bodyText);
    final printed = printReportA4Html(
      title,
      '<pre style="font-family:Consolas,monospace;font-size:13px;line-height:1.35;max-width:80mm;margin:0 auto;white-space:pre-wrap;">$safeText</pre>',
    );
    if (!mounted) return;
    if (printed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('🖨️ Impression lancée pour $title')),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: SelectableText(
            bodyText,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  String _buildParkingEntryText(_ParkingTicket t) {
    final store = widget.store;
    final sep = '------------------------------------';
    final tarifStr = t.rateMode == 'FIXED'
        ? 'Forfait: ${t.rateAmountMru.toStringAsFixed(0)} MRU'
        : '${t.rateAmountMru.toStringAsFixed(0)} MRU/h (${_pkFreeMinutes}m gratuit)';
    return [
      '====================================',
      t.paidAtEntry
          ? '    TICKET PARKING (PAYE ENTREE)'
          : '        TICKET ENTREE PARKING',
      '          ${store.tenantName}',
      sep,
      'Ticket: #${t.id}',
      'Caissier: ${store.currentStaff?.name ?? 'Staff'}',
      'Tarif / Type: ${t.vehicleType}',
      if (t.plate.isNotEmpty) 'Matricule: ${t.plate}',
      'Entree: ${_fmtDateHm(t.entryAt)}',
      'Tarif: $tarifStr',
      if (t.paidAtEntry) ...[
        sep,
        'TOTAL PAYE:             ${ReceiptFormatter.formatMru(t.paidMru ?? 0)}',
        'Mode: ${t.paymentMethod ?? 'Especes'}',
        'STATUT: PAYE A L\'ENTREE',
      ],
      sep,
      t.paidAtEntry
          ? 'Ticket regle. Merci et bonne visite !'
          : 'Conservez ce ticket pour la sortie.',
      '====================================',
    ].join('\n');
  }

  String _buildParkingExitText(_ParkingTicket t) {
    final store = widget.store;
    final sep = '------------------------------------';
    return [
      '====================================',
      '        RECU SORTIE PARKING',
      '          ${store.tenantName}',
      sep,
      'Ticket: #${t.id}',
      'Caissier: ${store.currentStaff?.name ?? 'Staff'}',
      if (t.plate.isNotEmpty) 'Matricule: ${t.plate}',
      'Entree: ${_fmtHm(t.entryAt)}  Sortie: ${_fmtHm(t.exitAt ?? DateTime.now())}',
      'Duree: ${_fmtDuration(t.elapsed())}',
      sep,
      'TOTAL TTC:              ${ReceiptFormatter.formatMru(t.paidMru ?? 0)}',
      'Mode: ${t.paymentMethod ?? 'Especes'}',
      sep,
      'Merci et bonne route !',
      '====================================',
    ].join('\n');
  }

  String _buildKidsTicketText(_KidsSession s) {
    final store = widget.store;
    final sep = '------------------------------------';
    final endLine = s.expectedEndAt != null
        ? 'Fin prevue: ${_fmtHm(s.expectedEndAt!)} (${s.durationMinutes} min)'
        : 'Duree: PASS ILLIMITE';
    return [
      '====================================',
      '     TICKET ESPACE ENFANTS / JEUX',
      '          ${store.tenantName}',
      sep,
      'Ticket: #${s.id}',
      'Caissier: ${store.currentStaff?.name ?? 'Staff'}',
      'Attraction: ${s.attractionName}',
      'Enfant(s): ${s.childName} (x${s.childrenCount})',
      if (s.parentPhone.isNotEmpty) 'Tel Parent: ${s.parentPhone}',
      'Debut: ${_fmtDateHm(s.startAt)}',
      endLine,
      sep,
      'TOTAL TTC:              ${ReceiptFormatter.formatMru(s.paidMru)}',
      'Mode: ${s.paymentMethod}',
      sep,
      'Bon amusement !',
      '====================================',
    ].join('\n');
  }

  Map<String, dynamic> get _currentRate {
    if (_parkingRates.isEmpty) {
      return {'name': 'Voiture', 'mode': 'FIXED', 'price': _pkFixedRateMru};
    }
    final idx = _selectedRateIdx.clamp(0, _parkingRates.length - 1);
    return _parkingRates[idx];
  }

  Future<void> _registerParkingEntry() async {
    final id = 'PK-${_pkCounter.toString().padLeft(3, '0')}';
    _pkCounter++;
    final rateCfg = _currentRate;
    final rateName = '${rateCfg['name'] ?? 'Voiture'}';
    final rateMode = '${rateCfg['mode'] ?? 'FIXED'}';
    final ratePrice = (rateCfg['price'] as num?)?.toDouble() ?? _pkFixedRateMru;
    final isOffert = _pkPayMethod.startsWith('Offert');
    final paidNow = _payAtEntry;
    final paidAmt = paidNow ? (isOffert ? 0.0 : ratePrice) : null;

    final ticket = _ParkingTicket(
      id: id,
      plate: _plateCtrl.text.trim().toUpperCase(),
      vehicleType: rateName,
      entryAt: DateTime.now(),
      rateMode: rateMode,
      rateAmountMru: ratePrice,
      paidMru: paidAmt,
      paymentMethod: paidNow ? _pkPayMethod : null,
      paidAtEntry: paidNow,
    );
    setState(() {
      _parkingTickets.insert(0, ticket);
      _plateCtrl.clear();
    });
    _save();
    if (paidNow) {
      widget.store.recordDirectServiceSale(
        serviceTag: 'PARKING',
        ticketId: ticket.id,
        itemLabel:
            'Parking ${ticket.vehicleType}${ticket.plate.isNotEmpty ? ' (${ticket.plate})' : ''}',
        amountMru: paidAmt ?? 0.0,
        paymentMethodLabel: _pkPayMethod,
      );
    }
    await _printTicket80mm(
      paidNow ? 'Ticket Parking Payé #$id' : 'Ticket Entrée Parking #$id',
      _buildParkingEntryText(ticket),
    );
  }

  Future<void> _checkoutParkingTicket(_ParkingTicket t) async {
    if (t.isPaid) {
      setState(() {
        t.exitAt = DateTime.now();
      });
      _save();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '✅ Sortie validée pour #${t.id} (déjà payé à l\'entrée : ${(t.paidMru ?? 0).toStringAsFixed(0)} MRU).'),
          ),
        );
      }
      return;
    }
    final p = FullTekThemes.paletteOf(context);
    final due = t.computeDueMru(freeMinutes: _pkFreeMinutes);
    String method = 'Espèces';
    final amountCtrl = TextEditingController(text: due.toStringAsFixed(0));

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Text('Sortie Parking #${t.id}'),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${t.vehicleType}${t.plate.isNotEmpty ? ' · ${t.plate}' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  'Entrée : ${_fmtHm(t.entryAt)} · Durée : ${_fmtDuration(t.elapsed())}',
                  style: TextStyle(color: p.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Montant à encaisser (MRU)',
                    suffixText: 'MRU',
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    'Espèces',
                    ...widget.store.activeWallets,
                    'Offert (Client Resto)',
                  ].map((m) {
                    return ChoiceChip(
                      label: Text(m, style: const TextStyle(fontSize: 12)),
                      selected: method == m,
                      onSelected: (_) => setD(() {
                        method = m;
                        if (m.startsWith('Offert')) {
                          amountCtrl.text = '0';
                        } else if (amountCtrl.text == '0') {
                          amountCtrl.text = due.toStringAsFixed(0);
                        }
                      }),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              onPressed: () => Navigator.of(ctx).pop(true),
              label: const Text('Valider Sortie & Imprimer'),
            ),
          ],
        ),
      ),
    );
    final finalAmt = double.tryParse(amountCtrl.text.trim()) ?? due;
    amountCtrl.dispose();
    if (confirmed != true) return;

    setState(() {
      t.exitAt = DateTime.now();
      t.paidMru = finalAmt;
      t.paymentMethod = method;
    });
    _save();
    widget.store.recordDirectServiceSale(
      serviceTag: 'PARKING',
      ticketId: t.id,
      itemLabel:
          'Parking ${t.vehicleType}${t.plate.isNotEmpty ? ' (${t.plate})' : ''}',
      amountMru: finalAmt,
      paymentMethodLabel: method,
    );
    await _printTicket80mm('Reçu Sortie Parking #${t.id}', _buildParkingExitText(t));
  }

  Future<void> _registerKidsSession() async {
    final attr = _attractions[_selectedAttractionIdx];
    final id = 'ENF-${_kidsCounter.toString().padLeft(3, '0')}';
    _kidsCounter++;
    final unitPrice = (attr['price'] as num).toDouble();
    final total = unitPrice * _childrenCount;
    final session = _KidsSession(
      id: id,
      childName: _childNameCtrl.text.trim().isEmpty
          ? 'Enfant #$id'
          : _childNameCtrl.text.trim(),
      parentPhone: _parentPhoneCtrl.text.trim(),
      childrenCount: _childrenCount,
      attractionName: '${attr['name']}',
      startAt: DateTime.now(),
      durationMinutes: (attr['minutes'] as num).toInt(),
      paidMru: total,
      paymentMethod: _kidsPayMethod,
    );
    setState(() {
      _kidsSessions.insert(0, session);
      _childNameCtrl.clear();
      _parentPhoneCtrl.clear();
      _childrenCount = 1;
    });
    _save();
    widget.store.recordDirectServiceSale(
      serviceTag: 'ATTRACTIONS',
      ticketId: session.id,
      itemLabel: '${session.attractionName} (${session.childName})',
      amountMru: total,
      paymentMethodLabel: session.paymentMethod,
      quantity: session.childrenCount,
    );
    await _printTicket80mm('Ticket Espace Enfants #$id', _buildKidsTicketText(session));
  }

  Future<void> _openParkingRatesDialog() async {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController(text: '100');
    final freeCtrl = TextEditingController(text: '$_pkFreeMinutes');
    String newMode = 'FIXED';
    int? editingIdx;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.tune_rounded, color: Colors.blueAccent, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tarifs Poste Parking (Personnalisables)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Créer / Modifier un tarif
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nom du tarif / véhicule *',
                          hintText: 'ex: Voiture, VIP, Nuit...',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: priceCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Prix (MRU) *',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ChoiceChip(
                      selected: newMode == 'FIXED',
                      label: const Text('Forfait fixe',
                          style: TextStyle(fontSize: 12)),
                      onSelected: (_) => setD(() => newMode = 'FIXED'),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      selected: newMode == 'HOURLY',
                      label: const Text('Horaire (/ heure)',
                          style: TextStyle(fontSize: 12)),
                      onSelected: (_) => setD(() => newMode = 'HOURLY'),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: () {
                        final nm = nameCtrl.text.trim();
                        final pr = double.tryParse(priceCtrl.text.trim());
                        if (nm.isEmpty || pr == null || pr < 0) return;
                        setState(() {
                          final entry = {
                            'name': nm,
                            'mode': newMode,
                            'price': pr,
                          };
                          if (editingIdx != null &&
                              editingIdx! >= 0 &&
                              editingIdx! < _parkingRates.length) {
                            _parkingRates[editingIdx!] = entry;
                          } else {
                            _parkingRates.add(entry);
                          }
                          if (newMode == 'FIXED') _pkFixedRateMru = pr;
                          if (newMode == 'HOURLY') _pkHourlyRateMru = pr;
                        });
                        _save();
                        nameCtrl.clear();
                        priceCtrl.text = '100';
                        editingIdx = null;
                        setD(() {});
                      },
                      icon: Icon(
                          editingIdx != null ? Icons.save : Icons.add_rounded,
                          size: 16),
                      label: Text(editingIdx != null ? 'Modifier' : 'Ajouter'),
                    ),
                  ],
                ),
                const Divider(height: 18),
                SizedBox(
                  height: 220,
                  child: _parkingRates.isEmpty
                      ? const Center(
                          child: Text('Aucun tarif configuré. Ajoutez-en un ci-dessus.'),
                        )
                      : ListView.separated(
                          itemCount: _parkingRates.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final r = _parkingRates[i];
                            final isHourly = r['mode'] == 'HOURLY';
                            final pr = (r['price'] as num).toDouble();
                            return ListTile(
                              dense: true,
                              leading: Icon(
                                isHourly
                                    ? Icons.schedule_rounded
                                    : Icons.local_parking_rounded,
                                color: isHourly ? Colors.orange : Colors.blue,
                              ),
                              title: Text('${r['name']}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13)),
                              subtitle: Text(
                                isHourly
                                    ? '${pr.toStringAsFixed(0)} MRU / heure'
                                    : 'Forfait fixe · ${pr.toStringAsFixed(0)} MRU',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Modifier',
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 18),
                                    onPressed: () {
                                      editingIdx = i;
                                      nameCtrl.text = '${r['name']}';
                                      priceCtrl.text = pr.toStringAsFixed(0);
                                      newMode = isHourly ? 'HOURLY' : 'FIXED';
                                      setD(() {});
                                    },
                                  ),
                                  if (_parkingRates.length > 1)
                                    IconButton(
                                      tooltip: 'Supprimer',
                                      icon: const Icon(Icons.delete_outline,
                                          size: 18, color: Colors.redAccent),
                                      onPressed: () {
                                        setState(() {
                                          _parkingRates.removeAt(i);
                                          if (_selectedRateIdx >=
                                              _parkingRates.length) {
                                            _selectedRateIdx = 0;
                                          }
                                        });
                                        _save();
                                        setD(() {});
                                      },
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                const Divider(height: 16),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Minutes gratuites (mode horaire uniquement) :',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                    SizedBox(
                      width: 100,
                      child: TextField(
                        controller: freeCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          suffixText: 'min',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) {
                          final m = int.tryParse(v.trim());
                          if (m != null && m >= 0) {
                            setState(() => _pkFreeMinutes = m);
                            _save();
                          }
                        },
                      ),
                    ),
                  ],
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
        ),
      ),
    );
    nameCtrl.dispose();
    priceCtrl.dispose();
    freeCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final today = DateTime.now();
    bool isToday(DateTime dt) =>
        dt.year == today.year && dt.month == today.month && dt.day == today.day;

    final activeParking = _parkingTickets.where((t) => t.isActive).toList();
    final closedParkingToday = _parkingTickets
        .where((t) => !t.isActive && isToday(t.exitAt ?? t.entryAt))
        .toList();
    final parkingRevenueToday = _parkingTickets
        .where((t) =>
            t.paidMru != null &&
            isToday(t.paidAtEntry ? t.entryAt : (t.exitAt ?? t.entryAt)))
        .fold<double>(0, (s, t) => s + (t.paidMru ?? 0));

    final activeKids = _kidsSessions.where((s) => s.isActive).toList();
    final todayKids = _kidsSessions.where((s) => isToday(s.startAt)).toList();
    final kidsRevenueToday =
        todayKids.fold<double>(0, (s, k) => s + k.paidMru);

    return Scaffold(
      backgroundColor: p.bg,
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header + 2-tab switch
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ChoiceChip(
                      key: const Key('pk_tab_parking'),
                      avatar: const Icon(Icons.local_parking_rounded, size: 17),
                      label: Text('🅿️ Poste Parking (${activeParking.length})',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      selected: _tab == 0,
                      onSelected: (_) => setState(() => _tab = 0),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      key: const Key('pk_tab_kids'),
                      avatar: const Icon(Icons.attractions_rounded, size: 17),
                      label: Text(
                          '🎡 Espace Enfants & Attractions (${activeKids.length})',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      selected: _tab == 1,
                      onSelected: (_) => setState(() => _tab = 1),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    _kpiPill('CA Parking Jour',
                        '${parkingRevenueToday.toStringAsFixed(0)} MRU', p.primary, p),
                    _kpiPill('CA Attractions Jour',
                        '${kidsRevenueToday.toStringAsFixed(0)} MRU', p.success, p),
                    if (_tab == 0)
                      OutlinedButton.icon(
                        onPressed: _openParkingRatesDialog,
                        icon: const Icon(Icons.tune_rounded, size: 16),
                        label: const Text('Tarifs'),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _tab == 0
                  ? _buildParkingTab(p, activeParking, closedParkingToday)
                  : _buildKidsTab(p, activeKids, todayKids),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kpiPill(String label, String val, Color color, PosPalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label : ',
              style: TextStyle(fontSize: 11.5, color: p.textMuted)),
          Text(val,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w900, color: color)),
        ],
      ),
    );
  }

  /// Compact, clean payment method selector:
  /// 5 main Mauritanian payment methods as chips + a compact dropdown for the remaining wallets.
  Widget _buildCompactPaySelector({
    required PosPalette p,
    required String selected,
    required bool includeOffert,
    required ValueChanged<String> onSelected,
  }) {
    const primaryWalletNames = ['Bankily', 'Masrivi', 'Sedad', 'BIM-Bank'];
    final allWallets = widget.store.activeWallets;
    final primaryMethods = <String>[
      'Espèces',
      ...primaryWalletNames.where((w) => allWallets.contains(w)),
      if (includeOffert) 'Offert (Client Resto)',
    ];
    final extraWallets =
        allWallets.where((w) => !primaryWalletNames.contains(w)).toList();
    final isExtraSelected = extraWallets.contains(selected);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: primaryMethods.map((m) {
            return ChoiceChip(
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              label: Text(
                m,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight:
                      selected == m ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
              selected: selected == m,
              onSelected: (_) => onSelected(m),
            );
          }).toList(),
        ),
        if (extraWallets.isNotEmpty) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: isExtraSelected ? selected : null,
            isDense: true,
            decoration: InputDecoration(
              labelText: isExtraSelected
                  ? 'Wallet sélectionné'
                  : 'Autres wallets (${extraWallets.length})',
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: p.border),
              ),
            ),
            items: extraWallets
                .map((w) => DropdownMenuItem(
                      value: w,
                      child: Text(w, style: const TextStyle(fontSize: 12)),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) onSelected(v);
            },
          ),
        ],
      ],
    );
  }

  Widget _buildParkingTab(
    PosPalette p,
    List<_ParkingTicket> active,
    List<_ParkingTicket> closedToday,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left: Quick Vehicle Entry
        SizedBox(
          width: 340,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('🚗 Nouvelle Entrée Véhicule',
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                              color: p.textPrimary)),
                      IconButton(
                        tooltip: 'Créer / Modifier Tarifs Parking',
                        onPressed: _openParkingRatesDialog,
                        icon: const Icon(Icons.add_circle_outline_rounded,
                            size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('pk_plate_input'),
                    controller: _plateCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Immatriculation (optionnel)',
                      prefixIcon: Icon(Icons.directions_car_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text('Tarif / Type véhicule :',
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: List.generate(_parkingRates.length, (i) {
                      final r = _parkingRates[i];
                      final isH = r['mode'] == 'HOURLY';
                      final pr = (r['price'] as num).toDouble();
                      return ChoiceChip(
                        label: Text(
                          '${r['name']} · ${pr.toStringAsFixed(0)} MRU${isH ? '/h' : ''}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: _selectedRateIdx == i,
                        onSelected: (_) => setState(() {
                          _selectedRateIdx = i;
                          _payAtEntry = !isH;
                        }),
                      );
                    }),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: const [
                      ButtonSegment(
                        value: true,
                        label: Text('💵 Entrée',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w800)),
                      ),
                      ButtonSegment(
                        value: false,
                        label: Text('⏱️ Sortie',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w800)),
                      ),
                    ],
                    selected: {_payAtEntry},
                    onSelectionChanged: (s) {
                      setState(() => _payAtEntry = s.first);
                      _save();
                    },
                  ),
                  if (_payAtEntry) ...[
                    const SizedBox(height: 10),
                    Text('Mode de règlement :',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.textMuted)),
                    const SizedBox(height: 6),
                    _buildCompactPaySelector(
                      p: p,
                      selected: _pkPayMethod,
                      includeOffert: true,
                      onSelected: (m) => setState(() => _pkPayMethod = m),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Builder(builder: (_) {
                    final r = _currentRate;
                    final pr = _pkPayMethod.startsWith('Offert')
                        ? 0.0
                        : ((r['price'] as num?)?.toDouble() ?? _pkFixedRateMru);
                    return FilledButton.icon(
                      key: const Key('pk_entry_submit_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: _payAtEntry ? p.success : p.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _registerParkingEntry,
                      icon: Icon(_payAtEntry
                          ? Icons.payments_rounded
                          : Icons.confirmation_number_rounded),
                      label: Text(
                        _payAtEntry
                            ? 'Encaisser ${pr.toStringAsFixed(0)} MRU + Ticket 80mm'
                            : 'Entrée + Imprimer Ticket 80mm',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        // Right: Active Vehicles + Closed Today
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                            visualDensity: VisualDensity.compact),
                        segments: [
                          ButtonSegment(
                            value: 0,
                            label: Text('🚗 Garés (${active.length})',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                          ButtonSegment(
                            value: 1,
                            label: Text(
                                '📋 Historique Entrées/Sorties (${_parkingTickets.length})',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                        ],
                        selected: {_pkListTab},
                        onSelectionChanged: (s) =>
                            setState(() => _pkListTab = s.first),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 14),
                if (_pkListTab == 1) ...[
                  TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      hintText:
                          'Rechercher immatriculation, n° ticket, type ou date (ex: 11/12)...',
                    ),
                    onChanged: (v) => setState(() => _pkHistoryQuery = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        final q = _pkHistoryQuery.trim().toLowerCase();
                        final allSorted = List<_ParkingTicket>.from(
                            _parkingTickets)
                          ..sort((a, b) => b.entryAt.compareTo(a.entryAt));
                        final filtered = allSorted.where((t) {
                          if (q.isEmpty) return true;
                          return t.id.toLowerCase().contains(q) ||
                              t.plate.toLowerCase().contains(q) ||
                              t.vehicleType.toLowerCase().contains(q) ||
                              _fmtDateTime(t.entryAt).toLowerCase().contains(q);
                        }).toList();
                        if (filtered.isEmpty) {
                          return Center(
                            child: Text(
                              'Aucun passage enregistré dans l\'historique.',
                              style: TextStyle(color: p.textMuted),
                            ),
                          );
                        }
                        return ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final t = filtered[idx];
                            final isOut = t.exitAt != null;
                            final dur = (t.exitAt ?? DateTime.now())
                                .difference(t.entryAt);
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: p.surfaceAlt,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: p.border),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isOut
                                        ? Icons.check_circle_rounded
                                        : Icons.local_parking_rounded,
                                    color: isOut ? p.success : p.primary,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '#${t.id} · ${t.plate.isEmpty ? t.vehicleType : '${t.plate} (${t.vehicleType})'}',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                              color: p.textPrimary),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '🟢 Entrée : ${_fmtDateTime(t.entryAt)}   ·   ${isOut ? '🔴 Sortie : ${_fmtDateTime(t.exitAt!)}' : '⏳ EN COURS'}   ·   Durée : ${_fmtDuration(dur)}',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: p.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '${(t.paidMru ?? 0).toStringAsFixed(0)} MRU\n${t.paymentMethod ?? ''}',
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.primary,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ] else
                Expanded(
                  child: active.isEmpty && closedToday.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun véhicule enregistré. Saisissez une entrée à gauche.',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : ListView(
                          children: [
                            ...active.map((t) {
                              final due =
                                  t.computeDueMru(freeMinutes: _pkFreeMinutes);
                              return Card(
                                color: p.surfaceAlt,
                                margin: const EdgeInsets.only(bottom: 8),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor:
                                        p.primary.withValues(alpha: 0.16),
                                    child: Icon(Icons.local_parking_rounded,
                                        color: p.primary),
                                  ),
                                  title: Text(
                                    '#${t.id} · ${t.plate.isEmpty ? t.vehicleType : '${t.plate} (${t.vehicleType})'}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800),
                                  ),
                                  subtitle: Text(
                                    t.isPaid
                                        ? 'Entrée ${_fmtHm(t.entryAt)} · Durée : ${_fmtDuration(t.elapsed())} · ✅ PAYÉ À L\'ENTRÉE (${(t.paidMru ?? 0).toStringAsFixed(0)} MRU · ${t.paymentMethod ?? ''})'
                                        : 'Entrée ${_fmtHm(t.entryAt)} · Durée : ${_fmtDuration(t.elapsed())} · À payer : ${due.toStringAsFixed(0)} MRU',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Réimprimer ticket entrée',
                                        onPressed: () => _printTicket80mm(
                                          'Duplicata Parking #${t.id}',
                                          _buildParkingEntryText(t),
                                        ),
                                        icon: const Icon(Icons.print_outlined,
                                            size: 20),
                                      ),
                                      FilledButton.icon(
                                        style: t.isPaid
                                            ? FilledButton.styleFrom(
                                                backgroundColor: p.success,
                                                foregroundColor: Colors.white,
                                              )
                                            : null,
                                        onPressed: () =>
                                            _checkoutParkingTicket(t),
                                        icon: const Icon(
                                            Icons.exit_to_app_rounded,
                                            size: 16),
                                        label: Text(t.isPaid
                                            ? 'Sortie (Payé ✓)'
                                            : 'Sortie · ${due.toStringAsFixed(0)} MRU'),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                            if (closedToday.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text('Historique Sorties du Jour',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: p.textMuted)),
                              const SizedBox(height: 6),
                              ...closedToday.take(20).map((t) => ListTile(
                                    dense: true,
                                    leading: Icon(Icons.check_circle_rounded,
                                        color: p.success, size: 18),
                                    title: Text(
                                        '#${t.id} · ${t.plate.isEmpty ? t.vehicleType : t.plate} (${_fmtDuration(t.elapsed())})'),
                                    subtitle: Text(
                                        '${_fmtHm(t.entryAt)} → ${_fmtHm(t.exitAt!)} · ${t.paymentMethod ?? ''}'),
                                    trailing: Text(
                                      '${(t.paidMru ?? 0).toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          color: p.success),
                                    ),
                                  )),
                            ],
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

  Widget _buildKidsTab(
    PosPalette p,
    List<_KidsSession> active,
    List<_KidsSession> todayAll,
  ) {
    final attr = _attractions[_selectedAttractionIdx];
    final previewTotal = ((attr['price'] as num).toDouble()) * _childrenCount;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left: New Kids Ticket
        SizedBox(
          width: 350,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('🎡 Nouveau Ticket Espace Enfants',
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                          color: p.textPrimary)),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('kids_name_input'),
                    controller: _childNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Prénom de l\'enfant (optionnel)',
                      prefixIcon: Icon(Icons.child_care_rounded),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _parentPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Téléphone Parent (alerte fin temps)',
                      prefixIcon: Icon(Icons.phone_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text('Formule / Attraction :',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: p.textMuted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: List.generate(_attractions.length, (i) {
                      final a = _attractions[i];
                      return ChoiceChip(
                        label: Text(
                          '${a['name']} (${(a['price'] as num).toStringAsFixed(0)} MRU)',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: _selectedAttractionIdx == i,
                        onSelected: (_) =>
                            setState(() => _selectedAttractionIdx = i),
                      );
                    }),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text('Nb enfants :',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      IconButton(
                        onPressed: _childrenCount > 1
                            ? () => setState(() => _childrenCount--)
                            : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text('$_childrenCount',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w900)),
                      IconButton(
                        onPressed: () => setState(() => _childrenCount++),
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                  _buildCompactPaySelector(
                    p: p,
                    selected: _kidsPayMethod,
                    includeOffert: false,
                    onSelected: (m) => setState(() => _kidsPayMethod = m),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const Key('kids_submit_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.success,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _registerKidsSession,
                    icon: const Icon(Icons.confirmation_number_rounded),
                    label: Text(
                      'Encaisser ${previewTotal.toStringAsFixed(0)} MRU + Ticket 80mm',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        // Right: Active Kids with live countdown
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                            visualDensity: VisualDensity.compact),
                        segments: [
                          ButtonSegment(
                            value: 0,
                            label: Text('⏳ En session (${active.length})',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                          ButtonSegment(
                            value: 1,
                            label: Text(
                                '📋 Historique Sécurité (${_kidsSessions.length})',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w800)),
                          ),
                        ],
                        selected: {_kidsListTab},
                        onSelectionChanged: (s) =>
                            setState(() => _kidsListTab = s.first),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 14),
                if (_kidsListTab == 1) ...[
                  TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      hintText:
                          'Rechercher prénom enfant, téléphone parent, n° ticket ou date (ex: 11/12)...',
                    ),
                    onChanged: (v) => setState(() => _kidsHistoryQuery = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        final q = _kidsHistoryQuery.trim().toLowerCase();
                        final allSorted = List<_KidsSession>.from(_kidsSessions)
                          ..sort((a, b) => b.startAt.compareTo(a.startAt));
                        final filtered = allSorted.where((s) {
                          if (q.isEmpty) return true;
                          return s.id.toLowerCase().contains(q) ||
                              s.childName.toLowerCase().contains(q) ||
                              s.parentPhone.toLowerCase().contains(q) ||
                              s.attractionName.toLowerCase().contains(q) ||
                              _fmtDateTime(s.startAt)
                                  .toLowerCase()
                                  .contains(q);
                        }).toList();
                        if (filtered.isEmpty) {
                          return Center(
                            child: Text(
                              'Aucune session enregistrée dans l\'historique.',
                              style: TextStyle(color: p.textMuted),
                            ),
                          );
                        }
                        return ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final s = filtered[idx];
                            final isOut = s.endedAt != null;
                            final dur = (s.endedAt ?? DateTime.now())
                                .difference(s.startAt);
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: p.surfaceAlt,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isOut
                                      ? p.border
                                      : p.primary.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isOut
                                        ? Icons.verified_user_rounded
                                        : Icons.child_care_rounded,
                                    color: isOut ? p.success : p.primary,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '#${s.id} · ${s.childName} (×${s.childrenCount}) — ${s.attractionName}',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                              color: p.textPrimary),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '📞 Parent : ${s.parentPhone.isEmpty ? 'Non renseigné' : s.parentPhone}',
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: p.primary),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '🟢 Entrée : ${_fmtDateTime(s.startAt)}   ·   ${isOut ? '🔴 Sortie : ${_fmtDateTime(s.endedAt!)}' : '⏳ EN SESSION'}   ·   Durée : ${_fmtDuration(dur)}',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: p.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '${s.paidMru.toStringAsFixed(0)} MRU\n${s.paymentMethod}',
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ] else
                Expanded(
                  child: active.isEmpty
                      ? Center(
                          child: Text(
                            'Aucune session enfant active pour le moment.',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : ListView.builder(
                          itemCount: active.length,
                          itemBuilder: (_, idx) {
                            final s = active[idx];
                            final rem = s.remainingMinutes();
                            final isExpired = s.durationMinutes > 0 && rem <= 0;
                            final isSoon =
                                s.durationMinutes > 0 && rem > 0 && rem <= 5;
                            final badgeColor = isExpired
                                ? Colors.redAccent
                                : (isSoon ? Colors.orange : p.success);
                            final statusTxt = s.durationMinutes == 0
                                ? '♾️ Illimité'
                                : (isExpired
                                    ? '⏰ TEMPS ÉCOULÉ (${rem.abs()}m)'
                                    : '⏳ Reste $rem min (fin ${_fmtHm(s.expectedEndAt!)})');
                            return Card(
                              color: isExpired
                                  ? Colors.redAccent.withValues(alpha: 0.12)
                                  : p.surfaceAlt,
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor:
                                      badgeColor.withValues(alpha: 0.18),
                                  child: Icon(Icons.attractions_rounded,
                                      color: badgeColor),
                                ),
                                title: Text(
                                  '#${s.id} · ${s.childName} (x${s.childrenCount}) — ${s.attractionName}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                                subtitle: Text(
                                  '$statusTxt${s.parentPhone.isNotEmpty ? ' · 📞 ${s.parentPhone}' : ''}',
                                  style: TextStyle(
                                      color: badgeColor,
                                      fontWeight: FontWeight.w700),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (s.durationMinutes > 0)
                                      OutlinedButton(
                                        onPressed: () {
                                          setState(() {
                                            s.durationMinutes += 30;
                                            s.paidMru += 100;
                                          });
                                          _save();
                                          widget.store.recordDirectServiceSale(
                                            serviceTag: 'ATTRACTIONS',
                                            ticketId: '${s.id}-EXT',
                                            itemLabel:
                                                'Prolongation +30m (${s.childName})',
                                            amountMru: 100,
                                            paymentMethodLabel: s.paymentMethod,
                                            quantity: s.childrenCount,
                                          );
                                        },
                                        child: const Text('+30m'),
                                      ),
                                    const SizedBox(width: 6),
                                    FilledButton(
                                      onPressed: () {
                                        setState(
                                            () => s.endedAt = DateTime.now());
                                        _save();
                                      },
                                      child: const Text('✅ Sortie'),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
