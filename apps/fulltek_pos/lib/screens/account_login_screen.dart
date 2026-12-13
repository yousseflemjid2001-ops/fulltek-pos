import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/fulltek_logo.dart';

/// Step 1 — SaaS Account Login.
/// Automatically adapts its luxury branding, copy, animations & quick-demo
/// experience when accessed via `hotel.full-tek.com` (Full·Tek Hotel PMS)
/// vs `app.full-tek.com` (Full·Tek Resto POS).
class AccountLoginScreen extends StatefulWidget {
  final PosStore store;
  const AccountLoginScreen({super.key, required this.store});

  @override
  State<AccountLoginScreen> createState() => _AccountLoginScreenState();
}

class _AccountLoginScreenState extends State<AccountLoginScreen>
    with TickerProviderStateMixin {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  late final AnimationController _entranceCtrl;
  late final AnimationController _ambientCtrl;
  late final Animation<double> _logoFade;
  late final Animation<Offset> _logoSlide;
  late final Animation<double> _cardFade;
  late final Animation<Offset> _cardSlide;
  late final Animation<double> _pillsFade;

  bool get _isHotelDomain => Uri.base.host.toLowerCase().contains('hotel.');
  bool get _isMarketDomain => Uri.base.host.toLowerCase().contains('market.');

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat(reverse: true);

    _logoFade = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
    );
    _logoSlide = Tween<Offset>(
      begin: const Offset(0, -0.14),
      end: Offset.zero,
    ).animate(_logoFade);

    _cardFade = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.20, 0.80, curve: Curves.easeOutCubic),
    );
    _cardSlide = Tween<Offset>(
      begin: const Offset(0, 0.10),
      end: Offset.zero,
    ).animate(_cardFade);

    _pillsFade = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.45, 1.0, curve: Curves.easeOut),
    );

    _entranceCtrl.forward();
  }

  @override
  void dispose() {
    _entranceCtrl.dispose();
    _ambientCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit({bool force = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.store.loginAccount(
      _userCtrl.text,
      _passCtrl.text,
      force: force,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final i18n = store.i18n;
    final p = FullTekThemes.paletteOf(context);
    final isHotel = _isHotelDomain;
    final isMarket = _isMarketDomain;
    final lang = store.lang;

    const gold = Color(0xFFD4AF37);
    const emerald = Color(0xFF0D9488);

    final titleText = isHotel
        ? (lang == 'ar'
            ? 'تسجيل الدخول إلى فندقي'
            : (lang == 'en'
                ? 'Hotel Workspace Sign-In'
                : 'Connexion à mon Hôtel'))
        : (isMarket
            ? (lang == 'ar'
                ? 'تسجيل الدخول إلى السوبرماركت'
                : (lang == 'en'
                    ? 'Supermarket Workspace Sign-In'
                    : 'Connexion à mon Supermarché'))
            : i18n.t('account_title'));

    final hintText = isHotel
        ? (lang == 'ar'
            ? 'إدارة الغرف، الحجوزات، الفواتير، المطعم والمحاسبة الفندقية USALI.'
            : (lang == 'en'
                ? 'Manage Rooms, Rack, Digital Check-In, Folios, POS & USALI Accounting.'
                : 'Accédez à votre espace Full·Tek Hotel (Rack Chambres, Folios, Room Charge POS & Night Audit).'))
        : (isMarket
            ? (lang == 'ar'
                ? 'إدارة الأقسام، الباركود، الميزان، المخزون، الصلاحية والمحاسبة.'
                : (lang == 'en'
                    ? 'Manage Aisles, Barcodes, Scales, Inventory, Promotions & ERP.'
                    : 'Accédez à votre espace Full·Tek Market (Rayons, Fiches Articles EAN-13, Balances, Stock & ERP).'))
            : i18n.t('account_hint'));

    final ctaText = isHotel
        ? (lang == 'ar'
            ? 'دخول إلى مساحة الفندق'
            : (lang == 'en' ? 'Open Hotel Workspace' : 'Ouvrir mon espace Hôtel'))
        : (isMarket
            ? (lang == 'ar'
                ? 'دخول إلى مساحة السوبرماركت'
                : (lang == 'en'
                    ? 'Open Market Workspace'
                    : 'Ouvrir mon espace Market'))
            : i18n.t('account_login'));

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Animated ambient luxury backdrop
          AnimatedBuilder(
            animation: _ambientCtrl,
            builder: (context, _) {
              final t = _ambientCtrl.value;
              return Container(
                decoration: isHotel
                    ? const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF060E1D),
                            Color(0xFF0C1E33),
                            Color(0xFF071B22),
                          ],
                        ),
                      )
                    : _bgDecoration(store, p),
                child: isHotel
                    ? Stack(
                        children: [
                          Positioned(
                            top: -110 + (26 * math.sin(t * math.pi)),
                            right: -90 + (20 * math.cos(t * math.pi)),
                            child: Container(
                              width: 380,
                              height: 380,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [
                                    gold.withValues(alpha: 0.16 + 0.06 * t),
                                    gold.withValues(alpha: 0.0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: -130 + (24 * math.cos(t * math.pi)),
                            left: -100 + (22 * math.sin(t * math.pi)),
                            child: Container(
                              width: 420,
                              height: 420,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [
                                    emerald.withValues(alpha: 0.22 + 0.07 * t),
                                    emerald.withValues(alpha: 0.0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : null,
              );
            },
          ),

          // Main Content
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 465),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Logo + Hospitality Premium Badge
                      FadeTransition(
                        opacity: _logoFade,
                        child: SlideTransition(
                          position: _logoSlide,
                          child: Column(
                            children: [
                              FullTekLogo(
                                size: 56,
                                variant: isHotel
                                    ? 'Hotel'
                                    : (isMarket ? 'Market' : 'Resto'),
                                forceDarkBackground: isHotel,
                              ),
                              if (isHotel) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: gold.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                        color: gold.withValues(alpha: 0.45)),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.hotel_class_rounded,
                                          size: 13, color: gold),
                                      SizedBox(width: 6),
                                      Text(
                                        'SUITE HÔTELIÈRE CLOUD · PMS & ERP',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.3,
                                          color: gold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),

                      // Elevated Glassmorphic Login Card
                      FadeTransition(
                        opacity: _cardFade,
                        child: SlideTransition(
                          position: _cardSlide,
                          child: Container(
                            padding: const EdgeInsets.all(26),
                            decoration: BoxDecoration(
                              color: isHotel
                                  ? const Color(0xFF0F1D32).withValues(alpha: 0.92)
                                  : p.surface,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isHotel
                                    ? gold.withValues(alpha: 0.30)
                                    : p.border,
                                width: isHotel ? 1.2 : 1.0,
                              ),
                              boxShadow: isHotel
                                  ? [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.45),
                                        blurRadius: 32,
                                        offset: const Offset(0, 14),
                                      ),
                                      BoxShadow(
                                        color: emerald.withValues(alpha: 0.10),
                                        blurRadius: 24,
                                        spreadRadius: -4,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  titleText,
                                  style: TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.3,
                                    color: isHotel ? Colors.white : p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  hintText,
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.4,
                                    color: isHotel
                                        ? const Color(0xFF94A3B8)
                                        : p.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                TextField(
                                  key: const Key('account_user_input'),
                                  controller: _userCtrl,
                                  style: isHotel
                                      ? const TextStyle(color: Colors.white)
                                      : null,
                                  textInputAction: TextInputAction.next,
                                  decoration: InputDecoration(
                                    labelText: i18n.t('account_user'),
                                    labelStyle: isHotel
                                        ? const TextStyle(
                                            color: Color(0xFF94A3B8))
                                        : null,
                                    prefixIcon: Icon(
                                      isHotel
                                          ? Icons.hotel_rounded
                                          : Icons.storefront_rounded,
                                      color: isHotel ? gold : null,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextField(
                                  key: const Key('account_pass_input'),
                                  controller: _passCtrl,
                                  style: isHotel
                                      ? const TextStyle(color: Colors.white)
                                      : null,
                                  obscureText: _obscure,
                                  onSubmitted: (_) => _busy ? null : _submit(),
                                  decoration: InputDecoration(
                                    labelText: i18n.t('account_pass'),
                                    labelStyle: isHotel
                                        ? const TextStyle(
                                            color: Color(0xFF94A3B8))
                                        : null,
                                    prefixIcon: Icon(
                                      Icons.lock_outline_rounded,
                                      color: isHotel ? gold : null,
                                    ),
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _obscure
                                            ? Icons.visibility_rounded
                                            : Icons.visibility_off_rounded,
                                        color: isHotel
                                            ? const Color(0xFF94A3B8)
                                            : null,
                                      ),
                                      onPressed: () =>
                                          setState(() => _obscure = !_obscure),
                                    ),
                                  ),
                                ),
                                if (_error != null) ...[
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: p.danger.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                          color:
                                              p.danger.withValues(alpha: 0.5)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Icon(
                                              store.lastLoginWasSessionConflict
                                                  ? Icons.devices_other_rounded
                                                  : Icons.error_outline_rounded,
                                              color: p.danger,
                                              size: 18,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                _error!,
                                                key: const Key('account_error'),
                                                style: TextStyle(
                                                    color: p.danger,
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 12.5),
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (store.lastLoginWasSessionConflict) ...[
                                          const SizedBox(height: 8),
                                          OutlinedButton.icon(
                                            onPressed: _busy
                                                ? null
                                                : () => _submit(force: true),
                                            icon: const Icon(
                                                Icons.logout_rounded,
                                                size: 16),
                                            label: const Text(
                                              'Forcer la déconnexion de l\'autre poste',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800),
                                            ),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: p.danger,
                                              side: BorderSide(color: p.danger),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 8,
                                                      horizontal: 10),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 20),
                                ElevatedButton.icon(
                                  key: const Key('account_login_btn'),
                                  style: isHotel
                                      ? ElevatedButton.styleFrom(
                                          backgroundColor: emerald,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 15),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          elevation: 4,
                                        )
                                      : null,
                                  onPressed: _busy ? null : _submit,
                                  icon: _busy
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white),
                                        )
                                      : Icon(isHotel
                                          ? Icons.meeting_room_rounded
                                          : Icons.login_rounded),
                                  label: Text(
                                    ctaText,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5),
                                  ),
                                ),
                                if (isMarket) ...[
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    key: const Key('market_demo_mode_btn'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF10B981),
                                      side: BorderSide(
                                          color: const Color(0xFF10B981)
                                              .withValues(alpha: 0.65),
                                          width: 1.3),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 13),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14)),
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () =>
                                            store.enterMarketDemoWorkspace(),
                                    icon: const Icon(Icons.storefront_rounded,
                                        size: 18),
                                    label: Text(
                                      lang == 'ar'
                                          ? 'تجربة وضع العرض السوبرماركت (فوري)'
                                          : (lang == 'en'
                                              ? 'Try Instant Market Demo (No Password)'
                                              : 'Tester en Mode Démo Market (Instantané)'),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13.5),
                                    ),
                                  ),
                                ],
                                if (isHotel) ...[
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    key: const Key('hotel_demo_mode_btn'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: gold,
                                      side: BorderSide(
                                          color: gold.withValues(alpha: 0.5)),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () => store.enterHotelDemoWorkspace(),
                                    icon: const Icon(Icons.explore_rounded,
                                        size: 18),
                                    label: Text(
                                      lang == 'ar'
                                          ? 'تجربة النسخة التجريبية للفندق (فوراً)'
                                          : (lang == 'en'
                                              ? 'Try Instant Hotel Demo (No Password)'
                                              : 'Tester en Mode Démo Hôtel (Instantané)'),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),

                      if (isMarket) ...[
                        const SizedBox(height: 16),
                        FadeTransition(
                          opacity: _pillsFade,
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: const [
                              _HotelFeaturePill(
                                  icon: Icons.qr_code_scanner_rounded,
                                  label: 'Scanner EAN-13'),
                              _HotelFeaturePill(
                                  icon: Icons.scale_rounded,
                                  label: 'Balances PLU'),
                              _HotelFeaturePill(
                                  icon: Icons.inventory_2_rounded,
                                  label: 'Multi-Packs & DLC'),
                              _HotelFeaturePill(
                                  icon: Icons.local_offer_rounded,
                                  label: 'Promotions & ERP'),
                            ],
                          ),
                        ),
                      ],
                      if (isHotel) ...[
                        const SizedBox(height: 16),
                        FadeTransition(
                          opacity: _pillsFade,
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: const [
                              _HotelFeaturePill(
                                  icon: Icons.calendar_view_month_rounded,
                                  label: 'Rack Interactif'),
                              _HotelFeaturePill(
                                  icon: Icons.room_service_rounded,
                                  label: 'Room Charge POS'),
                              _HotelFeaturePill(
                                  icon: Icons.cleaning_services_rounded,
                                  label: 'Gouvernance'),
                              _HotelFeaturePill(
                                  icon: Icons.nightlight_round,
                                  label: 'Night Audit USALI'),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: ['fr', 'ar', 'en'].map((code) {
                          final selected = store.lang == code;
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: ChoiceChip(
                              key: Key('account_lang_$code'),
                              label: Text(code.toUpperCase()),
                              selected: selected,
                              onSelected: (_) => store.setLanguage(code),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HotelFeaturePill extends StatelessWidget {
  final IconData icon;
  final String label;
  const _HotelFeaturePill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: const Color(0xFF34D399)),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Color(0xFFCBD5E1),
            ),
          ),
        ],
      ),
    );
  }
}

BoxDecoration _bgDecoration(PosStore store, PosPalette p) {
  final g = store.themeSpec.bgGradient;
  if (g != null) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: g,
      ),
    );
  }
  return BoxDecoration(color: p.bg);
}
