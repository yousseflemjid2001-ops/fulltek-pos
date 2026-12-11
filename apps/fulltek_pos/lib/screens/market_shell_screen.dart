import 'package:flutter/material.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/fulltek_logo.dart';
import 'back_office_view.dart';
import 'market_catalog_view.dart';

/// Dedicated Full·Tek Market Workspace Shell for `market.full-tek.com`.
/// 100% isolated from Full·Tek Resto (no tables, no kitchen KDS, no restaurant dishes).
class MarketShellScreen extends StatefulWidget {
  final PosStore store;
  const MarketShellScreen({super.key, required this.store});

  @override
  State<MarketShellScreen> createState() => _MarketShellScreenState();
}

class _MarketShellScreenState extends State<MarketShellScreen> {
  /// catalog | backoffice
  String _section = 'catalog';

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
          // Top Market Bar (Emerald Retail identity, 0 Resto elements)
          Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: const BoxDecoration(
              color: Color(0xFF0A1628),
              border: Border(
                bottom: BorderSide(color: Color(0xFF10B981), width: 2),
              ),
            ),
            child: Row(
              children: [
                const FullTekLogo(
                  size: 30,
                  variant: 'Market',
                  forceDarkBackground: true,
                  animate: false,
                ),
                const SizedBox(width: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    store.tenantName.isEmpty
                        ? 'Full·Tek Market'
                        : store.tenantName,
                    style: const TextStyle(
                      color: Color(0xFF6EE7B7),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                _navPill(
                  active: _section == 'catalog',
                  icon: Icons.storefront_rounded,
                  label: isAr
                      ? 'الأقسام والمنتجات (MDM)'
                      : 'Rayons & Articles Pro',
                  onTap: () => setState(() => _section = 'catalog'),
                ),
                const SizedBox(width: 8),
                _navPill(
                  active: _section == 'backoffice',
                  icon: Icons.account_balance_rounded,
                  label: isAr
                      ? 'الإدارة والمخزون والمحاسبة'
                      : 'Back-Office ERP Market',
                  onTap: () => setState(() => _section = 'backoffice'),
                ),
                const Spacer(),
                // Language quick toggle FR | عربي | EN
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
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.22)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                  ),
                  icon: const Icon(Icons.logout_rounded, size: 16),
                  label: Text(
                    isAr ? 'خروج' : 'Déconnexion',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () => store.logoutAccount(),
                ),
              ],
            ),
          ),
          // Active Market Body
          Expanded(
            child: _section == 'catalog'
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: MarketCatalogView(store: store),
                  )
                : BackOfficeScreen(store: store),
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
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF10B981)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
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
                size: 16, color: active ? Colors.white : Colors.white70),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : Colors.white70,
                fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                fontSize: 12.5,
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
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
