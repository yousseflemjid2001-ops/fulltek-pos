import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/models.dart';
import 'screens/admin_login_screen.dart';
import 'screens/new_store_wizard.dart';
import 'screens/store_detail_screen.dart';
import 'screens/tenant_live_observer_screen.dart';
import 'services/api_service.dart';
import 'theme/app_theme.dart';
import 'utils/file_reader.dart';
import 'widgets/offline_license_card.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FullTekSuperAdminApp());
}

class FullTekSuperAdminApp extends StatefulWidget {
  final bool enableSplash;

  const FullTekSuperAdminApp({
    super.key,
    this.enableSplash = true,
  });

  @override
  State<FullTekSuperAdminApp> createState() => _FullTekSuperAdminAppState();
}

class _FullTekSuperAdminAppState extends State<FullTekSuperAdminApp>
    with TickerProviderStateMixin {
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  String _lang = 'fr';
  bool _phoneFrameOnDesktop = false;

  String? _authToken;
  AdminProfile? _adminProfile;
  String? _sessionNotice;

  late final AnimationController _splashCtrl;
  late final AnimationController _orbitCtrl;
  Timer? _splashTimer;
  bool _showSplash = false;

  String tr(String key) => kStrings[_lang]?[key] ?? kStrings['fr']![key] ?? key;

  @override
  void initState() {
    super.initState();
    _authToken = ApiService.token;
    _adminProfile = ApiService.adminProfile;
    ApiService.onUnauthorized = _handleUnauthorized;

    _showSplash = widget.enableSplash && !kIsWeb;
    _splashCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    );
    _orbitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    if (_showSplash) {
      _splashCtrl.forward();
      _orbitCtrl.repeat();
      _splashTimer = Timer(const Duration(milliseconds: 1650), () {
        if (!mounted) return;
        _orbitCtrl.stop();
        setState(() => _showSplash = false);
      });
    }
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    _splashCtrl.dispose();
    _orbitCtrl.dispose();
    if (identical(ApiService.onUnauthorized, _handleUnauthorized)) {
      ApiService.onUnauthorized = null;
    }
    super.dispose();
  }

  void _logout({String? notice}) {
    ApiService.clearToken();
    _navKey.currentState?.popUntil((route) => route.isFirst);
    if (!mounted) return;
    setState(() {
      _authToken = null;
      _adminProfile = null;
      _sessionNotice = notice;
    });
  }

  void _handleUnauthorized() {
    _navKey.currentState?.popUntil((route) => route.isFirst);
    if (!mounted) return;
    if (_authToken != null || _adminProfile != null) {
      setState(() {
        _authToken = null;
        _adminProfile = null;
        _sessionNotice = tr('auth_expired');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = _lang == 'ar';
    return MaterialApp(
      navigatorKey: _navKey,
      title: 'Full·Tek Control — Super Admin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      darkTheme: AppTheme.darkTheme(),
      themeMode: ThemeMode.dark,
      builder: (context, child) {
        return Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 560;
              if (!isWide || !_phoneFrameOnDesktop) {
                return child!;
              }
              return Scaffold(
                backgroundColor: const Color(0xFF050B0E),
                body: Stack(
                  children: [
                    // Ambient Orbs
                    Positioned(
                      top: -100,
                      left: -80,
                      child: _GlowOrb(
                        size: 420,
                        color: FTColors.petrol.withValues(alpha: 0.45),
                      ),
                    ),
                    Positioned(
                      bottom: -120,
                      right: -60,
                      child: _GlowOrb(
                        size: 380,
                        color: FTColors.ochre.withValues(alpha: 0.18),
                      ),
                    ),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Container(
                          width: 430,
                          height: math.min(constraints.maxHeight - 32, 900),
                          decoration: BoxDecoration(
                            color: FTColors.bg,
                            borderRadius: BorderRadius.circular(44),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                              width: 3,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0xCC000000),
                                blurRadius: 60,
                                spreadRadius: 4,
                                offset: Offset(0, 24),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(41),
                            child: child!,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 18,
                      right: 20,
                      child: _FrameToggleBtn(
                        framed: _phoneFrameOnDesktop,
                        onToggle: () => setState(
                          () => _phoneFrameOnDesktop = !_phoneFrameOnDesktop,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
      home: Stack(
        children: [
          _authToken == null
              ? AdminLoginScreen(
                  lang: _lang,
                  tr: tr,
                  onLangChanged: (l) => setState(() => _lang = l),
                  initialNotice: _sessionNotice,
                  onAuthenticated: (token, admin) {
                    setState(() {
                      _authToken = token;
                      _adminProfile = admin;
                      _sessionNotice = null;
                    });
                  },
                )
              : SuperAdminHome(
                  key: ValueKey<String>(_authToken!),
                  lang: _lang,
                  tr: tr,
                  adminProfile: _adminProfile,
                  onLangChanged: (l) => setState(() => _lang = l),
                  onLogout: () => _logout(),
                ),
          if (_showSplash) _buildRootSplashOverlay(),
        ],
      ),
    );
  }

  Widget _buildRootSplashOverlay() {
    return AnimatedBuilder(
      animation: Listenable.merge([_splashCtrl, _orbitCtrl]),
      builder: (context, _) {
        final v = _splashCtrl.value;
        return Opacity(
          opacity: v > 0.85 ? ((1.0 - v) / 0.15).clamp(0.0, 1.0) : 1.0,
          child: Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.16),
                radius: 0.95,
                colors: [Color(0xFF17303A), Color(0xFF0B161B)],
              ),
            ),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    CustomPaint(
                      size: const Size(128, 128),
                      painter: _OrbitRingPainter(angle: _orbitCtrl.value * 2 * math.pi),
                    ),
                    Container(
                      width: 112,
                      height: 112,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0x8C264653), Color(0xE60F1B20)],
                        ),
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(
                          color: FTColors.ochre.withValues(alpha: 0.45),
                          width: 1.2,
                        ),
                        boxShadow: [
                          const BoxShadow(
                            color: Color(0x99000000),
                            blurRadius: 50,
                            offset: Offset(0, 24),
                          ),
                          BoxShadow(
                            color: FTColors.ochre.withValues(alpha: 0.22),
                            blurRadius: 40,
                          ),
                        ],
                      ),
                      child: Center(
                        child: FullTekPillsLogo(size: 62, progress: v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text.rich(
                    TextSpan(
                      text: 'Full·Tek ',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                      children: [
                        TextSpan(
                          text: 'Control',
                          style: TextStyle(color: FTColors.ochre),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tr('sp_sub'),
                  style: const TextStyle(fontSize: 12.5, color: FTColors.muted),
                ),
                const SizedBox(height: 18),
                Container(
                  width: 190,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: v.clamp(0.0, 1.0),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: const LinearGradient(
                          colors: [FTColors.ochre, FTColors.market],
                        ),
                      ),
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
}

class _FrameToggleBtn extends StatelessWidget {
  final bool framed;
  final VoidCallback onToggle;

  const _FrameToggleBtn({required this.framed, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: FTColors.night2.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(99),
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                framed ? Icons.fullscreen : Icons.phone_iphone,
                size: 16,
                color: FTColors.ochre,
              ),
              const SizedBox(width: 6),
              Text(
                framed ? 'Plein écran' : 'Châssis Mobile',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  final double size;
  final Color color;

  const _GlowOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, Colors.transparent]),
        ),
      ),
    );
  }
}

class SuperAdminHome extends StatefulWidget {
  final String lang;
  final String Function(String) tr;
  final ValueChanged<String> onLangChanged;
  final VoidCallback onLogout;
  final AdminProfile? adminProfile;

  const SuperAdminHome({
    super.key,
    required this.lang,
    required this.tr,
    required this.onLangChanged,
    required this.onLogout,
    this.adminProfile,
  });

  @override
  State<SuperAdminHome> createState() => _SuperAdminHomeState();
}

class _SuperAdminHomeState extends State<SuperAdminHome> {
  int _tabIndex = 0;
  String _filter = 'all';
  String _searchQuery = '';
  int _selectedMonth = 5;

  final List<TenantStore> _stores = [];
  final List<SubscriptionPayment> _payments = [];
  final List<AuditEntry> _audits = [];
  bool _apiConnected = false;

  int _selectedOfflineStoreId = 0;
  int _selectedOfflineDays = 30;
  OfflineLicenseResponse? _generatedLicense;
  bool _generatingLicense = false;
  String? _licenseError;

  int _selectedCatalogStoreId = 0;
  bool _importingStoreCatalog = false;
  CatalogImportResult? _storesTabImportResult;
  String? _storesTabImportFilename;
  String? _storesTabImportError;
  List<CatalogImportRowError> _storesTabRowErrors = const [];

  // Notifications Push vers Propriétaires (Caisse & Back-Office)
  List<Map<String, dynamic>> _notifications = [];
  bool _loadingNotifications = false;
  bool _sendingNotification = false;
  int? _notifTargetStoreId; // null = Tous les restaurants
  String _notifSeverity = 'info';
  String _notifCategory = 'custom';
  String _notifAudience = 'owner';
  final TextEditingController _notifTitleCtrl = TextEditingController();
  final TextEditingController _notifMsgCtrl = TextEditingController();

  List<Map<String, dynamic>> get _months {
    const names = [
      'Jan', 'Fév', 'Mar', 'Avr', 'Mai', 'Juin',
      'Juil', 'Août', 'Sept', 'Oct', 'Nov', 'Déc',
    ];
    final now = DateTime.now();
    final activeMrr = _stores
        .where((s) => s.status != StoreStatus.locked && s.status != StoreStatus.expired)
        .fold<int>(0, (sum, s) => sum + s.mrr);
    final list = <Map<String, dynamic>>[];
    for (int offset = 5; offset >= 0; offset--) {
      final dt = DateTime(now.year, now.month - offset, 1);
      list.add({
        'm': names[dt.month - 1],
        'y': dt.year,
        'v': offset == 0 ? activeMrr : 0,
      });
    }
    return list;
  }

  @override
  void initState() {
    super.initState();
    _syncFromApi();
    _loadNotifications();
  }

  @override
  void dispose() {
    _notifTitleCtrl.dispose();
    _notifMsgCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadNotifications() async {
    if (!mounted) return;
    setState(() => _loadingNotifications = true);
    final res = await ApiService.fetchNotifications();
    if (!mounted) return;
    setState(() {
      _loadingNotifications = false;
      if (res.ok && res.data != null) {
        _notifications = res.data!;
      }
    });
  }

  Future<void> _syncFromApi() async {
    final res = await ApiService.fetchDashboard();
    if (!mounted) return;
    if (!res.ok || res.data == null) {
      setState(() => _apiConnected = false);
      return;
    }
    final data = res.data!;
    setState(() {
      _apiConnected = true;
      _stores
        ..clear()
        ..addAll(data.stores);
      _payments
        ..clear()
        ..addAll(data.payments);
      _audits
        ..clear()
        ..addAll(data.audits);
      if (_stores.isNotEmpty) {
        if (!_stores.any((x) => x.id == _selectedOfflineStoreId)) {
          _selectedOfflineStoreId = _stores.first.id;
        }
        if (!_stores.any((x) => x.id == _selectedCatalogStoreId)) {
          _selectedCatalogStoreId = _stores.first.id;
        }
      }
    });
  }

  String t(String k) => widget.tr(k);

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: FTColors.greenOk, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(msg)),
            ],
          ),
        ),
      );
  }

  void _toastError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          backgroundColor: const Color(0xFF451616),
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: FTColors.danger, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(msg)),
            ],
          ),
        ),
      );
  }

  void _logAudit(String title, String sub) {
    final now = TimeOfDay.now();
    final hm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    setState(() {
      _audits.insert(0, AuditEntry(title: title, subtitle: sub, time: hm));
    });
  }

  Future<void> _extendStore(TenantStore s, {int days = 30}) async {
    setState(() {
      s.daysLeft += days;
      s.status = StoreStatus.active;
    });
    _logAudit('Licence +${days}j · ${s.name}', 'M. Taha · Prolongation Cloud');
    _toast('${s.name} : +$days jours activés');
    final res = await ApiService.extendTenant(s.id, days: days);
    if (!mounted) return;
    if (res.ok) {
      await _syncFromApi();
    } else if (res.statusCode != 401 && _apiConnected && res.error != null) {
      _toastError(res.error!);
    }
  }

  Future<void> _toggleLock(TenantStore s) async {
    setState(() {
      if (s.status == StoreStatus.locked) {
        s.status = s.daysLeft > 5 ? StoreStatus.active : StoreStatus.warn;
        _logAudit('Réactivation · ${s.name}', 'M. Taha · Déverrouillage Cloud');
        _toast('${s.name} réactivé');
      } else {
        s.status = StoreStatus.locked;
        _logAudit('Suspension · ${s.name}', 'M. Taha · Verrouillage distant');
        _toast('${s.name} suspendu à distance');
      }
    });
    final res = await ApiService.toggleLock(s.id);
    if (!mounted) return;
    if (res.ok) {
      await _syncFromApi();
    } else if (res.statusCode != 401 && _apiConnected && res.error != null) {
      _toastError(res.error!);
    }
  }

  Future<void> _approvePayment(SubscriptionPayment p) async {
    setState(() {
      _payments.removeWhere((x) => x.id == p.id);
      for (final s in _stores) {
        if (s.id == p.storeId) {
          s.daysLeft += 30;
          s.status = StoreStatus.active;
        }
      }
    });
    _logAudit(
      'Paiement ${p.method} · ${p.storeName}',
      'Réf. ${p.ref} · +${formatMru(p.amount)} MRU',
    );
    _toast('Paiement ${p.method} validé (+30j)');
    final res = await ApiService.approvePayment(p.id);
    if (!mounted) return;
    if (res.ok) {
      await _syncFromApi();
    } else if (res.statusCode != 401 && _apiConnected && res.error != null) {
      _toastError(res.error!);
    }
  }

  Future<void> _generateOfflineCode() async {
    if (_stores.isEmpty || _generatingLicense) return;
    final s = _stores.firstWhere(
      (x) => x.id == _selectedOfflineStoreId,
      orElse: () => _stores.first,
    );
    setState(() {
      _generatingLicense = true;
      _licenseError = null;
    });

    final res = await ApiService.generateOfflineCode(s.id, _selectedOfflineDays);
    if (!mounted) return;
    if (res.ok && res.data != null) {
      final license = res.data!;
      setState(() {
        _generatedLicense = license;
        _generatingLicense = false;
      });
      Clipboard.setData(ClipboardData(text: license.code));
      _toast('${license.code} · ${s.name}');
      await _syncFromApi();
      return;
    }

    final msg = (res.error != null && res.error!.trim().isNotEmpty)
        ? res.error!
        : t('lic_err');
    setState(() {
      _licenseError = msg;
      _generatingLicense = false;
    });
    if (res.statusCode != 401) {
      _toastError(msg);
    }
  }

  Future<void> _importCatalogFromStoresTab({bool sample = false}) async {
    if (_stores.isEmpty || _importingStoreCatalog) return;
    final store = _stores.firstWhere(
      (x) => x.id == _selectedCatalogStoreId,
      orElse: () => _stores.first,
    );
    try {
      PickedCatalogFile? picked;
      if (sample) {
        picked = PickedCatalogFile(
          filename: 'modele_${store.module.name}.csv',
          format: 'csv',
          csvText: catalogSampleCsvForModule(store.module),
        );
      } else {
        picked = await pickCatalogFile();
        if (!mounted) return;
        if (picked == null && !canPickCatalogFileNatively) {
          _openStoreDetails(store);
          return;
        }
      }
      if (picked == null) return;

      setState(() {
        _importingStoreCatalog = true;
        _storesTabImportResult = null;
        _storesTabImportFilename = picked!.filename;
        _storesTabImportError = null;
        _storesTabRowErrors = const [];
      });

      final res = await ApiService.importCatalog(
        store.id,
        filename: picked.filename,
        format: picked.format,
        csvText: picked.csvText,
        contentBase64: picked.contentBase64,
      );
      if (!mounted) return;

      if (res.ok && res.data != null) {
        final r = res.data!;
        setState(() {
          _importingStoreCatalog = false;
          _storesTabImportResult = r;
        });
        _toast(
          t('cat_ok')
              .replaceAll('{total}', '${r.totalRows}')
              .replaceAll('{created}', '${r.created}')
              .replaceAll('{updated}', '${r.updated}')
              .replaceAll('{cats}', '${r.categoriesCreated}'),
        );
        await _syncFromApi();
        return;
      }

      final msg = (res.error != null && res.error!.trim().isNotEmpty)
          ? res.error!
          : t('cat_err');
      setState(() {
        _importingStoreCatalog = false;
        _storesTabImportError = msg;
        _storesTabRowErrors = res.errors;
      });
      if (res.statusCode != 401) {
        _toastError(msg);
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e is FormatException ? e.message : e.toString();
      setState(() {
        _importingStoreCatalog = false;
        _storesTabImportError = msg;
        _storesTabRowErrors = const [];
      });
    }
  }

  String _currentTabTitle() {
    switch (_tabIndex) {
      case 0:
        return t('nav_home');
      case 1:
        return t('nav_stores');
      case 2:
        return t('nav_pay');
      case 3:
        return t('nav_fleet');
      case 4:
        return t('nav_audit');
      case 5:
        return 'Notifications';
      default:
        return t('nav_home');
    }
  }

  Widget _buildWebSidebar(bool expanded) {
    final navItems = [
      (0, Icons.space_dashboard_outlined, Icons.space_dashboard, t('nav_home'), null),
      (1, Icons.storefront_outlined, Icons.storefront, t('nav_stores'), _stores.length),
      (2, Icons.verified_user_outlined, Icons.verified_user, t('nav_pay'), null),
      (3, Icons.router_outlined, Icons.router, t('nav_fleet'), null),
      (4, Icons.shield_outlined, Icons.shield, t('nav_audit'), null),
      (5, Icons.notifications_active_outlined, Icons.notifications_active, 'Notifications', _notifications.isNotEmpty ? _notifications.length : null),
    ];

    return Container(
      key: const Key('web_sidebar_nav'),
      width: expanded ? 248 : 78,
      decoration: BoxDecoration(
        color: FTColors.night,
        border: Border(
          right: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Column(
        children: [
          // Brand Header
          Container(
            height: 76,
            padding: EdgeInsets.symmetric(horizontal: expanded ? 18 : 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
              ),
            ),
            child: Row(
              mainAxisAlignment:
                  expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: FTColors.night2,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: FTColors.ochre.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Center(child: FullTekPillsLogo(size: 24)),
                ),
                if (expanded) ...[
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text.rich(
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            TextSpan(
                              text: 'Full·Tek ',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                              children: [
                                TextSpan(
                                  text: 'Control',
                                  style: TextStyle(color: FTColors.ochre),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Text(
                          t('web_badge'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                            color: FTColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Primary "+ New Store" CTA in Sidebar
          Padding(
            padding: EdgeInsets.fromLTRB(
              expanded ? 14 : 12,
              16,
              expanded ? 14 : 12,
              10,
            ),
            child: SizedBox(
              width: double.infinity,
              height: 42,
              child: FilledButton.icon(
                onPressed: _openCreateStoreModal,
                style: FilledButton.styleFrom(
                  backgroundColor: FTColors.ochre,
                  foregroundColor: const Color(0xFF101916),
                  padding: EdgeInsets.symmetric(horizontal: expanded ? 14 : 0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.add_business_rounded, size: 18),
                label: expanded
                    ? Text(
                        t('new_client_btn'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),

          // Navigation Links
          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(
                horizontal: expanded ? 10 : 8,
                vertical: 6,
              ),
              children: navItems.map((item) {
                final idx = item.$1;
                final sel = _tabIndex == idx;
                final badgeCount = item.$5;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: sel
                        ? FTColors.ochre.withValues(alpha: 0.16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _tabIndex = idx),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: expanded ? 12 : 0,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: sel
                                ? FTColors.ochre.withValues(alpha: 0.45)
                                : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: expanded
                              ? MainAxisAlignment.start
                              : MainAxisAlignment.center,
                          children: [
                            Icon(
                              sel ? item.$3 : item.$2,
                              size: 20,
                              color: sel ? FTColors.ochre : FTColors.ink2,
                            ),
                            if (expanded) ...[
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  item.$4,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight:
                                        sel ? FontWeight.w800 : FontWeight.w600,
                                    color: sel ? Colors.white : FTColors.ink2,
                                  ),
                                ),
                              ),
                              if (badgeCount != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: sel
                                        ? FTColors.ochre
                                        : Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    badgeCount.toString(),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: sel
                                          ? const Color(0xFF101916)
                                          : Colors.white,
                                    ),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          // Footer: API Status & Logout
          Container(
            padding: EdgeInsets.all(expanded ? 14 : 10),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
              ),
            ),
            child: Column(
              children: [
                if (expanded)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: _apiConnected
                                ? FTColors.greenOk
                                : FTColors.warn,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _apiConnected
                                ? '${t('cloud_ok')} · API'
                                : t('cloud_ok'),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _apiConnected
                                  ? FTColors.greenOk
                                  : FTColors.warn,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  height: 38,
                  child: OutlinedButton.icon(
                    key: const Key('logout_button'),
                    onPressed: widget.onLogout,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: FTColors.ink2,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                      padding: EdgeInsets.symmetric(
                        horizontal: expanded ? 12 : 0,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.logout_rounded, size: 17),
                    label: expanded
                        ? Text(
                            t('btn_logout'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWebTopHeader() {
    return Container(
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: FTColors.night.withValues(alpha: 0.72),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _currentTabTitle(),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
                Text(
                  'Full·Tek Control · ${t('supervised_stores').replaceAll('{n}', '${_stores.length}')}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: FTColors.muted,
                  ),
                ),
              ],
            ),
          ),
          // Guide Technique Balances (Confidentiel Super-Admin)
          Tooltip(
            message: 'Guide Technique Balances (Dibal 500 / Sans DFS — Usage Interne)',
            child: OutlinedButton.icon(
              onPressed: _openScaleTechnicianGuideModal,
              style: OutlinedButton.styleFrom(
                foregroundColor: FTColors.ochre,
                side: BorderSide(color: FTColors.ochre.withValues(alpha: 0.45)),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.scale_rounded, size: 15),
              label: const Text(
                'Guide Balances',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Language Switcher FR | AR | EN
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: ['fr', 'ar', 'en'].map((code) {
                final active = widget.lang == code;
                return GestureDetector(
                  onTap: () => widget.onLangChanged(code),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: active ? FTColors.petrol : Colors.transparent,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      code.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: active ? Colors.white : FTColors.muted,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            tooltip: t('refresh_api'),
            onPressed: _syncFromApi,
            icon: const Icon(Icons.refresh_rounded, color: FTColors.ink2),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screenW = constraints.maxWidth;
        final isDesktop = screenW >= 900;
        final isExpandedSidebar = screenW >= 900;

        final content = AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: KeyedSubtree(
            key: ValueKey<int>(_tabIndex),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1360),
                child: _buildCurrentTab(),
              ),
            ),
          ),
        );

        if (isDesktop) {
          return Scaffold(
            body: Row(
              children: [
                _buildWebSidebar(isExpandedSidebar),
                Expanded(
                  child: Column(
                    children: [
                      _buildWebTopHeader(),
                      Expanded(child: content),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(76),
            child: _buildTopBar(),
          ),
          body: content,
          bottomNavigationBar: NavigationBar(
            height: 68,
            selectedIndex: _tabIndex,
            onDestinationSelected: (i) => setState(() => _tabIndex = i),
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.space_dashboard_outlined),
                selectedIcon: const Icon(Icons.space_dashboard),
                label: t('nav_home'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.storefront_outlined),
                selectedIcon: const Icon(Icons.storefront),
                label: t('nav_stores'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.verified_user_outlined),
                selectedIcon: const Icon(Icons.verified_user),
                label: t('nav_pay'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.router_outlined),
                selectedIcon: const Icon(Icons.router),
                label: t('nav_fleet'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.shield_outlined),
                selectedIcon: const Icon(Icons.shield),
                label: t('nav_audit'),
              ),
              const NavigationDestination(
                icon: Icon(Icons.notifications_active_outlined),
                selectedIcon: Icon(Icons.notifications_active),
                label: 'Notifs',
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopBar() {
    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 6,
        left: 14,
        right: 14,
        bottom: 8,
      ),
      decoration: BoxDecoration(
        color: FTColors.night.withValues(alpha: 0.92),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: FTColors.night2,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: FTColors.ochre.withValues(alpha: 0.45)),
            ),
            child: const Center(child: FullTekPillsLogo(size: 24)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text.rich(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    TextSpan(
                      text: 'Full·Tek ',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                      children: [
                        TextSpan(
                          text: 'Control',
                          style: TextStyle(color: FTColors.ochre),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: _apiConnected ? FTColors.greenOk : FTColors.warn,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        _apiConnected ? '${t('cloud_ok')} · API' : t('cloud_ok'),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _apiConnected ? FTColors.greenOk : FTColors.warn,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Language Switcher FR | AR | EN
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: ['fr', 'ar', 'en'].map((code) {
                final active = widget.lang == code;
                return GestureDetector(
                  onTap: () => widget.onLangChanged(code),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: active ? FTColors.petrol : Colors.transparent,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      code.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: active ? Colors.white : FTColors.muted,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(width: 6),
          // Guide Technique Balances (Confidentiel Super-Admin)
          Tooltip(
            message: 'Guide Balances (Interne)',
            child: Material(
              color: FTColors.night2,
              borderRadius: BorderRadius.circular(11),
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: _openScaleTechnicianGuideModal,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: FTColors.ochre.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Icon(
                    Icons.scale_rounded,
                    color: FTColors.ochre,
                    size: 18,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          // + New Store Quick Button
          Material(
            color: FTColors.ochre,
            borderRadius: BorderRadius.circular(11),
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: _openCreateStoreModal,
              child: const SizedBox(
                width: 36,
                height: 36,
                child: Icon(Icons.add, color: Color(0xFF101916), size: 20),
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Logout Button
          Material(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(11),
            child: InkWell(
              key: const Key('logout_button'),
              borderRadius: BorderRadius.circular(11),
              onTap: widget.onLogout,
              child: Tooltip(
                message: t('btn_logout'),
                child: const SizedBox(
                  width: 36,
                  height: 36,
                  child: Icon(
                    Icons.logout_rounded,
                    color: Color(0xFFFCA5A5),
                    size: 18,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openScaleTechnicianGuideModal() async {
    const guideText = '''🔒 GUIDE INTERNE FULL·TEK — INSTALLATION BALANCE DIBAL SÉRIE 500 / D545F (100% SANS DFS NI RGI)
(Usage réservé équipe technique Full·Tek — Ne pas exposer aux concurrents)

1️⃣ RÉSEAU ETHERNET (MENU 2 sec → 5 → 1) :
   • 5.1.1 IP Balance : ex. 192.168.1.50
   • 5.1.2 IP PC Caisse : ex. 192.168.1.20
   • Port RX = 3000 · Port TX = 3001 · Maître = 00

2️⃣ SORTIE & FORMAT ÉTIQUETTE PROPRE (MENU 2 sec → descendre jusqu'à DONNÉES [7]) :
   • Entrer dans DONNÉES → Paramètres d'impression → Paramètres étiquette :
     - Sortie étiquette = 160  (valider *)
     - Format étiquette = 15   (valider *)

3️⃣ CODE-BARRES EAN-13 POIDS FIXE (MENU 2 sec → 3 → 6) :
   • 3.6.6 (FORMAT EAN 13) : choisir F.81 (valider *)
   • 3.6.7 (ETIQUETTE EAN) : taper 22CCCCCWWWWW (valider *, puis maintenir MENU 2 sec)

4️⃣ NOM DU SUPERMARCHÉ (EN-TÊTE) :
   • MENU 2 sec → 4 → 1 (Ligne 1 : ex. DREAM MARKET) → * (activer En-tête dans 6 → 1)

5️⃣ DEVISE SUR L'ÉTIQUETTE (DT → MRU) :
   • Sur Dibal 500 configurée usine Tunisie, le format fixe 15 imprime la devise pays (DT / DT/kg, 3 décimales).
   • MENU 2s → 7 → 1 → 5 gère les devises programmables / taux de change (symbole jusqu'à 7 car. + D1/D2).
   • Pour remplacer totalement DT par MRU sur l'étiquette :
     - Option A : Changer le Pays/Devise principale dans le Menu Technicien Dibal (code revendeur).
     - Option B (recommandée pour 12 balances) : Créer 1 format libre (F.21–F.60) avec texte "MRU" / "MRU/kg" via DFS/DLD une seule fois, le capturer dans Full·Tek (« 🎨 Configurer Balance »), puis l'appliquer sur toutes les balances sans DFS !

6️⃣ MULTI-BALANCES (1 magasin = 3, 4 ou 12 balances IP) :
   • Donner une IP unique à chaque balance (192.168.1.50, .51, .52, .53...)
   • Dans Full·Tek Market : « + Balance IP » pour chaque balance + choisir son Rayon → « ⚡ Tout Sync »

7️⃣ PARAMÈTRES FULL·TEK MARKET (Param. CAB) :
   • Préfixe = 22 · PLU = 5 · Long = 5 · [✓] Le CAB contient le poids → Enregistrer''';

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: FTColors.night,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: FTColors.ochre.withValues(alpha: 0.4)),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: FTColors.ochre.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.scale_rounded,
                color: FTColors.ochre,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Guide Technique Balances (Interne)',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    'Dibal 500 / D545F — 100% Sans DFS · Confidentiel Super-Admin',
                    style: TextStyle(fontSize: 11, color: FTColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 580,
          child: SingleChildScrollView(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: FTColors.night2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: const SelectableText(
                guideText,
                style: TextStyle(
                  fontSize: 12.2,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                  color: FTColors.ink2,
                ),
              ),
            ),
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(const ClipboardData(text: guideText));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('📋 Guide technique Dibal 500 copié !'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copier le guide'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: FTColors.ochre,
              foregroundColor: const Color(0xFF101916),
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Fermer',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentTab() {
    switch (_tabIndex) {
      case 0:
        return _buildCockpitTab();
      case 1:
        return _buildStoresTab();
      case 2:
        return _buildLicensesTab();
      case 3:
        return _buildFleetTab();
      case 4:
        return _buildAuditTab();
      case 5:
        return _buildNotificationsTab();
      default:
        return _buildCockpitTab();
    }
  }

  // ===========================================================================
  // TAB 1 : COCKPIT MRR
  // ===========================================================================
  Widget _buildCockpitTab() {
    final activeCnt = _stores.where((s) => s.status == StoreStatus.active).length;
    final trialCnt = _stores.where((s) => s.status == StoreStatus.trial).length;
    final warnCnt = _stores
        .where((s) => s.status == StoreStatus.warn || (s.status == StoreStatus.active && s.daysLeft <= 5))
        .length;
    final expCnt = _stores
        .where((s) => s.status == StoreStatus.expired || s.status == StoreStatus.locked)
        .length;
    final totalMrr = _stores
        .where((s) => s.status != StoreStatus.expired && s.status != StoreStatus.locked)
        .fold<int>(0, (sum, s) => sum + s.mrr);
    final urgentStores = _stores
        .where((s) => s.status == StoreStatus.warn || s.status == StoreStatus.expired)
        .toList();

    // Real payment method split from actual payments or active stores
    final payCounts = <String, int>{
      'Bankily': 0,
      'Masrivi': 0,
      'Sedad': 0,
      'Cash': 0,
    };
    if (_payments.isNotEmpty) {
      for (final p in _payments) {
        final key = payCounts.containsKey(p.method) ? p.method : 'Cash';
        payCounts[key] = (payCounts[key] ?? 0) + p.amount;
      }
    } else {
      for (final s in _stores) {
        for (final m in s.payMethods) {
          if (payCounts.containsKey(m)) {
            payCounts[m] = (payCounts[m] ?? 0) + 1;
          }
        }
      }
    }
    final payTotal = payCounts.values.fold<int>(0, (a, b) => a + b);
    int pctOf(String k) =>
        payTotal == 0 ? 0 : ((payCounts[k]! * 100) / payTotal).round();

    void goToStores(String filter) {
      setState(() {
        _filter = filter;
        _tabIndex = 1;
      });
    }

    final heroCard = GlassCard(
      borderColor: FTColors.ochre.withValues(alpha: 0.4),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1D3B47), Color(0xFF102128), Color(0xFF1A2D25)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  t('mrr_lbl'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: FTColors.ink2,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: _syncFromApi,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (_apiConnected ? FTColors.market : FTColors.warn)
                        .withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: (_apiConnected ? FTColors.market : FTColors.warn)
                          .withValues(alpha: 0.5),
                    ),
                  ),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      _apiConnected
                          ? '● Live API · ${_stores.length} client(s)'
                          : '● Sync…',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: _apiConnected ? FTColors.greenOk : FTColors.warn,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: totalMrr.toDouble()),
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            builder: (context, val, _) => Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 6,
              children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    formatMru(val.round()),
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    t('cur'),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: FTColors.ochre,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _kpiBox(activeCnt.toString(), t('st_active'), FTColors.greenOk,
                  onTap: () => goToStores('active')),
              const SizedBox(width: 8),
              _kpiBox(trialCnt.toString(), t('st_trial'), const Color(0xFF7DD3FC),
                  onTap: () => goToStores('trial')),
              const SizedBox(width: 8),
              _kpiBox(warnCnt.toString(), t('st_warn'), const Color(0xFFFCD34D),
                  onTap: () => goToStores('warn')),
              const SizedBox(width: 8),
              _kpiBox(expCnt.toString(), t('st_exp'), const Color(0xFFFCA5A5),
                  onTap: () => goToStores('expired')),
            ],
          ),
        ],
      ),
    );

    final chartCard = GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      t('chart_h'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      t('chart_sub'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: FTColors.muted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 112,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(_months.length, (i) {
                    final m = _months[i];
                    final maxVal = _months.fold<int>(1, (mx, e) => math.max(mx, e['v'] as int));
                    final ratio = (m['v'] as int) / maxVal;
                    final isSel = i == _selectedMonth;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedMonth = i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 350),
                                    curve: Curves.easeOutCubic,
                                    height: 82 * ratio,
                                    width: double.infinity,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: isSel
                                            ? [FTColors.greenOk, FTColors.market]
                                            : [
                                                FTColors.ochre,
                                                FTColors.ochre.withValues(alpha: 0.3),
                                              ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                m['m'] as String,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: isSel ? Colors.white : FTColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        '${_months[_selectedMonth]['m']} ${_months[_selectedMonth]['y']}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        '${formatMru(_months[_selectedMonth]['v'] as int)} ${t('cur')}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: FTColors.ochre,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 820) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: heroCard),
                  const SizedBox(width: 14),
                  Expanded(flex: 6, child: chartCard),
                ],
              );
            }
            return Column(
              children: [
                heroCard,
                const SizedBox(height: 14),
                chartCard,
              ],
            );
          },
        ),
        const SizedBox(height: 14),

        // Payment Split Card (100% live & clickable -> Licences)
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => _tabIndex = 2),
          child: GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        t('pay_split_h'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      payTotal > 0 ? 'Voir Licences →' : 'Aucun paiement encore',
                      style: const TextStyle(fontSize: 11.5, color: FTColors.ochre),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: SizedBox(
                    height: 10,
                    child: payTotal == 0
                        ? Container(color: Colors.white.withValues(alpha: 0.08))
                        : Row(
                            children: [
                              if (pctOf('Bankily') > 0)
                                Expanded(flex: pctOf('Bankily'), child: Container(color: FTColors.ochre)),
                              if (pctOf('Masrivi') > 0)
                                Expanded(flex: pctOf('Masrivi'), child: Container(color: FTColors.pharma)),
                              if (pctOf('Sedad') > 0)
                                Expanded(flex: pctOf('Sedad'), child: Container(color: FTColors.market)),
                              if (pctOf('Cash') > 0)
                                Expanded(flex: pctOf('Cash'), child: Container(color: Colors.blueGrey)),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _legendChip('Bankily', '${pctOf('Bankily')}%', FTColors.ochre),
                    _legendChip('Masrivi', '${pctOf('Masrivi')}%', FTColors.pharma),
                    _legendChip('Sedad', '${pctOf('Sedad')}%', FTColors.market),
                    _legendChip(t('cash_lbl'), '${pctOf('Cash')}%', Colors.blueGrey),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        if (_stores.isEmpty)
          GlassCard(
            borderColor: FTColors.ochre.withValues(alpha: 0.35),
            child: Row(
              children: [
                const Icon(Icons.storefront_rounded, color: FTColors.ochre, size: 32),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Nouveau serveur prêt !',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Créez votre premier établissement client pour activer le suivi en direct.',
                        style: TextStyle(fontSize: 12.5, color: FTColors.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _openCreateStoreModal,
                  style: FilledButton.styleFrom(
                    backgroundColor: FTColors.ochre,
                    foregroundColor: const Color(0xFF101916),
                  ),
                  icon: const Icon(Icons.add_business_rounded, size: 18),
                  label: const Text('Nouveau client', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          )
        else ...[
          // Urgent Expirations
          Text(
            '${t('urgent_h')} (${urgentStores.length})',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          if (urgentStores.isEmpty)
            ..._stores.take(5).map((s) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildStoreCard(s),
                ))
          else
            ...urgentStores.map((s) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildStoreCard(s),
                )),
        ],
      ],
    );
  }

  Widget _kpiBox(String val, String label, Color color, {VoidCallback? onTap}) {
    return Expanded(
      child: Material(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    val,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: FTColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _legendChip(String name, String pct, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(name, style: const TextStyle(fontSize: 12, color: FTColors.ink2)),
          const SizedBox(width: 6),
          Text(
            pct,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 2 : BOUTIQUES / TENANTS
  // ===========================================================================
  Widget _buildStoresTab() {
    final q = _searchQuery.trim().toLowerCase();
    final list = _stores.where((s) {
      final matchFilter = _filter == 'all' ||
          (_filter == 'active'
              ? s.status == StoreStatus.active
              : _filter == 'trial'
                  ? s.status == StoreStatus.trial
                  : _filter == 'expired'
                      ? (s.status == StoreStatus.expired ||
                          s.status == StoreStatus.locked)
                      : _filter == 'warn'
                          ? (s.status == StoreStatus.warn ||
                              s.status == StoreStatus.expired ||
                              (s.status == StoreStatus.active && s.daysLeft <= 5))
                          : s.module.name == _filter);
      final matchQuery = q.isEmpty ||
          s.name.toLowerCase().contains(q) ||
          s.city.toLowerCase().contains(q) ||
          s.phone.contains(q);
      return matchFilter && matchQuery;
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 820;
            final searchField = TextField(
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: t('search_ph'),
                prefixIcon: const Icon(Icons.search, color: FTColors.muted),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.05),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                ),
              ),
            );
            final filterRow = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _filterChip('all', t('flt_all')),
                  const SizedBox(width: 6),
                  _filterChip('resto', t('mod_resto')),
                  const SizedBox(width: 6),
                  _filterChip('market', t('mod_market')),
                  const SizedBox(width: 6),
                  _filterChip('pharma', t('mod_pharma')),
                  const SizedBox(width: 6),
                  _filterChip('commercial', t('flt_commercial')),
                  const SizedBox(width: 6),
                  _filterChip('warn', t('flt_due')),
                ],
              ),
            );
            if (isWide) {
              return Row(
                children: [
                  Expanded(child: searchField),
                  const SizedBox(width: 14),
                  filterRow,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                searchField,
                const SizedBox(height: 10),
                filterRow,
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        if (_stores.isNotEmpty) ...[
          _buildStoresCatalogBar(),
          const SizedBox(height: 14),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 1060
                ? 2
                : (constraints.maxWidth >= 820 ? 2 : 1);
            if (cols == 1) {
              return Column(
                children: list
                    .map((s) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _buildStoreCard(s, showLock: true),
                        ))
                    .toList(),
              );
            }
            final cardW = (constraints.maxWidth - 14 * (cols - 1)) / cols;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: list
                  .map((s) => SizedBox(
                        width: cardW,
                        child: _buildStoreCard(s, showLock: true),
                      ))
                  .toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _buildStoresCatalogBar() {
    final effectiveStoreId = _stores.any((s) => s.id == _selectedCatalogStoreId)
        ? _selectedCatalogStoreId
        : _stores.first.id;
    return GlassCard(
      key: const Key('stores_catalog_import_bar'),
      padding: const EdgeInsets.all(12),
      borderColor: FTColors.market.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.upload_file_rounded, color: FTColors.ochre, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t('cat_h'),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            initialValue: effectiveStoreId,
            isExpanded: true,
            dropdownColor: FTColors.night2,
            decoration: InputDecoration(
              labelText: t('cat_store_lbl'),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            items: _stores
                .map((s) => DropdownMenuItem(
                      value: s.id,
                      child: Text(
                        s.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ))
                .toList(),
            onChanged: _importingStoreCatalog
                ? null
                : (v) {
                    if (v != null) setState(() => _selectedCatalogStoreId = v);
                  },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const Key('stores_catalog_import_btn'),
                onPressed: _importingStoreCatalog
                    ? null
                    : () => _importCatalogFromStoresTab(sample: false),
                style: FilledButton.styleFrom(
                  backgroundColor: FTColors.ochre,
                  foregroundColor: const Color(0xFF101916),
                ),
                icon: const Icon(Icons.file_upload_outlined, size: 16),
                label: Text(
                  _importingStoreCatalog ? t('cat_importing') : t('cat_btn'),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('stores_catalog_sample_btn'),
                onPressed: _importingStoreCatalog
                    ? null
                    : () => _importCatalogFromStoresTab(sample: true),
                icon: const Icon(Icons.bolt, size: 16, color: FTColors.greenOk),
                label: Text(
                  t('cat_sample_btn'),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (_storesTabImportResult != null) ...[
            const SizedBox(height: 8),
            Text(
              '${_storesTabImportFilename ?? 'catalog'} · '
              '${t('cat_total')}: ${_storesTabImportResult!.totalRows}, '
              '${t('cat_created')}: ${_storesTabImportResult!.created}, '
              '${t('cat_updated')}: ${_storesTabImportResult!.updated}, '
              '${t('cat_cats')}: ${_storesTabImportResult!.categoriesCreated}',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: FTColors.greenOk,
              ),
            ),
          ],
          if (_storesTabImportError != null) ...[
            const SizedBox(height: 8),
            Text(
              _storesTabImportError!,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFFFCA5A5),
              ),
            ),
            ..._storesTabRowErrors.map(
              (err) => Text(
                t('cat_row_err')
                    .replaceAll('{row}', '${err.row}')
                    .replaceAll('{msg}', err.message),
                style: const TextStyle(fontSize: 11, color: Color(0xFFFECACA)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filterChip(String key, String label) {
    final selected = _filter == key;
    return ChoiceChip(
      key: ValueKey<String>('filter_chip_$key'),
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _filter = key),
      selectedColor: FTColors.ochre.withValues(alpha: 0.22),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: selected ? FTColors.ochre : FTColors.ink2,
      ),
    );
  }

  Widget _buildStoreCard(TenantStore s, {bool showLock = false}) {
    return Hero(
      tag: 'store-${s.id}',
      flightShuttleBuilder: (
        BuildContext flightContext,
        Animation<double> animation,
        HeroFlightDirection flightDirection,
        BuildContext fromHeroContext,
        BuildContext toHeroContext,
      ) {
        final Hero toHero = toHeroContext.widget as Hero;
        return Material(
          color: Colors.transparent,
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            child: toHero.child,
          ),
        );
      },
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey<String>('store_card_${s.id}'),
          borderRadius: BorderRadius.circular(20),
          onTap: () => _openStoreDetails(s),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xD9182D36), Color(0xF20E191E)],
              ),
            ),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 6,
                      height: 40,
                      decoration: BoxDecoration(
                        color: s.moduleColor,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s.moduleName} · ${s.city} · ${s.tills} ${t('tills')}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: FTColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _statusBadge(s),
                  ],
                ),
                const Divider(height: 18, color: Colors.white10),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          '${formatMru(s.mrr)} ${t('cur')}',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: FTColors.ochre,
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 4,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      TenantLiveObserverScreen(store: s),
                                ),
                              );
                            },
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              backgroundColor: const Color(0xFF10B981)
                                  .withValues(alpha: 0.14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                                side: BorderSide(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.visibility_rounded,
                                size: 15, color: Color(0xFF10B981)),
                            label: const Text(
                              'Observer Live',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF10B981),
                              ),
                            ),
                          ),
                          if (showLock)
                            TextButton.icon(
                              onPressed: () => _toggleLock(s),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              icon: Icon(
                                s.status == StoreStatus.locked
                                    ? Icons.lock_open
                                    : Icons.lock_outline,
                                size: 15,
                                color: s.status == StoreStatus.locked
                                    ? FTColors.greenOk
                                    : FTColors.danger,
                              ),
                              label: Text(
                                s.status == StoreStatus.locked
                                    ? t('btn_unlock')
                                    : t('btn_lock'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: s.status == StoreStatus.locked
                                      ? FTColors.greenOk
                                      : FTColors.danger,
                                ),
                              ),
                            ),
                          FilledButton.tonal(
                            onPressed: () => _extendStore(s),
                            style: FilledButton.styleFrom(
                              backgroundColor: FTColors.ochre,
                              foregroundColor: const Color(0xFF101916),
                              minimumSize: const Size(0, 36),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                            ),
                            child: Text(
                              t('btn_extend'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusBadge(TenantStore s) {
    Color bg;
    Color fg;
    String label;
    if (s.status == StoreStatus.locked) {
      bg = Colors.blueGrey.withValues(alpha: 0.25);
      fg = Colors.white70;
      label = t('b_lock');
    } else if (s.status == StoreStatus.expired || s.daysLeft <= 0) {
      bg = FTColors.danger.withValues(alpha: 0.2);
      fg = const Color(0xFFFCA5A5);
      label = t('b_exp');
    } else if (s.status == StoreStatus.trial) {
      bg = FTColors.pharma.withValues(alpha: 0.2);
      fg = const Color(0xFF7DD3FC);
      label = t('b_trial').replaceAll('{d}', s.daysLeft.toString());
    } else if (s.status == StoreStatus.warn || s.daysLeft <= 5) {
      bg = FTColors.warn.withValues(alpha: 0.2);
      fg = const Color(0xFFFCD34D);
      label = t('b_warn').replaceAll('{d}', s.daysLeft.toString());
    } else {
      bg = FTColors.market.withValues(alpha: 0.2);
      fg = FTColors.greenOk;
      label = t('b_active').replaceAll('{d}', s.daysLeft.toString());
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: fg.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg),
      ),
    );
  }

  // ===========================================================================
  // TAB 3 : LICENCES OFFLINE & PAIEMENTS BANKILY/MASRIVI
  // ===========================================================================
  Widget _buildLicensesTab() {
    final int? effectiveStoreId = _stores.isEmpty
        ? null
        : (_stores.any((s) => s.id == _selectedOfflineStoreId)
            ? _selectedOfflineStoreId
            : _stores.first.id);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        GlassCard(
          borderColor: FTColors.ochre.withValues(alpha: 0.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t('off_gen_h'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              Text(
                t('off_gen_s'),
                style: const TextStyle(fontSize: 12, color: FTColors.muted),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                initialValue: effectiveStoreId,
                isExpanded: true,
                dropdownColor: FTColors.night2,
                decoration: InputDecoration(
                  labelText: t('sel_store'),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                items: _stores
                    .map((s) => DropdownMenuItem(
                          value: s.id,
                          child: Text(
                            '${s.name} (${s.city})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedOfflineStoreId = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _selectedOfflineDays,
                dropdownColor: FTColors.night2,
                decoration: InputDecoration(
                  labelText: t('sel_dur'),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                items: const [
                  DropdownMenuItem(value: 30, child: Text('+30 jours (1 mois)')),
                  DropdownMenuItem(value: 90, child: Text('+90 jours (3 mois)')),
                  DropdownMenuItem(value: 365, child: Text('+365 jours (1 an)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _selectedOfflineDays = v);
                },
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  key: const Key('licenses_generate_btn'),
                  onPressed: (_stores.isEmpty || _generatingLicense)
                      ? null
                      : _generateOfflineCode,
                  icon: _generatingLicense
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.vpn_key),
                  label: Text(
                    _generatingLicense ? t('lic_generating') : t('btn_gen'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              if (_licenseError != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const Key('licenses_tab_error'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: FTColors.danger.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: FTColors.danger),
                  ),
                  child: Text(
                    _licenseError!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFFCA5A5),
                    ),
                  ),
                ),
              ],
              if (_generatedLicense != null) ...[
                const SizedBox(height: 14),
                OfflineLicenseResultCard(
                  license: _generatedLicense!,
                  tr: t,
                  onCopied: (label) => _toast('$label · ${t('copied_ok')}'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '${t('pending_pay_h')} (${_payments.length})',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        ..._payments.map((p) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GlassCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.storeName,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${p.method} · ${p.ref} · ${p.time}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: FTColors.muted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              '${formatMru(p.amount)} ${t('cur')}',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: FTColors.ochre,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: () => _approvePayment(p),
                      child: Text(
                        t('btn_val'),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  // ===========================================================================
  // TAB 4 : PARC & MONITORING VPS
  // ===========================================================================
  Widget _buildFleetTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      t('vps_h'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      '99.98% UP',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: FTColors.greenOk,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Row(
                children: [
                  Expanded(
                    child: GaugeRing(
                      percent: 0.28,
                      color: FTColors.market,
                      valueText: '28%',
                      label: 'CPU Hetzner',
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: GaugeRing(
                      percent: 0.48,
                      color: FTColors.pharma,
                      valueText: '48%',
                      label: 'RAM 4 GB',
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: GaugeRing(
                      percent: 0.92,
                      color: FTColors.ochre,
                      valueText: '14 ms',
                      label: 'PostgreSQL',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          t('fleet_h'),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        ..._stores.map((s) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GlassCard(
                child: Row(
                  children: [
                    Icon(
                      s.online ? Icons.cloud_done : Icons.wifi_off,
                      color: s.online ? FTColors.greenOk : FTColors.warn,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${s.city} · ${s.tills} ${t('tills')}${!s.online ? ' · ${s.pendingSync} tickets LAN' : ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: FTColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        _logAudit(
                          'Support Sécurisé · ${s.name}',
                          'Diagnostic distant ouvert (${s.city})',
                        );
                        _toast('Session support tracée pour ${s.name}');
                        final res = await ApiService.logSupport(s.id);
                        if (!mounted) return;
                        if (res.ok) {
                          await _syncFromApi();
                        } else if (res.statusCode != 401 &&
                            _apiConnected &&
                            res.error != null) {
                          _toastError(res.error!);
                        }
                      },
                      child: Text(
                        t('btn_support'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  // ===========================================================================
  // TAB 5 : JOURNAL D'AUDIT & PROFIL M. TAHA
  // ===========================================================================
  Widget _buildAuditTab() {
    final admin = widget.adminProfile;
    final displayTitle = (admin != null && admin.fullName.isNotEmpty)
        ? 'Super-Admin · ${admin.fullName}'
        : t('admin_h');
    final roleLabel = (admin != null && admin.role.isNotEmpty)
        ? admin.role.replaceAll('_', '-')
        : 'SUPER-ADMIN';
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        GlassCard(
          borderColor: FTColors.ochre.withValues(alpha: 0.4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      displayTitle,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: FTColors.ochre.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      roleLabel,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: FTColors.ochre,
                      ),
                    ),
                  ),
                ],
              ),
              if (admin != null &&
                  (admin.username.isNotEmpty || admin.email.isNotEmpty)) ...[
                const SizedBox(height: 8),
                if (admin.username.isNotEmpty)
                  _infoRow(t('auth_user_lbl'), admin.username),
                if (admin.email.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _infoRow('Email', admin.email),
                ],
              ],
              const SizedBox(height: 12),
              _infoRow(t('adm_tel'), '+222 42 74 42 42'),
              const SizedBox(height: 6),
              _infoRow(t('adm_bk'), 'FT-22242'),
              const SizedBox(height: 6),
              _infoRow(t('adm_ms'), 'MS-4274'),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('audit_logout_button'),
                  onPressed: widget.onLogout,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFCA5A5),
                    side: BorderSide(color: FTColors.danger.withValues(alpha: 0.6)),
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 17),
                  label: Text(
                    t('btn_logout'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '${t('audit_h')} (${_audits.length})',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        GlassCard(
          child: Column(
            children: _audits
                .map((a) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: FTColors.ochre.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.verified_outlined,
                              size: 18,
                              color: FTColors.ochre,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.title,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${a.subtitle} · ${a.time}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: FTColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ))
                .toList(),
          ),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String val) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, color: FTColors.ink2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 5,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                val,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // HERO STORE DETAILS SCREEN
  // ===========================================================================
  void _openStoreDetails(TenantStore store) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => StoreDetailScreen(
          store: store,
          lang: widget.lang,
          tr: t,
          onExtend: () {
            _extendStore(store);
            setState(() {});
          },
          onToggleLock: () {
            _toggleLock(store);
            setState(() {});
          },
          onChanged: () async {
            setState(() {});
            final res = await ApiService.updateTenant(store);
            if (!mounted) return;
            if (res.ok) {
              await _syncFromApi();
            } else if (res.statusCode != 401 &&
                _apiConnected &&
                res.error != null) {
              _toastError(res.error!);
            }
          },
          onLicenseGenerated: _syncFromApi,
          onCatalogImported: _syncFromApi,
        ),
      ),
    );
  }

  // ===========================================================================
  // ASSISTANT PROFESSIONNEL : NOUVEAU CLIENT / BOUTIQUE (3 ÉTAPES)
  // ===========================================================================
  Future<void> _openCreateStoreModal() async {
    final created = await Navigator.of(context).push<TenantStore>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => NewStoreWizard(lang: widget.lang),
      ),
    );
    if (created == null || !mounted) return;
    final res = await ApiService.createTenant(created);
    if (!mounted) return;
    if (res.ok) {
      await _syncFromApi();
    } else if (res.statusCode == 401) {
      return;
    } else {
      if (_apiConnected && res.error != null) {
        _toastError(res.error!);
        return;
      }
      setState(() => _stores.insert(0, created));
      final payNote = created.initialPayMethod.isNotEmpty
          ? ' · ${created.initialPayMethod}${created.initialPayRef.isNotEmpty ? ' (${created.initialPayRef})' : ''}'
          : '';
      _logAudit(
        'Nouveau client · ${created.name}',
        '${created.moduleName} · ${created.tenantId} · ${created.tills} caisses$payNote',
      );
    }
    _toast('${created.name} activé (${created.tenantId})');
  }

  // ===========================================================================
  // TAB 6 : NOTIFICATIONS PUSH (PROPRIÉTAIRES CAISSE & BACK-OFFICE)
  // ===========================================================================
  Widget _buildNotificationsTab() {
    final presets = <Map<String, String>>[
      {
        'label': '🚀 Mise à jour bientôt',
        'severity': 'info',
        'category': 'update',
        'title': '🚀 Mise à jour Full·Tek prévue bientôt',
        'message':
            'Une nouvelle mise à jour de Full·Tek Resto sera déployée très prochainement avec des améliorations de performance et de nouvelles fonctionnalités. Aucune coupure prévue.',
      },
      {
        'label': '⏰ Fin de forfait (J-3)',
        'severity': 'warning',
        'category': 'billing',
        'title': '⏰ Rappel : Fin de forfait dans 3 jours',
        'message':
            'Votre abonnement Full·Tek arrive à échéance dans 3 jours. Merci de procéder au renouvellement (Bankily / Masrivi / Espèces) afin d’éviter toute interruption de service.',
      },
      {
        'label': '🚨 Dernier jour de forfait !',
        'severity': 'urgent',
        'category': 'billing',
        'title': '🚨 URGENT : Dernier jour de votre forfait',
        'message':
            'Attention : aujourd’hui est le dernier jour de votre forfait Full·Tek Resto. Veuillez contacter l’administration dès aujourd’hui pour renouveler votre licence.',
      },
      {
        'label': '🛠️ Maintenance planifiée',
        'severity': 'warning',
        'category': 'maintenance',
        'title': '🛠️ Maintenance Cloud planifiée cette nuit',
        'message':
            'Une courte maintenance serveur aura lieu entre 03h00 et 03h15. Votre caisse continue de fonctionner normalement en mode hors-ligne.',
      },
      {
        'label': '🎉 Nouveautés disponibles',
        'severity': 'success',
        'category': 'promo',
        'title': '🎉 Nouvelles fonctionnalités ERP disponibles !',
        'message':
            'Découvrez les nouveaux modules dans votre Back-Office : Trésorerie Multi-Comptes (580), Paie/Avances/Prêts (421) et Relais LAN sans Internet. Faites Ctrl+Shift+R pour profiter de la mise à jour.',
      },
    ];

    Color sevColor(String sev) {
      switch (sev) {
        case 'urgent':
          return FTColors.danger;
        case 'warning':
          return FTColors.ochre;
        case 'success':
          return FTColors.greenOk;
        default:
          return const Color(0xFF38BDF8);
      }
    }

    String sevLabel(String sev) {
      switch (sev) {
        case 'urgent':
          return '🚨 URGENT';
        case 'warning':
          return '⚠️ ATTENTION';
        case 'success':
          return '✅ SUCCÈS';
        default:
          return 'ℹ️ INFO';
      }
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // Composer card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: FTColors.night2,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: FTColors.night3),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: FTColors.ochre.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.notifications_active_rounded,
                      color: FTColors.ochre,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Envoyer une Notification Push (Caisse & Back-Office)',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'Diffusez un message personnalisé ou une alerte rapide directement sur la caisse et le Back-Office du propriétaire.',
                          style: TextStyle(
                            fontSize: 12,
                            color: FTColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                '⚡ Suggestions rapides (1 clic) :',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: FTColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: presets.map((pr) {
                  return ActionChip(
                    label: Text(
                      pr['label']!,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: () {
                      setState(() {
                        _notifTitleCtrl.text = pr['title']!;
                        _notifMsgCtrl.text = pr['message']!;
                        _notifSeverity = pr['severity']!;
                        _notifCategory = pr['category']!;
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 300,
                    child: DropdownButtonFormField<int?>(
                      initialValue: _notifTargetStoreId,
                      decoration: const InputDecoration(
                        labelText: 'Destinataire',
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('🌐 Tous les restaurants (Diffusion globale)'),
                        ),
                        ..._stores.map(
                          (s) => DropdownMenuItem<int?>(
                            value: s.id,
                            child: Text(
                              '🏪 ${s.name} (${s.tenantId})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _notifTargetStoreId = v),
                    ),
                  ),
                  SizedBox(
                    width: 210,
                    child: DropdownButtonFormField<String>(
                      initialValue: _notifSeverity,
                      decoration: const InputDecoration(
                        labelText: 'Niveau / Priorité',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'info', child: Text('ℹ️ Information')),
                        DropdownMenuItem(value: 'warning', child: Text('⚠️ Attention (Bannière)')),
                        DropdownMenuItem(value: 'urgent', child: Text('🚨 Urgent (Bannière rouge)')),
                        DropdownMenuItem(value: 'success', child: Text('✅ Succès / Nouveauté')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _notifSeverity = v);
                      },
                    ),
                  ),
                  SizedBox(
                    width: 230,
                    child: DropdownButtonFormField<String>(
                      initialValue: _notifAudience,
                      decoration: const InputDecoration(
                        labelText: 'Visible par',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'owner',
                          child: Text('👑 Propriétaire / Gérant uniquement'),
                        ),
                        DropdownMenuItem(
                          value: 'all',
                          child: Text('👥 Toute l’équipe caisse'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _notifAudience = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notifTitleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Titre de la notification *',
                  hintText: 'Ex: 🚀 Mise à jour bientôt · ou 🚨 Dernier jour de forfait',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notifMsgCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Message détaillé *',
                  hintText: 'Écrivez votre message personnalisé pour le propriétaire…',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: _loadingNotifications ? null : _loadNotifications,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Actualiser'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: FTColors.ochre,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: _sendingNotification
                        ? null
                        : () async {
                            final title = _notifTitleCtrl.text.trim();
                            final msg = _notifMsgCtrl.text.trim();
                            if (title.isEmpty || msg.isEmpty) {
                              _toastError('Saisissez un titre et un message.');
                              return;
                            }
                            setState(() => _sendingNotification = true);
                            final res = await ApiService.pushNotification(
                              tenantId: _notifTargetStoreId,
                              title: title,
                              message: msg,
                              severity: _notifSeverity,
                              category: _notifCategory,
                              targetAudience: _notifAudience,
                            );
                            if (!mounted) return;
                            setState(() => _sendingNotification = false);
                            if (res.ok) {
                              _notifTitleCtrl.clear();
                              _notifMsgCtrl.clear();
                              _toast('✅ Notification envoyée aux caisses & Back-Office !');
                              await _loadNotifications();
                            } else {
                              _toastError(
                                res.error ?? 'Erreur envoi notification',
                              );
                            }
                          },
                    icon: _sendingNotification
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded, size: 17),
                    label: const Text(
                      'Envoyer la Notification',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '📋 Historique des Notifications envoyées (${_notifications.length})',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 10),
        if (_loadingNotifications && _notifications.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_notifications.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: FTColors.night2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: FTColors.night3),
            ),
            child: const Text(
              'Aucune notification envoyée pour le moment. Utilisez les suggestions rapides ci-dessus pour envoyer votre premier message.',
              style: TextStyle(color: FTColors.muted),
            ),
          )
        else
          ..._notifications.map((n) {
            final sev = '${n['severity'] ?? 'info'}';
            final c = sevColor(sev);
            final id = (n['id'] as num?)?.toInt() ?? 0;
            final readCount = (n['readCount'] as num?)?.toInt() ?? 0;
            final targetName = '${n['tenantName'] ?? 'Tous les restaurants'}';
            final audience = '${n['targetAudience'] ?? 'owner'}' == 'all'
                ? 'Toute l’équipe'
                : 'Propriétaire / Gérant';
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: FTColors.night2,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.withValues(alpha: 0.45)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: c.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                sevLabel(sev),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: c,
                                ),
                              ),
                            ),
                            Text(
                              '🎯 $targetName · $audience',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: FTColors.muted,
                              ),
                            ),
                            Text(
                              '👁️ Lu par $readCount',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: FTColors.greenOk,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${n['title'] ?? ''}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${n['message'] ?? ''}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: FTColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Supprimer',
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: FTColors.danger,
                    ),
                    onPressed: () async {
                      final res = await ApiService.deleteNotification(id);
                      if (!mounted) return;
                      if (res.ok) {
                        _toast('🗑️ Notification supprimée.');
                        await _loadNotifications();
                      }
                    },
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

class _OrbitRingPainter extends CustomPainter {
  final double angle;

  _OrbitRingPainter({required this.angle});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(1), const Radius.circular(36));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..shader = SweepGradient(
        transform: GradientRotation(angle),
        colors: [
          Colors.transparent,
          FTColors.ochre.withValues(alpha: 0.3),
          FTColors.ochre,
          Colors.transparent,
        ],
        stops: const [0.0, 0.45, 0.72, 1.0],
      ).createShader(rect);

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _OrbitRingPainter oldDelegate) =>
      oldDelegate.angle != angle;
}
