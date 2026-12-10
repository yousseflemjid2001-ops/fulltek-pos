import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../services/hotel_store.dart';
import '../services/local_storage.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/whatsapp_share_chooser.dart';

/// 🛎️ Services Hôteliers 100 % dédiés Hôtellerie :
/// - Tab 0 : Room Service, Minibar, Blanchisserie, Spa & Transferts (Post direct sur Folio Chambre)
/// - Tab 1 : Salles de Conférence & Banquets (MICE) + Devis / Facture PDF A4 & WhatsApp
/// - Tab 2 : Parking Hôtel & Valet (Résident inclus / Report sur Chambre / Visiteur payant)
class HotelServicesView extends StatefulWidget {
  final PosStore store;
  final int initialTab; // 0 = Room Service & Extras, 1 = Salles MICE, 2 = Parking Valet
  final VoidCallback? onOpenFullRestaurantPos;

  const HotelServicesView({
    super.key,
    required this.store,
    this.initialTab = 0,
    this.onOpenFullRestaurantPos,
  });

  @override
  State<HotelServicesView> createState() => _HotelServicesViewState();
}

class _HotelServicesViewState extends State<HotelServicesView> {
  late final HotelStore _hotel;
  late int _tab;
  String? _selectedResId;
  String _serviceCategory = 'ROOM_SERVICE'; // ROOM_SERVICE | MINIBAR | LAUNDRY | SPA | TRANSFER
  final Map<String, ({String name, String kind, double price, int qty})> _cart = {};

  // MICE Conference & Banquet bookings (persisted locally per tenant)
  List<Map<String, dynamic>> _miceBookings = [];

  // Hotel Valet / Parking records (persisted locally per tenant)
  List<Map<String, dynamic>> _valetCars = [];

  static const _emerald = Color(0xFF0D9488);
  static const _gold = Color(0xFFD4AF37);

  static const List<({String cat, String kind, String name, double price, String unit})>
      _catalog = [
    // Room Service
    (cat: 'ROOM_SERVICE', kind: 'POS_RESTO', name: 'Petit-Déjeuner Continental en Chambre', price: 350, unit: 'plateau'),
    (cat: 'ROOM_SERVICE', kind: 'POS_RESTO', name: 'Petit-Déjeuner Royal VIP', price: 600, unit: 'plateau'),
    (cat: 'ROOM_SERVICE', kind: 'POS_RESTO', name: 'Menu Déjeuner / Dîner Room Service', price: 950, unit: 'menu'),
    (cat: 'ROOM_SERVICE', kind: 'POS_RESTO', name: 'Assiette Grillades Mixtes', price: 750, unit: 'plat'),
    (cat: 'ROOM_SERVICE', kind: 'POS_RESTO', name: 'Club Sandwich & Frites', price: 450, unit: 'plat'),
    (cat: 'ROOM_SERVICE', kind: 'POS_RESTO', name: 'Plateau Fruits Frais & Thé / Café', price: 400, unit: 'plateau'),
    // Minibar
    (cat: 'MINIBAR', kind: 'MINIBAR', name: 'Eau Minérale 0.5L (Minibar)', price: 100, unit: 'btl'),
    (cat: 'MINIBAR', kind: 'MINIBAR', name: 'Soda / Jus Frais (Minibar)', price: 180, unit: 'can'),
    (cat: 'MINIBAR', kind: 'MINIBAR', name: 'Café Capsule / Thé (Minibar)', price: 150, unit: 'unité'),
    (cat: 'MINIBAR', kind: 'MINIBAR', name: 'Snacks / Chocolat / Noix', price: 250, unit: 'sachet'),
    // Blanchisserie / Pressing
    (cat: 'LAUNDRY', kind: 'LAUNDRY', name: 'Lavage & Repassage Chemise / Polo', price: 200, unit: 'pièce'),
    (cat: 'LAUNDRY', kind: 'LAUNDRY', name: 'Pantalon / Boubou / Robe', price: 350, unit: 'pièce'),
    (cat: 'LAUNDRY', kind: 'LAUNDRY', name: 'Costume Complet (Pressing Express)', price: 800, unit: 'ensemble'),
    (cat: 'LAUNDRY', kind: 'LAUNDRY', name: 'Repassage Seul Express (2h)', price: 150, unit: 'pièce'),
    // Spa & Bien-être
    (cat: 'SPA', kind: 'SPA', name: 'Accès Piscine & Transat (Visiteur)', price: 1000, unit: 'pers'),
    (cat: 'SPA', kind: 'SPA', name: 'Hammam Traditionnel & Gommage', price: 2500, unit: 'séance'),
    (cat: 'SPA', kind: 'SPA', name: 'Massage Relaxant 60 min', price: 4000, unit: 'séance'),
    (cat: 'SPA', kind: 'SPA', name: 'Accès Salle de Sport / Fitness', price: 800, unit: 'jour'),
    // Transferts & Conciergerie
    (cat: 'TRANSFER', kind: 'PARKING', name: 'Transfert Aéroport (Aller simple)', price: 2500, unit: 'trajet'),
    (cat: 'TRANSFER', kind: 'PARKING', name: 'Transfert Aéroport VIP (4x4)', price: 4500, unit: 'trajet'),
    (cat: 'TRANSFER', kind: 'PARKING', name: 'Mise à disposition Chauffeur (Demi-journée)', price: 6000, unit: '4h'),
    (cat: 'TRANSFER', kind: 'PARKING', name: 'Late Check-Out (jusqu\'à 18h00)', price: 5000, unit: 'forfait'),
  ];

