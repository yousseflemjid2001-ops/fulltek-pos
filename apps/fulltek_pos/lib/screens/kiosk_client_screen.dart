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
/// - Optimisé en priorité pour les Bornes Tactiles Verticales 21.5" / 23.8" FHD (9:16 Portrait) :
///   Header → Bannière d'accueil → Colonne Catégories à gauche + Grille Produits à droite → Panier épinglé en bas.
/// - S'adapte aussi automatiquement en mode Paysage (tablettes / PC horizontaux).
/// - Le client compose sa commande, clique « Confirmer & Imprimer mon N° » (SANS encaisser).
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
  bool _mode3D = true;
  PosOrder? _confirmedOrder;
  Timer? _autoResetTimer;

  @override
  void dispose() {
    _autoResetTimer?.cancel();
    super.dispose();
  }

  double get _cartTotal => _cart.fold<double>(0.0, (s, l) => s + l.lineTotal);

  int get _cartCount => _cart.fold<int>(0, (s, l) => s + l.quantity);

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
            l.selectedModifiers
                .every((m) => mods.any((x) => x.optionId == m.optionId)),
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

  Future<void> _confirmAbandonCart() async {
    if (_cart.isEmpty) return;
    final p = FullTekThemes.paletteOf(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Row(
          children: [
            Icon(Icons.cancel_outlined, color: p.danger, size: 26),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Abandonner la commande ? · إلغاء الطلب؟',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        content: const Text(
          'Voulez-vous annuler toute votre commande et recommencer ?\nهل تريد إلغاء الطلب بالكامل والبدء من جديد؟',
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Non · لا'),
          ),
          ElevatedButton.icon(
            key: const Key('kiosk_confirm_abandon_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: p.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.delete_sweep_rounded, size: 18),
            label: const Text('Oui, abandonner · نعم، إلغاء'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() => _cart.clear());
    }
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

  Future<void> _showKioskTicketPreview(PosOrder order) async {
    final store = widget.store;
    final ticketText = ReceiptFormatter.formatKioskOrderTicket80mm(
      order: order,
      restaurantName: store.tenantName,
      restaurantNameAr: store.storeNameAr,
      phone: store.storePhone,
    );
    final printedKiosk = await store.trySilentDirectPrint(
      stationKey: 'KIOSK',
      text: ticketText,
      openDrawerOverride: false,
    );
    if (printedKiosk) return;
    final printedCaisse = await store.trySilentDirectPrint(
      stationKey: 'CAISSE',
      text: ticketText,
      openDrawerOverride: false,
    );
    if (printedCaisse || store.silentDirectPrintEnabled || !mounted) return;
    showReceiptPreviewDialog(
      context,
      title: '🎫 Ticket Borne · N° ${order.ticketNumber}',
      subtitle:
          'À présenter à la caisse pour régler · Puis suivez votre N° sur l\'écran TV',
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
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Vertical 21.5" / 23.8" Portrait Kiosk detection (height > width)
              final isVerticalKiosk =
                  constraints.maxHeight > constraints.maxWidth * 1.05;

              return Column(
                children: [
                  _buildHeader(store, p, lang, isAr, isVerticalKiosk),
                  if (_confirmedOrder != null)
                    Expanded(
                      child: _buildConfirmedScreen(_confirmedOrder!, p, isAr),
                    )
                  else if (isVerticalKiosk) ...[
                    // 21.5" / 23.8" VERTICAL KIOSK LAYOUT (9:16 Portrait)
                    _buildVerticalHeroBanner(store, p, isAr),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Left Vertical Categories Sidebar (TaixunPOS style)
                          SizedBox(
                            width: (constraints.maxWidth * 0.24)
                                .clamp(138.0, 220.0),
                            child: _buildVerticalCategorySidebar(
                                store, p, isAr),
                          ),
                          Container(width: 1.5, color: p.border),
                          // Right 2-3 Column Product Grid
                          Expanded(
                            child: _buildProductGrid(
                              store,
                              visibleItems,
                              p,
                              isAr,
                              crossAxisCount:
                                  constraints.maxWidth >= 760 ? 3 : 2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(height: 2, color: p.border),
                    // Bottom Pinned Cart Summary Bar (Your Order + Total + Confirm)
                    _buildBottomVerticalCartBar(
                      p,
                      isAr,
                      maxHeight: (constraints.maxHeight * 0.26)
                          .clamp(195.0, 290.0),
                    ),
                  ] else
                    // LANDSCAPE LAYOUT (Horizontal tablet / PC)
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            flex: 7,
                            child: Column(
                              children: [
                                _buildHorizontalCategoryStrip(store, p, isAr),
                                Expanded(
                                  child: _buildProductGrid(
                                    store,
                                    visibleItems,
                                    p,
                                    isAr,
                                    crossAxisCount:
                                        constraints.maxWidth >= 1200 ? 4 : 3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(width: 1.5, color: p.border),
                          SizedBox(
                            width: (constraints.maxWidth * 0.29)
                                .clamp(260.0, 335.0),
                            child: _buildSideCartSection(p, isAr),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    PosStore store,
    PosPalette p,
    String lang,
    bool isAr,
    bool isVertical,
  ) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isVertical ? 16 : 18,
        vertical: isVertical ? 12 : 10,
      ),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.border, width: 1.5)),
      ),
      child: Row(
        children: [
          const FullTekLogo(size: 36, variant: 'Resto'),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  store.tenantName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isVertical ? 20 : 18,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  '🖥️ Borne Tactile · Commandez ici  |  اطلب هنا ثم ادفع بالصندوق',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.primary,
                  ),
                ),
              ],
            ),
          ),
          // 2D / 3D visual toggle
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: InkWell(
              onTap: () => setState(() => _mode3D = !_mode3D),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  gradient: _mode3D
                      ? LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color.lerp(p.primary, Colors.white, 0.16)!,
                            p.primary,
                          ],
                        )
                      : null,
                  color: _mode3D ? null : p.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: _mode3D
                      ? Border(
                          top: BorderSide(
                              color: Colors.white.withValues(alpha: 0.35)),
                          bottom: BorderSide(
                            color: Color.lerp(p.primary, Colors.black, 0.42)!,
                            width: 3,
                          ),
                        )
                      : Border.all(color: p.border),
                ),
                child: Text(
                  _mode3D ? '🧊 3D' : '2D',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: _mode3D ? p.onPrimary : p.textMuted,
                  ),
                ),
              ),
            ),
          ),
          // Language switcher
          for (final code in const ['fr', 'ar', 'en'])
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                onTap: () => store.setLanguage(code),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: lang == code ? p.primary : p.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    code.toUpperCase(),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: lang == code ? p.onPrimary : p.textMuted,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 4),
          IconButton(
            key: const Key('kiosk_admin_lock_btn'),
            tooltip: 'Quitter le mode Borne (PIN Gérant)',
            onPressed: _promptAdminExit,
            icon: Icon(Icons.lock_outline_rounded, color: p.textMuted, size: 22),
          ),
        ],
      ),
    );
  }

  /// Sleek Hero Promo / Service-Mode Banner at the top of 21.5" / 23.8" Vertical Kiosk
  Widget _buildVerticalHeroBanner(PosStore store, PosPalette p, bool isAr) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            p.primary.withValues(alpha: _mode3D ? 0.30 : 0.24),
            p.accent.withValues(alpha: _mode3D ? 0.20 : 0.16),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: _mode3D
            ? Border(
                top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.32), width: 1.4),
                left: BorderSide(
                    color: p.primary.withValues(alpha: 0.45), width: 1.2),
                right: BorderSide(
                    color: p.primary.withValues(alpha: 0.45), width: 1.2),
                bottom: BorderSide(
                  color: Color.lerp(p.primary, Colors.black, 0.45)!,
                  width: 5,
                ),
              )
            : Border.all(color: p.primary.withValues(alpha: 0.45), width: 1.5),
        boxShadow: _mode3D
            ? [
                BoxShadow(
                  color: p.primary.withValues(alpha: 0.20),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr ? 'مرحباً بكم في ${store.tenantName}' : 'BIENVENUE · COMMANDE RAPIDE',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isAr
                      ? '1. اختر وجبتك  ·  2. اطبع رقمك  ·  3. ادفع عند الصندوق'
                      : '1. Choisissez vos plats  ·  2. Imprimez votre N°  ·  3. Réglez en caisse',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Large Emporter / Sur place toggle right on the hero banner
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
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
                  onTap: () => setState(() => _kioskMode = ServiceMode.dineIn),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerticalCategorySidebar(
    PosStore store,
    PosPalette p,
    bool isAr,
  ) {
    final cats = <({String id, String icon, String label})>[
      (id: 'all', icon: '🍽️', label: 'Tout / الكل'),
      for (final c in store.categories)
        (
          id: c.id,
          icon: c.icon.isEmpty ? '🍽️' : c.icon,
          label: (c.nameAr.trim().isNotEmpty &&
                  c.nameAr.trim().toLowerCase() != c.nameFr.trim().toLowerCase())
              ? '${c.nameFr}\n${c.nameAr}'
              : c.nameFr,
        ),
    ];

    return Container(
      color: p.surface.withValues(alpha: 0.65),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        itemCount: cats.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, idx) {
          final c = cats[idx];
          final selected = _selectedCatId == c.id;
          return InkWell(
            onTap: () => setState(() => _selectedCatId = c.id),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                gradient: _mode3D
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: selected
                            ? [
                                Color.lerp(p.primary, Colors.white, 0.18)!,
                                p.primary,
                              ]
                            : [
                                Color.lerp(p.surfaceAlt, Colors.white, 0.06)!,
                                p.surfaceAlt,
                              ],
                      )
                    : null,
                color: _mode3D ? null : (selected ? p.primary : p.surfaceAlt),
                borderRadius: BorderRadius.circular(14),
                border: _mode3D
                    ? Border(
                        top: BorderSide(
                          color: Colors.white
                              .withValues(alpha: selected ? 0.38 : 0.14),
                          width: 1.2,
                        ),
                        left: BorderSide(
                          color: selected ? p.primary : p.border,
                          width: 1.2,
                        ),
                        right: BorderSide(
                          color: selected ? p.primary : p.border,
                          width: 1.2,
                        ),
                        bottom: BorderSide(
                          color: selected
                              ? Color.lerp(p.primary, Colors.black, 0.44)!
                              : Color.lerp(p.border, Colors.black, 0.35)!,
                          width: selected ? 4.5 : 3.5,
                        ),
                      )
                    : Border.all(
                        color: selected ? p.primary : p.border,
                        width: selected ? 2 : 1,
                      ),
                boxShadow: _mode3D
                    ? [
                        BoxShadow(
                          color: selected
                              ? p.primary.withValues(alpha: 0.30)
                              : Colors.black.withValues(alpha: 0.16),
                          blurRadius: selected ? 12 : 6,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                children: [
                  Text(c.icon, style: const TextStyle(fontSize: 20)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      c.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: selected ? p.onPrimary : p.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHorizontalCategoryStrip(
    PosStore store,
    PosPalette p,
    bool isAr,
  ) {
    return SizedBox(
      height: 62,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        children: [
          _catChip(
            p: p,
            selected: _selectedCatId == 'all',
            label: '🍽️ Tout · الكل',
            onTap: () => setState(() => _selectedCatId = 'all'),
          ),
          ...store.categories.map((c) {
            final hasAr = c.nameAr.trim().isNotEmpty &&
                c.nameAr.trim().toLowerCase() != c.nameFr.trim().toLowerCase();
            return _catChip(
              p: p,
              selected: _selectedCatId == c.id,
              label: hasAr
                  ? '${c.icon} ${c.nameFr} · ${c.nameAr}'
                  : '${c.icon} ${c.nameFr}',
              onTap: () => setState(() => _selectedCatId = c.id),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildProductGrid(
    PosStore store,
    List<MenuItem> items,
    PosPalette p,
    bool isAr, {
    required int crossAxisCount,
  }) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          isAr ? 'لا توجد أصناف متاحة حالياً.' : 'Aucun article disponible.',
          style: TextStyle(fontSize: 16, color: p.textMuted),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.80,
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
              gradient: _mode3D
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color.lerp(p.surface, Colors.white, 0.06)!,
                        p.surface,
                      ],
                    )
                  : null,
              color: _mode3D ? null : p.surface,
              borderRadius: BorderRadius.circular(18),
              border: _mode3D
                  ? Border(
                      top: BorderSide(
                        color: inCartQty > 0
                            ? Color.lerp(p.primary, Colors.white, 0.35)!
                            : Colors.white.withValues(alpha: 0.22),
                        width: 1.5,
                      ),
                      left: BorderSide(
                        color: inCartQty > 0 ? p.primary : p.border,
                        width: inCartQty > 0 ? 2 : 1,
                      ),
                      right: BorderSide(
                        color: inCartQty > 0 ? p.primary : p.border,
                        width: inCartQty > 0 ? 2 : 1,
                      ),
                      bottom: BorderSide(
                        color: inCartQty > 0
                            ? Color.lerp(p.primary, Colors.black, 0.45)!
                            : Color.lerp(p.border, Colors.black, 0.35)!,
                        width: 5.5,
                      ),
                    )
                  : Border.all(
                      color: inCartQty > 0 ? p.primary : p.border,
                      width: inCartQty > 0 ? 2.5 : 1,
                    ),
              boxShadow: _mode3D
                  ? [
                      BoxShadow(
                        color: inCartQty > 0
                            ? p.primary.withValues(alpha: 0.28)
                            : Colors.black.withValues(alpha: 0.22),
                        blurRadius: inCartQty > 0 ? 18 : 12,
                        offset: const Offset(0, 7),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 6,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(17)),
                        child: DishImage(
                          imageUrl: item.imageUrl,
                          fallbackIcon: item.icon,
                          fallbackFontSize: 44,
                        ),
                      ),
                      if (inCartQty > 0)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: p.primary,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '×$inCartQty',
                              style: TextStyle(
                                fontSize: 13.5,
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
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.nameFr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary,
                              ),
                            ),
                            if (item.nameAr.trim().isNotEmpty &&
                                item.nameAr.trim().toLowerCase() !=
                                    item.nameFr.trim().toLowerCase())
                              Text(
                                item.nameAr.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textDirection: TextDirection.rtl,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: p.textMuted,
                                ),
                              ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${item.priceMru.toStringAsFixed(0)} MRU',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: p.primary,
                              ),
                            ),
                            Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p.primary,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.add_rounded,
                                size: 22,
                                color: p.onPrimary,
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
    );
  }

  /// Bottom Pinned Order Summary for 21.5" / 23.8" Vertical Kiosks (TaixunPOS style)
  Widget _buildBottomVerticalCartBar(
    PosPalette p,
    bool isAr, {
    required double maxHeight,
  }) {
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight, minHeight: 150),
      color: p.surface,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.shopping_bag_rounded, color: p.primary, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isAr
                      ? 'طلبك ($_cartCount)'
                      : 'Votre Commande ($_cartCount article${_cartCount > 1 ? 's' : ''})',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (_cart.isNotEmpty)
                TextButton.icon(
                  onPressed: () => setState(() => _cart.clear()),
                  icon: Icon(Icons.delete_outline_rounded,
                      size: 17, color: p.danger),
                  label: Text(
                    isAr ? 'مسح الكل' : 'Vider',
                    style: TextStyle(
                      color: p.danger,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const Divider(height: 8),
          Expanded(
            child: _cart.isEmpty
                ? Center(
                    child: Text(
                      isAr
                          ? 'المس أي وجبة أعلاه لإضافتها إلى طلبك'
                          : 'Touchez un plat ci-dessus pour composer votre commande',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: p.textMuted,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: _cart.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 6, color: p.border),
                    itemBuilder: (_, idx) {
                      final l = _cart[idx];
                      return Row(
                        children: [
                          Expanded(
                            child: Text(
                              l.item.label(widget.store.lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 92,
                            child: Text(
                              '${l.lineTotal.toStringAsFixed(0)} MRU',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                color: p.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _changeQty(l.lineId, -1),
                            icon: const Icon(
                                Icons.remove_circle_outline_rounded,
                                size: 24),
                          ),
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${l.quantity}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w900),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _changeQty(l.lineId, 1),
                            icon: Icon(Icons.add_circle_rounded,
                                size: 24, color: p.primary),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total caisse · الإجمالي',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textMuted,
                      ),
                    ),
                    Text(
                      '${_cartTotal.toStringAsFixed(0)} MRU',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: p.primary,
                      ),
                    ),
                  ],
                ),
              ),
              if (_cart.isNotEmpty) ...[
                SizedBox(
                  height: 58,
                  child: OutlinedButton.icon(
                    key: const Key('kiosk_abandon_vertical_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.danger,
                      side: BorderSide(color: p.danger, width: 1.8),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _confirmAbandonCart,
                    icon: const Icon(Icons.cancel_outlined, size: 20),
                    label: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Abandonner',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w900)),
                        Text('إلغاء الطلب',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w900)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: 5,
                child: SizedBox(
                  height: 58,
                  child: ElevatedButton.icon(
                    key: const Key('kiosk_confirm_order_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: p.success,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: (_cart.isEmpty || _submitting)
                        ? null
                        : _confirmKioskOrder,
                    icon: const Icon(Icons.confirmation_number_rounded,
                        size: 24),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _submitting
                                ? 'Envoi en cours...'
                                : 'CONFIRMER & IMPRIMER MON N°',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            _submitting
                                ? 'جاري الإرسال...'
                                : 'تأكيد وطباعة رقم الطلب',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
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
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: active ? p.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w900,
            color: active ? p.onPrimary : p.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _buildConfirmedScreen(PosOrder order, PosPalette p, bool isAr) {
    final totalStr = order.netTotal.toStringAsFixed(0);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 620),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            gradient: _mode3D
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.lerp(p.surface, Colors.white, 0.06)!,
                      p.surface,
                    ],
                  )
                : null,
            color: _mode3D ? null : p.surface,
            borderRadius: BorderRadius.circular(26),
            border: _mode3D
                ? Border(
                    top: BorderSide(
                        color: Color.lerp(p.success, Colors.white, 0.35)!,
                        width: 2),
                    left: BorderSide(color: p.success, width: 2),
                    right: BorderSide(color: p.success, width: 2),
                    bottom: BorderSide(
                      color: Color.lerp(p.success, Colors.black, 0.45)!,
                      width: 7,
                    ),
                  )
                : Border.all(color: p.success, width: 2.5),
            boxShadow: _mode3D
                ? [
                    BoxShadow(
                      color: p.success.withValues(alpha: 0.28),
                      blurRadius: 28,
                      offset: const Offset(0, 14),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_circle_rounded, color: p.success, size: 68),
              const SizedBox(height: 10),
              Text(
                'COMMANDE ENREGISTRÉE !',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'تم تسجيل طلبك بنجاح!',
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: p.success,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'VOTRE NUMÉRO D\'ORDRE  ·  رقم طلبك :',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: p.textMuted,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 42, vertical: 16),
                decoration: BoxDecoration(
                  gradient: _mode3D
                      ? LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            p.primary.withValues(alpha: 0.26),
                            p.primary.withValues(alpha: 0.12),
                          ],
                        )
                      : null,
                  color: _mode3D ? null : p.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(22),
                  border: _mode3D
                      ? Border(
                          top: BorderSide(
                              color: Colors.white.withValues(alpha: 0.35),
                              width: 1.5),
                          left: BorderSide(color: p.primary, width: 2.5),
                          right: BorderSide(color: p.primary, width: 2.5),
                          bottom: BorderSide(
                            color: Color.lerp(p.primary, Colors.black, 0.45)!,
                            width: 6.5,
                          ),
                        )
                      : Border.all(color: p.primary, width: 3),
                  boxShadow: _mode3D
                      ? [
                          BoxShadow(
                            color: p.primary.withValues(alpha: 0.28),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  order.ticketNumber,
                  key: const Key('kiosk_confirmed_number'),
                  style: TextStyle(
                    fontSize: 74,
                    fontWeight: FontWeight.w900,
                    color: p.primary,
                    letterSpacing: 3,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: p.warning.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.warning.withValues(alpha: 0.5)),
                ),
                child: Column(
                  children: [
                    Text(
                      '👉 Présentez votre ticket N° ${order.ticketNumber} à la CAISSE pour régler $totalStr MRU.\nDès le règlement, votre commande part en cuisine et s\'affiche sur l\'écran TV !',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                        height: 1.4,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Divider(
                          height: 1, color: p.warning.withValues(alpha: 0.45)),
                    ),
                    Text(
                      '👈 قدم تذكرتك رقم ${order.ticketNumber} عند الصندوق لدفع $totalStr أوقية.\nفور الدفع يبدأ التحضير بالمطبخ ويظهر رقمك على شاشة الانتظار!',
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: p.textPrimary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _showKioskTicketPreview(order),
                    icon: const Icon(Icons.print_rounded),
                    label: const Text('Réimprimer · إعادة طباعة'),
                  ),
                  ElevatedButton.icon(
                    key: const Key('kiosk_new_order_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: p.success,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 22, vertical: 15),
                    ),
                    onPressed: () {
                      _autoResetTimer?.cancel();
                      setState(() => _confirmedOrder = null);
                    },
                    icon: const Icon(Icons.add_shopping_cart_rounded),
                    label: const Text(
                      'Nouvelle Commande · طلب جديد',
                      style: TextStyle(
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
            gradient: _mode3D
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: selected
                        ? [
                            Color.lerp(p.primary, Colors.white, 0.18)!,
                            p.primary,
                          ]
                        : [
                            Color.lerp(p.surface, Colors.white, 0.06)!,
                            p.surface,
                          ],
                  )
                : null,
            color: _mode3D ? null : (selected ? p.primary : p.surface),
            borderRadius: BorderRadius.circular(999),
            border: _mode3D
                ? Border(
                    top: BorderSide(
                      color: Colors.white
                          .withValues(alpha: selected ? 0.38 : 0.16),
                      width: 1.1,
                    ),
                    left: BorderSide(
                        color: selected ? p.primary : p.border, width: 1.2),
                    right: BorderSide(
                        color: selected ? p.primary : p.border, width: 1.2),
                    bottom: BorderSide(
                      color: selected
                          ? Color.lerp(p.primary, Colors.black, 0.44)!
                          : Color.lerp(p.border, Colors.black, 0.32)!,
                      width: 3.5,
                    ),
                  )
                : Border.all(
                    color: selected ? p.primary : p.border,
                    width: 1.5,
                  ),
            boxShadow: _mode3D && selected
                ? [
                    BoxShadow(
                      color: p.primary.withValues(alpha: 0.28),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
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

  Widget _buildSideCartSection(PosPalette p, bool isAr) {
    return Container(
      color: p.surface,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.shopping_bag_rounded, color: p.primary, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Votre Commande · طلبك ($_cartCount)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (_cart.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() => _cart.clear()),
                  child: Text(
                    'Vider · مسح',
                    style:
                        TextStyle(color: p.danger, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
          const Divider(height: 12),
          Expanded(
            child: _cart.isEmpty
                ? Center(
                    child: Text(
                      'Touchez un article pour commander\nالمس أي صنف لإضافته إلى طلبك',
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
                            icon: const Icon(
                                Icons.remove_circle_outline_rounded,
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
              Expanded(
                child: Text(
                  'Total caisse · الإجمالي',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: p.textMuted,
                  ),
                ),
              ),
              Text(
                '${_cartTotal.toStringAsFixed(0)} MRU',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  color: p.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_cart.isNotEmpty) ...[
            SizedBox(
              height: 42,
              child: OutlinedButton.icon(
                key: const Key('kiosk_abandon_side_btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.danger,
                  side: BorderSide(color: p.danger, width: 1.5),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _confirmAbandonCart,
                icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                label: const Text(
                  'Abandonner toute la commande · إلغاء الطلب',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            height: 60,
            child: ElevatedButton.icon(
              key: const Key('kiosk_confirm_order_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: p.success,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              onPressed:
                  (_cart.isEmpty || _submitting) ? null : _confirmKioskOrder,
              icon: const Icon(Icons.confirmation_number_rounded, size: 20),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _submitting
                          ? 'Envoi en cours...'
                          : 'CONFIRMER & IMPRIMER MON N°',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      _submitting ? 'جاري الإرسال...' : 'تأكيد وطباعة رقم الطلب',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
