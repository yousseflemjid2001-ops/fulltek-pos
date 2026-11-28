import 'dart:async';
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/receipt_formatter.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/dish_image.dart';
import '../widgets/fulltek_logo.dart';
import 'checkout_dialog.dart';
import 'modifiers_dialog.dart';

/// Écran dédié « Borne de Commande Client (Kiosk) » :
/// - Interface 100 % tactile verrouillée pour les clients (aucun accès caisse/Z/paramètres).
/// - Le client compose sa commande, clique « Confirmer & Imprimer mon numéro » (SANS encaisser).
/// - Un ticket spécial avec TRÈS GRAND NUMÉRO D'ORDRE (B-001, B-002...) est généré et envoyé
///   dans la file « Commandes Borne » du caissier.
/// - Sortie protégée par Code PIN Administrateur / Gérant.
class KioskClientScreen extends StatefulWidget {
  final PosStore store;
  final VoidCallback onExitKiosk;

  const KioskClientScreen({
    super.key,
    required this.store,
    required this.onExitKiosk,
  });

  @override
  State<KioskClientScreen> createState() => _KioskClientScreenState();
}

class _KioskClientScreenState extends State<KioskClientScreen> {
  String _selectedCatId = 'all';
  ServiceMode _kioskMode = ServiceMode.takeaway;
  final List<OrderItem> _cart = [];
  int _lineSeq = 1;
  bool _submitting = false;
  PosOrder? _confirmedOrder;
  Timer? _autoResetTimer;

  @override
  void dispose() {
    _autoResetTimer?.cancel();
    super.dispose();
  }

  double get _cartTotal =>
      _cart.fold<double>(0.0, (s, l) => s + l.lineTotal);

  int get _cartCount =>
      _cart.fold<int>(0, (s, l) => s + l.quantity);

  Future<void> _addItem(MenuItem item) async {
    if (!item.available) return;
    List<SelectedModifier> mods = const [];
    String? note;
    if (item.hasModifiers) {
      final res = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => ModifiersDialog(item: item, lang: widget.store.lang),
      );
      if (res == null || !mounted) return;
      mods = (res['modifiers'] as List<SelectedModifier>?) ?? const [];
      final rawNote = (res['note'] as String?)?.trim() ?? '';
      note = rawNote.isEmpty ? null : rawNote;
    }

