import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../services/fullscreen_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/fulltek_logo.dart';
import '../widgets/touch_keyboard.dart';
import 'back_office_view.dart';
import 'closing_z_view.dart';
import 'market_catalog_view.dart';
import 'market_kiosk_view.dart';
import 'market_operations_view.dart';
import 'market_pos_view.dart';
import 'market_price_checker_view.dart';
import 'menu_stock_view.dart';

/// Dedicated Full·Tek Market Workspace Shell for `market.full-tek.com`.
/// 100% isolated from Full·Tek Resto, with a unified "Fonctions" menu modal just like Resto!
class MarketShellScreen extends StatefulWidget {
  final PosStore store;
  const MarketShellScreen({super.key, required this.store});

  @override
  State<MarketShellScreen> createState() => _MarketShellScreenState();
}

class _MarketShellScreenState extends State<MarketShellScreen> {
  /// pos | catalog | ops | closing | backoffice
  String _section = 'pos';
  int _opsTabIndex = 0;
  String? _backOfficeInitialSectionId;
  bool _isFullscreen = isFullscreenActive();

  @override
  void initState() {
    super.initState();
    widget.store.market.bindTenant(widget.store.tenantCode);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.store.market.hasConfirmedTerminalThisSession) {
        _openTerminalSelectorDialog(isInitialPrompt: true);
      }
    });
  }

  Future<void> _openTerminalSelectorDialog({bool isInitialPrompt = false}) async {
    final p = FullTekThemes.paletteOf(context);
    final mkt = widget.store.market;
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final locCtrl = TextEditingController();
    bool showAddForm = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !isInitialPrompt,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final terms = mkt.activeTerminals;
          final currentId = mkt.activeTerminal.id;
          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                const Icon(Icons.desktop_windows_rounded,
                    color: Color(0xFF0EA5E9)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Sélection du Terminal de Caisse',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        'Choisissez le poste sur lequel vous travaillez (C1, C2, C3…)',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => setDlg(() => showAddForm = !showAddForm),
                  icon: Icon(
                    showAddForm ? Icons.close_rounded : Icons.add_rounded,
                    size: 16,
                  ),
                  label: Text(showAddForm ? 'Fermer' : '+ Poste'),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showAddForm) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: const Color(0xFF0EA5E9)
                                  .withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Nouveau Terminal de Caisse',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 12.5),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                SizedBox(
                                  width: 90,
                                  child: TextField(
                                    controller: codeCtrl,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      labelText: 'Code',
                                      hintText: 'C${terms.length + 1}',
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: nameCtrl,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      labelText: 'Nom du poste',
                                      hintText: 'Ex: Caisse ${terms.length + 1}',
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: locCtrl,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      labelText: 'Emplacement',
                                      hintText: 'Ex: Sortie, Étage...',
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.icon(
                                onPressed: () {
                                  final nextNum = mkt.terminals.length + 1;
                                  final code = codeCtrl.text.trim().isEmpty
                                      ? 'C$nextNum'
                                      : codeCtrl.text.trim().toUpperCase();
                                  final name = nameCtrl.text.trim().isEmpty
                                      ? 'Caisse $nextNum'
                                      : nameCtrl.text.trim();
                                  final loc = locCtrl.text.trim().isEmpty
                                      ? 'Magasin'
                                      : locCtrl.text.trim();
                                  final newId =
                                      'term-${code.toLowerCase()}-${DateTime.now().millisecondsSinceEpoch}';
                                  mkt.upsertTerminal(MarketTerminal(
                                    id: newId,
                                    code: code,
                                    name: name,
                                    location: loc,
                                  ));
                                  codeCtrl.clear();
                                  nameCtrl.clear();
                                  locCtrl.clear();
                                  setDlg(() => showAddForm = false);
                                },
                                icon: const Icon(Icons.save_rounded, size: 16),
                                label: const Text('Ajouter ce terminal'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    ...terms.map((t) {
                      final isSelected = t.id == currentId;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFF0EA5E9).withValues(alpha: 0.14)
                              : p.surfaceAlt.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? const Color(0xFF0EA5E9)
                                : p.border,
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: ListTile(
                          onTap: () {
                            mkt.selectActiveTerminal(t.id, markConfirmed: true);
                            widget.store.logAuditEvent(
                              action: 'CONNEXION TERMINAL',
                              comment: 'Poste actif : ${t.code} · ${t.name}',
                            );
                            Navigator.of(ctx).pop();
                            if (mounted) setState(() {});
                          },
                          leading: Container(
                            width: 48,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF0EA5E9)
                                  : p.primary.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              t.code,
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                color: isSelected ? Colors.white : p.primary,
                              ),
                            ),
                          ),
                          title: Text(
                            t.name,
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                              color: p.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            '${t.location} · Prochain ticket : #${t.code}-${t.nextTicketSeq}',
                            style:
                                TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isSelected)
                                const Icon(Icons.check_circle_rounded,
                                    color: Color(0xFF10B981), size: 22),
                              if (terms.length > 1 && !isSelected)
                                IconButton(
                                  tooltip: 'Supprimer ce poste',
                                  icon: Icon(Icons.delete_outline_rounded,
                                      size: 18, color: p.textMuted),
                                  onPressed: () {
                                    mkt.deleteTerminal(t.id);
                                    setDlg(() {});
                                  },
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
            actions: [
              FilledButton.icon(
                onPressed: () {
                  mkt.selectActiveTerminal(mkt.activeTerminal.id,
                      markConfirmed: true);
                  Navigator.of(ctx).pop();
                  if (mounted) setState(() {});
                },
                icon: const Icon(Icons.check_rounded, size: 17),
                label: Text(
                    'Continuer sur ${mkt.activeTerminal.code} (${mkt.activeTerminal.name})'),
              ),
            ],
          );
        },
      ),
    );
    codeCtrl.dispose();
    nameCtrl.dispose();
    locCtrl.dispose();
  }

  String _sectionTitle(bool isAr) {
    if (_section == 'pos') return isAr ? 'الصندوق (POS)' : 'Caisse Market';
    if (_section == 'catalog') {
      return isAr ? 'الأقسام والمنتجات' : 'Rayons & Articles Pro';
    }
    if (_section == 'closing') return isAr ? 'إغلاق X / Z' : 'Clôture X / Z';
    if (_section == 'kiosk') {
      return isAr ? 'الخدمة الذاتية (بورن)' : 'Borne Client (Scan & Go)';
    }
    if (_section == 'pricechecker') {
      return isAr ? 'عارض الأسعار' : 'Afficheur Identificateur des Prix';
    }
    if (_section == 'backoffice') return isAr ? 'الإدارة ERP' : 'Back-Office ERP';
    return switch (_opsTabIndex) {
      0 => 'Réceptions & Achats (BR)',
      1 => 'Alertes Lots & DLC (FEFO)',
      2 => 'Ventes, Marges & Carte Stock',
      3 => 'Étiquettes & Balances PLU',
      4 => 'Promotions & Inventaire',
      _ => 'Import/Export & Réassort',
    };
  }

  void _navigateTo(String section, {int opsTab = 0, String? boSectionId}) {
    setState(() {
      _section = section;
      _opsTabIndex = opsTab;
      _backOfficeInitialSectionId = boSectionId;
    });
  }

  Future<void> _openFunctionsMenu() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final isAr = store.lang == 'ar';
    final mkt = store.market;
    final dlcAlerts = mkt.expiredLotsCount + mkt.expiringSoonLotsCount;

    final tiles = <({
      IconData icon,
      Color color,
      String title,
      String subtitle,
      bool active,
      int badge,
      VoidCallback onTap,
    })>[
      (
        icon: Icons.point_of_sale_rounded,
        color: const Color(0xFF10B981),
        title: isAr ? 'الصندوق (POS)' : 'Caisse Market',
        subtitle: 'Scanner EAN-13, Balances, Attente & Rappel',
        active: _section == 'pos',
        badge: 0,
        onTap: () => _navigateTo('pos'),
      ),
      (
        icon: Icons.tablet_mac_rounded,
        color: const Color(0xFF06B6D4),
        title: isAr ? 'الخدمة الذاتية (Borne)' : 'Borne Client (Scan & Go)',
        subtitle: 'Self-Scan rush / Ramadan → Ticket BRN vers Caisse',
        active: _section == 'kiosk',
        badge: mkt.kioskTickets.length,
        onTap: () => _navigateTo('kiosk'),
      ),
      (
        icon: Icons.price_check_rounded,
        color: const Color(0xFF10B981),
        title: isAr ? 'عارض الأسعار' : 'Afficheur / Identificateur Prix',
        subtitle: 'Vérificateur prix rayon FR/AR, Packs & Promos',
        active: _section == 'pricechecker',
        badge: 0,
        onTap: () => _navigateTo('pricechecker'),
      ),
      (
        icon: Icons.storefront_rounded,
        color: const Color(0xFF0EA5E9),
        title: isAr ? 'الأقسام والمنتجات' : 'Rayons & Articles Pro',
        subtitle: 'Taxonomie 3 niv., Marques, Packs/Cartons, DLC',
        active: _section == 'catalog',
        badge: 0,
        onTap: () => _navigateTo('catalog'),
      ),
      (
        icon: Icons.local_shipping_rounded,
        color: const Color(0xFF059669),
        title: 'Réceptions & Achats (BR)',
        subtitle: 'Bons de Réception, PMP Auto, Fournisseurs 401',
        active: _section == 'ops' && _opsTabIndex == 0,
        badge: 0,
        onTap: () => _navigateTo('ops', opsTab: 0),
      ),
      (
        icon: Icons.event_available_rounded,
        color: dlcAlerts > 0 ? const Color(0xFFDC2626) : const Color(0xFFF59E0B),
        title: 'Alertes Lots & DLC (FEFO)',
        subtitle: 'Produits expirés, alertes DLC & rotation FEFO',
        active: _section == 'ops' && _opsTabIndex == 1,
        badge: dlcAlerts,
        onTap: () => _navigateTo('ops', opsTab: 1),
      ),
      (
        icon: Icons.bar_chart_rounded,
        color: const Color(0xFF6366F1),
        title: 'Ventes, Marges & Carte Stock',
        subtitle: 'Top Ventes, Marge PMP, CA Rayon & Mouvements',
        active: _section == 'ops' && _opsTabIndex == 2,
        badge: 0,
        onTap: () => _navigateTo('ops', opsTab: 2),
      ),
      (
        icon: Icons.qr_code_2_rounded,
        color: const Color(0xFF0284C7),
        title: 'Étiquettes & Balances PLU',
        subtitle: 'Gondoles A4/58×40 EAN-13, Dibal/Rongta/Aclas',
        active: _section == 'ops' && _opsTabIndex == 3,
        badge: 0,
        onTap: () => _navigateTo('ops', opsTab: 3),
      ),
      (
        icon: Icons.campaign_rounded,
        color: const Color(0xFFEC4899),
        title: 'Promotions & Inventaire',
        subtitle: 'Offres 2+1 / -X% Auto, Inventaire Scan & Casse',
        active: _section == 'ops' && _opsTabIndex == 4,
        badge: 0,
        onTap: () => _navigateTo('ops', opsTab: 4),
      ),
      (
        icon: Icons.sync_alt_rounded,
        color: const Color(0xFFD97706),
        title: 'Import/Export & Réassort',
        subtitle: 'Catalogue Excel CSV & Commandes Auto Min/Max',
        active: _section == 'ops' && _opsTabIndex == 5,
        badge: mkt.lowStockArticlesCount,
        onTap: () => _navigateTo('ops', opsTab: 5),
      ),
      (
        icon: Icons.receipt_long_rounded,
        color: const Color(0xFF14B8A6),
        title: isAr ? 'إغلاق X / Z' : 'Clôture Z & Sync',
        subtitle: 'Comptage caisse, rapport X/Z & synchronisation',
        active: _section == 'closing',
        badge: 0,
        onTap: () => _navigateTo('closing'),
      ),
      (
        icon: Icons.account_balance_rounded,
        color: const Color(0xFF7C3AED),
        title: isAr ? 'الإدارة ERP' : 'Back-Office ERP',
        subtitle: 'Achats, Factures, Comptabilité, Profils & Droits',
        active: _section == 'backoffice',
        badge: 0,
        onTap: () => _navigateTo('backoffice'),
      ),
      (
        icon: Icons.delete_forever_rounded,
        color: const Color(0xFFDC2626),
        title: isAr ? 'تصفير وتنظيف قاعدة البيانات' : 'Purge & Mise à zéro',
        subtitle: 'Purge totale ou avec options (conserver articles/clients)',
        active: false,
        badge: 0,
        onTap: () => showPurgeDatabaseDialog(context, store),
      ),
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880, maxHeight: 620),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Row(
                  children: [
                    Icon(Icons.apps_rounded, color: p.primary, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Full·Tek Market — Fonctions & Modules',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            '${store.tenantName.isNotEmpty ? store.tenantName : 'Supermarché'} · Accès direct à tous les modules Market',
                            style: TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(Icons.close_rounded, color: p.textMuted),
                    ),
                  ],
                ),
                const Divider(height: 18),
                // 3-Column Pro Grid (exact Resto Fonctions style)
                Expanded(
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 285,
                      mainAxisExtent: 82,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemCount: tiles.length,
                    itemBuilder: (_, i) {
                      final t = tiles[i];
                      return Material(
                        color: t.active
                            ? t.color.withValues(alpha: 0.14)
                            : p.surfaceAlt,
                        borderRadius: BorderRadius.circular(13),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(13),
                          onTap: () {
                            Navigator.of(ctx).pop();
                            t.onTap();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: t.active
                                    ? t.color
                                    : p.border,
                                width: t.active ? 1.8 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: t.color.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(t.icon, color: t.color, size: 22),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              t.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w900,
                                                fontSize: 12.5,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                          ),
                                          if (t.badge > 0)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 1),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFDC2626),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                '${t.badge}',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        t.subtitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: p.textMuted,
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const Divider(height: 16),
                // Footer (Languages + Logout)
                Row(
                  children: [
                    _langBtn(p, 'FR', 'fr', closeCtx: ctx),
                    const SizedBox(width: 4),
                    _langBtn(p, 'عربي', 'ar', closeCtx: ctx),
                    const SizedBox(width: 4),
                    _langBtn(p, 'EN', 'en', closeCtx: ctx),
                    const Spacer(),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.danger,
                        side: BorderSide(color: p.danger.withValues(alpha: 0.45)),
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        store.logoutAccount();
                      },
                      icon: const Icon(Icons.logout_rounded, size: 17),
                      label: Text(isAr ? 'تسجيل الخروج' : 'Déconnexion'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final isAr = store.lang == 'ar';
    final alerts = store.market.expiredLotsCount +
        store.market.expiringSoonLotsCount;

    return Scaffold(
      backgroundColor: p.bg,
      body: Column(
        children: [
          // Clean Top Market Bar: Logo + Caisse Quick Home + Unified "Fonctions" Button (like Resto) + Thèmes
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: p.headerBg,
              border: Border(
                bottom: BorderSide(color: p.primary, width: 2),
              ),
            ),
            child: Row(
              children: [
                FullTekLogo(
                  size: 28,
                  variant: 'Market',
                  forceDarkBackground:
                      ThemeData.estimateBrightnessForColor(p.headerBg) ==
                          Brightness.dark,
                  animate: false,
                ),
                const SizedBox(width: 12),
                // Direct Home Button: Caisse Market
                _navPill(
                  active: _section == 'pos',
                  icon: Icons.point_of_sale_rounded,
                  label: isAr ? 'الصندوق (POS)' : 'Caisse Market',
                  onTap: () => _navigateTo('pos'),
                ),
                if (_section != 'pos') ...[
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded,
                      size: 18, color: p.textMuted),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      _sectionTitle(isAr),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                // Unified "Fonctions" Button (all Market modules in 1 clean grid modal, just like Resto!)
                FilledButton.icon(
                  key: const Key('market_functions_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.primary,
                    foregroundColor: p.onPrimary,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _openFunctionsMenu,
                  icon: const Icon(Icons.apps_rounded, size: 18),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isAr ? 'الوظائف' : 'Fonctions',
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 12.5),
                      ),
                      if (alerts > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '$alerts',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                // Sélecteur Terminal Actif (C1 / C2 / C3...)
                Tooltip(
                  message:
                      'Terminal actif : ${store.market.activeTerminal.code} · ${store.market.activeTerminal.name} (cliquer pour changer de poste)',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _openTerminalSelectorDialog(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0EA5E9).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF0EA5E9).withValues(alpha: 0.65),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.desktop_windows_rounded,
                            color: Color(0xFF0EA5E9),
                            size: 15,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '${store.market.activeTerminal.code} · ${store.market.activeTerminal.name}',
                            style: const TextStyle(
                              color: Color(0xFF0EA5E9),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.arrow_drop_down_rounded,
                            color: Color(0xFF0EA5E9),
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // 1-Click Lancement Rapide Back-Office ERP
                Tooltip(
                  message: isAr
                      ? 'فتح الإدارة الخلفية (Back-Office ERP)'
                      : 'Lancer le Back-Office ERP (Catalogue, Stock, Achats, Compta)',
                  child: InkWell(
                    key: const Key('market_quick_backoffice_btn'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _navigateTo(
                      (_section == 'backoffice' &&
                              _backOfficeInitialSectionId != 'team_fiscal')
                          ? 'pos'
                          : 'backoffice',
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: (_section == 'backoffice' &&
                                _backOfficeInitialSectionId != 'team_fiscal')
                            ? const Color(0xFF2563EB)
                            : const Color(0xFF2563EB).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF2563EB).withValues(
                            alpha: (_section == 'backoffice' &&
                                    _backOfficeInitialSectionId != 'team_fiscal')
                                ? 1.0
                                : 0.55,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.dashboard_customize_rounded,
                            color: (_section == 'backoffice' &&
                                    _backOfficeInitialSectionId != 'team_fiscal')
                                ? Colors.white
                                : const Color(0xFF2563EB),
                            size: 16,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isAr ? 'الإدارة ERP' : 'Back-Office',
                            style: TextStyle(
                              color: (_section == 'backoffice' &&
                                      _backOfficeInitialSectionId !=
                                          'team_fiscal')
                                  ? Colors.white
                                  : const Color(0xFF2563EB),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // 1-Click Clôture X / Z de Caisse
                Tooltip(
                  message: isAr
                      ? 'تقرير X وإغلاق الصندوق Z'
                      : 'Rapport X & Clôture Z de Caisse',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _navigateTo(
                        _section == 'closing' ? 'pos' : 'closing'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: _section == 'closing'
                            ? const Color(0xFF14B8A6)
                            : const Color(0xFF14B8A6).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF14B8A6)
                              .withValues(alpha: _section == 'closing' ? 1.0 : 0.55),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.receipt_long_rounded,
                            color: _section == 'closing'
                                ? Colors.white
                                : const Color(0xFF0D9488),
                            size: 16,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isAr ? 'إغلاق X / Z' : 'X / Z',
                            style: TextStyle(
                              color: _section == 'closing'
                                  ? Colors.white
                                  : const Color(0xFF0D9488),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // 1-Click Comptes, Profils & Droits d'accès (RBAC)
                Tooltip(
                  message: isAr
                      ? 'إدارة الحسابات والمستخدمين وصلاحيات الدخول'
                      : 'Gestion des Comptes, Utilisateurs, Badges & Droits d’accès',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _navigateTo('backoffice',
                        boSectionId: 'team_fiscal'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: (_section == 'backoffice' &&
                                _backOfficeInitialSectionId == 'team_fiscal')
                            ? const Color(0xFF7C3AED)
                            : const Color(0xFF7C3AED).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF7C3AED).withValues(alpha: 0.55),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.manage_accounts_rounded,
                            color: (_section == 'backoffice' &&
                                    _backOfficeInitialSectionId == 'team_fiscal')
                                ? Colors.white
                                : const Color(0xFF7C3AED),
                            size: 16,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isAr ? 'الحسابات والصلاحيات' : 'Comptes & Droits',
                            style: TextStyle(
                              color: (_section == 'backoffice' &&
                                      _backOfficeInitialSectionId ==
                                          'team_fiscal')
                                  ? Colors.white
                                  : const Color(0xFF7C3AED),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // Theme / Colors Switcher (5 Full·Tek themes)
                PopupMenuButton<FullTekThemeId>(
                  key: const Key('market_theme_menu'),
                  tooltip: isAr
                      ? 'تغيير الألوان / الثيم'
                      : 'Changer de thème / couleurs',
                  onSelected: store.setTheme,
                  itemBuilder: (_) => store.availableThemes
                      .map(
                        (spec) => PopupMenuItem<FullTekThemeId>(
                          value: spec.id,
                          child: Row(
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: spec.palette.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: Text(spec.label(store.lang))),
                              if (store.themeId == spec.id)
                                Icon(Icons.check_rounded,
                                    size: 16, color: spec.palette.primary),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: p.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border:
                          Border.all(color: p.primary.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.palette_rounded,
                            color: p.primary, size: 17),
                        const SizedBox(width: 5),
                        Text(
                          isAr ? 'الألوان' : 'Thèmes',
                          style: TextStyle(
                            color: p.primary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // 1-Click Mode Caisse: Tactile vs Clavier PC (sans écran tactile)
                Tooltip(
                  message: store.market.isKeyboardMode
                      ? 'Mode Clavier PC actif (sans écran tactile) — cliquer pour passer en Mode Tactile'
                      : 'Mode Tactile actif — cliquer pour passer en Mode Clavier PC (supérettes sans tactile)',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      final next =
                          store.market.isKeyboardMode ? 'TOUCH' : 'KEYBOARD';
                      store.market.setPosInputMode(next);
                      TouchKeyboardController.instance
                          .setAutoOpen(next == 'TOUCH' && kIsWeb);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: store.market.isKeyboardMode
                            ? const Color(0xFF10B981).withValues(alpha: 0.16)
                            : p.surfaceAlt.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: store.market.isKeyboardMode
                              ? const Color(0xFF10B981)
                              : p.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            store.market.isKeyboardMode
                                ? Icons.keyboard_rounded
                                : Icons.touch_app_rounded,
                            color: store.market.isKeyboardMode
                                ? const Color(0xFF10B981)
                                : p.textPrimary,
                            size: 16,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            store.market.isKeyboardMode
                                ? (isAr ? 'لوحة مفاتيح' : 'Mode Clavier')
                                : (isAr ? 'شاشة لمس' : 'Mode Tactile'),
                            style: TextStyle(
                              color: store.market.isKeyboardMode
                                  ? const Color(0xFF10B981)
                                  : p.textPrimary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // 1-Click Écran Client (Double Affichage Arrière + QR Paiement)
                Tooltip(
                  message: isAr
                      ? 'فتح شاشة الزبون الخلفية (السلة + رمز QR للدفع)'
                      : 'Ouvrir l’Écran Client arrière (Double Affichage Panier + QR Paiement)',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: store.openCustomerDisplay,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0EA5E9).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF0EA5E9).withValues(alpha: 0.55),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.tv_rounded,
                            color: Color(0xFF0EA5E9),
                            size: 16,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isAr ? 'شاشة الزبون' : 'Écran Client',
                            style: const TextStyle(
                              color: Color(0xFF0EA5E9),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // Compact Language Toggle FR | عربي | EN
                Container(
                  decoration: BoxDecoration(
                    color: p.surfaceAlt.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _langBtn(p, 'FR', 'fr'),
                      _langBtn(p, 'عربي', 'ar'),
                      _langBtn(p, 'EN', 'en'),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: _isFullscreen
                      ? (isAr ? 'خروج من ملء الشاشة' : 'Quitter plein écran')
                      : (isAr ? 'ملء الشاشة' : 'Plein écran'),
                  style: IconButton.styleFrom(
                    foregroundColor: _isFullscreen ? p.primary : p.textPrimary,
                    backgroundColor: _isFullscreen
                        ? p.primary.withValues(alpha: 0.16)
                        : p.surfaceAlt.withValues(alpha: 0.65),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: Icon(
                    _isFullscreen
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                    size: 19,
                  ),
                  onPressed: () async {
                    await toggleFullscreen();
                    if (mounted) {
                      setState(() => _isFullscreen = isFullscreenActive());
                    }
                  },
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: isAr ? 'تسجيل الخروج' : 'Déconnexion',
                  style: IconButton.styleFrom(
                    foregroundColor: p.textPrimary,
                    backgroundColor: p.surfaceAlt.withValues(alpha: 0.65),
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
                  child: MarketOperationsView(
                    store: store,
                    initialTabIndex: _opsTabIndex,
                  ),
                ),
              'closing' => ClosingZView(store: store),
              'kiosk' => MarketKioskView(
                  store: store,
                  onExitKiosk: () => _navigateTo('pos'),
                ),
              'pricechecker' => MarketPriceCheckerView(
                  store: store,
                  onExit: () => _navigateTo('pos'),
                ),
              _ => BackOfficeScreen(
                  store: store,
                  initialSectionId: _backOfficeInitialSectionId,
                  onBackToPos: () => _navigateTo('pos'),
                ),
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
    final p = FullTekThemes.paletteOf(context);
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active ? p.primary : p.surfaceAlt.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active ? p.primary : p.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? p.onPrimary : p.textPrimary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: active ? p.onPrimary : p.textPrimary,
                fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _langBtn(
    PosPalette p,
    String label,
    String code, {
    BuildContext? closeCtx,
  }) {
    final active = widget.store.lang == code;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () {
        widget.store.setLanguage(code);
        if (closeCtx != null) Navigator.of(closeCtx).pop();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: active ? p.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? p.onPrimary : p.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
