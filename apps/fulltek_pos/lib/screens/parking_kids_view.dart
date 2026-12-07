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
  });

  bool get isActive => exitAt == null;

  Duration elapsed([DateTime? now]) =>
      (exitAt ?? now ?? DateTime.now()).difference(entryAt);

  double computeDueMru({int freeMinutes = 15, DateTime? now}) {
    if (paidMru != null) return paidMru!;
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
  String _selectedVehicle = 'Voiture';
  String _selectedPkMode = 'FIXED'; // FIXED | HOURLY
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
      '        TICKET ENTREE PARKING',
      '          ${store.tenantName}',
      sep,
      'Ticket: #${t.id}',
      'Vehicule: ${t.vehicleType}',
      if (t.plate.isNotEmpty) 'Matricule: ${t.plate}',
      'Entree: ${_fmtDateHm(t.entryAt)}',
      'Tarif: $tarifStr',
      sep,
      'Conservez ce ticket pour la sortie.',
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

  Future<void> _registerParkingEntry() async {
    final id = 'PK-${_pkCounter.toString().padLeft(3, '0')}';
    _pkCounter++;
    final rate = _selectedPkMode == 'FIXED' ? _pkFixedRateMru : _pkHourlyRateMru;
    final ticket = _ParkingTicket(
      id: id,
      plate: _plateCtrl.text.trim().toUpperCase(),
      vehicleType: _selectedVehicle,
      entryAt: DateTime.now(),
      rateMode: _selectedPkMode,
      rateAmountMru: rate,
    );
    setState(() {
      _parkingTickets.insert(0, ticket);
      _plateCtrl.clear();
    });
    _save();
    await _printTicket80mm('Ticket Entrée Parking #$id', _buildParkingEntryText(ticket));
  }

  Future<void> _checkoutParkingTicket(_ParkingTicket t) async {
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
    final fixedCtrl = TextEditingController(text: _pkFixedRateMru.toStringAsFixed(0));
    final hourCtrl = TextEditingController(text: _pkHourlyRateMru.toStringAsFixed(0));
    final freeCtrl = TextEditingController(text: '$_pkFreeMinutes');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('⚙️ Tarifs Poste Parking'),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: fixedCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Tarif Forfait fixe (MRU)', suffixText: 'MRU'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: hourCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Tarif Horaire (MRU / heure)', suffixText: 'MRU'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: freeCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Minutes gratuites (mode horaire)',
                    suffixText: 'min'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Enregistrer')),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _pkFixedRateMru = double.tryParse(fixedCtrl.text.trim()) ?? _pkFixedRateMru;
        _pkHourlyRateMru = double.tryParse(hourCtrl.text.trim()) ?? _pkHourlyRateMru;
        _pkFreeMinutes = int.tryParse(freeCtrl.text.trim()) ?? _pkFreeMinutes;
      });
      _save();
    }
    fixedCtrl.dispose();
    hourCtrl.dispose();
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
    final parkingRevenueToday = closedParkingToday.fold<double>(
        0, (s, t) => s + (t.paidMru ?? 0));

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
                  Text('🚗 Nouvelle Entrée Véhicule',
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                          color: p.textPrimary)),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('pk_plate_input'),
                    controller: _plateCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Immatriculation (ex: 4521 AA 00)',
                      prefixIcon: Icon(Icons.directions_car_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: ['Voiture', '4x4 / SUV', 'Moto', 'Camion'].map((v) {
                      return ChoiceChip(
                        label: Text(v, style: const TextStyle(fontSize: 12)),
                        selected: _selectedVehicle == v,
                        onSelected: (_) => setState(() => _selectedVehicle = v),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Text(
                              'Forfait ${_pkFixedRateMru.toStringAsFixed(0)} MRU',
                              style: const TextStyle(fontSize: 11.5)),
                          selected: _selectedPkMode == 'FIXED',
                          onSelected: (_) =>
                              setState(() => _selectedPkMode = 'FIXED'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ChoiceChip(
                          label: Text(
                              '${_pkHourlyRateMru.toStringAsFixed(0)} MRU/h',
                              style: const TextStyle(fontSize: 11.5)),
                          selected: _selectedPkMode == 'HOURLY',
                          onSelected: (_) =>
                              setState(() => _selectedPkMode = 'HOURLY'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const Key('pk_entry_submit_btn'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _registerParkingEntry,
                    icon: const Icon(Icons.confirmation_number_rounded),
                    label: const Text('Entrée + Imprimer Ticket 80mm',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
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
                Text(
                  'Véhicules actuellement garés (${active.length}) · Sorties jour (${closedToday.length})',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                      color: p.textPrimary),
                ),
                const Divider(height: 16),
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
                                    'Entrée ${_fmtHm(t.entryAt)} · Durée : ${_fmtDuration(t.elapsed())} · À payer : ${due.toStringAsFixed(0)} MRU',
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
                                        onPressed: () =>
                                            _checkoutParkingTicket(t),
                                        icon: const Icon(
                                            Icons.exit_to_app_rounded,
                                            size: 16),
                                        label: Text(
                                            'Sortie · ${due.toStringAsFixed(0)} MRU'),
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
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: ['Espèces', ...widget.store.activeWallets]
                        .map((m) => ChoiceChip(
                              label:
                                  Text(m, style: const TextStyle(fontSize: 11.5)),
                              selected: _kidsPayMethod == m,
                              onSelected: (_) =>
                                  setState(() => _kidsPayMethod = m),
                            ))
                        .toList(),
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
                Text(
                  'Enfants en session (${active.length}) · Tickets du jour (${todayAll.length})',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                      color: p.textPrimary),
                ),
                const Divider(height: 16),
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