  String get _miceKey => 'fulltek_hotel_mice_v1_${widget.store.tenantCode}';
  String get _valetKey => 'fulltek_hotel_valet_v1_${widget.store.tenantCode}';

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_refresh);
    if (_hotel.inHouseReservations.isNotEmpty) {
      _selectedResId = _hotel.inHouseReservations.first.id;
    }
    _loadExtras();
  }

  @override
  void didUpdateWidget(covariant HotelServicesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      setState(() => _tab = widget.initialTab);
    }
  }

  @override
  void dispose() {
    _hotel.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _loadExtras() {
    try {
      final mRaw = localStorageRead(_miceKey);
      if (mRaw != null && mRaw.isNotEmpty) {
        final list = jsonDecode(mRaw);
        if (list is List) {
          _miceBookings = list
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
      final vRaw = localStorageRead(_valetKey);
      if (vRaw != null && vRaw.isNotEmpty) {
        final list = jsonDecode(vRaw);
        if (list is List) {
          _valetCars = list
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {}
  }

  void _saveMice() => localStorageWrite(_miceKey, jsonEncode(_miceBookings));
  void _saveValet() => localStorageWrite(_valetKey, jsonEncode(_valetCars));

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: switch (_tab) {
        1 => _buildMiceTab(p),
        2 => _buildValetParkingTab(p),
        _ => _buildRoomServiceExtrasTab(p),
      },
    );
  }

  // ==================== TAB 0 : ROOM SERVICE, MINIBAR, PRESSING, SPA ====================

  Widget _buildRoomServiceExtrasTab(PosPalette p) {
    final occupied = _hotel.inHouseReservations;
    if (_selectedResId != null && !occupied.any((r) => r.id == _selectedResId)) {
      _selectedResId = occupied.isNotEmpty ? occupied.first.id : null;
    } else if (_selectedResId == null && occupied.isNotEmpty) {
      _selectedResId = occupied.first.id;
    }

    final visibleItems =
        _catalog.where((c) => c.cat == _serviceCategory).toList();
    final cartTotal = _cart.values
        .fold<double>(0, (s, item) => s + item.price * item.qty);

    void postCartToRoom() {
      if (_cart.isEmpty) return;
      if (_selectedResId == null) {
        _toast('⚠️ Aucune chambre occupée sélectionnée.');
        return;
      }
      final res = occupied.firstWhere((r) => r.id == _selectedResId);
      final rmNum = _hotel.roomNumberFor(res.roomId);
      final detail = _cart.values
          .map((e) => '${e.qty}× ${e.name}')
          .join(', ');
      final primaryKind = _cart.values.first.kind;
      final catTitle = switch (_serviceCategory) {
        'MINIBAR' => 'Minibar Ch. $rmNum',
        'LAUNDRY' => 'Blanchisserie Ch. $rmNum',
        'SPA' => 'Spa / Bien-être Ch. $rmNum',
        'TRANSFER' => 'Conciergerie / Transfert Ch. $rmNum',
        _ => 'Room Service Ch. $rmNum',
      };
      final err = _hotel.postRoomCharge(
        reservationId: res.id,
        kind: primaryKind,
        label: catTitle,
        amountMru: cartTotal,
        detail: detail,
      );
      if (err != null) {
        _toast('⚠️ $err');
        return;
      }
      setState(() => _cart.clear());
      _toast(
          '✅ ${cartTotal.toStringAsFixed(0)} MRU postés directement sur le Folio de la Chambre $rmNum (${res.guestName}) !');
    }

    Future<void> directPayCart() async {
      if (_cart.isEmpty) return;
      String method = 'Espèces';
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: const Text('Encaissement Direct (Visiteur / Externe)'),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total : ${cartTotal.toStringAsFixed(0)} MRU',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 16)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      'Espèces',
                      ...widget.store.activeWallets,
                    ].toSet().map((m) {
                      return ChoiceChip(
                        selected: method == m,
                        label: Text(m, style: const TextStyle(fontSize: 12)),
                        onSelected: (_) => setD(() => method = m),
                      );
                    }).toList(),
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
                  child: const Text('Encaisser')),
            ],
          ),
        ),
      );
      if (ok != true) return;
      final detail = _cart.values.map((e) => '${e.qty}× ${e.name}').join(', ');
      widget.store.recordDirectServiceSale(
        serviceTag: 'HOTEL_SERVICES',
        ticketId: 'SRV-${DateTime.now().millisecondsSinceEpoch % 100000}',
        itemLabel: detail,
        amountMru: cartTotal,
        paymentMethodLabel: method,
      );
      setState(() => _cart.clear());
      _toast('✅ Encaissement ${cartTotal.toStringAsFixed(0)} MRU enregistré ($method).');
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left: Categories + Hospitality Service Cards
        Expanded(
          flex: 3,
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
                        for (final c in const [
                          ('ROOM_SERVICE', '🍽️ Room Service'),
                          ('MINIBAR', '🥤 Minibar'),
                          ('LAUNDRY', '👔 Blanchisserie'),
                          ('SPA', '🧖 Spa & Piscine'),
                          ('TRANSFER', '🚐 Transfert & VIP'),
                        ])
                          ChoiceChip(
                            selected: _serviceCategory == c.$1,
                            label: Text(c.$2,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12)),
                            onSelected: (_) =>
                                setState(() => _serviceCategory = c.$1),
                          ),
                      ],
                    ),
                    if (widget.onOpenFullRestaurantPos != null)
                      OutlinedButton.icon(
                        onPressed: widget.onOpenFullRestaurantPos,
                        icon: const Icon(Icons.restaurant_menu_rounded, size: 15),
                        label: const Text('Caisse Resto complète',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                  ],
                ),
                const Divider(height: 18),
                Expanded(
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 250,
                      mainAxisExtent: 108,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemCount: visibleItems.length,
                    itemBuilder: (_, i) {
                      final it = visibleItems[i];
                      final qtyInCart = _cart[it.name]?.qty ?? 0;
                      return Material(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() {
                            final cur = _cart[it.name];
                            _cart[it.name] = (
                              name: it.name,
                              kind: it.kind,
                              price: it.price,
                              qty: (cur?.qty ?? 0) + 1,
                            );
                          }),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: qtyInCart > 0
                                    ? _emerald
                                    : p.border,
                                width: qtyInCart > 0 ? 1.6 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  it.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                    color: p.textPrimary,
                                  ),
                                ),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '${it.price.toStringAsFixed(0)} MRU / ${it.unit}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13,
                                        color: _emerald,
                                      ),
                                    ),
                                    if (qtyInCart > 0)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: _emerald,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '×$qtyInCart',
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w900),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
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
        const SizedBox(width: 14),

        // Right: Room Assignment & Folio Posting Cart
        SizedBox(
          width: 355,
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
                const Text('🏨 Facturation sur Chambre (Folio)',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
                const SizedBox(height: 10),
                if (occupied.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Aucune chambre en séjour (In-House). Faites un Check-In dans Réception ou encaissez en visiteur externe.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    value: _selectedResId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Chambre Occupée Destinataire',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: occupied
                        .map((r) => DropdownMenuItem(
                              value: r.id,
                              child: Text(
                                'Ch. ${_hotel.roomNumberFor(r.roomId)} · ${r.guestName}${r.noPost ? ' [NO POST]' : ''}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _selectedResId = v),
                  ),
                const Divider(height: 18),
                Expanded(
                  child: _cart.isEmpty
                      ? Center(
                          child: Text(
                            'Sélectionnez des prestations à gauche\n(Room Service, Minibar, Pressing, Spa, Transfert).',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _cart.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final item = _cart.values.elementAt(idx);
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(item.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12)),
                              subtitle: Text(
                                  '${item.qty} × ${item.price.toStringAsFixed(0)} = ${(item.qty * item.price).toStringAsFixed(0)} MRU',
                                  style: const TextStyle(fontSize: 11)),
                              trailing: IconButton(
                                icon: const Icon(Icons.remove_circle_outline,
                                    size: 18, color: Colors.redAccent),
                                onPressed: () => setState(() {
                                  if (item.qty <= 1) {
                                    _cart.remove(item.name);
                                  } else {
                                    _cart[item.name] = (
                                      name: item.name,
                                      kind: item.kind,
                                      price: item.price,
                                      qty: item.qty - 1,
                                    );
                                  }
                                }),
                              ),
                            );
                          },
                        ),
                ),
                const Divider(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('TOTAL PRESTATIONS',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 12)),
                    Text('${cartTotal.toStringAsFixed(0)} MRU',
                        style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                            color: _emerald)),
                  ],
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _emerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed:
                      (_cart.isEmpty || occupied.isEmpty) ? null : postCartToRoom,
                  icon: const Icon(Icons.hotel_rounded, size: 18),
                  label: const Text('Poster sur Folio Chambre',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _cart.isEmpty ? null : directPayCart,
                  icon: const Icon(Icons.payments_outlined, size: 16),
                  label: const Text('Encaisser Direct (Visiteur Externe)'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ==================== TAB 1 : SALLES DE CONFÉRENCE & BANQUETS (MICE) ====================

  Widget _buildMiceTab(PosPalette p) {
    Future<void> openNewMiceDialog() async {
      final clientCtrl = TextEditingController();
      final phoneCtrl = TextEditingController();
      final hallCtrl = TextEditingController(text: 'Salle Conférence Atlas (80 pers)');
      final dateCtrl = TextEditingController(text: _hotel.businessDate);
      final paxCtrl = TextEditingController(text: '50');
      final totalCtrl = TextEditingController(text: '45000');
      final notesCtrl =
          TextEditingController(text: 'Sonorisation + Vidéoprojecteur + 2 Pauses Café');
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('🏛️ Nouvelle Réservation Salle / Banquet (MICE)'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: clientCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Organisme / Entreprise / Client *',
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Téléphone / WhatsApp',
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: hallCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Salle / Espace',
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: dateCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Date (AAAA-MM-JJ)',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: paxCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Participants (PAX)',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: totalCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Forfait TTC (MRU)',
                              border: OutlineInputBorder(),
                              isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                        labelText: 'Prestations incluses (Traiteur, AV, Pauses...)',
                        border: OutlineInputBorder(),
                        isDense: true),
                  ),
                ],
              ),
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
      if (ok == true && clientCtrl.text.trim().isNotEmpty) {
        setState(() {
          _miceBookings.insert(0, {
            'id': 'MICE-${DateTime.now().millisecondsSinceEpoch % 100000}',
            'client': clientCtrl.text.trim(),
            'phone': phoneCtrl.text.trim(),
            'hall': hallCtrl.text.trim(),
            'date': dateCtrl.text.trim(),
            'pax': int.tryParse(paxCtrl.text.trim()) ?? 30,
            'totalMru': double.tryParse(totalCtrl.text.trim()) ?? 0,
            'notes': notesCtrl.text.trim(),
            'paid': false,
          });
        });
        _saveMice();
        _toast('✅ Réservation Salle / Banquet enregistrée.');
      }
      clientCtrl.dispose();
      phoneCtrl.dispose();
      hallCtrl.dispose();
      dateCtrl.dispose();
      paxCtrl.dispose();
      totalCtrl.dispose();
      notesCtrl.dispose();
    }

    String buildMiceHtml(Map<String, dynamic> b) {
      const esc = HtmlEscape();
      return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:14px;">
  <h2 style="margin:0 0 4px;">DEVIS / CONFIRMATION SALLE &amp; BANQUET (${esc.convert('${b['id']}')})</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:12px;">${esc.convert(widget.store.tenantName)}</div>
  <table border="1" cellspacing="0" cellpadding="8" style="width:100%;border-collapse:collapse;font-size:12px;">
    <tr><td style="background:#f8fafc;font-weight:800;width:34%;">Client / Organisme</td><td><b>${esc.convert('${b['client']}')}</b> (${esc.convert('${b['phone']}')})</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Salle réservée</td><td>${esc.convert('${b['hall']}')}</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Date &amp; Capacité</td><td>${esc.convert('${b['date']}')} · ${b['pax']} participants</td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Prestations incluses</td><td>${esc.convert('${b['notes']}')}</td></tr>
    <tr><td style="background:#ecfdf5;font-weight:900;">FORFAIT TOTAL TTC</td><td style="background:#ecfdf5;font-weight:900;font-size:15px;">${(b['totalMru'] as num).toStringAsFixed(0)} MRU</td></tr>
  </table>
</div>''';
    }

    return Container(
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                '🏛️ Salles de Conférence, Séminaires & Banquets (MICE)',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: _emerald, foregroundColor: Colors.white),
                onPressed: openNewMiceDialog,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Réserver une Salle'),
              ),
            ],
          ),
          const Divider(height: 18),
          Expanded(
            child: _miceBookings.isEmpty
                ? Center(
                    child: Text(
                      'Aucune salle réservée. Cliquez sur "Réserver une Salle" pour créer un séminaire, banquet ou conférence.',
                      style: TextStyle(color: p.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: _miceBookings.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final b = _miceBookings[idx];
                      final paid = b['paid'] == true;
                      final tot = (b['totalMru'] as num).toDouble();
                      final msg =
                          '''*Confirmation Salle / Banquet (${b['id']})* — ${widget.store.tenantName}
• Client : ${b['client']}
• Salle : ${b['hall']} (${b['pax']} pers.)
• Date : ${b['date']}
• Prestations : ${b['notes']}
• *Forfait TTC : ${tot.toStringAsFixed(0)} MRU*''';
                      return ListTile(
                        tileColor: p.surfaceAlt,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: p.border)),
                        title: Text(
                          '${b['hall']} · ${b['client']} (${b['pax']} pers.)',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'Date : ${b['date']} · ${tot.toStringAsFixed(0)} MRU · ${b['notes']}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            if (!paid)
                              FilledButton(
                                style: FilledButton.styleFrom(
                                    backgroundColor: _emerald,
                                    foregroundColor: Colors.white),
                                onPressed: () {
                                  setState(() => b['paid'] = true);
                                  _saveMice();
                                  widget.store.recordDirectServiceSale(
                                    serviceTag: 'HOTEL_MICE',
                                    ticketId: '${b['id']}',
                                    itemLabel: 'Salle ${b['hall']} (${b['client']})',
                                    amountMru: tot,
                                    paymentMethodLabel: 'Virement Bancaire',
                                  );
                                  _toast('✅ Forfait Salle encaissé en Trésorerie.');
                                },
                                child: const Text('Encaisser'),
                              )
                            else
                              const Chip(
                                label: Text('✅ Réglé',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800)),
                              ),
                            OutlinedButton.icon(
                              onPressed: () => printReportA4Html(
                                  'Devis Salle ${b['id']}', buildMiceHtml(b)),
                              icon: const Icon(Icons.picture_as_pdf_rounded,
                                  size: 15),
                              label: const Text('PDF'),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF16A34A),
                                  foregroundColor: Colors.white),
                              onPressed: () => showWhatsAppShareChooser(
                                context: context,
                                title: 'Salle ${b['id']}',
                                onOpenWhatsApp: () => openExternalUrl(
                                    'https://wa.me/?text=${Uri.encodeComponent(msg)}'),
                                onExportPdf: () => printReportA4Html(
                                    'Devis Salle ${b['id']}', buildMiceHtml(b)),
                                messageText: msg,
                                phone: '${b['phone'] ?? ''}',
                                tenantCode: widget.store.tenantCode,
                                buildPdfHtml: () => buildMiceHtml(b),
                              ),
                              icon: const Icon(Icons.share_rounded, size: 15),
                              label: const Text('WhatsApp'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // ==================== TAB 2 : PARKING HÔTEL & SERVICE VALET ====================

  Widget _buildValetParkingTab(PosPalette p) {
    final plateCtrl = TextEditingController();
    final slotCtrl = TextEditingController(text: 'P-01');
    final feeCtrl = TextEditingController(text: '200');
    final occupied = _hotel.inHouseReservations;
    String mode = 'RESIDENT'; // RESIDENT (gratuit/inclus) | ROOM_CHARGE | VISITOR
    String? resId = occupied.isNotEmpty ? occupied.first.id : null;

    return StatefulBuilder(
      builder: (ctx, setV) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 350,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🅿️ Enregistrement Véhicule · Valet Hôtel',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: plateCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Immatriculation *',
                      hintText: 'ex: 4521 AA 00',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: slotCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Place / Emplacement Valet',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        selected: mode == 'RESIDENT',
                        label: const Text('🏨 Résident (Inclus)',
                            style: TextStyle(fontSize: 11.5)),
                        onSelected: (_) => setV(() => mode = 'RESIDENT'),
                      ),
                      if (occupied.isNotEmpty)
                        ChoiceChip(
                          selected: mode == 'ROOM_CHARGE',
                          label: const Text('🧾 Facturer sur Chambre',
                              style: TextStyle(fontSize: 11.5)),
                          onSelected: (_) => setV(() => mode = 'ROOM_CHARGE'),
                        ),
                      ChoiceChip(
                        selected: mode == 'VISITOR',
                        label: const Text('💵 Visiteur Payant',
                            style: TextStyle(fontSize: 11.5)),
                        onSelected: (_) => setV(() => mode = 'VISITOR'),
                      ),
                    ],
                  ),
                  if ((mode == 'RESIDENT' || mode == 'ROOM_CHARGE') &&
                      occupied.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: resId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Chambre du Résident',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: occupied
                          .map((r) => DropdownMenuItem(
                                value: r.id,
                                child: Text(
                                    'Ch. ${_hotel.roomNumberFor(r.roomId)} · ${r.guestName}'),
                              ))
                          .toList(),
                      onChanged: (v) => setV(() => resId = v),
                    ),
                  ],
                  if (mode != 'RESIDENT') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: feeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Tarif Parking / Valet (MRU)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: _emerald, foregroundColor: Colors.white),
                    onPressed: () {
                      final plate = plateCtrl.text.trim().toUpperCase();
                      if (plate.isEmpty) {
                        _toast('Saisissez l\'immatriculation.');
                        return;
                      }
                      final fee = mode == 'RESIDENT'
                          ? 0.0
                          : (double.tryParse(feeCtrl.text.trim()) ?? 0);
                      String roomLabel = 'Visiteur';
                      if (resId != null &&
                          (mode == 'RESIDENT' || mode == 'ROOM_CHARGE')) {
                        final r = occupied.firstWhere((x) => x.id == resId);
                        roomLabel =
                            'Ch. ${_hotel.roomNumberFor(r.roomId)} (${r.guestName})';
                        if (mode == 'ROOM_CHARGE' && fee > 0) {
                          final err = _hotel.postRoomCharge(
                            reservationId: r.id,
                            kind: 'PARKING',
                            label: 'Parking Valet ($plate)',
                            amountMru: fee,
                          );
                          if (err != null) {
                            _toast('⚠️ $err');
                            return;
                          }
                        }
                      } else if (mode == 'VISITOR' && fee > 0) {
                        widget.store.recordDirectServiceSale(
                          serviceTag: 'PARKING',
                          ticketId: 'VAL-${DateTime.now().millisecondsSinceEpoch % 10000}',
                          itemLabel: 'Parking Hôtel Visiteur ($plate)',
                          amountMru: fee,
                          paymentMethodLabel: 'Espèces',
                        );
                      }
                      setState(() {
                        _valetCars.insert(0, {
                          'id': 'V-${DateTime.now().millisecondsSinceEpoch}',
                          'plate': plate,
                          'slot': slotCtrl.text.trim(),
                          'room': roomLabel,
                          'mode': mode,
                          'fee': fee,
                          'inAt': DateTime.now().toIso8601String(),
                          'out': false,
                        });
                      });
                      _saveValet();
                      plateCtrl.clear();
                      _toast('✅ Véhicule $plate enregistré au Parking Hôtel.');
                    },
                    icon: const Icon(Icons.directions_car_rounded, size: 17),
                    label: const Text('Enregistrer Entrée Valet'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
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
                    'Véhicules au Parking Hôtel (${_valetCars.where((v) => v['out'] != true).length} garé(s))',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 14.5),
                  ),
                  const Divider(height: 16),
                  Expanded(
                    child: _valetCars.isEmpty
                        ? Center(
                            child: Text(
                              'Aucun véhicule enregistré au parking de l\'hôtel.',
                              style: TextStyle(color: p.textMuted),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _valetCars.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final v = _valetCars[i];
                              final isOut = v['out'] == true;
                              return ListTile(
                                tileColor: p.surfaceAlt,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    side: BorderSide(color: p.border)),
                                leading: CircleAvatar(
                                  backgroundColor:
                                      (isOut ? Colors.grey : _gold)
                                          .withValues(alpha: 0.18),
                                  child: Icon(Icons.directions_car_rounded,
                                      color: isOut ? Colors.grey : _gold),
                                ),
                                title: Text(
                                  '${v['plate']} · Place ${v['slot']} · ${v['room']}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13),
                                ),
                                subtitle: Text(
                                  '${v['mode'] == 'RESIDENT' ? 'Résident Hôtel (Inclus)' : '${(v['fee'] as num).toStringAsFixed(0)} MRU (${v['mode'] == 'ROOM_CHARGE' ? 'Sur Folio Chambre' : 'Payé Visiteur'})'}',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                trailing: isOut
                                    ? const Chip(
                                        label: Text('Sorti',
                                            style: TextStyle(fontSize: 11)))
                                    : FilledButton.tonal(
                                        onPressed: () {
                                          setState(() => v['out'] = true);
                                          _saveValet();
                                        },
                                        child: const Text('Remettre Clés / Sortie'),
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
      ),
    );
  }
}