    setState(() {
      final existingIdx = _cart.indexWhere(
        (l) =>
            l.item.id == item.id &&
            l.kitchenNote == note &&
            l.selectedModifiers.length == mods.length &&
            l.selectedModifiers.every((m) => mods.any((x) => x.optionId == m.optionId)),
      );
      if (existingIdx != -1) {
        final cur = _cart[existingIdx];
        _cart[existingIdx] = cur.copyWith(quantity: cur.quantity + 1);
      } else {
        _cart.add(
          OrderItem(
            lineId: 'KLN-${_lineSeq++}',
            item: item,
            quantity: 1,
            selectedModifiers: mods,
            kitchenNote: note,
            isTakeaway: _kioskMode == ServiceMode.takeaway,
          ),
        );
      }
    });
  }

  void _changeQty(String lineId, int delta) {
    setState(() {
      final idx = _cart.indexWhere((l) => l.lineId == lineId);
      if (idx == -1) return;
      final next = _cart[idx].quantity + delta;
      if (next <= 0) {
        _cart.removeAt(idx);
      } else {
        _cart[idx] = _cart[idx].copyWith(quantity: next);
      }
    });
  }

  Future<void> _confirmKioskOrder() async {
    if (_cart.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    try {
      final created = await widget.store.submitKioskOrderFromCustomer(
        items: List<OrderItem>.from(_cart),
        mode: _kioskMode,
      );
      if (!mounted) return;
      setState(() {
        _confirmedOrder = created;
        _cart.clear();
        _submitting = false;
      });
      _startAutoResetTimer();
      _showKioskTicketPreview(created);
    } catch (_) {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _startAutoResetTimer() {
    _autoResetTimer?.cancel();
    _autoResetTimer = Timer(const Duration(seconds: 18), () {
      if (mounted && _confirmedOrder != null) {
        setState(() => _confirmedOrder = null);
      }
    });
  }

  void _showKioskTicketPreview(PosOrder order) {
    final store = widget.store;
    final ticketText = ReceiptFormatter.formatKioskOrderTicket80mm(
      order: order,
      restaurantName: store.tenantName,
      restaurantNameAr: store.storeNameAr,
      phone: store.storePhone,
    );
    showReceiptPreviewDialog(
      context,
      title: '🎫 Ticket Borne · N° ${order.ticketNumber}',
      subtitle: 'À présenter à la caisse pour régler · Puis suivez votre N° sur l\'écran TV',
      receiptText: ticketText,
      logoDataUrl: store.receiptLogoDataUrl,
      logoPosition: store.receiptLogoPosition,
    );
  }

  Future<void> _promptAdminExit() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final pinCtrl = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.lock_rounded, color: p.primary),
              const SizedBox(width: 8),
              const Text(
                'Quitter le Mode Borne Client',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
            ],
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Entrez le Code PIN Administrateur / Gérant pour quitter l\'écran Borne Client.',
                  style: TextStyle(fontSize: 12.5, color: p.textMuted),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('kiosk_exit_pin_input'),
                  controller: pinCtrl,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Code PIN Gérant / Master',
                    prefixIcon: const Icon(Icons.vpn_key_outlined),
                    errorText: err,
                  ),
                  onSubmitted: (_) {
                    final pin = pinCtrl.text.trim();
                    final valid = store.verifyManagerPin(pin) != null ||
                        store.verifyBackOfficePin(pin) != null;
                    if (!valid) {
                      setD(() => err = 'Code PIN incorrect.');
                      return;
                    }
                    Navigator.of(ctx).pop(true);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annuler'),
            ),
            ElevatedButton(
              key: const Key('kiosk_exit_confirm_btn'),
              onPressed: () {
                final pin = pinCtrl.text.trim();
                final valid = store.verifyManagerPin(pin) != null ||
                    store.verifyBackOfficePin(pin) != null;
                if (!valid) {
                  setD(() => err = 'Code PIN incorrect.');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Déverrouiller'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();
    if (ok == true && mounted) {
      widget.onExitKiosk();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final lang = store.lang;
    final isAr = lang == 'ar';

    final visibleItems = store.menuItems.where((m) {
      if (!m.available) return false;
      if (_selectedCatId == 'all') return true;
      return m.categoryId == _selectedCatId;
    }).toList();

    return Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Column(
            children: [
              // Kiosk Header Bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(bottom: BorderSide(color: p.border, width: 1.5)),
                ),
                child: Row(
                  children: [
                    const FullTekLogo(size: 36, variant: 'Resto'),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            store.tenantName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            isAr
                                ? '🖥️ جهاز الطلب الذاتي — اختر وجبتك ثم ادفع عند الصندوق'
                                : '🖥️ Borne de Commande Client — Commandez ici, réglez en caisse avec votre N°',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Mode toggle: Emporter vs Sur place
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _modeChip(
                            p: p,
                            active: _kioskMode == ServiceMode.takeaway,
                            label: isAr ? '🛍️ سفري' : '🛍️ Emporter',
                            onTap: () =>
                                setState(() => _kioskMode = ServiceMode.takeaway),
                          ),
                          const SizedBox(width: 4),
                          _modeChip(
                            p: p,
                            active: _kioskMode == ServiceMode.dineIn,
                            label: isAr ? '🍽️ بالصالة' : '🍽️ Sur place',
                            onTap: () =>
                                setState(() => _kioskMode = ServiceMode.dineIn),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Language toggle
                    for (final code in const ['fr', 'ar', 'en'])
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: InkWell(
                          onTap: () => store.setLanguage(code),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(
                              color: lang == code ? p.primary : p.surfaceAlt,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: p.border),
                            ),
                            child: Text(
                              code.toUpperCase(),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color:
                                    lang == code ? p.onPrimary : p.textMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 6),
                    IconButton(
                      key: const Key('kiosk_admin_lock_btn'),
                      tooltip: 'Quitter le mode Borne (PIN Gérant)',
                      onPressed: _promptAdminExit,
                      icon: Icon(Icons.lock_outline_rounded,
                          color: p.textMuted, size: 22),
                    ),
                  ],
                ),
              ),

              // Main Content: Either Confirmation Big Number OR Ordering UI
              Expanded(
                child: _confirmedOrder != null
                    ? _buildConfirmedScreen(_confirmedOrder!, p, isAr)
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 820;
                          final menuSection = _buildMenuSection(
                            store,
                            visibleItems,
                            p,
                            isAr,
                          );
                          final cartSection = _buildCartSection(p, isAr);
                          if (wide) {
                            return Row(
                              children: [
                                Expanded(flex: 7, child: menuSection),
                                Container(width: 1.5, color: p.border),
                                SizedBox(width: 340, child: cartSection),
                              ],
                            );
                          }
                          return Column(
                            children: [
                              Expanded(child: menuSection),
                              Container(height: 1.5, color: p.border),
                              SizedBox(height: 220, child: cartSection),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _modeChip({
    required PosPalette p,
    required bool active,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? p.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w900,
            color: active ? p.onPrimary : p.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _buildConfirmedScreen(PosOrder order, PosPalette p, bool isAr) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.success, width: 2.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_circle_rounded, color: p.success, size: 64),
              const SizedBox(height: 10),
              Text(
                isAr ? 'تم تسجيل طلبك بنجاح!' : 'COMMANDE ENREGISTRÉE !',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                isAr ? 'رقم طلبك :' : 'VOTRE NUMÉRO D\'ORDRE :',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: p.textMuted,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: p.primary, width: 2.5),
                ),
                child: Text(
                  order.ticketNumber,
                  key: const Key('kiosk_confirmed_number'),
                  style: TextStyle(
                    fontSize: 68,
                    fontWeight: FontWeight.w900,
                    color: p.primary,
                    letterSpacing: 3,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.warning.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.warning.withValues(alpha: 0.5)),
                ),
                child: Text(
                  isAr
                      ? '👉 توجه إلى الصندوق مع تذكرتك رقم ${order.ticketNumber} لدفع ${order.netTotal.toStringAsFixed(0)} أوقية، ثم تابع رقمك على الشاشة!'
                      : '👉 Présentez votre ticket N° ${order.ticketNumber} à la CAISSE pour régler ${order.netTotal.toStringAsFixed(0)} MRU.\nDès le règlement, votre commande part en cuisine et s\'affiche sur l\'écran TV !',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _showKioskTicketPreview(order),
                    icon: const Icon(Icons.print_rounded),
                    label: Text(isAr ? 'إعادة طباعة التذكرة' : 'Réimprimer Ticket'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    key: const Key('kiosk_new_order_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: p.success,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 22, vertical: 14),
                    ),
                    onPressed: () {
                      _autoResetTimer?.cancel();
                      setState(() => _confirmedOrder = null);
                    },
                    icon: const Icon(Icons.add_shopping_cart_rounded),
                    label: Text(
                      isAr ? 'طلب جديد' : 'Nouvelle Commande',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMenuSection(
    PosStore store,
    List<MenuItem> items,
    PosPalette p,
    bool isAr,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Categories horizontal strip
        SizedBox(
          height: 62,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            children: [
              _catChip(
                p: p,
                selected: _selectedCatId == 'all',
                label: isAr ? '🍽️ الكل' : '🍽️ Tout le Menu',
                onTap: () => setState(() => _selectedCatId = 'all'),
              ),
              ...store.categories.map((c) => _catChip(
                    p: p,
                    selected: _selectedCatId == c.id,
                    label: '${c.icon} ${c.label(store.lang)}',
                    onTap: () => setState(() => _selectedCatId = c.id),
                  )),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Text(
                    isAr ? 'لا توجد أصناف متاحة حالياً.' : 'Aucun article disponible.',
                    style: TextStyle(fontSize: 16, color: p.textMuted),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 215,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.86,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, idx) {
                    final item = items[idx];
                    final inCartQty = _cart
                        .where((l) => l.item.id == item.id)
                        .fold<int>(0, (s, l) => s + l.quantity);
                    return InkWell(
                      key: Key('kiosk_item_${item.id}'),
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => _addItem(item),
                      child: Container(
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: inCartQty > 0 ? p.primary : p.border,
                            width: inCartQty > 0 ? 2.2 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 5,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ClipRRect(
                                    borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(17)),
                                    child: DishImage(
                                      imageUrl: item.imageUrl,
                                      fallbackIcon: item.icon,
                                      fallbackFontSize: 42,
                                    ),
                                  ),
                                  if (inCartQty > 0)
                                    Positioned(
                                      top: 8,
                                      right: 8,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 9, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: p.primary,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '×$inCartQty',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w900,
                                            color: p.onPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 4,
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      item.label(store.lang),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          '${item.priceMru.toStringAsFixed(0)} MRU',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
                                            color: p.primary,
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: p.primary
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            isAr ? '+ إضافة' : '+ Ajouter',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w900,
                                              color: p.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _catChip({
    required PosPalette p,
    required bool selected,
    required String label,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? p.primary : p.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? p.primary : p.border,
              width: 1.5,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
              color: selected ? p.onPrimary : p.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCartSection(PosPalette p, bool isAr) {
    return Container(
      color: p.surface,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.shopping_bag_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr
                      ? 'طلبك ($_cartCount)'
                      : 'Votre Commande ($_cartCount)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (_cart.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() => _cart.clear()),
                  child: Text(
                    isAr ? 'مسح' : 'Vider',
                    style: TextStyle(color: p.danger, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
          const Divider(height: 12),
          Expanded(
            child: _cart.isEmpty
                ? Center(
                    child: Text(
                      isAr
                          ? 'المس أي صنف لإضافته إلى طلبك'
                          : 'Touchez un article pour commencer votre commande',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: p.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: _cart.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 8, color: p.border),
                    itemBuilder: (_, idx) {
                      final l = _cart[idx];
                      return Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l.item.label(widget.store.lang),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                                Text(
                                  '${l.lineTotal.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: p.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _changeQty(l.lineId, -1),
                            icon: const Icon(Icons.remove_circle_outline_rounded,
                                size: 22),
                          ),
                          Text(
                            '${l.quantity}',
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w900),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _changeQty(l.lineId, 1),
                            icon: Icon(Icons.add_circle_rounded,
                                size: 22, color: p.primary),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          const Divider(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isAr ? 'الإجمالي (الدفع بالصندوق)' : 'Total à régler en caisse',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: p.textMuted,
                ),
              ),
              Text(
                '${_cartTotal.toStringAsFixed(0)} MRU',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: p.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 54,
            child: ElevatedButton.icon(
              key: const Key('kiosk_confirm_order_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: p.success,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              onPressed:
                  (_cart.isEmpty || _submitting) ? null : _confirmKioskOrder,
              icon: const Icon(Icons.confirmation_number_rounded, size: 22),
              label: Text(
                _submitting
                    ? (isAr ? 'جاري الإرسال...' : 'Envoi en cours...')
                    : (isAr
                        ? 'تأكيد وطباعة رقم الطلب'
                        : 'CONFIRMER & IMPRIMER MON N°'),
                style: const TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
