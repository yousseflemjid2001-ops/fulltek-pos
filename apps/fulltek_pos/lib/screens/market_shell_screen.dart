import 'package:flutter/material.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/fulltek_logo.dart';
import 'back_office_view.dart';
import 'closing_z_view.dart';
import 'market_catalog_view.dart';
import 'market_operations_view.dart';
import 'market_pos_view.dart';

/// Dedicated Full·Tek Market Workspace Shell for `market.full-tek.com`.
/// 100% isolated from Full·Tek Resto (no tables, no kitchen KDS, no restaurant dishes).
class MarketShellScreen extends StatefulWidget {
  final PosStore store;
  const MarketShellScreen({super.key, required this.store});

  @override
  State<MarketShellScreen> createState() => _MarketShellScreenState();
}

class _MarketShellScreenState extends State<MarketShellScreen> {
  /// pos | catalog | closing | backoffice
  String _section = 'pos';

  @override
  void initState() {
    super.initState();
    widget.store.market.bindTenant(widget.store.tenantCode);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final isAr = store.lang == 'ar';

    return Scaffold(
      backgroundColor: p.bg,
      body: Column(
        children: [
          // Top Market Bar (Emerald Retail identity, compact so nothing clips)
          Container(
            height: 58,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              color: Color(0xFF0A1628),
              border: Border(
                bottom: BorderSide(color: Color(0xFF10B981), width: 2),
              ),
            ),
            child: Row(
              children: [
                const FullTekLogo(
                  size: 28,
                  variant: 'Market',
                  forceDarkBackground: true,
                  animate: false,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _navPill(
                          active: _section == 'pos',
                          icon: Icons.point_of_sale_rounded,
                          label: isAr ? 'الصندوق (POS)' : 'Caisse Market',
                          onTap: () => setState(() => _section = 'pos'),
                        ),
                        const SizedBox(width: 6),
                        _navPill(
                          active: _section == 'catalog',
                          icon: Icons.storefront_rounded,
                          label: isAr
                              ? 'الأقسام والمنتجات'
                              : 'Rayons & Articles',
                          onTap: () => setState(() => _section = 'catalog'),
                        ),
                        const SizedBox(width: 6),
                        _navPill(
                          active: _section == 'ops',
                          icon: Icons.local_shipping_rounded,
                          label: isAr
                              ? 'الاستلام، الصلاحية والإحصاء'
                              : 'Réceptions, DLC & Stats',
                          onTap: () => setState(() => _section = 'ops'),
                        ),
                        const SizedBox(width: 6),
                        _navPill(
                          active: _section == 'closing',
                          icon: Icons.receipt_long_rounded,
                          label: isAr ? 'إغلاق X / Z' : 'Clôture X / Z',
                          onTap: () => setState(() => _section = 'closing'),
                        ),
                        const SizedBox(width: 6),
                        _navPill(
                          active: _section == 'backoffice',
                          icon: Icons.account_balance_rounded,
                          label: isAr ? 'الإدارة ERP' : 'Back-Office ERP',
                          onTap: () => setState(() => _section = 'backoffice'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Compact Language Toggle FR | عربي | EN
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.14)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _langBtn('FR', 'fr'),
                      _langBtn('عربي', 'ar'),
                      _langBtn('EN', 'en'),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: isAr ? 'تسجيل الخروج' : 'Déconnexion',
                  style: IconButton.styleFrom(
                    foregroundColor: Colors.white70,
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  onPressed: () => store.logoutAccount(),
                ),
              ],
            ),
          ),
          // Active Market Body
          Expanded(
            child: switch (_section) {
              'pos' => MarketPosView(store: store),
              'catalog' => Padding(
                  padding: const EdgeInsets.all(14),
                  child: MarketCatalogView(store: store),
                ),
              'ops' => Padding(
                  padding: const EdgeInsets.all(14),
                  child: MarketOperationsView(store: store),
                ),
              'closing' => ClosingZView(store: store),
              _ => BackOfficeScreen(store: store),
            },
          ),
        ],
      ),
    );
  }

  Widget _navPill({
    required bool active,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF10B981)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active
                ? const Color(0xFF34D399)
                : Colors.white.withValues(alpha: 0.14),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 15, color: active ? Colors.white : Colors.white70),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : Colors.white70,
                fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _langBtn(String label, String code) {
    final active = widget.store.lang == code;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => widget.store.setLanguage(code),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF10B981) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : Colors.white70,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
