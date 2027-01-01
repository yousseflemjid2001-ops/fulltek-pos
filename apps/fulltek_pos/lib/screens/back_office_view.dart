import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/backoffice_models.dart';
import '../models/market_models.dart';
import '../models/pos_models.dart';
import '../services/backoffice_drafts.dart';
import '../services/depot_pos_link_service.dart';
import '../services/document_barcode_helper.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../services/stock_families_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/fulltek_logo.dart';
import '../widgets/owner_notifications_widget.dart';
import '../widgets/payment_receipt_dialog.dart';
import '../widgets/pricing_assistants.dart';
import '../widgets/reception_barcode_labels_dialog.dart';
import '../widgets/stock_diagnostic_repair_dialog.dart';
import '../widgets/permission_pin_guard.dart';
import '../widgets/tiers_csv_import_dialog.dart';
import '../widgets/touch_keyboard.dart';
import '../widgets/whatsapp_share_chooser.dart';
import 'accounting_capital_panel.dart';
import 'accounting_suite_panel.dart';
import 'backoffice_visual_hq_view.dart';
import 'closing_z_view.dart';
import 'consumables_control_view.dart';
import 'delivery_drivers_view.dart';
import 'general_settings_hub_view.dart';
import 'market_ai_studio_view.dart';
import 'market_catalog_view.dart';
import 'market_financial_dashboard_view.dart';
import 'market_pro_inventory_view.dart';
import 'menu_stock_view.dart';
import 'multi_depot_panel.dart';
import 'owner_dashboard_view.dart';
import 'payroll_hr_view.dart';
import 'printers_settings_view.dart';
import 'resto_ai_studio_view.dart';
import 'qr_menu_manager_view.dart';
import 'reports_audit_view.dart';
import 'stock_movements_panel.dart';
import 'stock_state_panel.dart';
import 'team_profiles_view.dart';
import 'tiers_accounts_view.dart';
import 'unified_crm_view.dart';

/// Full-Tek Resto Back-Office ERP Complet :
/// 1. Tableau de Bord & KPIs
/// 2. Fournisseurs & Achats Multi-Lignes (avec entrée en stock & recalcul PMP auto)
/// 3. Facturation B2B / Traiteur Multi-Lignes (Devis -> Facture, Aperçu A4 & Montant en lettres)
/// 4. Fiches Techniques & Marges (Recettes BOM, Food Cost MRU & % par plat)
/// 5. Inventaire Physique, Pertes & Casse (Waste)
/// 6. Comptabilité Pro (Compte de Résultat, TVA DGI 16 %, Charges, Grand Livre + Export CSV)
/// 7. Trésorerie Multi-Comptes (Espèces, Bankily, Masrivi, Sedad, Bimbank, Click) & Clôtures Z
/// 8. Menu, Familles, Suppléments & Stock
/// 9. Journal des Ventes Caisse
/// 10. Clients & Carnet Karni
/// 11. Équipe, Accès Back-Office & Identité Fiscale (NIF / RC)
class BackOfficeScreen extends StatefulWidget {
  final PosStore store;
  final StaffMember? operatorStaff;
  final String? initialSectionId;
  final VoidCallback? onBackToPos;

  const BackOfficeScreen({
    super.key,
    required this.store,
    this.operatorStaff,
    this.initialSectionId,
    this.onBackToPos,
  });

  @override
  State<BackOfficeScreen> createState() => _BackOfficeScreenState();
}

class _BackOfficeScreenState extends State<BackOfficeScreen> {
  int _sectionIndex = 0;
  String? _appliedInitialSectionId;
  bool _prevTouchKbAutoOpen = false;
  bool _boTouchKbEnabled = false;
  bool _showVisualHq = false;
  String _salesQuery = '';
  int _supplierSubTab = 0; // 0 = Fournisseurs, 1 = Factures Achats, 2 = Réassortiment Auto, 3 = Mouvements & Retours Stock
  int _financeSubTab = 0; // 0 = Comptes Tiers (411/401), 1 = Paie & Prêts (421)
  int _recipesSubTab = 0; // 0 = Fiches Articles, 1 = Sous-Recettes, 2 = Marchandises, 3 = Menu Engineering
  String _merchandiseFamilyFilter = 'ALL'; // ALL | NONE | <familyCode>
  final Map<String, double> _restockQtyByIngId = {};
  final Set<String> _restockSelectedIds = {};
  final List<Map<String, dynamic>> _inventoryVarianceLogs = [];
  int _accountingSubTab = 0; // 0 = Résultat & TVA, 1 = Charges, 2 = Grand Livre
  String _expPeriodFilter = 'ALL'; // TODAY | WEEK | MONTH | EXACT | ALL
  DateTime? _expExactDay;
  String _expSearchQuery = '';
  int _treasurySubTab = 0; // 0 = Comptes & Flux, 1 = Clôtures Z
  String _treasuryTerminalFilter = 'ALL'; // ALL | C1 | C2 | C3 | BACK-OFFICE
  int _teamSubTab = 0; // 0 = Équipe & Droits, 1 = Identité Fiscale (NIF/RC)
  String? _selectedBomProductId;

  // Filters for Facturation Ventes (Devis · BL · Facture)
  String _invTypeFilter = 'ALL'; // ALL | FACTURE | BL | DEVIS
  String _invStatusFilter = 'ALL'; // ALL | UNPAID | PAID | CONVERTED
  String _invPeriodFilter = 'ALL'; // TODAY | YESTERDAY | WEEK | MONTH | YEAR | EXACT | ALL
  DateTime? _invExactDay;
  String _invSearchQuery = '';

  // Filters for Factures & Réceptions Fournisseurs (Entrées Stock)
  String _purStatusFilter = 'ALL'; // ALL | ACHAT | RETURNED | DRAFT | UNPAID | PAID
  String _purPeriodFilter = 'ALL'; // TODAY | YESTERDAY | WEEK | MONTH | YEAR | EXACT | ALL
  DateTime? _purExactDay;
  String _purSearchQuery = '';

  // Filters for Journal de Trésorerie (580), Inventaires & Enquêtes
  String _treasuryTypeFilter = 'ALL'; // ALL | TRANSFER_580 | INVENTORY | OPEN_INVESTIGATION | RESOLVED
  String _treasuryPeriodFilter = 'ALL'; // TODAY | YESTERDAY | WEEK | MONTH | YEAR | EXACT | ALL
  DateTime? _treasuryExactDay;
  DateTime? _treasuryAsOf; // null = Temps Réel ; non-null = Solde historique à cette date & heure

  // Filters for Journal des Ventes Caisse
  String _salesPeriodFilter = 'ALL'; // TODAY | YESTERDAY | WEEK | MONTH | YEAR | EXACT | ALL
  DateTime? _salesExactDay;
  String _salesPosteFilter = 'ALL'; // ALL | C1 | C2 | C3 | ...

  bool _isEditingText() {
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _matchesDocPeriod(String ymd, String period, {DateTime? exactDay}) {
    if (period == 'ALL') return true;
    final dt = DateTime.tryParse(ymd.length >= 10 ? ymd.substring(0, 10) : ymd);
    if (dt == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final docDay = DateTime(dt.year, dt.month, dt.day);
    switch (period) {
      case 'TODAY':
        return docDay == today;
      case 'YESTERDAY':
        return docDay == today.subtract(const Duration(days: 1));
      case 'WEEK':
        return !docDay.isBefore(today.subtract(const Duration(days: 6)));
      case 'MONTH':
        return dt.year == now.year && dt.month == now.month;
      case 'YEAR':
        return dt.year == now.year;
      case 'EXACT':
        final target = exactDay ?? today;
        return docDay == DateTime(target.year, target.month, target.day);
      default:
        return true;
    }
  }

  String _exactDayLabel(DateTime? d) {
    if (d == null) return '📅 Date précise';
    return '📅 ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  static const _expenseCategories = [
    'Loyer',
    'Salaires Équipe',
    'SOMELEC / SNDE',
    'Gaz & Charbon Cuisine',
    'Carburant & Véhicules',
    'Transport & Livraison',
    'Maintenance & Matériel',
    'Internet & Téléphone',
    'Emballages & Hygiène',
    'Impôts, Patente & Taxes',
    'Frais Bancaires & Wallets',
    'Assurance',
    'Marketing & Pub',
    'Pertes & Casse Stock',
    'Divers',
  ];

  String _customExpenseCatKey(PosStore store) {
    final code = store.tenantCode.trim();
    return code.isNotEmpty
        ? 'fulltek_custom_expense_cats_v1_$code'
        : 'fulltek_custom_expense_cats_v1';
  }

  List<String> _loadCustomExpenseCategories(PosStore store) {
    try {
      final raw = localStorageRead(_customExpenseCatKey(store));
      if (raw == null || raw.trim().isEmpty) return [];
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList();
      }
    } catch (_) {}
    return [];
  }

  void _saveCustomExpenseCategories(PosStore store, List<String> cats) {
    try {
      localStorageWrite(_customExpenseCatKey(store), jsonEncode(cats));
    } catch (_) {}
  }

  static const _supplierCategories = [
    'Alimentaire',
    'Boucherie / Poissons',
    'Boissons & Café',
    'Fruits & Légumes',
    'Boulangerie / Farine',
    'Emballages',
    'Équipement & Gaz',
  ];

  static const _payMethods = [
    'Cash',
    'Bankily',
    'Masrivi',
    'Sedad',
    'Bimbank',
    'Click',
    'Virement Bancaire',
  ];

  @override
  void initState() {
    super.initState();
    widget.store.setActiveBackOfficeOperator(widget.operatorStaff);
    _showVisualHq = widget.initialSectionId == null &&
        widget.store.market.enableVisualHqBackoffice;
    _prevTouchKbAutoOpen = TouchKeyboardController.instance.autoOpenEnabled;
    TouchKeyboardController.instance.setAutoOpen(false);
    TouchKeyboardController.instance.hide();
    Future.microtask(() => widget.store.fetchBackOfficeData());
  }

  @override
  void didUpdateWidget(covariant BackOfficeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.operatorStaff?.id != widget.operatorStaff?.id) {
      widget.store.setActiveBackOfficeOperator(widget.operatorStaff);
    }
  }

  @override
  void dispose() {
    widget.store.setActiveBackOfficeOperator(null);
    TouchKeyboardController.instance.setAutoOpen(_prevTouchKbAutoOpen);
    super.dispose();
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final p = FullTekThemes.paletteOf(context);
        final wide = MediaQuery.of(context).size.width >= 960;
        final actor = widget.operatorStaff ?? store.currentStaff;

        final actorProfile =
            actor != null ? store.profileForStaff(actor) : null;
        bool canBo(PosPermission perm) {
          if (actor == null) return true;
          if (actor.role == PosRole.owner) return true;
          if (actorProfile != null) return actorProfile.can(perm);
          return RbacMatrix.can(actor.role, perm);
        }

        final isAr = store.lang == 'ar';
        final isEn = store.lang == 'en';
        final isMarketMode = Uri.base.host.toLowerCase().contains('market.');
        String tr(String fr, String ar, String en) =>
            isAr ? ar : (isEn ? en : fr);

        final allSections = <({
          String id,
          String categoryKey,
          String label,
          IconData icon,
          PosPermission permission,
          Widget view,
        })>[
          // 1. PILOTAGE & ANALYSE
          (
            id: 'dashboard',
            categoryKey: 'pilotage',
            label: isMarketMode
                ? tr('Tableau de Bord Financier', 'لوحة القيادة المالية', 'Financial Dashboard')
                : tr('Tableau de Bord', 'لوحة القيادة', 'Dashboard'),
            icon: Icons.dashboard_rounded,
            permission: PosPermission.boDashboard,
            view: isMarketMode
                ? MarketFinancialDashboardView(store: store)
                : OwnerDashboardView(store: store),
          ),
          (
            id: 'reports_audit',
            categoryKey: 'pilotage',
            label: tr('Rapports, Graphiques & Audit', 'التقارير والتدقيق', 'Reports, Charts & Audit'),
            icon: Icons.analytics_rounded,
            permission: PosPermission.boSalesJournal,
            view: ReportsAuditView(store: store),
          ),
          if (isMarketMode)
            (
              id: 'market_ai_studio',
              categoryKey: 'pilotage',
              label: tr('🚀 Studio IA Market (Top 3)', '🚀 استوديو الذكاء الاصطناعي', '🚀 Market AI Studio'),
              icon: Icons.auto_awesome_rounded,
              permission: PosPermission.boDashboard,
              view: MarketAiStudioView(store: store),
            ),
          if (!isMarketMode)
            (
              id: 'resto_ai_studio',
              categoryKey: 'pilotage',
              label: tr('🚀 Studio IA Resto (Top 3)', '🚀 استوديو الذكاء الاصطناعي للمطعم', '🚀 Resto AI Studio'),
              icon: Icons.auto_awesome_rounded,
              permission: PosPermission.boDashboard,
              view: RestoAiStudioView(store: store),
            ),
          // 2. VENTES & CLIENTS
          (
            id: 'sales',
            categoryKey: 'ventes',
            label: tr('Journal des Ventes Caisse', 'سجل مبيعات الصندوق', 'POS Sales Journal'),
            icon: Icons.receipt_long_rounded,
            permission: PosPermission.boSalesJournal,
            view: _buildSalesJournal(store, p),
          ),
          (
            id: 'b2b_invoices',
            categoryKey: 'ventes',
            label: tr(
              'Facturation Ventes (Devis · BL · Facture)',
              'فواتير المبيعات (عرض · تسليم · فاتورة)',
              'Sales Invoicing (Quote · DN · Invoice)',
            ),
            icon: Icons.description_rounded,
            permission: PosPermission.boB2bInvoices,
            view: _buildB2bInvoices(store, p),
          ),
          (
            id: 'karni',
            categoryKey: 'ventes',
            label: tr('Clients (CRM) & Karni', 'الزبناء والكرني', 'Customers (CRM) & Credit'),
            icon: Icons.people_alt_rounded,
            permission: PosPermission.boKarni,
            view: UnifiedCrmView(store: store),
          ),
          (
            id: 'delivery_drivers',
            categoryKey: 'ventes',
            label: tr('Livreurs & État Quotidien', 'السائقون والتسوية اليومية', 'Drivers & Daily Payout'),
            icon: Icons.delivery_dining_rounded,
            permission: PosPermission.boSalesJournal,
            view: DeliveryDriversView(store: store),
          ),
          if (!isMarketMode)
            (
              id: 'qr_menu',
              categoryKey: 'ventes',
              label: tr('Menu QR & Commande en Ligne', 'قائمة QR والطلب أونلاين', 'QR Menu & Online Order'),
              icon: Icons.qr_code_2_rounded,
              permission: PosPermission.boMenuStock,
              view: QrMenuManagerView(
                store: store,
                onOrderAccepted: () {
                  if (mounted) Navigator.of(context).pop();
                },
              ),
            ),
          // 3. CATALOGUE, STOCK & ACHATS
          if (isMarketMode)
            (
              id: 'market_families',
              categoryKey: 'stock',
              label: tr('Familles, Rayons & Marques', 'العائلات والأقسام والماركات', 'Families, Aisles & Brands'),
              icon: Icons.account_tree_rounded,
              permission: PosPermission.boMenuStock,
              view: Padding(
                padding: const EdgeInsets.all(16),
                child: MarketCatalogView(
                  key: const ValueKey('mkt_cat_families'),
                  store: store,
                  initialTab: 1,
                ),
              ),
            ),
          if (isMarketMode)
            (
              id: 'market_mdm',
              categoryKey: 'stock',
              label: tr('Articles Pro (Catalogue)', 'المنتجات (سوبرماركت)', 'Products Catalog Pro'),
              icon: Icons.storefront_rounded,
              permission: PosPermission.boMenuStock,
              view: Padding(
                padding: const EdgeInsets.all(16),
                child: MarketCatalogView(
                  key: const ValueKey('mkt_cat_articles'),
                  store: store,
                  initialTab: 0,
                ),
              ),
            ),
          if (!isMarketMode)
            (
              id: 'menu_stock',
              categoryKey: 'stock',
              label: tr('Menu, Familles & Suppléments', 'القائمة والأصناف', 'Menu, Categories & Extras'),
              icon: Icons.inventory_2_rounded,
              permission: PosPermission.boMenuStock,
              view: MenuStockView(store: store),
            ),
          (
            id: 'suppliers_purchases',
            categoryKey: 'stock',
            label: tr('Stock & Achats', 'المخزون والمشتريات', 'Stock & Purchases'),
            icon: Icons.local_shipping_rounded,
            permission: PosPermission.boSuppliersPurchases,
            view: _buildSuppliersAndPurchases(store, p),
          ),
          if (!isMarketMode)
            (
              id: 'merchandise_direct',
              categoryKey: 'stock',
              label: tr('Marchandises & Familles', 'البضائع والعائلات', 'Merchandise & Families'),
              icon: Icons.category_rounded,
              permission: PosPermission.boRecipesFoodCost,
              view: _buildRecipesAndFoodCost(store, p),
            ),
          if (!isMarketMode)
            (
              id: 'recipes_foodcost',
              categoryKey: 'stock',
              label: tr('Fiches Techniques & Marges', 'البطاقات التقنية والهوامش', 'Recipes, Merchandise & Margins'),
              icon: Icons.restaurant_menu_rounded,
              permission: PosPermission.boRecipesFoodCost,
              view: _buildRecipesAndFoodCost(store, p),
            ),
          (
            id: 'inventory_waste',
            categoryKey: 'stock',
            label: isMarketMode
                ? tr('📋 Inventaire Pro (Collecteur / PDA)', '📋 الجرد الذكي PDA', '📋 Pro Inventory (PDA)')
                : tr('Inventaire & Pertes Stock', 'الجرد وخسائر المخزون', 'Inventory & Waste'),
            icon: isMarketMode ? Icons.qr_code_scanner_rounded : Icons.fact_check_rounded,
            permission: PosPermission.boInventoryWaste,
            view: isMarketMode
                ? MarketProInventoryView(store: store)
                : _buildInventoryAndWaste(store, p),
          ),
          (
            id: 'consumables_control',
            categoryKey: 'stock',
            label: tr('Consommables & Anti-Vol', 'المستهلكات ومكافحة السرقة', 'Consumables & Anti-Fraud'),
            icon: Icons.verified_user_rounded,
            permission: PosPermission.boInventoryWaste,
            view: ConsumablesControlView(store: store),
          ),
          // 4. FINANCE & COMPTABILITÉ
          (
            id: 'finance',
            categoryKey: 'finance',
            label: tr('Finance (Tiers & Paie)', 'المالية (الغير والأجور)', 'Finance (Accounts & Payroll)'),
            icon: Icons.account_box_rounded,
            permission: PosPermission.boAccounting,
            view: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text(
                          isAr
                              ? 'حسابات الغير (زبناء 411 / موردون 401)'
                              : '💼 Comptes Tiers (411 / 401) & Règlements',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        selected: _financeSubTab == 0,
                        onSelected: (_) => setState(() => _financeSubTab = 0),
                      ),
                      ChoiceChip(
                        label: Text(
                          isAr
                              ? 'الأجور والسلفات والقروض (421)'
                              : '👥 Paie, Avances & Prêts Employés (421)',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        selected: _financeSubTab == 1,
                        onSelected: (_) => setState(() => _financeSubTab = 1),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _financeSubTab == 0
                      ? TiersAccountsView(
                          store: store,
                          onOpenCompensation: () =>
                              _openHybridCompensationDialog(store),
                        )
                      : PayrollHrView(store: store),
                ),
              ],
            ),
          ),
          (
            id: 'accounting',
            categoryKey: 'finance',
            label: tr('Comptabilité', 'المحاسبة', 'Accounting'),
            icon: Icons.account_balance_rounded,
            permission: PosPermission.boAccounting,
            view: _buildAccountingAndExpenses(store, p),
          ),
          (
            id: 'treasury_z',
            categoryKey: 'finance',
            label: tr('Trésorerie & Clôtures Z', 'الخزينة وإغلاق Z', 'Treasury & Z Closings'),
            icon: Icons.account_balance_wallet_rounded,
            permission: PosPermission.boTreasuryZ,
            view: _buildTreasuryAndClosings(store, p),
          ),
          // 5. PARAMÈTRES & ÉQUIPE
          (
            id: 'general_settings',
            categoryKey: 'settings',
            label: tr('Paramétrage Général & Gouvernance',
                'الإعدادات العامة والحوكمة', 'General Settings & Governance'),
            icon: Icons.tune_rounded,
            permission: PosPermission.boProfilesUsers,
            view: GeneralSettingsHubView(store: store),
          ),
          (
            id: 'printers',
            categoryKey: 'settings',
            label: tr('Imprimantes (Sans Aperçu)', 'الطابعات', 'Printers (Silent)'),
            icon: Icons.print_rounded,
            permission: PosPermission.boMenuStock,
            view: PrintersSettingsView(store: store),
          ),
          (
            id: 'team_fiscal',
            categoryKey: 'settings',
            label: tr('Profils & Utilisateurs', 'المستخدمون والصلاحيات', 'Profiles & Users'),
            icon: Icons.manage_accounts_rounded,
            permission: PosPermission.boProfilesUsers,
            view: _buildTeamAndFiscalSettings(store, p),
          ),
        ];

        final navCategories = <({
          String key,
          String label,
          IconData icon,
          Color accent,
        })>[
          (
            key: 'pilotage',
            label: tr('PILOTAGE & ANALYSE', 'القيادة والتحليل', 'ANALYTICS'),
            icon: Icons.insights_rounded,
            accent: const Color(0xFF818CF8),
          ),
          (
            key: 'ventes',
            label: tr('VENTES & CLIENTS', 'المبيعات والزبناء', 'SALES & CRM'),
            icon: Icons.point_of_sale_rounded,
            accent: const Color(0xFF34D399),
          ),
          (
            key: 'stock',
            label: tr('CATALOGUE & STOCK', 'القائمة والمخزون', 'CATALOG & STOCK'),
            icon: Icons.inventory_2_outlined,
            accent: const Color(0xFFFBBF24),
          ),
          (
            key: 'finance',
            label: tr('FINANCE & COMPTA', 'المالية والمحاسبة', 'FINANCE & ACCOUNTING'),
            icon: Icons.account_balance_outlined,
            accent: const Color(0xFF38BDF8),
          ),
          (
            key: 'settings',
            label: tr('PARAMÈTRES & ÉQUIPE', 'PARAMÈTRES & ÉQUIPE', 'SETTINGS & TEAM'),
            icon: Icons.tune_rounded,
            accent: const Color(0xFFC084FC),
          ),
        ];

        final sections = allSections
            .where((s) => canBo(s.permission))
            .toList(growable: false);
        final effectiveSections =
            sections.isNotEmpty ? sections : [allSections.first];

        if (widget.initialSectionId != null &&
            widget.initialSectionId != _appliedInitialSectionId) {
          final targetIdx = effectiveSections
              .indexWhere((s) => s.id == widget.initialSectionId);
          _appliedInitialSectionId = widget.initialSectionId;
          if (targetIdx != -1) {
            _sectionIndex = targetIdx;
          }
        }

        final safeIdx = _sectionIndex.clamp(0, effectiveSections.length - 1);
        final activeSec = effectiveSections[safeIdx];
        final activeCatKey = activeSec.categoryKey;
        final activeCat = navCategories.firstWhere(
          (c) => c.key == activeCatKey,
          orElse: () => navCategories.first,
        );

        final visibleCats = <({
          ({String key, String label, IconData icon, Color accent}) cat,
          List<({int idx, dynamic sec})> items,
        })>[];
        for (final cat in navCategories) {
          final catItems = <({int idx, dynamic sec})>[];
          for (var i = 0; i < effectiveSections.length; i++) {
            if (effectiveSections[i].categoryKey == cat.key) {
              catItems.add((idx: i, sec: effectiveSections[i]));
            }
          }
          if (catItems.isNotEmpty) {
            visibleCats.add((cat: cat, items: catItems));
          }
        }

        void selectSection(int idx, dynamic s) {
          setState(() {
            _showVisualHq = false;
            _sectionIndex = idx;
            if (s.id == 'merchandise_direct') {
              _recipesSubTab = 2;
            } else if (s.id == 'recipes_foodcost' && _recipesSubTab == 2) {
              _recipesSubTab = 0;
            }
          });
        }

        Widget buildCategoryButton(
          ({String key, String label, IconData icon, Color accent}) cat,
          List<({int idx, dynamic sec})> items,
        ) {
          final isSelected = cat.key == activeCatKey;
          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(13),
              onTap: () {
                if (!isSelected && items.isNotEmpty) {
                  selectSection(items.first.idx, items.first.sec);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: 54,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  gradient: isSelected
                      ? LinearGradient(
                          colors: [
                            cat.accent,
                            Color.lerp(cat.accent, Colors.black, 0.22)!,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : null,
                  color: isSelected ? null : p.surface,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: isSelected ? cat.accent : p.border,
                    width: isSelected ? 1.5 : 1,
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: cat.accent.withValues(alpha: 0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Colors.white.withValues(alpha: 0.22)
                            : cat.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(
                        cat.icon,
                        size: 19,
                        color: isSelected ? Colors.white : cat.accent,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cat.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.2,
                              color: isSelected ? Colors.white : p.textPrimary,
                            ),
                          ),
                          Text(
                            '${items.length} ${items.length > 1 ? tr('modules', 'وحدات', 'modules') : tr('module', 'وحدة', 'module')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: isSelected
                                  ? Colors.white.withValues(alpha: 0.85)
                                  : p.textMuted,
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
        }

        Widget buildTopRibbon() {
          final activeGroup = visibleCats.firstWhere(
            (g) => g.cat.key == activeCatKey,
            orElse: () => visibleCats.first,
          );
          return Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide)
                  Row(
                    children: [
                      for (var i = 0; i < visibleCats.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: buildCategoryButton(
                            visibleCats[i].cat,
                            visibleCats[i].items,
                          ),
                        ),
                      ],
                    ],
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < visibleCats.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          SizedBox(
                            width: 195,
                            child: buildCategoryButton(
                              visibleCats[i].cat,
                              visibleCats[i].items,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < activeGroup.items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        () {
                          final entry = activeGroup.items[i];
                          final s = entry.sec;
                          final isSubActive = entry.idx == safeIdx;
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: Key('bo_nav_${s.id}'),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => selectSection(entry.idx, s),
                              child: Container(
                                height: 35,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12),
                                decoration: BoxDecoration(
                                  color: isSubActive
                                      ? activeCat.accent
                                      : p.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isSubActive
                                        ? activeCat.accent
                                        : p.border,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      s.icon,
                                      size: 16,
                                      color: isSubActive
                                          ? Colors.white
                                          : activeCat.accent,
                                    ),
                                    const SizedBox(width: 7),
                                    Text(
                                      s.label,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: isSubActive
                                            ? FontWeight.w900
                                            : FontWeight.w700,
                                        color: isSubActive
                                            ? Colors.white
                                            : p.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }(),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        KeyEventResult handleBackOfficeKey(KeyEvent ev) {
          if (ev is! KeyDownEvent) return KeyEventResult.ignored;
          // Do not intercept keys when a modal dialog is open on top
          if (ModalRoute.of(context)?.isCurrent == false) {
            return KeyEventResult.ignored;
          }
          final lk = ev.logicalKey;
          final pk = ev.physicalKey;
          final alt = HardwareKeyboard.instance.isAltPressed;
          final ctrl = HardwareKeyboard.instance.isControlPressed;
          final editing = _isEditingText();

          // Alt + 1..5 → Direct switch to Top Ribbon Category
          if (alt && !ctrl) {
            int? catIdx;
            if (pk == PhysicalKeyboardKey.digit1 ||
                pk == PhysicalKeyboardKey.numpad1 ||
                lk == LogicalKeyboardKey.digit1) {
              catIdx = 0;
            } else if (pk == PhysicalKeyboardKey.digit2 ||
                pk == PhysicalKeyboardKey.numpad2 ||
                lk == LogicalKeyboardKey.digit2) {
              catIdx = 1;
            } else if (pk == PhysicalKeyboardKey.digit3 ||
                pk == PhysicalKeyboardKey.numpad3 ||
                lk == LogicalKeyboardKey.digit3) {
              catIdx = 2;
            } else if (pk == PhysicalKeyboardKey.digit4 ||
                pk == PhysicalKeyboardKey.numpad4 ||
                lk == LogicalKeyboardKey.digit4) {
              catIdx = 3;
            } else if (pk == PhysicalKeyboardKey.digit5 ||
                pk == PhysicalKeyboardKey.numpad5 ||
                lk == LogicalKeyboardKey.digit5) {
              catIdx = 4;
            }
            if (catIdx != null && catIdx < visibleCats.length) {
              final target = visibleCats[catIdx].items.first;
              selectSection(target.idx, target.sec);
              return KeyEventResult.handled;
            }
          }

          // Helper to cycle Top Ribbon categories
          void cycleCategory(int delta) {
            if (visibleCats.length <= 1) return;
            final curCatIdx =
                visibleCats.indexWhere((e) => e.cat.key == activeCatKey);
            final nextCatIdx =
                ((curCatIdx < 0 ? 0 : curCatIdx) + delta + visibleCats.length) %
                    visibleCats.length;
            final target = visibleCats[nextCatIdx].items.first;
            selectSection(target.idx, target.sec);
          }

          // Helper to cycle sub-modules within the active category
          void cycleSubModule(int delta) {
            final curEntry = visibleCats.firstWhere(
              (e) => e.cat.key == activeCatKey,
              orElse: () => visibleCats.first,
            );
            final items = curEntry.items;
            if (items.length <= 1) return;
            final pos = items.indexWhere((x) => x.idx == safeIdx);
            final nextPos =
                ((pos < 0 ? 0 : pos) + delta + items.length) % items.length;
            selectSection(items[nextPos].idx, items[nextPos].sec);
          }

          // Ctrl + Left/Right → Switch Top Ribbon Category (works anywhere)
          if (ctrl && !alt) {
            if (lk == LogicalKeyboardKey.arrowRight ||
                pk == PhysicalKeyboardKey.arrowRight) {
              cycleCategory(1);
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.arrowLeft ||
                pk == PhysicalKeyboardKey.arrowLeft) {
              cycleCategory(-1);
              return KeyEventResult.handled;
            }
          }

          // Alt + Left/Right → Switch Sub-Module (works anywhere)
          if (alt && !ctrl) {
            if (lk == LogicalKeyboardKey.arrowRight ||
                pk == PhysicalKeyboardKey.arrowRight) {
              cycleSubModule(1);
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.arrowLeft ||
                pk == PhysicalKeyboardKey.arrowLeft) {
              cycleSubModule(-1);
              return KeyEventResult.handled;
            }
          }

          // When NOT typing inside a TextField:
          // - Up/Down → Switch Top Ribbon Categories
          // - Left/Right → Switch internal sub-tabs (or sub-modules if none)
          if (!editing && !alt && !ctrl) {
            if (lk == LogicalKeyboardKey.arrowRight ||
                pk == PhysicalKeyboardKey.arrowRight) {
              final id = activeSec.id;
              if (id == 'suppliers_purchases') {
                setState(() => _supplierSubTab = (_supplierSubTab + 1) % 6);
                return KeyEventResult.handled;
              }
              if (id == 'finance') {
                setState(() => _financeSubTab = (_financeSubTab + 1) % 2);
                return KeyEventResult.handled;
              }
              if (id == 'accounting') {
                setState(() => _accountingSubTab = (_accountingSubTab + 1) % 3);
                return KeyEventResult.handled;
              }
              if (id == 'treasury_z') {
                setState(() => _treasurySubTab = (_treasurySubTab + 1) % 2);
                return KeyEventResult.handled;
              }
              if (id == 'team_fiscal') {
                setState(() => _teamSubTab = (_teamSubTab + 1) % 2);
                return KeyEventResult.handled;
              }
              if (id == 'recipes_foodcost') {
                setState(() => _recipesSubTab = (_recipesSubTab + 1) % 4);
                return KeyEventResult.handled;
              }
              cycleSubModule(1);
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.arrowLeft ||
                pk == PhysicalKeyboardKey.arrowLeft) {
              final id = activeSec.id;
              if (id == 'suppliers_purchases') {
                setState(() => _supplierSubTab = (_supplierSubTab + 5) % 6);
                return KeyEventResult.handled;
              }
              if (id == 'finance') {
                setState(() => _financeSubTab = (_financeSubTab + 1) % 2);
                return KeyEventResult.handled;
              }
              if (id == 'accounting') {
                setState(() => _accountingSubTab = (_accountingSubTab + 2) % 3);
                return KeyEventResult.handled;
              }
              if (id == 'treasury_z') {
                setState(() => _treasurySubTab = (_treasurySubTab + 1) % 2);
                return KeyEventResult.handled;
              }
              if (id == 'team_fiscal') {
                setState(() => _teamSubTab = (_teamSubTab + 1) % 2);
                return KeyEventResult.handled;
              }
              if (id == 'recipes_foodcost') {
                setState(() => _recipesSubTab = (_recipesSubTab + 3) % 4);
                return KeyEventResult.handled;
              }
              cycleSubModule(-1);
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        }

        return Theme(
          data: Theme.of(context).copyWith(
            visualDensity: VisualDensity.compact,
          ),
          child: Focus(
            autofocus: true,
            onKeyEvent: (_, ev) => handleBackOfficeKey(ev),
            child: Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: false,
              backgroundColor: p.headerBg,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              shape: Border(bottom: BorderSide(color: p.border)),
              titleSpacing: 14,
              title: Row(
                children: [
                  if (!_showVisualHq) ...[
                    FilledButton.icon(
                      key: const Key('bo_back_to_visual_hq_btn'),
                      onPressed: () => setState(() => _showVisualHq = true),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0EA5E9),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        minimumSize: const Size(0, 34),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.arrow_back_rounded, size: 17),
                      label: Text(
                        isAr ? 'رجوع' : 'Retour QG',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  FullTekLogo(
                    size: 26,
                    variant: isMarketMode ? 'Market' : 'Resto',
                    animate: false,
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: activeCat.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: activeCat.accent.withValues(alpha: 0.45)),
                    ),
                    child: Text(
                      'BACK-OFFICE ERP',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.6,
                        color: activeCat.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message:
                        'Version Full·Tek Web $kFullTekWebVersion (Ctrl + F5 pour actualiser)',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: p.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: p.primary.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        kFullTekWebVersion,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          fontFamily: 'monospace',
                          color: p.primary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _showVisualHq
                          ? '${store.tenantName} · QG Visuel Back-Office ERP'
                          : '${store.tenantName} · ${activeSec.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  if (wide && actor != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        '${actor.name} · ${actor.role.label(store.lang)}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted,
                        ),
                      ),
                    ),
                  if (wide) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: activeCat.accent.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: activeCat.accent.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        '⌨️ Alt+1..5 · Alt+←/→ Modules · ←/→ Onglets · Tab',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: p.textMuted,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                if (store.isLoadingBackOffice)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        setState(() => _showVisualHq = !_showVisualHq),
                    style: OutlinedButton.styleFrom(
                      foregroundColor:
                          _showVisualHq ? Colors.white : const Color(0xFF0EA5E9),
                      backgroundColor: _showVisualHq
                          ? const Color(0xFF0EA5E9)
                          : const Color(0xFF0EA5E9).withValues(alpha: 0.12),
                      side: BorderSide(
                          color:
                              const Color(0xFF0EA5E9).withValues(alpha: 0.55)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: Icon(
                      _showVisualHq
                          ? Icons.view_list_rounded
                          : Icons.grid_view_rounded,
                      size: 16,
                    ),
                    label: Text(
                      _showVisualHq ? 'Vue Onglets' : '🏢 QG Visuel',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: OwnerNotificationBellButton(store: store),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: _boTouchKbEnabled
                      ? 'Désactiver le clavier tactile (optionnel)'
                      : 'Activer le clavier tactile (dépannage)',
                  onPressed: () {
                    setState(() => _boTouchKbEnabled = !_boTouchKbEnabled);
                    TouchKeyboardController.instance
                        .setAutoOpen(_boTouchKbEnabled);
                    if (_boTouchKbEnabled) {
                      TouchKeyboardController.instance.openForCurrentFocus();
                    } else {
                      TouchKeyboardController.instance.hide();
                    }
                  },
                  icon: Icon(
                    Icons.keyboard_alt_outlined,
                    color: _boTouchKbEnabled ? const Color(0xFF10B981) : p.textMuted,
                  ),
                ),
                IconButton(
                  tooltip: 'Synchroniser avec le serveur',
                  onPressed: () {
                    store.fetchCloudCatalog();
                    store.fetchBackOfficeData();
                    store.fetchOwnerNotifications();
                  },
                  icon: Icon(Icons.sync_rounded, color: p.textPrimary),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: FilledButton.icon(
                    key: const Key('bo_back_to_pos_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () {
                      if (widget.onBackToPos != null) {
                        widget.onBackToPos!();
                      } else {
                        Navigator.of(context).pop();
                      }
                    },
                    icon: const Icon(Icons.point_of_sale_rounded, size: 17),
                    label: Text(
                      isAr ? 'العودة إلى الصندوق' : 'Retour à la Caisse',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ),
            body: Column(
              children: [
                OwnerNotificationBanner(store: store),
                if (!_showVisualHq) buildTopRibbon(),
                Expanded(
                  child: _showVisualHq
                      ? BackOfficeVisualHqView(
                          store: store,
                          isMarketMode: isMarketMode,
                          onOpenSection: (secId) {
                            final tIdx = effectiveSections
                                .indexWhere((s) => s.id == secId);
                            if (tIdx != -1) {
                              selectSection(tIdx, effectiveSections[tIdx]);
                            } else {
                              setState(() => _showVisualHq = false);
                            }
                          },
                        )
                      : effectiveSections[safeIdx].view,
                ),
              ],
            ),
          ),
          ),
        );
      },
    );
  }

  // =========================================================================
  // 1. FOURNISSEURS & ACHATS MULTI-LIGNES (AVEC ENTRÉE EN STOCK & PMP AUTO)
  // =========================================================================

  Future<void> _openHybridCompensationDialog(PosStore store) async {
    final p = FullTekThemes.paletteOf(context);
    if (store.karniCustomers.isEmpty || store.restoSuppliers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Enregistrez au moins 1 Client (411) et 1 Fournisseur (401) pour effectuer une compensation.'),
        ),
      );
      return;
    }

    String selectedClientId = store.karniCustomers.first.id;
    int selectedSupplierId = store.restoSuppliers.first.id;
    // Prefer an already-linked hybrid pair if one exists
    for (final c in store.karniCustomers) {
      final sid = int.tryParse(c.linkedSupplierId ?? '');
      if (sid != null && store.restoSuppliers.any((s) => s.id == sid)) {
        selectedClientId = c.id;
        selectedSupplierId = sid;
        break;
      }
    }

    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String? err;
    String? lastCompRef;
    double lastCompAmount = 0;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final client = store.karniCustomers.firstWhere(
            (c) => c.id == selectedClientId,
            orElse: () => store.karniCustomers.first,
          );
          final supplier = store.restoSuppliers.firstWhere(
            (s) => s.id == selectedSupplierId,
            orElse: () => store.restoSuppliers.first,
          );
          final bal = store.hybridBalanceFor(
            clientId: client.id,
            supplierId: supplier.id,
          );
          final isLinked = client.linkedSupplierId == '${supplier.id}';

          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.balance_rounded, color: p.primary, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '⚖️ Tiers Hybride & Compensation Bilatérale (411 ↔ 401)',
                    style:
                        TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: client.id,
                            decoration: const InputDecoration(
                              labelText: 'Compte Client (411)',
                              isDense: true,
                            ),
                            items: store.karniCustomers
                                .map((c) => DropdownMenuItem(
                                      value: c.id,
                                      child: Text(
                                        '${c.accountRef.isNotEmpty ? c.accountRef : '411'} · ${c.name}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setD(() {
                                selectedClientId = v;
                                err = null;
                                amountCtrl.clear();
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: supplier.id,
                            decoration: const InputDecoration(
                              labelText: 'Compte Fournisseur (401)',
                              isDense: true,
                            ),
                            items: store.restoSuppliers
                                .map((s) => DropdownMenuItem(
                                      value: s.id,
                                      child: Text(
                                        '${store.supplierAccountRef(s)} · ${s.name}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setD(() {
                                selectedSupplierId = v;
                                err = null;
                                amountCtrl.clear();
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            isLinked
                                ? '🔗 Liés en Tiers Hybride'
                                : 'Non liés (sera lié à la compensation)',
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w800),
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () {
                            if (isLinked) {
                              store.unlinkHybridClientSupplier(client.id);
                            } else {
                              store.linkHybridClientSupplier(
                                  client.id, supplier.id);
                            }
                            setD(() {});
                          },
                          icon: Icon(
                              isLinked ? Icons.link_off_rounded : Icons.link_rounded,
                              size: 16),
                          label: Text(isLinked ? 'Délier' : 'Lier ce Tiers'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: p.surfaceAlt,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: p.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Client nous doit (411)',
                                    style: TextStyle(
                                        fontSize: 10.5, color: p.textMuted)),
                                Text(
                                  '+${bal.clientOwes411.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: p.success),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: p.surfaceAlt,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: p.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Nous devons (401)',
                                    style: TextStyle(
                                        fontSize: 10.5, color: p.textMuted)),
                                Text(
                                  '-${bal.weOwe401.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: p.danger),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: p.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: p.primary.withValues(alpha: 0.5)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Solde Net Consolidé',
                                    style: TextStyle(
                                        fontSize: 10.5, color: p.textMuted)),
                                Text(
                                  '${bal.netConsolidated >= 0 ? '+' : ''}${bal.netConsolidated.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: p.primary),
                                ),
                                Text(
                                  bal.netConsolidated > 0.01
                                      ? 'Net à encaisser'
                                      : (bal.netConsolidated < -0.01
                                          ? 'Net à lui payer'
                                          : 'Comptes équilibrés'),
                                  style: TextStyle(
                                      fontSize: 10, color: p.textMuted),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText:
                            'Montant à compenser (Max : ${bal.maxCompensable.toStringAsFixed(0)} MRU — laisser vide pour max)',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Note / Référence factures (optionnel)',
                        hintText: 'Ex: Arrêté de compte fin de mois',
                        isDense: true,
                      ),
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(err!,
                          style: TextStyle(
                              color: p.danger,
                              fontWeight: FontWeight.w800,
                              fontSize: 12)),
                    ],
                    if (lastCompRef != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.success.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: p.success.withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '✅ Pièce $lastCompRef validée (${lastCompAmount.toStringAsFixed(0)} MRU · 0 MRU Trésorerie)',
                                style: TextStyle(
                                    color: p.success,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12),
                              ),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.print_rounded, size: 15),
                              label: const Text('Protocole A4'),
                              onPressed: () {
                                final html = '''
                                  <style>@page { size: A4 portrait; margin: 15mm; }</style>
                                  <div style="font-family:Arial,sans-serif;color:#0f172a;padding:12px;">
                                    <h2 style="margin:0;">${store.tenantName} — AVIS &amp; PROTOCOLE DE COMPENSATION (411 ↔ 401)</h2>
                                    <p style="font-size:11px;color:#475569;">Pièce OD : <b>$lastCompRef</b> · Date : ${DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ')}</p>
                                    <table border="1" cellspacing="0" cellpadding="8" style="width:100%;border-collapse:collapse;font-size:12px;margin-top:10px;">
                                      <tr><td style="background:#f8fafc;width:42%;"><b>Compte Client (411 crédité)</b></td><td>${client.accountRef} — ${client.name}</td></tr>
                                      <tr><td style="background:#f8fafc;"><b>Compte Fournisseur (401 débité)</b></td><td>${store.supplierAccountRef(supplier)} — ${supplier.name}</td></tr>
                                      <tr><td style="background:#f8fafc;"><b>Montant Compensé (Hors Trésorerie)</b></td><td style="font-size:16px;font-weight:900;color:#059669;">${lastCompAmount.toStringAsFixed(0)} MRU</td></tr>
                                      <tr><td style="background:#f8fafc;"><b>Nouveau Solde Client (411)</b></td><td>${bal.clientOwes411.toStringAsFixed(0)} MRU</td></tr>
                                      <tr><td style="background:#f8fafc;"><b>Nouveau Solde Fournisseur (401)</b></td><td>${bal.weOwe401.toStringAsFixed(0)} MRU</td></tr>
                                      <tr><td style="background:#f8fafc;"><b>Solde Net Consolidé Restant</b></td><td><b>${bal.netConsolidated.toStringAsFixed(0)} MRU</b></td></tr>
                                    </table>
                                    <div style="display:flex;justify-content:space-between;gap:20px;margin-top:32px;font-size:11px;">
                                      <div style="flex:1;border:1px dashed #94a3b8;padding:12px;height:70px;border-radius:6px;"><b>Signature &amp; Cachet ${store.tenantName} :</b></div>
                                      <div style="flex:1;border:1px dashed #94a3b8;padding:12px;height:70px;border-radius:6px;"><b>Signature &amp; Cachet ${supplier.name} :</b></div>
                                    </div>
                                  </div>
                                ''';
                                printReportA4Html('Compensation $lastCompRef', html);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.balance_rounded, size: 17),
                label: Text(
                    '⚖️ Compenser (${(double.tryParse(amountCtrl.text.trim()) ?? bal.maxCompensable).toStringAsFixed(0)} MRU)'),
                onPressed: bal.maxCompensable <= 0.01
                    ? null
                    : () {
                        final parsedAmt =
                            double.tryParse(amountCtrl.text.trim());
                        final r = store.compensateClientSupplier(
                          clientId: client.id,
                          supplierId: supplier.id,
                          amountMru: parsedAmt,
                          note: noteCtrl.text,
                        );
                        if (r.error != null) {
                          setD(() => err = r.error);
                          return;
                        }
                        setD(() {
                          err = null;
                          lastCompRef = r.compRef;
                          lastCompAmount =
                              parsedAmt != null && parsedAmt > 0
                                  ? parsedAmt
                                  : bal.maxCompensable;
                          amountCtrl.clear();
                        });
                      },
              ),
            ],
          );
        },
      ),
    );
    amountCtrl.dispose();
    noteCtrl.dispose();
  }

  Widget _buildSuppliersAndPurchases(PosStore store, PosPalette p) {
    final totalDebt = store.restoSuppliers
        .fold<double>(0, (s, sup) => s + sup.balanceDueMru);
    final totalPurchases = store.restoPurchases
        .fold<double>(0, (s, pur) => s + pur.totalTtcMru);
    final unpaidPurchases = store.restoPurchases
        .fold<double>(0, (s, pur) => s + pur.remainingMru);
    final lowStockItems = store.ingredients
        .where((i) => !i.id.startsWith('ing-sub-') && i.currentStock <= i.minStock)
        .toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    selected: _supplierSubTab == 0,
                    onSelected: (_) => setState(() => _supplierSubTab = 0),
                    label: Text(
                        'Fournisseurs (${store.restoSuppliers.length})'),
                  ),
                  ChoiceChip(
                    selected: _supplierSubTab == 1,
                    onSelected: (_) => setState(() => _supplierSubTab = 1),
                    label: Text(
                        'Factures & Réceptions (${store.restoPurchases.length})'),
                  ),
                  ChoiceChip(
                    selected: _supplierSubTab == 2,
                    selectedColor: p.warning.withValues(alpha: 0.25),
                    onSelected: (_) => setState(() => _supplierSubTab = 2),
                    label: Text(
                        '⚠️ Réassortiment Auto (${lowStockItems.length})'),
                  ),
                  ChoiceChip(
                    selected: _supplierSubTab == 3,
                    onSelected: (_) => setState(() => _supplierSubTab = 3),
                    label: Text(store.lang == 'ar'
                        ? '📊 حركة المخزون'
                        : '📊 Mouvement de Stock'),
                  ),
                  ChoiceChip(
                    selected: _supplierSubTab == 4,
                    onSelected: (_) => setState(() => _supplierSubTab = 4),
                    label: Text(store.lang == 'ar'
                        ? '🏬 المخازن والتحويلات'
                        : '🏬 Multi-Dépôts & Transferts'),
                  ),
                  ChoiceChip(
                    selected: _supplierSubTab == 5,
                    onSelected: (_) => setState(() => _supplierSubTab = 5),
                    label: Text(store.lang == 'ar'
                        ? '📦 حالة المخزون (التاريخ والقيمة)'
                        : '📦 État de Stock (Date & Valeur)'),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Builder(builder: (_) {
                    final drafts = BackOfficeDraftStore.load(store.tenantCode,
                        kind: 'PURCHASE');
                    if (drafts.isEmpty) return const SizedBox.shrink();
                    return FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.amber.withValues(alpha: 0.22),
                        foregroundColor: Colors.amber.shade900,
                      ),
                      onPressed: () =>
                          _openDraftsModal(store, kind: 'PURCHASE'),
                      icon: const Icon(Icons.pause_circle_outline_rounded,
                          size: 17),
                      label: Text('⏸️ En attente (${drafts.length})',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    );
                  }),
                  OutlinedButton.icon(
                    onPressed: () => _openSupplierDialog(store),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                    label: const Text('Nouveau Fournisseur'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final n =
                          await showImportSuppliersCsvDialog(context, store);
                      if (n > 0 && mounted) {
                        _toast(
                            '✅ $n fournisseur(s) et leurs soldes initiaux importés !');
                      }
                    },
                    icon: const Icon(Icons.upload_file_rounded, size: 17),
                    label: const Text('Importer Fournisseurs CSV'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _openSupplierOrderDialog(store),
                    icon: const Icon(Icons.assignment_outlined, size: 17),
                    label: const Text('Bon de Commande'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openPurchaseDialog(store),
                    icon: const Icon(Icons.add_shopping_cart_rounded, size: 17),
                    label: const Text('Réception / Facture Achat (PMP)'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.deepOrange,
                      side: const BorderSide(color: Colors.deepOrange),
                    ),
                    onPressed: () =>
                        showQuickSupplierReturnDialog(context, store),
                    icon:
                        const Icon(Icons.assignment_return_rounded, size: 17),
                    label: const Text('Retour Fournisseur'),
                  ),
                  if (store.tenantModule == 'market' ||
                      Uri.base.host.toLowerCase().contains('market.'))
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0EA5E9),
                        side: const BorderSide(color: Color(0xFF0EA5E9)),
                      ),
                      onPressed: () async {
                        final ok = await ensurePermissionOrPin(
                          context,
                          store,
                          permission: PosPermission.runDiagnosticRepair,
                          actionTitle: 'Diagnostic & Réparation Stock',
                        );
                        if (!ok || !context.mounted) return;
                        await showStockDiagnosticRepairDialog(context, store);
                        if (mounted) setState(() {});
                      },
                      icon: const Icon(Icons.health_and_safety_rounded,
                          size: 17),
                      label: Text(
                        store.canCurrent(PosPermission.runDiagnosticRepair)
                            ? 'Diagnostic & Réparation Stock'
                            : '🔒 Diagnostic Stock (PIN)',
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _kpiChip('Fournisseurs actifs', '${store.restoSuppliers.length}',
                  p.primary, p),
              _kpiChip('Volume Achats TTC',
                  '${totalPurchases.toStringAsFixed(0)} MRU', p.accent, p),
              _kpiChip(
                  'Dettes Fournisseurs',
                  '${(totalDebt > unpaidPurchases ? totalDebt : unpaidPurchases).toStringAsFixed(0)} MRU',
                  p.danger,
                  p),
              _kpiChip(
                  'Alertes Stock Bas',
                  '${lowStockItems.length} article(s)',
                  lowStockItems.isEmpty ? p.success : p.warning,
                  p),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _supplierSubTab == 5
                ? StockStatePanel(store: store)
                : _supplierSubTab == 4
                ? MultiDepotPanel(store: store)
                : _supplierSubTab == 3
                ? StockMovementsPanel(store: store)
                : _supplierSubTab == 2
                    ? _buildAutoRestockSuggestions(store, lowStockItems, p)
                    : (_supplierSubTab == 0
                ? (store.restoSuppliers.isEmpty
                    ? Center(
                        child: Text(
                          'Aucun fournisseur enregistré. Cliquez sur "Nouveau Fournisseur".',
                          style: TextStyle(color: p.textMuted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: store.restoSuppliers.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final sup = store.restoSuppliers[idx];
                          final supPurchases = store.restoPurchases
                              .where((pur) =>
                                  pur.supplierId == sup.id ||
                                  pur.supplierName.toLowerCase() ==
                                      sup.name.toLowerCase())
                              .length;
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor:
                                      p.primary.withValues(alpha: 0.14),
                                  child: Icon(Icons.storefront_rounded,
                                      color: p.primary, size: 19),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: p.primary
                                                  .withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                            ),
                                            child: Text(
                                              '401-${sup.id.toString().padLeft(4, '0')}',
                                              style: TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w900,
                                                color: p.primary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Text(sup.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    color: p.textPrimary)),
                                          ),
                                        ],
                                      ),
                                      Text(
                                        '${sup.category} · $supPurchases facture(s)${sup.phone.isNotEmpty ? ' · ${sup.phone}' : ''}${sup.nif.isNotEmpty ? ' · NIF: ${sup.nif}' : ''}',
                                        style: TextStyle(
                                            fontSize: 12, color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      'Dette: ${sup.balanceDueMru.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                        color: sup.balanceDueMru > 0
                                            ? p.danger
                                            : p.success,
                                      ),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Bon de Commande (PDF / WhatsApp)',
                                          icon: Icon(
                                              Icons.assignment_outlined,
                                              size: 18,
                                              color: p.primary),
                                          onPressed: () =>
                                              _openSupplierOrderDialog(
                                                  store,
                                                  initialSupplier: sup),
                                        ),
                                        IconButton(
                                          tooltip: 'Relevé Fournisseur',
                                          icon: const Icon(
                                              Icons.receipt_long_outlined,
                                              size: 18),
                                          onPressed: () =>
                                              _showSupplierStatement(
                                                  store, sup),
                                        ),
                                        IconButton(
                                          tooltip: 'Modifier',
                                          icon: const Icon(Icons.edit_outlined,
                                              size: 18),
                                          onPressed: () => _openSupplierDialog(
                                              store,
                                              existing: sup),
                                        ),
                                        IconButton(
                                          tooltip: 'Supprimer',
                                          icon: Icon(Icons.delete_outline,
                                              size: 18, color: p.danger),
                                          onPressed: () async {
                                            final err = await store
                                                .deleteRestoSupplier(sup.id);
                                            if (err != null) {
                                              _toast(err, isError: true);
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ))
                : _buildPurchasesListWithFilters(store, p)),
          ),
        ],
      ),
    );
  }

  Widget _docStatusBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  Widget _buildInlineDraftCard(
      PosStore store, BackOfficeDraft d, PosPalette p) {
    final dt = d.updatedAt.toLocal();
    final stamp =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade700.withValues(alpha: 0.55), width: 1.4),
      ),
      child: Row(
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
                    _docStatusBadge('⏸️ EN ATTENTE', Colors.amber.shade900),
                    _docStatusBadge(d.docType, p.primary),
                    Text(
                      d.tierName.isNotEmpty ? d.tierName : '(Sans tiers)',
                      style: TextStyle(
                          fontWeight: FontWeight.w900, color: p.textPrimary),
                    ),
                    Text(
                      stamp,
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${d.itemCount} ligne(s) enregistrée(s) en brouillon · Total provisoire : ${d.totalMru.toStringAsFixed(0)} MRU',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.amber.shade800,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.play_arrow_rounded, size: 17),
            label: const Text('Reprendre', style: TextStyle(fontSize: 12)),
            onPressed: () {
              if (d.kind == 'PURCHASE') {
                _openPurchaseDialog(store, resumeDraft: d);
              } else {
                _openInvoiceDialog(
                  store,
                  docType: d.docType,
                  resumeDraft: d,
                );
              }
            },
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Supprimer brouillon',
            icon: Icon(Icons.delete_outline_rounded, size: 18, color: p.danger),
            onPressed: () {
              BackOfficeDraftStore.remove(store.tenantCode, d.id);
              setState(() {});
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPurchasesListWithFilters(PosStore store, PosPalette p) {
    final q = _purSearchQuery.trim().toLowerCase();
    final filtered = store.restoPurchases.where((pur) {
      final st = pur.status.toUpperCase();
      final isPaid = st == 'PAID';
      final isReturned =
          st == 'RETURNED' || pur.docNumber.toUpperCase().startsWith('RET-');
      if (_purStatusFilter == 'ACHAT' && isReturned) return false;
      if (_purStatusFilter == 'RETURNED' && !isReturned) return false;
      if (_purStatusFilter == 'PAID' && (!isPaid || isReturned)) return false;
      if (_purStatusFilter == 'UNPAID' && (isPaid || isReturned)) return false;
      if (!_matchesDocPeriod(pur.docDate, _purPeriodFilter,
          exactDay: _purExactDay)) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${pur.docNumber} ${pur.supplierName} ${pur.notes} ${pur.items.map((e) => e.name).join(' ')}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    final sumTtc = filtered.fold<double>(0, (s, x) => s + x.totalTtcMru);
    final sumRem = filtered.fold<double>(0, (s, x) => s + x.remainingMru);

    ({String filename, String content}) buildPurchasesCsvData() {
      final sb = StringBuffer()
        ..writeln(
            '\uFEFFNumero;Date;Fournisseur;HT (MRU);TVA (MRU);TTC (MRU);Paye (MRU);Reste (MRU);Statut;Mode;Articles');
      for (final pur in filtered) {
        final arts = pur.items
            .map((l) => '${l.name} (${l.qty} ${l.unit})')
            .join(', ')
            .replaceAll('"', '""');
        sb.writeln(
            '"${pur.docNumber}";"${pur.docDate}";"${pur.supplierName.replaceAll('"', '""')}";${pur.subtotalHtMru.toStringAsFixed(0)};${pur.tvaMru.toStringAsFixed(0)};${pur.totalTtcMru.toStringAsFixed(0)};${pur.paidMru.toStringAsFixed(0)};${pur.remainingMru.toStringAsFixed(0)};"${pur.status}";"${pur.payMethod}";"$arts"');
      }
      return (
        filename: 'achats_fournisseurs_$_purPeriodFilter.csv',
        content: sb.toString(),
      );
    }

    void exportPurchasesCsv() {
      final d = buildPurchasesCsvData();
      downloadTextFile(d.filename, d.content);
    }

    String buildPurchasesPdfHtml() {
      const esc = HtmlEscape();
      final rows = filtered
          .map((pur) => '<tr>'
              '<td><b>${esc.convert(pur.docNumber)}</b></td>'
              '<td>${esc.convert(pur.docDate)}</td>'
              '<td>${esc.convert(pur.supplierName)}</td>'
              '<td style="text-align:right;">${pur.totalTtcMru.toStringAsFixed(0)}</td>'
              '<td style="text-align:right;color:#15803d;">${pur.paidMru.toStringAsFixed(0)}</td>'
              '<td style="text-align:right;color:#dc2626;">${pur.remainingMru.toStringAsFixed(0)}</td>'
              '<td>${esc.convert(pur.status)}</td>'
              '</tr>')
          .join('');
      return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:10px;">
  <h2 style="margin:0 0 4px;">Journal Factures & Réceptions Fournisseurs (Entrées Stock) — ${esc.convert(store.tenantName)}</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:10px;">Période : $_purPeriodFilter · Statut : $_purStatusFilter · ${filtered.length} pièce(s) · Total TTC : ${sumTtc.toStringAsFixed(0)} MRU · Reste Dû : ${sumRem.toStringAsFixed(0)} MRU</div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead style="background:#e2e8f0;font-weight:800;">
      <tr><th>N° Pièce</th><th>Date</th><th>Fournisseur</th><th style="text-align:right;">TTC (MRU)</th><th style="text-align:right;">Payé</th><th style="text-align:right;">Reste Dû</th><th>Statut</th></tr>
    </thead>
    <tbody>$rows</tbody>
  </table>
</div>''';
    }

    void exportPurchasesPdf() {
      printReportA4Html('Journal Achats Fournisseurs', buildPurchasesPdfHtml());
    }

    String buildPurchasesWhatsAppMsg() => '''*Factures & Réceptions Fournisseurs (${store.tenantName})*
• Filtre : $_purStatusFilter ($_purPeriodFilter) · ${filtered.length} réception(s)
• Total Achats TTC : *${sumTtc.toStringAsFixed(0)} MRU*
• Reste à Payer : *${sumRem.toStringAsFixed(0)} MRU*''';

    void sharePurchasesWhatsApp() {
      openExternalUrl(
          'https://wa.me/?text=${Uri.encodeComponent(buildPurchasesWhatsAppMsg())}');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final item in [
                ('ALL', 'Toutes', p.primary),
                ('ACHAT', '📦 Achats', const Color(0xFF0EA5E9)),
                ('RETURNED', '↩️ Retours', const Color(0xFFEF4444)),
                ('UNPAID', '⏳ Impayées', const Color(0xFFF59E0B)),
                ('PAID', '✅ Payées', const Color(0xFF10B981)),
                ('DRAFT', '⏸️ En attente', const Color(0xFF8B5CF6)),
              ])
                ChoiceChip(
                  selected: _purStatusFilter == item.$1,
                  selectedColor: item.$3.withValues(alpha: 0.22),
                  backgroundColor: item.$3.withValues(alpha: 0.07),
                  side: BorderSide(
                    color: _purStatusFilter == item.$1
                        ? item.$3
                        : item.$3.withValues(alpha: 0.35),
                    width: _purStatusFilter == item.$1 ? 1.5 : 1,
                  ),
                  checkmarkColor: item.$3,
                  label: Text(
                    item.$2,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: _purStatusFilter == item.$1
                          ? item.$3
                          : p.textPrimary,
                    ),
                  ),
                  onSelected: (_) => setState(() => _purStatusFilter = item.$1),
                ),
              DropdownButton<String>(
                value: _purPeriodFilter,
                underline: const SizedBox.shrink(),
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary),
                items: [
                  const DropdownMenuItem(
                      value: 'TODAY', child: Text("📅 Aujourd'hui")),
                  const DropdownMenuItem(
                      value: 'YESTERDAY', child: Text('📅 Hier')),
                  const DropdownMenuItem(
                      value: 'WEEK', child: Text('📅 7 jours')),
                  const DropdownMenuItem(
                      value: 'MONTH', child: Text('📅 Ce mois')),
                  const DropdownMenuItem(
                      value: 'YEAR', child: Text('📅 Cette année')),
                  DropdownMenuItem(
                      value: 'EXACT',
                      child: Text(_exactDayLabel(_purExactDay))),
                  const DropdownMenuItem(
                      value: 'ALL', child: Text('📅 Toutes dates')),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  if (v == 'EXACT') {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _purExactDay ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null && mounted) {
                      setState(() {
                        _purExactDay = picked;
                        _purPeriodFilter = 'EXACT';
                      });
                    }
                    return;
                  }
                  setState(() => _purPeriodFilter = v);
                },
              ),
              SizedBox(
                width: 270,
                height: 36,
                child: TextField(
                  onChanged: (v) => setState(() => _purSearchQuery = v),
                  onSubmitted: (raw) {
                    final code = raw.trim().toUpperCase();
                    if (code.isEmpty) return;
                    RestoPurchase? hit;
                    for (final pur in store.restoPurchases) {
                      if (pur.docNumber.trim().toUpperCase() == code) {
                        hit = pur;
                        break;
                      }
                    }
                    hit ??= filtered.length == 1 ? filtered.first : null;
                    if (hit != null) {
                      _showA4PurchasePreview(store, hit);
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              'Pièce d’achat / BR « $code » introuvable.'),
                        ),
                      );
                    }
                  },
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.qr_code_scanner_rounded,
                        size: 17, color: Color(0xFF0EA5E9)),
                    hintText: 'Scanner Code-Barres / N° / Fournisseur...',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              _kpiChip('${filtered.length} pièce(s)',
                  '${sumTtc.toStringAsFixed(0)} MRU', p.primary, p),
              if (sumRem > 0)
                _kpiChip('Reste Dû', '${sumRem.toStringAsFixed(0)} MRU',
                    p.danger, p),
              OutlinedButton.icon(
                onPressed: exportPurchasesCsv,
                icon: const Icon(Icons.table_chart_rounded, size: 15),
                label: const Text('Excel/CSV', style: TextStyle(fontSize: 11.5)),
              ),
              OutlinedButton.icon(
                onPressed: exportPurchasesPdf,
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                label: const Text('PDF', style: TextStyle(fontSize: 11.5)),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => showWhatsAppShareChooser(
                  context: context,
                  title: 'Journal Achats Fournisseurs',
                  onOpenWhatsApp: sharePurchasesWhatsApp,
                  onExportPdf: exportPurchasesPdf,
                  onExportCsv: exportPurchasesCsv,
                  messageText: buildPurchasesWhatsAppMsg(),
                  tenantCode: store.tenantCode,
                  buildPdfHtml: buildPurchasesPdfHtml,
                  buildCsvData: buildPurchasesCsvData,
                ),
                icon: const Icon(Icons.share_rounded, size: 15),
                label: const Text('WhatsApp', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Builder(builder: (_) {
            final pendingDrafts = (_purStatusFilter == 'ALL' ||
                    _purStatusFilter == 'DRAFT')
                ? BackOfficeDraftStore.load(store.tenantCode, kind: 'PURCHASE')
                    .where((d) =>
                        q.isEmpty ||
                        d.tierName.toLowerCase().contains(q))
                    .toList()
                : <BackOfficeDraft>[];
            final visiblePurchases =
                _purStatusFilter == 'DRAFT' ? <RestoPurchase>[] : filtered;
            final totalItems = pendingDrafts.length + visiblePurchases.length;
            if (totalItems == 0) {
              return Center(
                child: Text(
                  store.restoPurchases.isEmpty && pendingDrafts.isEmpty
                      ? 'Aucune facture d\'achat enregistrée.'
                      : 'Aucune facture d\'achat ne correspond à ces filtres.',
                  style: TextStyle(color: p.textMuted),
                ),
              );
            }
            return ListView.separated(
              itemCount: totalItems,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                if (idx < pendingDrafts.length) {
                  return _buildInlineDraftCard(store, pendingDrafts[idx], p);
                }
                final pur = visiblePurchases[idx - pendingDrafts.length];
                final isPaid = pur.status == 'PAID';
                final isPartial = pur.status == 'PARTIAL';
                final isReturned = pur.status.toUpperCase() == 'RETURNED';
                final statusColor = isReturned
                    ? Colors.redAccent
                    : (isPaid
                        ? p.success
                        : (isPartial ? Colors.blue : Colors.deepOrange));
                final statusLbl = isReturned
                    ? (pur.docNumber.startsWith('RET-')
                        ? '↩️ RETOUR FOURN.'
                        : '↩️ ANNULÉ / RETOURNÉ')
                    : (isPaid
                        ? '✅ VALIDÉ · PAYÉ'
                        : (isPartial
                            ? '⏳ VALIDÉ · PARTIEL'
                            : '⏳ VALIDÉ · IMPAYÉ'));
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: statusColor.withValues(alpha: 0.35)),
                  ),
                  child: Row(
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
                                _docStatusBadge(statusLbl, statusColor),
                                Text(pur.docNumber,
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        color: p.textPrimary)),
                                Text(pur.supplierName,
                                    style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: p.primary)),
                                Text(pur.docDateTimeLabel,
                                    style: TextStyle(
                                        fontSize: 11.5, color: p.textMuted)),
                              ],
                            ),
                                const SizedBox(height: 3),
                                Text(
                                  'HT: ${pur.subtotalHtMru.toStringAsFixed(0)} · TVA: ${pur.tvaMru.toStringAsFixed(0)} · Payé: ${pur.paidMru.toStringAsFixed(0)} MRU (${pur.payMethod})',
                                  style: TextStyle(
                                      fontSize: 12, color: p.textMuted),
                                ),
                                if (pur.items.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      'Matières reçues : ${pur.items.map((l) => '${l.name} (${l.qty} ${l.unit} × ${_fmtPrice(l.unitCostMru)})').join(', ')}',
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          color: p.accent,
                                          fontWeight: FontWeight.w600),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${pur.totalTtcMru.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                    color: p.textPrimary),
                              ),
                              const SizedBox(height: 4),
                              if (isReturned)
                                Text('RETOURNÉ',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: p.danger))
                              else if (isPaid)
                                Text('PAYÉ',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: p.success))
                              else
                                FilledButton.tonal(
                                  onPressed: () =>
                                      _openPayPurchaseDialog(store, pur),
                                  child: Text(
                                      'Régler ${pur.remainingMru.toStringAsFixed(0)} MRU'),
                                ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                alignment: WrapAlignment.end,
                                children: [
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () =>
                                        _showA4PurchasePreview(store, pur),
                                    icon: const Icon(Icons.print_outlined,
                                        size: 14),
                                    label: const Text(
                                      'Aperçu / Imprimer',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  if (store.tenantModule.toLowerCase() ==
                                          'market' &&
                                      pur.items.isNotEmpty)
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFF0284C7),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () =>
                                          showReceptionBarcodeLabelsDialog(
                                        context,
                                        store,
                                        docRef: pur.docNumber,
                                        lines: pur.items,
                                      ),
                                      icon: const Icon(Icons.qr_code_2_rounded,
                                          size: 14),
                                      label: const Text(
                                        'Étiquettes (Qté)',
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                  if (!isReturned)
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.redAccent,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () async {
                                        final reasonCtrl = TextEditingController(
                                            text:
                                                'Retour marchandise / Annulation réception');
                                        final ok = await showDialog<bool>(
                                          context: context,
                                          builder: (c2) => AlertDialog(
                                            title: Text(
                                                '↩️ Retour / Annulation · ${pur.docNumber}'),
                                            content: SizedBox(
                                              width: 420,
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const Text(
                                                    'Crée une pièce de Retour Fournisseur (RET-xxx), déduit les quantités du stock et ajuste le solde fournisseur tout en conservant la trace comptable.',
                                                    style: TextStyle(
                                                        fontSize: 12,
                                                        color: Colors.blueGrey),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  TextField(
                                                    controller: reasonCtrl,
                                                    decoration:
                                                        const InputDecoration(
                                                      labelText:
                                                          'Motif du retour / annulation',
                                                      border:
                                                          OutlineInputBorder(),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.of(c2).pop(false),
                                                child: const Text('Annuler'),
                                              ),
                                              FilledButton(
                                                style: FilledButton.styleFrom(
                                                  backgroundColor:
                                                      Colors.redAccent,
                                                ),
                                                onPressed: () =>
                                                    Navigator.of(c2).pop(true),
                                                child: const Text(
                                                    'Confirmer Retour'),
                                              ),
                                            ],
                                          ),
                                        );
                                        final reason = reasonCtrl.text.trim();
                                        reasonCtrl.dispose();
                                        if (ok != true) return;
                                        final err = await store
                                            .createSupplierReturnForPurchase(
                                          pur.id,
                                          reason: reason.isNotEmpty
                                              ? reason
                                              : 'Retour fournisseur',
                                        );
                                        if (err != null) {
                                          _toast(err, isError: true);
                                        } else {
                                          _toast(
                                              '↩️ Retour fournisseur créé + Stock & Solde ajustés !');
                                          if (mounted &&
                                              store.restoPurchases.isNotEmpty) {
                                            _showA4PurchasePreview(store,
                                                store.restoPurchases.first);
                                          }
                                        }
                                      },
                                      icon: const Icon(Icons.undo_rounded,
                                          size: 14),
                                      label: const Text(
                                        'Retour',
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () => _openPurchaseDialog(
                                      store,
                                      initialPurchase: pur,
                                    ),
                                    icon: const Icon(Icons.copy_rounded,
                                        size: 14),
                                    label: const Text(
                                      'Copier',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
          }),
        ),
      ],
    );
  }

  String _fmtPrice(double v) {
    if ((v - v.roundToDouble()).abs() < 0.0001) return v.toStringAsFixed(0);
    final s = v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
    return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
  }

  Future<void> _showA4PurchasePreview(PosStore store, RestoPurchase pur) {
    final words = restoAmountToFrenchWords(pur.totalTtcMru);
    String supPhone = '';
    String supNif = '';
    for (final s in store.restoSuppliers) {
      if ((pur.supplierId != null && s.id == pur.supplierId) ||
          s.name.trim().toLowerCase() ==
              pur.supplierName.trim().toLowerCase()) {
        supPhone = s.phone;
        supNif = s.nif;
        break;
      }
    }

    String buildHtml({required bool a5}) {
      const esc = HtmlEscape();
      final pageSize = a5 ? 'A5 portrait' : 'A4 portrait';
      final pad = a5 ? '14px' : '24px';
      final monogram = store.tenantName.trim().isNotEmpty
          ? store.tenantName.trim().substring(0, 1).toUpperCase()
          : 'F';
      final mktById = {for (final a in store.market.articles) a.id: a};
      final ingById = {for (final i in store.ingredients) i.id: i};
      final rowsHtml = pur.items.isEmpty
          ? '<tr><td colspan="6" style="text-align:center;color:#64748b;padding:10px;">Réception globale sans détail de lignes</td></tr>'
          : pur.items.map((l) {
              final lineTotal = l.qty * l.unitCostMru;
              final mktArt = mktById[l.ingredientId];
              final ingArt = ingById[l.ingredientId];
              final barcode = (mktArt?.primaryBarcode ?? ingArt?.barcode ?? '').trim();
              final sku = (mktArt?.sku ?? ingArt?.sku ?? '').trim();
              final idParts = <String>[
                if (barcode.isNotEmpty) '<b>${esc.convert(barcode)}</b>',
                if (sku.isNotEmpty) '<span style="color:#64748b;">${esc.convert(sku)}</span>',
              ];
              final idHtml = idParts.isEmpty ? '—' : idParts.join('<br/>');
              return '<tr>'
                  '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;font-size:10.5px;font-family:Consolas,monospace;color:#0f172a;">$idHtml</td>'
                  '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;font-weight:600;">${esc.convert(l.name)}</td>'
                  '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:center;">${l.qty.toStringAsFixed(l.qty == l.qty.roundToDouble() ? 0 : 2)}</td>'
                  '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:center;">${esc.convert(l.unit)}</td>'
                  '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:right;">${_fmtPrice(l.unitCostMru)}</td>'
                  '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:800;">${lineTotal.toStringAsFixed(0)} MRU</td>'
                  '</tr>';
            }).join('');
      return '''
<style>
  @page { size: $pageSize; margin: 10mm; }
  body { font-family: "Segoe UI", Arial, sans-serif; color: #0f172a; margin: 0; }
  .sheet { padding: $pad; }
  .hdr { display:flex; justify-content:space-between; align-items:flex-start; border-bottom:2.5px solid #1e3a8a; padding-bottom:12px; margin-bottom:14px; }
  .brand { display:flex; align-items:center; gap:10px; }
  .logo { width:40px; height:40px; border-radius:9px; background:#1e3a8a; color:#fff; font-weight:900; font-size:20px; display:flex; align-items:center; justify-content:center; }
  .co { font-size:18px; font-weight:900; color:#0f172a; }
  .meta { font-size:11px; color:#475569; margin-top:2px; }
  .badge { display:inline-block; background:#1e3a8a; color:#fff; font-weight:900; font-size:12px; padding:5px 11px; border-radius:6px; letter-spacing:0.4px; }
  .sup-box { background:#f8fafc; border:1px solid #cbd5e1; border-radius:8px; padding:10px 14px; margin-bottom:14px; display:flex; justify-content:space-between; font-size:12px; }
  table.items { width:100%; border-collapse:collapse; font-size:12px; margin-bottom:14px; }
  table.items th { background:#1e293b; color:#fff; padding:8px; font-weight:800; }
  .totals { width:290px; margin-left:auto; border-collapse:collapse; font-size:12.5px; }
  .totals td { padding:5px 8px; border-bottom:1px solid #e2e8f0; }
  .totals tr.ttc td { background:#1e3a8a; color:#fff; font-weight:900; font-size:13.5px; border:none; }
  .words { margin-top:12px; font-size:11.5px; color:#334155; font-style:italic; }
  .sigs { display:flex; justify-content:space-between; margin-top:28px; font-size:11px; color:#475569; }
  .sig-col { width:42%; text-align:center; border-top:1px dashed #94a3b8; padding-top:6px; }
</style>
<div class="sheet">
  <div class="hdr">
    <div class="brand">
      <div class="logo">$monogram</div>
      <div>
        <div class="co">${esc.convert(store.tenantName)}</div>
        ${store.storeAddress.isNotEmpty ? '<div class="meta">${esc.convert(store.storeAddress)}</div>' : ''}
        ${store.storePhone.isNotEmpty ? '<div class="meta">Tél: ${esc.convert(store.storePhone)}</div>' : ''}
        ${store.storeNif.isNotEmpty || store.storeRc.isNotEmpty ? '<div class="meta">${store.storeNif.isNotEmpty ? 'NIF: ${esc.convert(store.storeNif)}  ' : ''}${store.storeRc.isNotEmpty ? 'RC: ${esc.convert(store.storeRc)}' : ''}</div>' : ''}
      </div>
    </div>
    <div style="text-align:right;">
      <div class="badge" style="${(pur.docNumber.startsWith('RET-') || pur.totalTtcMru < 0) ? 'background:#dc2626;' : ''}">${(pur.docNumber.startsWith('RET-') || pur.totalTtcMru < 0) ? 'BON DE RETOUR / ANNULATION FOURNISSEUR' : 'BON DE RÉCEPTION / FACTURE ACHAT'}</div>
      <div class="meta" style="margin-top:6px;"><b>N° ${esc.convert(pur.docNumber)}</b></div>
      <div class="meta">Date : ${esc.convert(pur.docDate)}</div>
    </div>
  </div>

  <div class="sup-box">
    <div>
      <div style="font-size:10px;text-transform:uppercase;color:#64748b;font-weight:800;">Fournisseur (401)</div>
      <div style="font-size:14px;font-weight:900;color:#0f172a;">${esc.convert(pur.supplierName)}</div>
      ${supPhone.isNotEmpty ? '<div class="meta">Tél: ${esc.convert(supPhone)}</div>' : ''}
      ${supNif.isNotEmpty ? '<div class="meta">NIF: ${esc.convert(supNif)}</div>' : ''}
    </div>
    <div style="text-align:right;">
      <div style="font-size:10px;text-transform:uppercase;color:#64748b;font-weight:800;">Règlement & Statut</div>
      <div style="font-weight:800;">${esc.convert(pur.payMethod)}</div>
      <div style="font-weight:900;color:${pur.status == 'PAID' ? '#15803d' : '#dc2626'};">${pur.status == 'PAID' ? 'PAYÉ ✓' : 'RESTE DÛ : ${pur.remainingMru.toStringAsFixed(0)} MRU'}</div>
    </div>
  </div>

  <table class="items">
    <thead>
      <tr>
        <th style="text-align:left;width:130px;">Code-barres / Réf</th>
        <th style="text-align:left;">Article / Matière première</th>
        <th style="text-align:center;">Qté</th>
        <th style="text-align:center;">Unité</th>
        <th style="text-align:right;">Coût Unit. (MRU)</th>
        <th style="text-align:right;">Total (MRU)</th>
      </tr>
    </thead>
    <tbody>$rowsHtml</tbody>
  </table>

  <table class="totals">
    <tr><td>Total Hors Taxes (HT)</td><td style="text-align:right;font-weight:700;">${pur.subtotalHtMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td>TVA (16 %)</td><td style="text-align:right;font-weight:700;">${pur.tvaMru.toStringAsFixed(0)} MRU</td></tr>
    <tr class="ttc"><td>TOTAL TTC</td><td style="text-align:right;">${pur.totalTtcMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td>Montant déjà réglé</td><td style="text-align:right;color:#15803d;font-weight:800;">${pur.paidMru.toStringAsFixed(0)} MRU</td></tr>
    <tr><td><b>Reste à payer</b></td><td style="text-align:right;color:${pur.remainingMru > 0.01 ? '#dc2626' : '#15803d'};font-weight:900;">${pur.remainingMru.toStringAsFixed(0)} MRU</td></tr>
  </table>

  <div class="words">Arrêtée la présente pièce d'achat à la somme de : <b>${esc.convert(words)}</b>.</div>
  ${pur.notes.isNotEmpty ? '<div class="meta" style="margin-top:6px;"><b>Notes :</b> ${esc.convert(pur.notes)}</div>' : ''}

  <div class="sigs">
    <div class="sig-col">Réceptionnaire / Magasinier (${esc.convert(store.tenantName)})</div>
    <div class="sig-col">Fournisseur / Livreur (${esc.convert(pur.supplierName)})</div>
  </div>
  ${DocumentBarcodeHelper.buildA4DocumentBarcodeStrip(docNumber: pur.docNumber, docType: 'BON DE RÉCEPTION / ACHAT', storeName: store.tenantName, totalMru: pur.totalTtcMru)}
</div>''';
    }

    String buildPurchaseWhatsappMsg() {
      final sb = StringBuffer()
        ..writeln('*Bon de Réception / Facture Achat · ${pur.docNumber}*')
        ..writeln(store.tenantName)
        ..writeln('• Fournisseur : *${pur.supplierName}*')
        ..writeln('• Date : ${pur.docDate}')
        ..writeln('• *Total TTC : ${pur.totalTtcMru.toStringAsFixed(0)} MRU*')
        ..writeln('• Payé : ${pur.paidMru.toStringAsFixed(0)} MRU (${pur.payMethod})')
        ..writeln('• Reste à payer : *${pur.remainingMru.toStringAsFixed(0)} MRU*');
      if (pur.items.isNotEmpty) {
        sb.writeln('');
        sb.writeln('Articles reçus :');
        for (final l in pur.items) {
          sb.writeln(
              '  · ${l.name} : ${l.qty} ${l.unit} × ${_fmtPrice(l.unitCostMru)} = ${(l.qty * l.unitCostMru).toStringAsFixed(0)} MRU');
        }
      }
      return sb.toString();
    }

    final purDigits = supPhone.replaceAll(RegExp(r'[^0-9]'), '');
    final purFullPhone = purDigits.length == 8 ? '222$purDigits' : purDigits;

    void shareWhatsapp() {
      final msg = buildPurchaseWhatsappMsg();
      final url = purFullPhone.isNotEmpty
          ? 'https://wa.me/$purFullPhone?text=${Uri.encodeComponent(msg)}'
          : 'https://wa.me/?text=${Uri.encodeComponent(msg)}';
      openExternalUrl(url);
    }

    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          '📦 Aperçu Réception / Facture Achat · ${pur.docNumber}',
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
        ),
        content: SizedBox(
          width: 660,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.blueGrey.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: Colors.blueGrey.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(pur.supplierName,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 15)),
                          Text(
                              'Date : ${pur.docDate} · Mode : ${pur.payMethod}',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.blueGrey)),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${pur.totalTtcMru.toStringAsFixed(0)} MRU TTC',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color: Color(0xFF1E3A8A)),
                          ),
                          Text(
                            pur.status == 'PAID'
                                ? 'PAYÉ ✓'
                                : 'Reste : ${pur.remainingMru.toStringAsFixed(0)} MRU',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: pur.status == 'PAID'
                                  ? const Color(0xFF15803D)
                                  : Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (pur.items.isNotEmpty)
                  DataTable(
                    headingRowHeight: 36,
                    dataRowMinHeight: 34,
                    dataRowMaxHeight: 42,
                    columnSpacing: 14,
                    columns: const [
                      DataColumn(
                          label: Text('Article',
                              style: TextStyle(fontWeight: FontWeight.w800))),
                      DataColumn(
                          label: Text('Qté',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                          numeric: true),
                      DataColumn(
                          label: Text('Unité',
                              style: TextStyle(fontWeight: FontWeight.w800))),
                      DataColumn(
                          label: Text('Coût Unit.',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                          numeric: true),
                      DataColumn(
                          label: Text('Total',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                          numeric: true),
                    ],
                    rows: pur.items
                        .map((l) => DataRow(cells: [
                              DataCell(Text(l.name,
                                  style: const TextStyle(fontSize: 12.5))),
                              DataCell(Text(l.qty.toStringAsFixed(
                                  l.qty == l.qty.roundToDouble() ? 0 : 2))),
                              DataCell(Text(l.unit)),
                              DataCell(Text(
                                  '${_fmtPrice(l.unitCostMru)} MRU')),
                              DataCell(Text(
                                '${(l.qty * l.unitCostMru).toStringAsFixed(0)} MRU',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800),
                              )),
                            ]))
                        .toList(),
                  ),
                const Divider(height: 20),
                Text(
                  'HT : ${pur.subtotalHtMru.toStringAsFixed(0)} MRU · TVA : ${pur.tvaMru.toStringAsFixed(0)} MRU · Payé : ${pur.paidMru.toStringAsFixed(0)} MRU · Reste : ${pur.remainingMru.toStringAsFixed(0)} MRU',
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Arrêtée à : $words.',
                  style: const TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: Colors.blueGrey),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fermer'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
            ),
            onPressed: () => showWhatsAppShareChooser(
              context: ctx,
              title: 'Réception ${pur.docNumber}',
              onOpenWhatsApp: shareWhatsapp,
              onExportPdf: () => printReportA4Html(
                  'Réception ${pur.docNumber} (A4)', buildHtml(a5: false)),
              messageText: buildPurchaseWhatsappMsg(),
              phone: purFullPhone,
              tenantCode: store.tenantCode,
              buildPdfHtml: () => buildHtml(a5: false),
            ),
            icon: const Icon(Icons.share_rounded, size: 16),
            label: const Text('WhatsApp'),
          ),
          if (pur.paidMru > 0.01)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                showPaymentReceiptDialog(
                  ctx,
                  store,
                  isSupplier: true,
                  tierName: pur.supplierName,
                  tierPhone: purFullPhone,
                  docNumber: pur.docNumber,
                  amountPaidMru: pur.paidMru,
                  totalDocMru: pur.totalTtcMru,
                  previousPaidMru: 0,
                  payMethod: pur.payMethod,
                  reference: pur.notes,
                );
              },
              icon: const Icon(Icons.receipt_long_rounded, size: 16),
              label: Text('Reçu Règlement (${pur.paidMru.toStringAsFixed(0)} MRU)'),
            ),
          OutlinedButton.icon(
            onPressed: () => printReportA4Html(
                'Réception ${pur.docNumber} (A5)', buildHtml(a5: true)),
            icon: const Icon(Icons.print_rounded, size: 16),
            label: const Text('PDF A5'),
          ),
          FilledButton.icon(
            onPressed: () => printReportA4Html(
                'Réception ${pur.docNumber} (A4)', buildHtml(a5: false)),
            icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
            label: const Text('Imprimer PDF A4'),
          ),
        ],
      ),
    );
  }

  Widget _buildAutoRestockSuggestions(
      PosStore store, List<Ingredient> lowStockItems, PosPalette p) {
    if (lowStockItems.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline_rounded, size: 46, color: p.success),
            const SizedBox(height: 10),
            Text(
              'Tous vos ingrédients sont au-dessus de leur seuil d’alerte !',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              'Vous pouvez tout de même générer un Bon de Commande manuel.',
              style: TextStyle(fontSize: 12.5, color: p.textMuted),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => _openSupplierOrderDialog(store),
              icon: const Icon(Icons.assignment_outlined, size: 18),
              label: const Text('Créer un Bon de Commande Manuel'),
            ),
          ],
        ),
      );
    }

    for (final ing in lowStockItems) {
      _restockQtyByIngId.putIfAbsent(ing.id, () {
        final target = (ing.minStock * 2.5) - ing.currentStock;
        final suggested = target > ing.minStock ? target : (ing.minStock > 0 ? ing.minStock : 5.0);
        return double.parse(suggested.toStringAsFixed(2));
      });
    }

    final selectedItems = lowStockItems
        .where((i) => _restockSelectedIds.isEmpty || _restockSelectedIds.contains(i.id))
        .toList();
    final estimatedTotal = selectedItems.fold<double>(
      0,
      (s, i) => s + ((_restockQtyByIngId[i.id] ?? 1.0) * i.pmpCostMru),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.warning.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.warning.withValues(alpha: 0.45)),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '⚠️ ${lowStockItems.length} ingrédient(s) sous le seuil d’alerte',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13.5,
                        color: p.textPrimary),
                  ),
                  Text(
                    'Sélectionnez les articles à commander · Estimation : ${estimatedTotal.toStringAsFixed(0)} MRU',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: () {
                  final lines = selectedItems
                      .map((i) => <String, dynamic>{
                            'name': i.nameFr,
                            'unit': i.unit,
                            'qty': _restockQtyByIngId[i.id] ?? 1.0,
                            'unitPrice': i.pmpCostMru,
                          })
                      .toList();
                  _openSupplierOrderDialog(store, initialLines: lines);
                },
                icon: const Icon(Icons.assignment_turned_in_rounded, size: 18),
                label: Text(
                    'Générer Bon de Commande (${selectedItems.length} art.)'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
            itemCount: lowStockItems.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, idx) {
              final ing = lowStockItems[idx];
              final checked = _restockSelectedIds.isEmpty ||
                  _restockSelectedIds.contains(ing.id);
              final qty = _restockQtyByIngId[ing.id] ?? 1.0;
              final est = qty * ing.pmpCostMru;
              return Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: checked
                          ? p.primary.withValues(alpha: 0.5)
                          : p.border),
                ),
                child: Row(
                  children: [
                    Checkbox(
                      value: checked,
                      onChanged: (v) {
                        setState(() {
                          if (_restockSelectedIds.isEmpty) {
                            _restockSelectedIds.addAll(
                                lowStockItems.map((e) => e.id));
                          }
                          if (v == true) {
                            _restockSelectedIds.add(ing.id);
                          } else {
                            _restockSelectedIds.remove(ing.id);
                          }
                        });
                      },
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(ing.nameFr,
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: p.textPrimary)),
                          Text(
                            'Stock actuel: ${ing.currentStock.toStringAsFixed(2)} ${ing.unit} · Seuil min: ${ing.minStock.toStringAsFixed(2)} ${ing.unit} · PMP: ${ing.pmpCostMru.toStringAsFixed(0)} MRU',
                            style: TextStyle(fontSize: 11.5, color: p.danger),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Diminuer',
                          icon: const Icon(Icons.remove_circle_outline, size: 20),
                          onPressed: () {
                            setState(() {
                              final next = (qty - 1).clamp(0.5, 9999.0);
                              _restockQtyByIngId[ing.id] =
                                  double.parse(next.toStringAsFixed(2));
                            });
                          },
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: p.surfaceAlt,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            '${qty.toStringAsFixed(qty == qty.roundToDouble() ? 0 : 2)} ${ing.unit}',
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Augmenter',
                          icon: const Icon(Icons.add_circle_outline, size: 20),
                          onPressed: () {
                            setState(() {
                              final next = (qty + 1).clamp(0.5, 9999.0);
                              _restockQtyByIngId[ing.id] =
                                  double.parse(next.toStringAsFixed(2));
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 90,
                      child: Text(
                        '~${est.toStringAsFixed(0)} MRU',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontWeight: FontWeight.w900, color: p.primary),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _openSupplierOrderDialog(
    PosStore store, {
    RestoSupplier? initialSupplier,
    List<Map<String, dynamic>>? initialLines,
  }) async {
    RestoSupplier? selectedSup = initialSupplier ??
        (store.restoSuppliers.isNotEmpty ? store.restoSuppliers.first : null);
    final customSupNameCtrl = TextEditingController(text: selectedSup?.name ?? '');
    final customSupPhoneCtrl =
        TextEditingController(text: selectedSup?.phone ?? '');
    final noteCtrl =
        TextEditingController(text: 'Merci de confirmer la disponibilité et le délai de livraison.');
    final now = DateTime.now();
    final poNumber =
        'BC-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${(now.millisecondsSinceEpoch % 900) + 100}';

    final lines = <Map<String, dynamic>>[
      if (initialLines != null && initialLines.isNotEmpty)
        ...initialLines.map((e) => Map<String, dynamic>.from(e))
      else if (store.ingredients.isNotEmpty)
        {
          'name': store.ingredients.first.nameFr,
          'unit': store.ingredients.first.unit,
          'qty': 5.0,
          'unitPrice': store.ingredients.first.pmpCostMru,
        },
    ];

    final addRefCtrl = TextEditingController();
    final addRefFocus = FocusNode();
    final addNameCtrl = TextEditingController();
    final addUnitCtrl = TextEditingController(text: 'kg');
    final addQtyCtrl = TextEditingController(text: '5');
    final addPriceCtrl = TextEditingController(text: '0');
    String? scanFeedback;

    // Catalogue unifié (Ingrédients + Articles Menu) pour recherche live & scan code-barres/Réf
    final catalogSuggestions = <Map<String, dynamic>>[
      for (final ing in store.ingredients)
        {
          'sku': ing.sku,
          'barcode': ing.barcode,
          'name': ing.nameFr,
          'unit': ing.unit,
          'unitPrice': store.lastPurchasePriceByIngId[ing.id] ?? ing.pmpCostMru,
          'kind': 'Stock',
        },
      for (final item in store.menuItems)
        if (!store.ingredients.any(
            (i) => i.nameFr.trim().toLowerCase() == item.nameFr.trim().toLowerCase()))
          {
            'sku': item.sku,
            'barcode': '',
            'name': item.nameFr,
            'unit': 'u',
            'unitPrice': item.priceMru,
            'kind': 'Menu',
          },
    ];

    String buildWhatsAppText() {
      final supName = customSupNameCtrl.text.trim().isNotEmpty
          ? customSupNameCtrl.text.trim()
          : 'Fournisseur';
      final sb = StringBuffer();
      final bizLabel = (store.tenantModule == 'market' ||
              Uri.base.host.toLowerCase().contains('market.'))
          ? 'Magasin'
          : ((store.tenantModule == 'hotel' ||
                  Uri.base.host.toLowerCase().contains('hotel.'))
              ? 'Hôtel'
              : 'Restaurant');
      sb.writeln('📋 *BON DE COMMANDE $poNumber*');
      sb.writeln('$bizLabel : ${store.tenantName}');
      if (store.storePhone.isNotEmpty) sb.writeln('Tél : ${store.storePhone}');
      sb.writeln('Fournisseur : $supName');
      sb.writeln('Date : ${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}');
      sb.writeln('------------------------');
      double total = 0;
      for (final l in lines) {
        final q = ((l['qty'] as num?)?.toDouble() ?? 0);
        final pr = ((l['unitPrice'] as num?)?.toDouble() ?? 0);
        final sub = q * pr;
        total += sub;
        sb.writeln(
            '• ${l['name']} : ${q.toStringAsFixed(q == q.roundToDouble() ? 0 : 2)} ${l['unit']}${pr > 0 ? ' (~${sub.toStringAsFixed(0)} MRU)' : ''}');
      }
      sb.writeln('------------------------');
      if (total > 0) {
        sb.writeln('*Total estimé : ${total.toStringAsFixed(0)} MRU*');
      }
      if (noteCtrl.text.trim().isNotEmpty) {
        sb.writeln('Note : ${noteCtrl.text.trim()}');
      }
      return sb.toString();
    }

    String buildA4Html() {
      final esc = const HtmlEscape();
      final supName = customSupNameCtrl.text.trim().isNotEmpty
          ? customSupNameCtrl.text.trim()
          : 'Fournisseur';
      final supPhone = customSupPhoneCtrl.text.trim();
      double total = 0;
      final rows = StringBuffer();
      for (final l in lines) {
        final q = ((l['qty'] as num?)?.toDouble() ?? 0);
        final pr = ((l['unitPrice'] as num?)?.toDouble() ?? 0);
        final sub = q * pr;
        total += sub;
        rows.writeln(
            '<tr><td>${esc.convert('${l['name']}')}</td><td class="num">${q.toStringAsFixed(q == q.roundToDouble() ? 0 : 2)} ${esc.convert('${l['unit']}')}</td><td class="num">${pr.toStringAsFixed(0)} MRU</td><td class="num">${sub.toStringAsFixed(0)} MRU</td></tr>');
      }
      return '''
<div class="header">
  <div>
    <h1>${esc.convert(store.tenantName)}</h1>
    <div class="meta">${esc.convert(store.storeAddress)} ${store.storePhone.isNotEmpty ? '· Tél: ${esc.convert(store.storePhone)}' : ''}</div>
    ${store.storeNif.isNotEmpty ? '<div class="meta">NIF: ${esc.convert(store.storeNif)} ${store.storeRc.isNotEmpty ? '· RC: ${esc.convert(store.storeRc)}' : ''}</div>' : ''}
  </div>
  <div style="text-align:right;">
    <div style="font-size:16px;font-weight:900;color:#059669;">BON DE COMMANDE</div>
    <div class="meta"><b>N° ${esc.convert(poNumber)}</b></div>
    <div class="meta">Date: ${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}</div>
  </div>
</div>
<h2>Destinataire / Fournisseur</h2>
<p><b>${esc.convert(supName)}</b>${supPhone.isNotEmpty ? ' · Tél: ${esc.convert(supPhone)}' : ''}${selectedSup != null && selectedSup!.nif.isNotEmpty ? ' · NIF: ${esc.convert(selectedSup!.nif)}' : ''}</p>
<h2>Articles Commandés (${lines.length})</h2>
<table>
  <thead><tr><th>Désignation</th><th class="num">Quantité</th><th class="num">P.U. Estimé</th><th class="num">Total Estimé</th></tr></thead>
  <tbody>
    $rows
    <tr class="total-row"><td colspan="3">TOTAL ESTIMÉ</td><td class="num">${total.toStringAsFixed(0)} MRU</td></tr>
  </tbody>
</table>
${noteCtrl.text.trim().isNotEmpty ? '<p><b>Notes / Livraison :</b> ${esc.convert(noteCtrl.text.trim())}</p>' : ''}
<div style="margin-top:28px;display:flex;justify-content:space-between;">
  <div>Signature ${(store.tenantModule == 'market' || Uri.base.host.toLowerCase().contains('market.')) ? 'Magasin' : ((store.tenantModule == 'hotel' || Uri.base.host.toLowerCase().contains('hotel.')) ? 'Hôtel' : 'Restaurant')}<br/><br/>___________________</div>
  <div>Cachet & Accord Fournisseur<br/><br/>___________________</div>
</div>
''';
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final totalEst = lines.fold<double>(
              0,
              (s, l) =>
                  s +
                  (((l['qty'] as num?)?.toDouble() ?? 0) *
                      ((l['unitPrice'] as num?)?.toDouble() ?? 0)));
          return AlertDialog(
            title: Text('Bon de Commande Fournisseur · $poNumber'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (store.restoSuppliers.isNotEmpty) ...[
                      DropdownButtonFormField<int>(
                        initialValue: selectedSup?.id,
                        decoration: const InputDecoration(
                            labelText: 'Choisir un fournisseur enregistré'),
                        items: store.restoSuppliers
                            .map((s) => DropdownMenuItem<int>(
                                value: s.id,
                                child: Text('${s.name} (${s.phone})')))
                            .toList(),
                        onChanged: (v) {
                          final found = store.restoSuppliers
                              .where((s) => s.id == v)
                              .firstOrNull;
                          if (found != null) {
                            setD(() {
                              selectedSup = found;
                              customSupNameCtrl.text = found.name;
                              customSupPhoneCtrl.text = found.phone;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: customSupNameCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Nom Fournisseur', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: customSupPhoneCtrl,
                            decoration: const InputDecoration(
                                labelText: 'WhatsApp / Tél (ex: 36322225)',
                                isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('Lignes du Bon de Commande',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    ...lines.asMap().entries.map((entry) {
                      final i = entry.key;
                      final l = entry.value;
                      final refTag = '${l['ref'] ?? ''}'.trim();
                      return Card(
                        margin: const EdgeInsets.only(bottom: 4),
                        child: ListTile(
                          dense: true,
                          title: Text(
                              refTag.isNotEmpty
                                  ? '[$refTag] ${l['name']}'
                                  : '${l['name']}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                              '${l['qty']} ${l['unit']} × ${(l['unitPrice'] as num).toStringAsFixed(0)} MRU'),
                          trailing: IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setD(() => lines.removeAt(i)),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                    // 🔫 Champ Scanner Code-Barres / Référence SKU (ajout direct au scan)
                    TextField(
                      controller: addRefCtrl,
                      focusNode: addRefFocus,
                      decoration: const InputDecoration(
                        labelText: '🔫 Scanner Code-barres ou saisir Référence (Entrée)',
                        hintText: 'Scannez le code-barres ou tapez SKU puis Entrée...',
                        prefixIcon: Icon(Icons.qr_code_scanner_rounded, size: 18),
                        isDense: true,
                      ),
                      onSubmitted: (raw) {
                        final q = raw.trim().toLowerCase();
                        if (q.isEmpty) return;
                        final found = catalogSuggestions.where((c) {
                          final bc = '${c['barcode'] ?? ''}'.trim().toLowerCase();
                          final sku = '${c['sku'] ?? ''}'.trim().toLowerCase();
                          return (bc.isNotEmpty && bc == q) ||
                              (sku.isNotEmpty && sku == q);
                        }).firstOrNull;
                        if (found != null) {
                          final qty =
                              double.tryParse(addQtyCtrl.text.trim()) ?? 1.0;
                          final refCode = '${found['barcode'] ?? ''}'.trim().isNotEmpty
                              ? '${found['barcode']}'
                              : '${found['sku'] ?? ''}';
                          setD(() {
                            final existingIdx = lines.indexWhere((l) =>
                                '${l['name']}'.toLowerCase() ==
                                '${found['name']}'.toLowerCase());
                            if (existingIdx != -1) {
                              lines[existingIdx]['qty'] =
                                  ((lines[existingIdx]['qty'] as num?)?.toDouble() ?? 0) +
                                      (qty > 0 ? qty : 1.0);
                            } else {
                              lines.add({
                                'ref': refCode,
                                'name': found['name'],
                                'unit': found['unit'],
                                'qty': qty > 0 ? qty : 1.0,
                                'unitPrice':
                                    ((found['unitPrice'] as num?)?.toDouble() ?? 0.0),
                              });
                            }
                            scanFeedback = '✅ Ajouté au scan : ${found['name']}';
                            addRefCtrl.clear();
                          });
                        } else {
                          setD(() {
                            scanFeedback =
                                '⚠️ Aucun article avec le code/réf "$raw" — tapez la désignation ci-dessous.';
                          });
                        }
                        addRefFocus.requestFocus();
                      },
                    ),
                    if (scanFeedback != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        scanFeedback!,
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: addNameCtrl,
                            onChanged: (_) => setD(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Désignation (tapez 1-3 lettres ex: L, LA, LAI...)',
                              prefixIcon: Icon(Icons.search_rounded, size: 17),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: addQtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Qté', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: addUnitCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Unité', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: addPriceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'P.U.', isDense: true),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Ajouter ligne',
                          icon: const Icon(Icons.add_circle_rounded,
                              color: Colors.green),
                          onPressed: () {
                            if (addNameCtrl.text.trim().isEmpty) return;
                            setD(() {
                              lines.add({
                                'ref': addRefCtrl.text.trim(),
                                'name': addNameCtrl.text.trim(),
                                'unit': addUnitCtrl.text.trim().isEmpty
                                    ? 'u'
                                    : addUnitCtrl.text.trim(),
                                'qty': double.tryParse(addQtyCtrl.text.trim()) ??
                                    1.0,
                                'unitPrice':
                                    double.tryParse(addPriceCtrl.text.trim()) ??
                                        0.0,
                              });
                              addNameCtrl.clear();
                              addRefCtrl.clear();
                              scanFeedback = null;
                            });
                          },
                        ),
                      ],
                    ),
                    // 🔍 Liste déroulante live de suggestions dès la 1ère lettre tapée
                    Builder(builder: (_) {
                      final q = addNameCtrl.text.trim().toLowerCase();
                      if (q.isEmpty) return const SizedBox.shrink();
                      final matches = catalogSuggestions.where((c) {
                        final nm = '${c['name']}'.toLowerCase();
                        final sku = '${c['sku'] ?? ''}'.toLowerCase();
                        final bc = '${c['barcode'] ?? ''}'.toLowerCase();
                        return nm.contains(q) || sku.contains(q) || bc.contains(q);
                      }).toList()
                        ..sort((a, b) {
                          final aStarts = '${a['name']}'.toLowerCase().startsWith(q) ? 0 : 1;
                          final bStarts = '${b['name']}'.toLowerCase().startsWith(q) ? 0 : 1;
                          return aStarts.compareTo(bStarts);
                        });
                      if (matches.isEmpty) return const SizedBox.shrink();
                      return Container(
                        margin: const EdgeInsets.only(top: 6),
                        constraints: const BoxConstraints(maxHeight: 165),
                        decoration: BoxDecoration(
                          color: Theme.of(ctx).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: Theme.of(ctx).colorScheme.primary.withValues(alpha: 0.4)),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: matches.length > 8 ? 8 : matches.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final m = matches[idx];
                            final sku = '${m['sku'] ?? ''}'.trim();
                            final bc = '${m['barcode'] ?? ''}'.trim();
                            final refLabel = [
                              if (sku.isNotEmpty) 'Réf: $sku',
                              if (bc.isNotEmpty) 'CB: $bc',
                            ].join(' · ');
                            final pu = ((m['unitPrice'] as num?)?.toDouble() ?? 0.0);
                            return ListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              title: Text(
                                '${m['name']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12.5),
                              ),
                              subtitle: Text(
                                '${refLabel.isNotEmpty ? '$refLabel · ' : ''}${m['unit']} · ${pu.toStringAsFixed(0)} MRU',
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: const Icon(Icons.touch_app_rounded,
                                  size: 16, color: Colors.teal),
                              onTap: () {
                                setD(() {
                                  addNameCtrl.text = '${m['name']}';
                                  addRefCtrl.text = bc.isNotEmpty ? bc : sku;
                                  addUnitCtrl.text = '${m['unit']}';
                                  addPriceCtrl.text = pu.toStringAsFixed(0);
                                  scanFeedback = null;
                                });
                              },
                            );
                          },
                        ),
                      );
                    }),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Note / Délai souhaité', isDense: true),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Total estimé : ${totalEst.toStringAsFixed(0)} MRU (${lines.length} ligne(s))',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
              OutlinedButton.icon(
                onPressed: lines.isEmpty
                    ? null
                    : () {
                        printReportA4Html(
                          'Bon de Commande $poNumber',
                          buildA4Html(),
                        );
                        _toast('Bon de Commande A4 ouvert pour impression / PDF.');
                      },
                icon: const Icon(Icons.print_rounded, size: 17),
                label: const Text('Imprimer / PDF A4'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
                onPressed: lines.isEmpty
                    ? null
                    : () {
                        final txt = buildWhatsAppText();
                        final digits = customSupPhoneCtrl.text
                            .replaceAll(RegExp(r'[^0-9]'), '');
                        final fullPhone =
                            digits.length == 8 ? '222$digits' : digits;
                        final url = fullPhone.isNotEmpty
                            ? 'https://wa.me/$fullPhone?text=${Uri.encodeComponent(txt)}'
                            : 'https://wa.me/?text=${Uri.encodeComponent(txt)}';
                        Clipboard.setData(ClipboardData(text: txt));
                        openExternalUrl(url);
                        _toast('Bon de commande prêt sur WhatsApp (et copié).');
                      },
                icon: const Icon(Icons.chat_rounded, size: 17),
                label: const Text('Envoyer WhatsApp'),
              ),
            ],
          );
        },
      ),
    );
    customSupNameCtrl.dispose();
    customSupPhoneCtrl.dispose();
    noteCtrl.dispose();
    addNameCtrl.dispose();
    addUnitCtrl.dispose();
    addQtyCtrl.dispose();
    addPriceCtrl.dispose();
  }

  // =========================================================================
  // 2. FACTURATION B2B / TRAITEUR MULTI-LIGNES + APERÇU FACTURE A4 PRO
  // =========================================================================

  Widget _buildB2bInvoices(PosStore store, PosPalette p) {
    final q = _invSearchQuery.trim().toLowerCase();
    final filteredInvoices = store.restoInvoices.where((inv) {
      if (_invTypeFilter != 'ALL' &&
          inv.docType.toUpperCase() != _invTypeFilter) {
        return false;
      }
      final st = inv.status.toUpperCase();
      if (_invStatusFilter == 'PAID' && st != 'PAID') return false;
      if (_invStatusFilter == 'UNPAID' && (st == 'PAID' || st == 'CONVERTED')) {
        return false;
      }
      if (_invStatusFilter == 'CONVERTED' && st != 'CONVERTED') return false;
      if (!_matchesDocPeriod(inv.docDate, _invPeriodFilter,
          exactDay: _invExactDay)) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${inv.docNumber} ${inv.clientName} ${inv.clientPhone} ${inv.docType} ${inv.items.map((e) => e.label).join(' ')}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    final totalB2b = filteredInvoices
        .where((i) => i.docType == 'FACTURE')
        .fold<double>(0, (s, i) => s + i.totalTtcMru);
    final totalRemaining = filteredInvoices
        .where((i) => i.docType == 'FACTURE')
        .fold<double>(0, (s, i) => s + i.remainingMru);
    final countDevis =
        filteredInvoices.where((i) => i.docType == 'DEVIS' && i.status != 'CONVERTED').length;
    final countBl =
        filteredInvoices.where((i) => i.docType == 'BL' && i.status != 'CONVERTED').length;

    ({String filename, String content}) buildInvoicesCsvData() {
      final sb = StringBuffer()
        ..writeln(
            '\uFEFFType;Numero;Date;Client;Telephone;HT (MRU);TVA (MRU);TTC (MRU);Paye (MRU);Reste (MRU);Statut;Mode');
      for (final i in filteredInvoices) {
        sb.writeln(
            '"${i.docType}";"${i.docNumber}";"${i.docDate}";"${i.clientName.replaceAll('"', '""')}";"${i.clientPhone}";${i.subtotalHtMru.toStringAsFixed(0)};${i.tvaMru.toStringAsFixed(0)};${i.totalTtcMru.toStringAsFixed(0)};${i.paidMru.toStringAsFixed(0)};${i.remainingMru.toStringAsFixed(0)};"${i.status}";"${i.payMethod}"');
      }
      return (
        filename: 'facturation_b2b_${_invTypeFilter.toLowerCase()}.csv',
        content: sb.toString(),
      );
    }

    void exportInvoicesCsv() {
      final d = buildInvoicesCsvData();
      downloadTextFile(d.filename, d.content);
    }

    String buildInvoicesPdfHtml() {
      const esc = HtmlEscape();
      final rows = filteredInvoices
          .map((i) => '<tr>'
              '<td><b>${esc.convert(i.docType)}</b></td>'
              '<td>${esc.convert(i.docNumber)}</td>'
              '<td>${esc.convert(i.docDate)}</td>'
              '<td>${esc.convert(i.clientName)}</td>'
              '<td style="text-align:right;">${i.totalTtcMru.toStringAsFixed(0)}</td>'
              '<td style="text-align:right;color:#15803d;">${i.paidMru.toStringAsFixed(0)}</td>'
              '<td style="text-align:right;color:#dc2626;">${i.remainingMru.toStringAsFixed(0)}</td>'
              '<td>${esc.convert(i.status)}</td>'
              '</tr>')
          .join('');
      return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:10px;">
  <h2 style="margin:0 0 4px;">Journal Facturation Ventes (Devis · BL · Factures) — ${esc.convert(store.tenantName)}</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:10px;">Filtre : $_invTypeFilter · Période : $_invPeriodFilter · ${filteredInvoices.length} document(s) · Factures TTC : ${totalB2b.toStringAsFixed(0)} MRU · Créances : ${totalRemaining.toStringAsFixed(0)} MRU</div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead style="background:#e2e8f0;font-weight:800;">
      <tr><th>Type</th><th>N° Pièce</th><th>Date</th><th>Client</th><th style="text-align:right;">TTC (MRU)</th><th style="text-align:right;">Réglé</th><th style="text-align:right;">Reste</th><th>Statut</th></tr>
    </thead>
    <tbody>$rows</tbody>
  </table>
</div>''';
    }

    void exportInvoicesPdf() {
      printReportA4Html('Journal Facturation Ventes', buildInvoicesPdfHtml());
    }

    String buildInvoicesWhatsAppMsg() => '''*Facturation Ventes (${store.tenantName})*
• Filtre : $_invTypeFilter ($_invPeriodFilter) · ${filteredInvoices.length} doc(s)
• Factures B2B TTC : *${totalB2b.toStringAsFixed(0)} MRU*
• Créances restantes : *${totalRemaining.toStringAsFixed(0)} MRU*
• Devis en cours : $countDevis · BL en cours : $countBl''';

    void shareInvoicesWhatsApp() {
      openExternalUrl(
          'https://wa.me/?text=${Uri.encodeComponent(buildInvoicesWhatsAppMsg())}');
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _kpiChip('Factures B2B TTC',
                      '${totalB2b.toStringAsFixed(0)} MRU', p.primary, p),
                  _kpiChip('Créances Clients B2B',
                      '${totalRemaining.toStringAsFixed(0)} MRU', p.warning, p),
                  _kpiChip('Devis / BL en cours', '$countDevis / $countBl', p.accent, p),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Builder(builder: (_) {
                    final drafts = BackOfficeDraftStore.load(store.tenantCode,
                        kind: 'INVOICE');
                    if (drafts.isEmpty) return const SizedBox.shrink();
                    return FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.amber.withValues(alpha: 0.22),
                        foregroundColor: Colors.amber.shade900,
                      ),
                      onPressed: () =>
                          _openDraftsModal(store, kind: 'INVOICE'),
                      icon: const Icon(Icons.pause_circle_outline_rounded,
                          size: 17),
                      label: Text('⏸️ En attente (${drafts.length})',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    );
                  }),
                  if (store.tenantModule == 'market' ||
                      Uri.base.host.toLowerCase().contains('market.'))
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0284C7),
                        side: const BorderSide(color: Color(0xFF0EA5E9)),
                      ),
                      onPressed: () async {
                        await showDialog<void>(
                          context: context,
                          barrierColor: Colors.transparent,
                          builder: (_) => MarketCatalogView(
                            store: store,
                            launchDraftsModalOnly: true,
                          ),
                        );
                        if (mounted) setState(() {});
                      },
                      icon: Icon(
                        store.market.reserveStockOnDraftInvoices
                            ? Icons.lock_clock_rounded
                            : Icons.receipt_long_outlined,
                        size: 17,
                      ),
                      label: Text(
                        'BL / Factures Ouverts (${store.market.openDraftOrders.length})',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        _openInvoiceDialog(store, docType: 'DEVIS'),
                    icon: const Icon(Icons.request_quote_outlined, size: 17),
                    label: const Text('Nouveau Devis'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _openInvoiceDialog(store, docType: 'BL'),
                    icon: const Icon(Icons.local_shipping_outlined, size: 17),
                    label: const Text('Nouveau BL'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEF4444),
                      side: const BorderSide(color: Color(0xFFEF4444)),
                    ),
                    onPressed: () =>
                        _openInvoiceDialog(store, docType: 'AVOIR'),
                    icon: const Icon(Icons.assignment_return_rounded, size: 17),
                    label: const Text('Nouvel Avoir',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  ElevatedButton.icon(
                    onPressed: () =>
                        _openInvoiceDialog(store, docType: 'FACTURE'),
                    icon: const Icon(Icons.receipt_rounded, size: 17),
                    label: const Text('Nouvelle Facture A4 B2B'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Filter bar: Type + Period + Status + Search + Excel/PDF/WhatsApp
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final item in [
                  ('ALL', 'Tous', p.primary),
                  ('FACTURE', '🧾 Factures', const Color(0xFF10B981)),
                  ('AVOIR', '↩️ Avoirs', const Color(0xFFEF4444)),
                  ('BL', '🚚 BL', const Color(0xFF0EA5E9)),
                  ('DEVIS', '📋 Devis', const Color(0xFFF59E0B)),
                ])
                  ChoiceChip(
                    selected: _invTypeFilter == item.$1,
                    selectedColor: item.$3.withValues(alpha: 0.22),
                    backgroundColor: item.$3.withValues(alpha: 0.07),
                    side: BorderSide(
                      color: _invTypeFilter == item.$1
                          ? item.$3
                          : item.$3.withValues(alpha: 0.35),
                      width: _invTypeFilter == item.$1 ? 1.5 : 1,
                    ),
                    checkmarkColor: item.$3,
                    label: Text(
                      item.$2,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _invTypeFilter == item.$1
                            ? item.$3
                            : p.textPrimary,
                      ),
                    ),
                    onSelected: (_) => setState(() => _invTypeFilter = item.$1),
                  ),
                const SizedBox(width: 4),
                DropdownButton<String>(
                  value: _invPeriodFilter,
                  underline: const SizedBox.shrink(),
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary),
                  items: [
                    const DropdownMenuItem(
                        value: 'TODAY', child: Text("📅 Aujourd'hui")),
                    const DropdownMenuItem(
                        value: 'YESTERDAY', child: Text('📅 Hier')),
                    const DropdownMenuItem(
                        value: 'WEEK', child: Text('📅 7 jours')),
                    const DropdownMenuItem(
                        value: 'MONTH', child: Text('📅 Ce mois')),
                    const DropdownMenuItem(
                        value: 'YEAR', child: Text('📅 Cette année')),
                    DropdownMenuItem(
                        value: 'EXACT',
                        child: Text(_exactDayLabel(_invExactDay))),
                    const DropdownMenuItem(
                        value: 'ALL', child: Text('📅 Toutes dates')),
                  ],
                  onChanged: (v) async {
                    if (v == null) return;
                    if (v == 'EXACT') {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _invExactDay ?? DateTime.now(),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _invExactDay = picked;
                          _invPeriodFilter = 'EXACT';
                        });
                      }
                      return;
                    }
                    setState(() => _invPeriodFilter = v);
                  },
                ),
                DropdownButton<String>(
                  value: _invStatusFilter,
                  underline: const SizedBox.shrink(),
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary),
                  items: const [
                    DropdownMenuItem(value: 'ALL', child: Text('Tous statuts')),
                    DropdownMenuItem(value: 'DRAFT', child: Text('⏸️ En attente')),
                    DropdownMenuItem(value: 'UNPAID', child: Text('⏳ Impayés / En cours')),
                    DropdownMenuItem(value: 'PAID', child: Text('✅ Encaissés')),
                    DropdownMenuItem(value: 'CONVERTED', child: Text('✓ Convertis')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _invStatusFilter = v);
                  },
                ),
                SizedBox(
                  width: 270,
                  height: 36,
                  child: TextField(
                    onChanged: (v) => setState(() => _invSearchQuery = v),
                    onSubmitted: (raw) {
                      final code = raw.trim().toUpperCase();
                      if (code.isEmpty) return;
                      RestoB2bInvoice? hit;
                      for (final inv in store.restoInvoices) {
                        if (inv.docNumber.trim().toUpperCase() == code) {
                          hit = inv;
                          break;
                        }
                      }
                      hit ??= () {
                        final matches = store.restoInvoices
                            .where((inv) =>
                                inv.docNumber
                                    .trim()
                                    .toUpperCase()
                                    .contains(code) ||
                                inv.clientName
                                    .trim()
                                    .toUpperCase()
                                    .contains(code))
                            .toList();
                        return matches.length == 1 ? matches.first : null;
                      }();
                      if (hit != null) {
                        _showA4InvoicePreview(store, hit);
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content:
                                Text('Document « $code » introuvable.'),
                          ),
                        );
                      }
                    },
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.qr_code_scanner_rounded,
                          size: 17, color: Color(0xFF0EA5E9)),
                      hintText: 'Scanner Code-Barres / N° / Client...',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: exportInvoicesCsv,
                  icon: const Icon(Icons.table_chart_rounded, size: 15),
                  label: const Text('Excel/CSV', style: TextStyle(fontSize: 11.5)),
                ),
                OutlinedButton.icon(
                  onPressed: exportInvoicesPdf,
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                  label: const Text('PDF', style: TextStyle(fontSize: 11.5)),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => showWhatsAppShareChooser(
                    context: context,
                    title: 'Journal Facturation Ventes',
                    onOpenWhatsApp: shareInvoicesWhatsApp,
                    onExportPdf: exportInvoicesPdf,
                    onExportCsv: exportInvoicesCsv,
                    messageText: buildInvoicesWhatsAppMsg(),
                    tenantCode: store.tenantCode,
                    buildPdfHtml: buildInvoicesPdfHtml,
                    buildCsvData: buildInvoicesCsvData,
                  ),
                  icon: const Icon(Icons.share_rounded, size: 15),
                  label: const Text('WhatsApp', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Builder(builder: (_) {
              final pendingDrafts = (_invStatusFilter == 'ALL' ||
                      _invStatusFilter == 'DRAFT')
                  ? BackOfficeDraftStore.load(store.tenantCode, kind: 'INVOICE')
                      .where((d) {
                        if (_invTypeFilter != 'ALL' &&
                            d.docType.toUpperCase() != _invTypeFilter) {
                          return false;
                        }
                        if (q.isNotEmpty &&
                            !d.tierName.toLowerCase().contains(q)) {
                          return false;
                        }
                        return true;
                      })
                      .toList()
                  : <BackOfficeDraft>[];
              final visibleInvoices =
                  _invStatusFilter == 'DRAFT' ? <RestoB2bInvoice>[] : filteredInvoices;
              final totalItems = pendingDrafts.length + visibleInvoices.length;
              if (totalItems == 0) {
                return Center(
                  child: Text(
                    store.restoInvoices.isEmpty && pendingDrafts.isEmpty
                        ? 'Aucune facture B2B / Traiteur. Créez un devis ou une facture multi-lignes avec aperçu A4.'
                        : 'Aucun document ne correspond à ces filtres.',
                    style: TextStyle(color: p.textMuted),
                  ),
                );
              }
              final sumHt = visibleInvoices.fold<double>(
                  0, (s, i) => s + i.subtotalHtMru);
              final sumTva =
                  visibleInvoices.fold<double>(0, (s, i) => s + i.tvaMru);
              final sumTtc =
                  visibleInvoices.fold<double>(0, (s, i) => s + i.totalTtcMru);

              Widget hdrCell(String text,
                  {int? flex,
                  double? width,
                  TextAlign align = TextAlign.left}) {
                final child = Text(
                  text,
                  textAlign: align,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: p.textMuted,
                    letterSpacing: 0.3,
                  ),
                );
                if (width != null) return SizedBox(width: width, child: child);
                return Expanded(flex: flex ?? 2, child: child);
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (pendingDrafts.isNotEmpty) ...[
                    ...pendingDrafts.map(
                      (d) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildInlineDraftCard(store, d, p),
                      ),
                    ),
                  ],
                  if (visibleInvoices.isNotEmpty)
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            // ── En-tête Tableau ERP Aligné ──
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: p.primary.withValues(alpha: 0.08),
                                border: Border(
                                    bottom: BorderSide(color: p.border)),
                              ),
                              child: Row(
                                children: [
                                  hdrCell('TYPE', width: 82),
                                  const SizedBox(width: 8),
                                  hdrCell('N° DOCUMENT', width: 118),
                                  const SizedBox(width: 8),
                                  hdrCell('DATE & HEURE', width: 128),
                                  const SizedBox(width: 8),
                                  hdrCell('CLIENT & ARTICLES', flex: 5),
                                  const SizedBox(width: 8),
                                  hdrCell('HT (MRU)',
                                      width: 86, align: TextAlign.right),
                                  const SizedBox(width: 8),
                                  hdrCell('TVA (MRU)',
                                      width: 78, align: TextAlign.right),
                                  const SizedBox(width: 8),
                                  hdrCell('TOTAL TTC',
                                      width: 102, align: TextAlign.right),
                                  const SizedBox(width: 10),
                                  hdrCell('STATUT',
                                      width: 146, align: TextAlign.center),
                                  const SizedBox(width: 8),
                                  hdrCell('ACTIONS',
                                      width: 225, align: TextAlign.right),
                                ],
                              ),
                            ),
                            // ── Lignes Alignées ──
                            Expanded(
                              child: ListView.separated(
                                itemCount: visibleInvoices.length,
                                separatorBuilder: (_, _) => Divider(
                                    height: 1,
                                    color: p.border.withValues(alpha: 0.65)),
                                itemBuilder: (_, idx) {
                                  final inv = visibleInvoices[idx];
                                  final isPaid = inv.status == 'PAID';
                                  final isPartial = inv.status == 'PARTIAL';
                                  final isConverted =
                                      inv.status.toUpperCase() == 'CONVERTED';
                                  final isAvoir =
                                      inv.docType.toUpperCase() == 'AVOIR';
                                  final isCredited =
                                      inv.status.toUpperCase() == 'CREDITED';
                                  final isDevis = inv.docType == 'DEVIS';
                                  final canDeleteDoc =
                                      store.allowModifyValidatedInvoices ||
                                          (!isConverted &&
                                              !isCredited &&
                                              !isAvoir &&
                                              inv.docType.toUpperCase() !=
                                                  'FACTURE');
                                  final statusColor = (isAvoir || isCredited)
                                      ? Colors.redAccent
                                      : (isConverted
                                          ? Colors.teal
                                          : (isPaid
                                              ? p.success
                                              : (isPartial
                                                  ? Colors.blue
                                                  : (isDevis
                                                      ? Colors.indigo
                                                      : Colors.deepOrange))));
                                  final statusLbl = isAvoir
                                      ? '↩️ AVOIR'
                                      : (isCredited
                                          ? '↩️ AVOIR ÉMIS'
                                          : (isConverted
                                              ? '✓ CONVERTI'
                                              : (isPaid
                                                  ? '✅ ENCAISSÉ'
                                                  : (isPartial
                                                      ? '⏳ PARTIEL'
                                                      : (isDevis
                                                          ? '📋 DEVIS'
                                                          : '⏳ IMPAYÉ')))));
                                  final itemsSummary = inv.items
                                      .map((l) =>
                                          '${l.qty.toStringAsFixed(0)}× ${l.label}')
                                      .join(' · ');

                                  return Container(
                                    color: idx.isEven
                                        ? p.surface
                                        : p.bg.withValues(alpha: 0.45),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 9),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        SizedBox(
                                          width: 82,
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: _docStatusBadge(
                                              inv.docType,
                                              isAvoir
                                                  ? const Color(0xFFEF4444)
                                                  : (inv.docType.toUpperCase() ==
                                                          'BL'
                                                      ? const Color(0xFF0EA5E9)
                                                      : (isDevis
                                                          ? const Color(
                                                              0xFFF59E0B)
                                                          : const Color(
                                                              0xFF10B981))),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 118,
                                          child: Text(
                                            inv.docNumber,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 12.5,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 128,
                                          child: Text(
                                            inv.docDateTimeLabel,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: p.textMuted,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          flex: 5,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                inv.clientName +
                                                    (inv.clientNif.isNotEmpty
                                                        ? ' · NIF ${inv.clientNif}'
                                                        : ''),
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 13,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                              if (itemsSummary.isNotEmpty)
                                                Text(
                                                  itemsSummary,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: p.accent,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 86,
                                          child: Text(
                                            inv.subtotalHtMru
                                                .toStringAsFixed(0),
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: p.textMuted,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 78,
                                          child: Text(
                                            inv.tvaMru.toStringAsFixed(0),
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: p.textMuted,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 102,
                                          child: Text(
                                            '${inv.totalTtcMru.toStringAsFixed(0)} MRU',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w900,
                                              color: isAvoir
                                                  ? Colors.redAccent
                                                  : p.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        SizedBox(
                                          width: 146,
                                          child: Center(
                                            child: _docStatusBadge(
                                                statusLbl, statusColor),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 225,
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.end,
                                            children: [
                                              IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                tooltip:
                                                    'Aperçu Facture A4 & Impression',
                                                icon: const Icon(
                                                    Icons.print_outlined,
                                                    size: 18),
                                                onPressed: () =>
                                                    _showA4InvoicePreview(
                                                        store, inv),
                                              ),
                                              IconButton(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                tooltip:
                                                    'Dupliquer / Copier en nouveau document',
                                                icon: const Icon(
                                                    Icons.copy_rounded,
                                                    size: 17),
                                                onPressed: () =>
                                                    _openInvoiceDialog(
                                                  store,
                                                  docType: inv.docType,
                                                  initialInvoice: inv,
                                                ),
                                              ),
                                              if (isDevis && !isConverted)
                                                OutlinedButton(
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 4),
                                                    minimumSize: Size.zero,
                                                    tapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                  ),
                                                  onPressed: () =>
                                                      _openInvoiceDialog(
                                                    store,
                                                    docType: 'FACTURE',
                                                    initialInvoice: inv,
                                                    convertSourceId: inv.id,
                                                  ),
                                                  child: const Text('→ Fac',
                                                      style: TextStyle(
                                                          fontSize: 11)),
                                                )
                                              else if (inv.docType == 'BL' &&
                                                  !isConverted)
                                                OutlinedButton(
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 4),
                                                    minimumSize: Size.zero,
                                                    tapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                  ),
                                                  onPressed: () =>
                                                      _openInvoiceDialog(
                                                    store,
                                                    docType: 'FACTURE',
                                                    initialInvoice: inv,
                                                    convertSourceId: inv.id,
                                                  ),
                                                  child: const Text('→ Fac',
                                                      style: TextStyle(
                                                          fontSize: 11)),
                                                )
                                              else if (!isAvoir &&
                                                  !isCredited &&
                                                  !isConverted &&
                                                  !isPaid)
                                                FilledButton.tonal(
                                                  style: FilledButton.styleFrom(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 4),
                                                    minimumSize: Size.zero,
                                                    tapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                  ),
                                                  onPressed: () =>
                                                      _openPayB2bInvoiceDialog(
                                                          store, inv),
                                                  child: Text(
                                                    'Payer',
                                                    style: const TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700),
                                                  ),
                                                ),
                                              if ((inv.isFacture || inv.isBl) &&
                                                  !isCredited &&
                                                  !isConverted) ...[
                                                const SizedBox(width: 4),
                                                OutlinedButton(
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    foregroundColor:
                                                        Colors.redAccent,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 7,
                                                        vertical: 4),
                                                    minimumSize: Size.zero,
                                                    tapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                  ),
                                                  onPressed: () async {
                                                    final reasonCtrl =
                                                        TextEditingController(
                                                            text:
                                                                'Annulation / Retour client');
                                                    bool returnToStock = true;
                                                    bool refundPayment = true;
                                                    final ok =
                                                        await showDialog<bool>(
                                                      context: context,
                                                      builder: (c2) =>
                                                          StatefulBuilder(
                                                        builder: (c2, setAvo) =>
                                                            AlertDialog(
                                                          title: Text(
                                                              '↩️ Créer une Facture d\'Avoir · ${inv.docNumber}'),
                                                          content: SizedBox(
                                                            width: 440,
                                                            child: Column(
                                                              mainAxisSize:
                                                                  MainAxisSize
                                                                      .min,
                                                              crossAxisAlignment:
                                                                  CrossAxisAlignment
                                                                      .start,
                                                              children: [
                                                                const Text(
                                                                  'Une facture/BL validé ne se supprime pas : cette action génère un Avoir officiel (AVO-xxx) qui annule le montant dans le compte client (411), la trésorerie et les rapports.',
                                                                  style: TextStyle(
                                                                      fontSize:
                                                                          12,
                                                                      color: Colors
                                                                          .blueGrey),
                                                                ),
                                                                const SizedBox(
                                                                    height: 10),
                                                                TextField(
                                                                  controller:
                                                                      reasonCtrl,
                                                                  decoration:
                                                                      const InputDecoration(
                                                                    labelText:
                                                                        'Motif de l\'avoir',
                                                                    border:
                                                                        OutlineInputBorder(),
                                                                  ),
                                                                ),
                                                                const SizedBox(
                                                                    height: 8),
                                                                CheckboxListTile(
                                                                  dense: true,
                                                                  contentPadding:
                                                                      EdgeInsets
                                                                          .zero,
                                                                  value:
                                                                      returnToStock,
                                                                  onChanged: (v) =>
                                                                      setAvo(() =>
                                                                          returnToStock =
                                                                              v ?? true),
                                                                  title: const Text(
                                                                    '📦 Réintégrer les articles retournés en Stock',
                                                                    style: TextStyle(
                                                                        fontSize:
                                                                            12.5,
                                                                        fontWeight:
                                                                            FontWeight
                                                                                .w700),
                                                                  ),
                                                                ),
                                                                if (inv.paidMru >
                                                                    0.01) ...[
                                                                  const Divider(
                                                                      height:
                                                                          12),
                                                                  Text(
                                                                    'Montant déjà encaissé (${inv.paidMru.toStringAsFixed(0)} MRU · ${inv.payMethod}) :',
                                                                    style: const TextStyle(
                                                                        fontSize:
                                                                            12,
                                                                        fontWeight:
                                                                            FontWeight
                                                                                .w800),
                                                                  ),
                                                                  CheckboxListTile(
                                                                    dense: true,
                                                                    contentPadding:
                                                                        EdgeInsets
                                                                            .zero,
                                                                    value:
                                                                        refundPayment,
                                                                    onChanged: (v) =>
                                                                        setAvo(() =>
                                                                            refundPayment =
                                                                                v ?? true),
                                                                    title: Text(
                                                                      refundPayment
                                                                          ? '💸 Rembourser immédiatement (${inv.paidMru.toStringAsFixed(0)} MRU déduit de ${inv.payMethod})'
                                                                          : '🏦 Conserver en Avoir sur Compte Client 411 (+${inv.paidMru.toStringAsFixed(0)} MRU d\'avance)',
                                                                      style: const TextStyle(
                                                                          fontSize:
                                                                              12,
                                                                          fontWeight:
                                                                              FontWeight
                                                                                  .w700),
                                                                    ),
                                                                  ),
                                                                ],
                                                              ],
                                                            ),
                                                          ),
                                                          actions: [
                                                            TextButton(
                                                              onPressed: () =>
                                                                  Navigator.of(
                                                                          c2)
                                                                      .pop(
                                                                          false),
                                                              child: const Text(
                                                                  'Annuler'),
                                                            ),
                                                            FilledButton(
                                                              style: FilledButton
                                                                  .styleFrom(
                                                                backgroundColor:
                                                                    Colors
                                                                        .redAccent,
                                                              ),
                                                              onPressed: () =>
                                                                  Navigator.of(
                                                                          c2)
                                                                      .pop(
                                                                          true),
                                                              child: const Text(
                                                                  'Émettre Facture d\'Avoir'),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    );
                                                    final reason =
                                                        reasonCtrl.text.trim();
                                                    reasonCtrl.dispose();
                                                    if (ok != true) return;
                                                    final err = await store
                                                        .createCreditNoteForInvoice(
                                                      inv.id,
                                                      reason: reason.isNotEmpty
                                                          ? reason
                                                          : 'Avoir client',
                                                      returnToStock:
                                                          returnToStock,
                                                      refundPayment:
                                                          refundPayment,
                                                    );
                                                    if (err != null) {
                                                      _toast(err,
                                                          isError: true);
                                                    } else {
                                                      _toast(
                                                          '↩️ Facture d\'Avoir officielle émise${returnToStock ? ' · Stock réintégré' : ''} !');
                                                      if (mounted &&
                                                          store.restoInvoices
                                                              .isNotEmpty) {
                                                        _showA4InvoicePreview(
                                                            store,
                                                            store.restoInvoices
                                                                .first);
                                                      }
                                                    }
                                                  },
                                                  child: const Text('Avoir',
                                                      style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w800)),
                                                ),
                                              ],
                                              if (canDeleteDoc)
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  tooltip: 'Supprimer',
                                                  icon: Icon(
                                                      Icons.delete_outline,
                                                      size: 17,
                                                      color: p.danger),
                                                  onPressed: () async {
                                                    final err = await store
                                                        .deleteRestoB2bInvoice(
                                                            inv.id);
                                                    if (err != null) {
                                                      _toast(err,
                                                          isError: true);
                                                    }
                                                  },
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                            // ── Pied de tableau (Totaux alignés) ──
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 9),
                              decoration: BoxDecoration(
                                color: p.primary.withValues(alpha: 0.06),
                                border:
                                    Border(top: BorderSide(color: p.border)),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'TOTAL (${visibleInvoices.length} document${visibleInvoices.length > 1 ? 's' : ''})',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 86,
                                    child: Text(
                                      sumHt.toStringAsFixed(0),
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5,
                                          color: p.textPrimary),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 78,
                                    child: Text(
                                      sumTva.toStringAsFixed(0),
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5,
                                          color: p.textPrimary),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 102,
                                    child: Text(
                                      '${sumTtc.toStringAsFixed(0)} MRU',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13,
                                          color: p.primary),
                                    ),
                                  ),
                                  const SizedBox(width: 389),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 3. FICHES TECHNIQUES & MARGES (RECETTES BOM & FOOD COST %)
  // =========================================================================

  static const _commonAllergens = [
    'Gluten',
    'Lait / Lactose',
    'Œufs',
    'Arachides',
    'Fruits à coque',
    'Sésame',
    'Poisson',
    'Crustacés',
    'Soja',
    'Moutarde',
  ];

  List<String> _unitOptionsFor(String stockUnit) {
    final u = stockUnit.trim().toLowerCase();
    if (u == 'kg' || u == 'g') return const ['g', 'kg'];
    if (u == 'l' || u == 'litre' || u == 'litres' || u == 'ml' || u == 'cl') {
      return const ['ml', 'cl', 'L'];
    }
    return [stockUnit.trim().isEmpty ? 'u' : stockUnit.trim()];
  }

  double _convertToStockUnit(double enteredQty, String fromUnit, String stockUnit) {
    final f = fromUnit.trim().toLowerCase();
    final t = stockUnit.trim().toLowerCase();
    if (f == t) return enteredQty;
    if (f == 'g' && t == 'kg') return enteredQty / 1000.0;
    if (f == 'kg' && t == 'g') return enteredQty * 1000.0;
    if (f == 'ml' && (t == 'l' || t == 'litre' || t == 'litres')) {
      return enteredQty / 1000.0;
    }
    if (f == 'cl' && (t == 'l' || t == 'litre' || t == 'litres')) {
      return enteredQty / 100.0;
    }
    if ((f == 'l' || f == 'litre' || f == 'litres') && t == 'ml') {
      return enteredQty * 1000.0;
    }
    if ((f == 'l' || f == 'litre' || f == 'litres') && t == 'cl') {
      return enteredQty * 100.0;
    }
    if (f == 'ml' && t == 'cl') return enteredQty / 10.0;
    if (f == 'cl' && t == 'ml') return enteredQty * 10.0;
    return enteredQty;
  }

  String _formatSmartBomQty(double qtyInStockUnit, String stockUnit) {
    final u = stockUnit.trim().toLowerCase();
    if (u == 'kg' && qtyInStockUnit > 0 && qtyInStockUnit < 1.0) {
      final grams = qtyInStockUnit * 1000.0;
      return '${grams.toStringAsFixed(grams == grams.roundToDouble() ? 0 : 1)} g';
    }
    if ((u == 'l' || u == 'litre' || u == 'litres') &&
        qtyInStockUnit > 0 &&
        qtyInStockUnit < 1.0) {
      final ml = qtyInStockUnit * 1000.0;
      return '${ml.toStringAsFixed(ml == ml.roundToDouble() ? 0 : 1)} ml';
    }
    final formatted = qtyInStockUnit == qtyInStockUnit.roundToDouble()
        ? qtyInStockUnit.toStringAsFixed(0)
        : qtyInStockUnit.toStringAsFixed(3).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    return '$formatted $stockUnit';
  }

  void _printDishTechSheetA4(PosStore store, MenuItem d, List<RecipeBomLine> lines, double cost) {
    final esc = const HtmlEscape();
    final meta = store.recipeTechSheets[d.id] ?? const <String, dynamic>{};
    final steps = '${meta['steps'] ?? ''}'.trim();
    final allergens = ((meta['allergens'] as List?) ?? const [])
        .map((e) => '$e')
        .toList();
    final prepMin = ((meta['prepMinutes'] as num?)?.toInt() ?? 15);
    final portions = ((meta['portions'] as num?)?.toInt() ?? 1);
    final notes = '${meta['notes'] ?? ''}'.trim();
    final priceHt = d.priceMru - (d.priceMru * 16 / 116);
    final foodCostPct = priceHt > 0 ? (cost / priceHt * 100) : 0.0;

    final rows = StringBuffer();
    for (final l in lines) {
      final ing = store.ingredients
          .where((i) => i.id == l.ingredientId || i.sku == l.ingredientSku)
          .firstOrNull;
      final ingName = ing?.nameFr ?? l.ingredientId;
      final unit = ing?.unit ?? '';
      final lineCost = l.qtyPerUnit * (ing?.pmpCostMru ?? 0);
      rows.writeln(
          '<tr><td>${esc.convert(ingName)}</td><td class="num"><b>${esc.convert(_formatSmartBomQty(l.qtyPerUnit, unit))}</b></td><td class="num">${(ing?.pmpCostMru ?? 0).toStringAsFixed(0)} MRU / ${esc.convert(unit)}</td><td class="num">${lineCost.toStringAsFixed(1)} MRU</td></tr>');
    }

    final allergensHtml = allergens.isEmpty
        ? '<p><i>Aucun allergène majeur déclaré.</i></p>'
        : '<div style="padding:8px 12px;background:#fef2f2;border:1px solid #ef4444;border-radius:8px;color:#991b1b;font-weight:800;">⚠️ ALLERGÈNES : ${esc.convert(allergens.join(' · '))}</div>';

    final stepsHtml = steps.isEmpty
        ? '<p><i>Aucune étape renseignée (cliquez sur « Étapes & Allergènes » pour compléter).</i></p>'
        : '<div style="white-space:pre-wrap;padding:10px 12px;background:#f8fafc;border:1px solid #cbd5e1;border-radius:8px;">${esc.convert(steps)}</div>';

    final bodyHtml = '''
<div class="header">
  <div>
    <h1>FICHE TECHNIQUE CUISINE · ${esc.convert(d.nameFr)}</h1>
    <div class="meta">${esc.convert(store.tenantName)} · SKU: ${esc.convert(d.sku)}</div>
  </div>
  <div style="text-align:right;">
    <div style="font-size:14px;font-weight:900;">Portions : $portions · Temps : $prepMin min</div>
    <div class="meta">Prix TTC: ${d.priceMru.toStringAsFixed(0)} MRU · Food Cost: ${foodCostPct.toStringAsFixed(1)} %</div>
  </div>
</div>
<h2>Ingrédients & Grammages (pour $portions portion(s))</h2>
<table>
  <thead><tr><th>Ingrédient / Sous-recette</th><th class="num">Quantité exacte</th><th class="num">PMP Unitaire</th><th class="num">Coût Matière</th></tr></thead>
  <tbody>
    $rows
    <tr class="total-row"><td colspan="3">COÛT MATIÈRE TOTAL (PMP)</td><td class="num">${cost.toStringAsFixed(1)} MRU</td></tr>
  </tbody>
</table>
<h2>Allergènes</h2>
$allergensHtml
<h2>Étapes de Préparation & Dressage</h2>
$stepsHtml
${notes.isNotEmpty ? '<h2>Notes Chef / Conservation</h2><p>${esc.convert(notes)}</p>' : ''}
''';
    printReportA4Html('Fiche Technique - ${d.nameFr}', bodyHtml);
    _toast('Fiche Technique A4 ouverte pour impression / PDF.');
  }

  Future<void> _openTechSheetMetaDialog(PosStore store, MenuItem dish) async {
    final existing = store.recipeTechSheets[dish.id] ?? const <String, dynamic>{};
    final stepsCtrl = TextEditingController(text: '${existing['steps'] ?? ''}');
    final notesCtrl = TextEditingController(text: '${existing['notes'] ?? ''}');
    final prepCtrl = TextEditingController(
        text: '${existing['prepMinutes'] ?? 15}');
    final portionsCtrl =
        TextEditingController(text: '${existing['portions'] ?? 1}');
    final selectedAllergens = <String>{
      ...((existing['allergens'] as List?) ?? const []).map((e) => '$e'),
    };

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Étapes & Allergènes · ${dish.nameFr}'),
          content: SizedBox(
            width: 540,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: prepCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Temps préparation (min)',
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: portionsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Nb portions', isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('Allergènes présents :',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _commonAllergens.map((alg) {
                      final active = selectedAllergens.contains(alg);
                      return FilterChip(
                        selected: active,
                        label: Text(alg, style: const TextStyle(fontSize: 11.5)),
                        onSelected: (v) {
                          setD(() {
                            if (v) {
                              selectedAllergens.add(alg);
                            } else {
                              selectedAllergens.remove(alg);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: stepsCtrl,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Étapes de préparation & dressage',
                      hintText: '1. Mariner la viande 2h...\n2. Saisir au grill 4 min...\n3. Dresser avec la sauce...',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notes Chef / Conservation / Température',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            ElevatedButton(
              onPressed: () {
                store.saveRecipeTechSheet(
                  productId: dish.id,
                  steps: stepsCtrl.text,
                  allergens: selectedAllergens.toList(),
                  prepMinutes: int.tryParse(prepCtrl.text.trim()) ?? 15,
                  portions: int.tryParse(portionsCtrl.text.trim()) ?? 1,
                  notes: notesCtrl.text,
                );
                Navigator.of(ctx).pop();
                _toast('Étapes & allergènes enregistrés.');
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    stepsCtrl.dispose();
    notesCtrl.dispose();
    prepCtrl.dispose();
    portionsCtrl.dispose();
  }

  Future<void> _openSubRecipeDialog(PosStore store,
      {Map<String, dynamic>? existing}) async {
    final baseIngredients =
        store.ingredients.where((i) => !i.id.startsWith('ing-sub-')).toList();
    if (baseIngredients.isEmpty) {
      _toast('Ajoutez d’abord des ingrédients de base dans Menu & Stock.',
          isError: true);
      return;
    }
    final nameCtrl = TextEditingController(text: '${existing?['name'] ?? ''}');
    final yieldCtrl =
        TextEditingController(text: '${existing?['yieldQty'] ?? 1.0}');
    String yieldUnit = '${existing?['yieldUnit'] ?? 'kg'}';
    final notesCtrl =
        TextEditingController(text: '${existing?['notes'] ?? ''}');
    final lines = <Map<String, dynamic>>[
      ...(((existing?['lines'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))),
    ];
    String pickIngId = baseIngredients.first.id;
    String pickUnit = _unitOptionsFor(baseIngredients.first.unit).first;
    final pickQtyCtrl = TextEditingController(text: '200');

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final pickedIng = baseIngredients
              .where((i) => i.id == pickIngId)
              .firstOrNull ?? baseIngredients.first;
          double batchTotal = 0;
          for (final l in lines) {
            final ing = baseIngredients
                .where((i) => i.id == l['ingredientId'])
                .firstOrNull;
            if (ing != null) {
              batchTotal +=
                  ((l['qtyPerBatch'] as num?)?.toDouble() ?? 0) * ing.pmpCostMru;
            }
          }
          final yq = double.tryParse(yieldCtrl.text.trim()) ?? 1.0;
          final unitPmp = yq > 0 ? batchTotal / yq : 0.0;

          return AlertDialog(
            title: Text(existing == null
                ? 'Nouvelle Sous-Recette (Sauce / Marinade / Pâte)'
                : 'Modifier Sous-Recette · ${existing['name']}'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nom de la sous-recette (ex: Sauce Ail Maison)',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: yieldCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Rendement obtenu',
                              isDense: true,
                            ),
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: yieldUnit,
                            decoration: const InputDecoration(
                                labelText: 'Unité finale', isDense: true),
                            items: const ['kg', 'L', 'pcs']
                                .map((u) =>
                                    DropdownMenuItem(value: u, child: Text(u)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => yieldUnit = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('Ingrédients du lot :',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    ...lines.asMap().entries.map((e) {
                      final l = e.value;
                      final ing = baseIngredients
                          .where((i) => i.id == l['ingredientId'])
                          .firstOrNull;
                      final q = ((l['qtyPerBatch'] as num?)?.toDouble() ?? 0);
                      final c = q * (ing?.pmpCostMru ?? 0);
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                            '${ing?.nameFr ?? l['ingredientId']} · ${_formatSmartBomQty(q, ing?.unit ?? '')}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${c.toStringAsFixed(1)} MRU',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800)),
                            IconButton(
                              icon: const Icon(Icons.close, size: 17),
                              onPressed: () =>
                                  setD(() => lines.removeAt(e.key)),
                            ),
                          ],
                        ),
                      );
                    }),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            initialValue: pickIngId,
                            decoration: const InputDecoration(
                                labelText: 'Ingrédient', isDense: true),
                            items: baseIngredients
                                .map((i) => DropdownMenuItem(
                                    value: i.id,
                                    child: Text('${i.nameFr} (${i.unit})')))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                final ing = baseIngredients
                                    .firstWhere((i) => i.id == v);
                                setD(() {
                                  pickIngId = v;
                                  pickUnit = _unitOptionsFor(ing.unit).first;
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: pickQtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Qté', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 70,
                          child: DropdownButtonFormField<String>(
                            initialValue: pickUnit,
                            decoration: const InputDecoration(
                                labelText: 'Unité', isDense: true),
                            items: _unitOptionsFor(pickedIng.unit)
                                .map((u) =>
                                    DropdownMenuItem(value: u, child: Text(u)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => pickUnit = v);
                            },
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add_circle_rounded,
                              color: Colors.green),
                          onPressed: () {
                            final rawQ =
                                double.tryParse(pickQtyCtrl.text.trim()) ?? 0;
                            if (rawQ <= 0) return;
                            final converted = _convertToStockUnit(
                                rawQ, pickUnit, pickedIng.unit);
                            setD(() {
                              lines.add({
                                'ingredientId': pickedIng.id,
                                'qtyPerBatch': converted,
                              });
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Notes / Conservation (ex: 48h au frais)',
                          isDense: true),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Coût lot : ${batchTotal.toStringAsFixed(1)} MRU → PMP calculé : ${unitPmp.toStringAsFixed(1)} MRU / $yieldUnit',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              ElevatedButton(
                onPressed: () {
                  if (nameCtrl.text.trim().isEmpty || lines.isEmpty) {
                    _toast('Nom et au moins 1 ingrédient requis.',
                        isError: true);
                    return;
                  }
                  store.saveSubRecipe(
                    id: existing?['id']?.toString(),
                    name: nameCtrl.text,
                    yieldQty: double.tryParse(yieldCtrl.text.trim()) ?? 1.0,
                    yieldUnit: yieldUnit,
                    lines: lines,
                    notes: notesCtrl.text,
                  );
                  Navigator.of(ctx).pop();
                  _toast(
                      'Sous-recette enregistrée et disponible comme ingrédient dans vos plats !');
                },
                child: const Text('Enregistrer'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
    yieldCtrl.dispose();
    notesCtrl.dispose();
    pickQtyCtrl.dispose();
  }

  Future<void> _openAddMerchandiseDialog(
    PosStore store, {
    Ingredient? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.nameFr ?? '');
    final barcodeCtrl = TextEditingController(text: existing?.barcode ?? '');
    final stockCtrl = TextEditingController(
        text: existing != null ? existing.currentStock.toStringAsFixed(2) : '10');
    final minCtrl = TextEditingController(
        text: existing != null ? existing.minStock.toStringAsFixed(2) : '3');
    final costCtrl = TextEditingController(
        text: existing != null ? existing.pmpCostMru.toStringAsFixed(0) : '0');
    const allowedUnits = ['kg', 'L', 'pcs', 'boite', 'sachet'];
    String unit = (existing != null && allowedUnits.contains(existing.unit))
        ? existing.unit
        : 'kg';
    String selectedFamilyCode = existing != null
        ? (StockFamiliesStore.familyCodeFor(
              store.tenantCode,
              ingredientId: existing.id,
              sku: existing.sku,
            ) ??
            '')
        : '';

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final families = StockFamiliesStore.loadFamilies(store.tenantCode);
          if (selectedFamilyCode.isNotEmpty &&
              !families.any((f) => f.code == selectedFamilyCode)) {
            selectedFamilyCode = '';
          }
          return AlertDialog(
          title: Text(existing == null
              ? 'Nouvelle Marchandise / Matière Première (Stock)'
              : 'Modifier la Marchandise (${existing.nameFr})'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Exemples : Canette Coca (pcs), Pain Arabe (pcs), Poulet (kg), Pommes de terre (kg), Huile (L)…',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nom de la marchandise / matière première',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: selectedFamilyCode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Famille de Marchandise',
                          prefixIcon: Icon(Icons.category_outlined, size: 18),
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Sans famille'),
                          ),
                          ...families.map(
                            (f) => DropdownMenuItem(
                              value: f.code,
                              child: Text(f.displayLabel),
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            setD(() => selectedFamilyCode = v ?? ''),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await showStockFamiliesManagerDialog(
                          ctx,
                          store,
                          onChanged: () => setD(() {}),
                        );
                        setD(() {});
                      },
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Famille'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SizedBox(
                      width: 125,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Référence (auto)',
                          isDense: true,
                        ),
                        child: Text(
                          existing?.sku ??
                              'MRC-${(store.ingredients.length + 1).toString().padLeft(3, '0')}',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: barcodeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Code-Barres EAN / Scanner (optionnel)',
                          hintText: 'Ex: 6111035001234',
                          prefixIcon:
                              Icon(Icons.qr_code_scanner_rounded, size: 18),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: unit,
                        decoration: const InputDecoration(
                            labelText: 'Unité stock', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'kg', child: Text('kg (poids)')),
                          DropdownMenuItem(value: 'L', child: Text('L (liquide)')),
                          DropdownMenuItem(value: 'pcs', child: Text('pcs (pièce / canette)')),
                          DropdownMenuItem(value: 'boite', child: Text('boite')),
                          DropdownMenuItem(value: 'sachet', child: Text('sachet')),
                        ],
                        onChanged: (v) {
                          if (v != null) setD(() => unit = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: costCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Prix d’achat / unité (MRU)',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.calculate_rounded, size: 16),
                    label: const Text(
                      '🧮 Aide Calcul Prix d’Achat (Import Multi-Devises & Colisage)',
                      style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () async {
                      final computed = await showPurchasePriceAssistantDialog(
                        context: ctx,
                        palette: PosPalette.of(ctx),
                        articleName: nameCtrl.text.trim(),
                        unitLabel: unit,
                        initialUnitCostMru:
                            double.tryParse(costCtrl.text.trim()) ?? 0,
                        currentStock: existing?.currentStock ?? 0,
                        currentPmpMru: existing?.pmpCostMru ?? 0,
                      );
                      if (computed != null) {
                        setD(() => costCtrl.text = computed.toStringAsFixed(2));
                      }
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: stockCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Stock initial',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: minCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Seuil alerte min',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                final stockVal =
                    double.tryParse(stockCtrl.text.trim().replaceAll(',', '.')) ??
                        0;
                final minVal =
                    double.tryParse(minCtrl.text.trim().replaceAll(',', '.')) ??
                        2;
                final costVal =
                    double.tryParse(costCtrl.text.trim().replaceAll(',', '.')) ??
                        0;
                final trimmedName = nameCtrl.text.trim();
                final err = existing == null
                    ? await store.addIngredient(
                        nameFr: trimmedName,
                        barcode: barcodeCtrl.text.trim(),
                        unit: unit,
                        currentStock: stockVal,
                        minThreshold: minVal,
                        pmpCostMru: costVal,
                      )
                    : await store.updateIngredient(
                        id: existing.id,
                        nameFr: trimmedName,
                        barcode: barcodeCtrl.text.trim(),
                        unit: unit,
                        currentStock: stockVal,
                        minThreshold: minVal,
                        pmpCostMru: costVal,
                      );
                if (err != null) {
                  _toast(err, isError: true);
                  return;
                }
                // Persist Merchandise Family assignment
                Ingredient? savedIng = existing;
                if (savedIng == null) {
                  final matches = store.ingredients.where((i) =>
                      i.nameFr.trim().toLowerCase() ==
                      trimmedName.toLowerCase());
                  if (matches.isNotEmpty) savedIng = matches.last;
                }
                if (savedIng != null) {
                  StockFamiliesStore.assignIngredient(
                    store.tenantCode,
                    ingredientId: savedIng.id,
                    sku: savedIng.sku,
                    familyCode: selectedFamilyCode,
                  );
                }
                if (mounted) setState(() {});
                if (ctx.mounted) Navigator.of(ctx).pop();
                _toast(existing == null
                    ? 'Marchandise ajoutée au stock ! Vous pouvez maintenant la lier à vos articles.'
                    : 'Marchandise « $trimmedName » mise à jour.');
              },
              icon: Icon(
                  existing == null ? Icons.add_rounded : Icons.check_rounded,
                  size: 17),
              label: const Text('Enregistrer'),
            ),
          ],
        );
        },
      ),
    );
    nameCtrl.dispose();
    barcodeCtrl.dispose();
    stockCtrl.dispose();
    minCtrl.dispose();
    costCtrl.dispose();
  }

  Future<void> _openAiPurchaseAssistantDialog(PosStore store) async {
    int horizonDays = 7;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final p = FullTekThemes.paletteOf(ctx);
          final suggestions =
              store.buildAiPurchaseForecast(horizonDays: horizonDays);
          final totalEst = suggestions.fold<double>(
              0, (s, r) => s + (r['estCost'] as double));
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Assistant IA · Préparation Commande Achats'),
                ),
              ],
            ),
            content: SizedBox(
              width: 640,
              height: 440,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Horizon de couverture :',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                      for (final d in [3, 7, 14, 30])
                        ChoiceChip(
                          selected: horizonDays == d,
                          label: Text(
                            d == 7
                                ? '7 jours (1 semaine)'
                                : d == 14
                                    ? '14 jours'
                                    : d == 30
                                        ? '30 jours'
                                        : '$d jours',
                          ),
                          onSelected: (_) => setD(() => horizonDays = d),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Analyse automatique sur vos ventes & fiches techniques : ${suggestions.length} marchandise(s) à commander pour couvrir les $horizonDays prochains jours · Budget estimé : ${totalEst.toStringAsFixed(0)} MRU.',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: suggestions.isEmpty
                        ? Center(
                            child: Text(
                              '✅ Vos stocks actuels couvrent déjà les $horizonDays prochains jours !',
                              style: TextStyle(color: p.textMuted),
                            ),
                          )
                        : ListView.separated(
                            itemCount: suggestions.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 6),
                            itemBuilder: (_, idx) {
                              final row = suggestions[idx];
                              final ing = row['ingredient'] as Ingredient;
                              final toOrder = row['toOrder'] as double;
                              final dailyUse = row['dailyUse'] as double;
                              final estCost = row['estCost'] as double;
                              final urgent = row['urgent'] == true;
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: urgent
                                        ? p.danger.withValues(alpha: 0.6)
                                        : p.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${urgent ? '🔴 ' : ''}${ing.nameFr}',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800),
                                          ),
                                          Text(
                                            'Stock: ${ing.currentStock.toStringAsFixed(1)} ${ing.unit} · Conso/j: ${dailyUse.toStringAsFixed(2)} ${ing.unit} · Alerte: ${ing.minStock.toStringAsFixed(1)}',
                                            style: TextStyle(
                                                fontSize: 11.5,
                                                color: p.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          'Commander : ${toOrder.toStringAsFixed(ing.unit == 'pcs' ? 0 : 2)} ${ing.unit}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            color: p.primary,
                                          ),
                                        ),
                                        Text(
                                          '≈ ${estCost.toStringAsFixed(0)} MRU',
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              color: p.textMuted),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
              if (suggestions.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: () {
                    final rowsHtml = suggestions.map((r) {
                      final ing = r['ingredient'] as Ingredient;
                      final qty = r['toOrder'] as double;
                      final unitCost = r['unitCost'] as double;
                      final est = r['estCost'] as double;
                      return '<tr><td><b>${ing.nameFr}</b></td><td style="text-align:right">${ing.currentStock.toStringAsFixed(2)} ${ing.unit}</td><td style="text-align:right"><b>${qty.toStringAsFixed(ing.unit == 'pcs' ? 0 : 2)} ${ing.unit}</b></td><td style="text-align:right">${unitCost.toStringAsFixed(0)} MRU</td><td style="text-align:right"><b>${est.toStringAsFixed(0)} MRU</b></td></tr>';
                    }).join();
                    printReportA4Html(
                      'Bon de Commande IA — Couverture $horizonDays jours',
                      '<h2>${store.tenantName} — Proposition de Commande Achats ($horizonDays jours)</h2>'
                          '<p>Généré automatiquement par l’Assistant IA Full·Tek selon l’historique de consommation et les seuils d’alerte.</p>'
                          '<table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:12px;">'
                          '<tr style="background:#e2e8f0;color:#0f172a;font-weight:800;"><th>Marchandise</th><th>Stock Actuel</th><th>Qté à Commander</th><th>Prix Unit.</th><th>Total Estimé</th></tr>'
                          '$rowsHtml'
                          '<tr style="background:#ecfdf5"><td colspan="4"><b>TOTAL ESTIMÉ</b></td><td style="text-align:right"><b>${totalEst.toStringAsFixed(0)} MRU</b></td></tr>'
                          '</table>',
                    );
                  },
                  icon: const Icon(Icons.print_rounded, size: 17),
                  label: const Text('Imprimer Bon de Commande A4'),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _quickLink1to1Merchandise(PosStore store, MenuItem dish) async {
    var existingIng = store.ingredients
        .where((i) => i.nameFr.trim().toLowerCase() == dish.nameFr.trim().toLowerCase())
        .firstOrNull;
    if (existingIng == null) {
      final err = await store.addIngredient(
        nameFr: dish.nameFr,
        unit: 'pcs',
        currentStock: 24,
        minThreshold: 6,
        pmpCostMru: (dish.priceMru * 0.5).roundToDouble(),
      );
      if (err != null) {
        _toast(err, isError: true);
        return;
      }
      existingIng = store.ingredients
          .where((i) => i.nameFr.trim().toLowerCase() == dish.nameFr.trim().toLowerCase())
          .firstOrNull;
    }
    if (existingIng == null) return;
    final linkErr = await store.saveRecipeBomLine(
      productId: dish.id,
      ingredientId: existingIng.id,
      qtyPerUnit: 1.0,
    );
    if (linkErr != null) {
      _toast(linkErr, isError: true);
    } else {
      _toast('🔗 ${dish.nameFr} relié 1:1 à la marchandise « ${existingIng.nameFr} » (1 pcs par vente) !');
    }
  }

  Widget _buildRecipesAndFoodCost(PosStore store, PosPalette p) {
    final dishes = store.menuItems;
    if (_selectedBomProductId == null && dishes.isNotEmpty) {
      _selectedBomProductId = dishes.first.id;
    }

    double dishFoodCost(MenuItem d) {
      final lines = store.recipesBom
          .where((r) => r.productId == d.id || r.productSku == d.sku);
      double cost = 0;
      for (final l in lines) {
        final ing = store.ingredients
            .where((i) => i.id == l.ingredientId || i.sku == l.ingredientSku)
            .firstOrNull;
        if (ing != null) {
          cost += l.qtyPerUnit * store.effectiveIngredientCost(ing);
        }
      }
      return cost;
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Ligne 1 : Onglets à gauche · Mode valorisation (PMP / Dernier Achat) aligné à droite
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ChoiceChip(
                              showCheckmark: false,
                              selected: _recipesSubTab == 0,
                              onSelected: (_) =>
                                  setState(() => _recipesSubTab = 0),
                              label: Text('Fiches Articles (${dishes.length})',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              showCheckmark: false,
                              selected: _recipesSubTab == 2,
                              onSelected: (_) =>
                                  setState(() => _recipesSubTab = 2),
                              label: Text(
                                  'Marchandises / Matières 1ères (${store.ingredients.length})',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              showCheckmark: false,
                              selected: _recipesSubTab == 1,
                              onSelected: (_) =>
                                  setState(() => _recipesSubTab = 1),
                              label: Text(
                                  'Sous-Recettes (${store.subRecipes.length})',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              showCheckmark: false,
                              selected: _recipesSubTab == 3,
                              onSelected: (_) =>
                                  setState(() => _recipesSubTab = 3),
                              label: const Text('Menu Engineering',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _valuationModeToggle(store, p),
                  ],
                ),
                const Divider(height: 16),
                // Ligne 2 : Barre d'actions uniforme (même hauteur 36px, même rayon 9px)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      height: 36,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9)),
                        ),
                        onPressed: () => _openAddMerchandiseDialog(store),
                        icon: const Icon(Icons.inventory_2_outlined, size: 16),
                        label: const Text('+ Nouvelle Marchandise',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    SizedBox(
                      height: 36,
                      child: OutlinedButton.icon(
                        key: const Key('merchandise_families_btn'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9)),
                        ),
                        onPressed: () => showStockFamiliesManagerDialog(
                          context,
                          store,
                          onChanged: () => setState(() {}),
                        ),
                        icon: const Icon(Icons.category_outlined, size: 16),
                        label: const Text('Familles Marchandises',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    SizedBox(
                      height: 36,
                      child: OutlinedButton.icon(
                        key: const Key('ai_purchase_assistant_btn'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9)),
                        ),
                        onPressed: store.ingredients.isEmpty
                            ? null
                            : () => _openAiPurchaseAssistantDialog(store),
                        icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                        label: const Text('Assistant IA Commandes',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    SizedBox(
                      height: 36,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9)),
                        ),
                        onPressed: () {
                          if (store.ingredients.isEmpty) {
                            _openAddMerchandiseDialog(store);
                          } else {
                            _openSubRecipeDialog(store);
                          }
                        },
                        icon: const Icon(Icons.soup_kitchen_outlined, size: 16),
                        label: const Text('Sous-Recette',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    SizedBox(
                      height: 36,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.primary,
                          foregroundColor: p.onPrimary,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9)),
                        ),
                        onPressed: dishes.isEmpty
                            ? null
                            : () {
                                if (store.ingredients.isEmpty) {
                                  _openAddMerchandiseDialog(store);
                                } else {
                                  _openAddRecipeBomDialog(store);
                                }
                              },
                        icon: const Icon(Icons.add_link_rounded, size: 16),
                        label: const Text('Lier Marchandise → Article',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _recipesSubTab == 3
                ? _buildMenuEngineeringView(store, dishes, dishFoodCost, p)
                : (_recipesSubTab == 2
                ? (store.ingredients.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Aucune marchandise / matière première enregistrée (ex: Canette Coca, Pain Arabe, Poulet, Frites).',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.textMuted),
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: () => _openAddMerchandiseDialog(store),
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('Créer ma première Marchandise'),
                            ),
                          ],
                        ),
                      )
                    : Builder(
                        builder: (context) {
                          final families =
                              StockFamiliesStore.loadFamilies(store.tenantCode);
                          final famMap = StockFamiliesStore.loadAssignments(
                              store.tenantCode);
                          final filteredIngs = store.ingredients.where((ing) {
                            final famCode = StockFamiliesStore.familyCodeFor(
                              store.tenantCode,
                              ingredientId: ing.id,
                              sku: ing.sku,
                              cachedMap: famMap,
                            );
                            if (_merchandiseFamilyFilter == 'ALL') return true;
                            if (_merchandiseFamilyFilter == 'NONE') {
                              return famCode == null || famCode.isEmpty;
                            }
                            return famCode == _merchandiseFamilyFilter;
                          }).toList();

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  ChoiceChip(
                                    label: Text(
                                        'Toutes (${store.ingredients.length})'),
                                    selected:
                                        _merchandiseFamilyFilter == 'ALL',
                                    onSelected: (_) => setState(
                                        () => _merchandiseFamilyFilter = 'ALL'),
                                  ),
                                  ChoiceChip(
                                    label: const Text('Sans famille'),
                                    selected:
                                        _merchandiseFamilyFilter == 'NONE',
                                    onSelected: (_) => setState(() =>
                                        _merchandiseFamilyFilter = 'NONE'),
                                  ),
                                  ...families.map((f) {
                                    final cnt = store.ingredients
                                        .where((ing) =>
                                            StockFamiliesStore.familyCodeFor(
                                              store.tenantCode,
                                              ingredientId: ing.id,
                                              sku: ing.sku,
                                              cachedMap: famMap,
                                            ) ==
                                            f.code)
                                        .length;
                                    return ChoiceChip(
                                      label: Text('${f.displayLabel} ($cnt)'),
                                      selected:
                                          _merchandiseFamilyFilter == f.code,
                                      onSelected: (_) => setState(() =>
                                          _merchandiseFamilyFilter = f.code),
                                    );
                                  }),
                                  ActionChip(
                                    avatar: const Icon(Icons.add_rounded,
                                        size: 16),
                                    label: const Text('Gérer Familles'),
                                    onPressed: () =>
                                        showStockFamiliesManagerDialog(
                                      context,
                                      store,
                                      onChanged: () => setState(() {}),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Expanded(
                                child: filteredIngs.isEmpty
                                    ? Center(
                                        child: Text(
                                          'Aucune marchandise dans cette famille.',
                                          style: TextStyle(color: p.textMuted),
                                        ),
                                      )
                                    : ListView.separated(
                                        itemCount: filteredIngs.length,
                                        separatorBuilder: (_, _) =>
                                            const SizedBox(height: 8),
                                        itemBuilder: (_, idx) {
                                          final ing = filteredIngs[idx];
                                          final low =
                                              ing.currentStock <= ing.minStock;
                                          final fam =
                                              StockFamiliesStore.familyFor(
                                            store.tenantCode,
                                            ingredientId: ing.id,
                                            sku: ing.sku,
                                            cachedFamilies: families,
                                            cachedMap: famMap,
                                          );
                                          return Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: p.surface,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                  color: low
                                                      ? p.danger
                                                          .withValues(alpha: 0.5)
                                                      : p.border),
                                            ),
                                            child: Row(
                                              children: [
                                                CircleAvatar(
                                                  backgroundColor: (low
                                                          ? p.danger
                                                          : p.primary)
                                                      .withValues(alpha: 0.14),
                                                  child: Icon(
                                                      Icons.inventory_2_rounded,
                                                      color: low
                                                          ? p.danger
                                                          : p.primary,
                                                      size: 19),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Wrap(
                                                        spacing: 8,
                                                        runSpacing: 4,
                                                        crossAxisAlignment:
                                                            WrapCrossAlignment
                                                                .center,
                                                        children: [
                                                          Text(ing.nameFr,
                                                              style: TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w800,
                                                                  color: p
                                                                      .textPrimary)),
                                                          if (fam != null)
                                                            Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          7,
                                                                      vertical:
                                                                          2),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: p.accent
                                                                    .withValues(
                                                                        alpha:
                                                                            0.15),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            6),
                                                              ),
                                                              child: Text(
                                                                fam.displayLabel,
                                                                style: TextStyle(
                                                                    fontSize:
                                                                        10.5,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w800,
                                                                    color: p
                                                                        .accent),
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                      Text(
                                                        'Unité : ${ing.unit}${ing.barcode.isNotEmpty ? ' · Code-barres : ${ing.barcode}' : ''} · Stock actuel : ${ing.currentStock.toStringAsFixed(2)} ${ing.unit} (alerte ≤ ${ing.minStock.toStringAsFixed(1)}) · PMP : ${ing.pmpCostMru.toStringAsFixed(0)} MRU/${ing.unit}',
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            color: low
                                                                ? p.danger
                                                                : p.textMuted),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                IconButton(
                                  key: Key('edit_merchandise_${ing.id}'),
                                  tooltip: 'Modifier la marchandise',
                                  icon: Icon(Icons.edit_rounded,
                                      size: 19, color: p.textPrimary),
                                  onPressed: () => _openAddMerchandiseDialog(
                                    store,
                                    existing: ing,
                                  ),
                                ),
                                Builder(
                                  builder: (_) {
                                    final moved = store.isIngredientMoved(ing);
                                    return IconButton(
                                      key: Key('delete_merchandise_${ing.id}'),
                                      tooltip: moved
                                          ? 'Déjà mouvementé (suppression protégée)'
                                          : 'Supprimer la marchandise',
                                      icon: Icon(
                                        moved
                                            ? Icons.lock_outline_rounded
                                            : Icons.delete_outline_rounded,
                                        size: 19,
                                        color: moved ? p.textMuted : p.danger,
                                      ),
                                      onPressed: () async {
                                        if (moved) {
                                          _toast(
                                            'Suppression refusée : « ${ing.nameFr} » est déjà mouvementé (utilisé dans une fiche technique, sous-recette ou achat).',
                                            isError: true,
                                          );
                                          return;
                                        }
                                        final confirmed = await showDialog<bool>(
                                          context: context,
      barrierDismissible: false,
                                          builder: (ctx) => AlertDialog(
                                            title: const Text(
                                                'Supprimer la marchandise'),
                                            content: Text(
                                                'Voulez-vous vraiment supprimer « ${ing.nameFr} » du stock ?'),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.of(ctx).pop(false),
                                                child: const Text('Annuler'),
                                              ),
                                              ElevatedButton(
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: p.danger,
                                                  foregroundColor: Colors.white,
                                                ),
                                                onPressed: () =>
                                                    Navigator.of(ctx).pop(true),
                                                child: const Text('Supprimer'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (confirmed != true) return;
                                        final err =
                                            await store.deleteIngredient(ing.id);
                                        if (err != null) {
                                          _toast(err, isError: true);
                                        } else {
                                          _toast(
                                              'Marchandise « ${ing.nameFr} » supprimée.');
                                        }
                                      },
                                    );
                                  },
                                ),
                              ],
                            ),
                          );
                                        },
                                      ),
                              ),
                            ],
                          );
                        },
                      ))
                : (_recipesSubTab == 1
                ? (store.subRecipes.isEmpty
                    ? Center(
                        child: Text(
                          'Aucune sous-recette (sauce, marinade, pâte). Cliquez sur « Nouvelle Sous-Recette » pour la créer et l’utiliser dans vos plats.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.textMuted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: store.subRecipes.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final sub = store.subRecipes[idx];
                          final unitPmp = store.computeSubRecipeUnitCost(sub);
                          final subLines = (sub['lines'] as List?) ?? const [];
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor:
                                      p.primary.withValues(alpha: 0.14),
                                  child: Icon(Icons.soup_kitchen_rounded,
                                      color: p.primary, size: 19),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('${sub['name']}',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14,
                                              color: p.textPrimary)),
                                      Text(
                                        'Rendement : ${sub['yieldQty']} ${sub['yieldUnit']} · ${subLines.length} ingrédient(s) · PMP calculé : ${unitPmp.toStringAsFixed(1)} MRU/${sub['yieldUnit']}',
                                        style: TextStyle(
                                            fontSize: 12, color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Modifier',
                                  icon: const Icon(Icons.edit_outlined,
                                      size: 18),
                                  onPressed: () => _openSubRecipeDialog(store,
                                      existing: sub),
                                ),
                                IconButton(
                                  tooltip: 'Supprimer',
                                  icon: Icon(Icons.delete_outline,
                                      size: 18, color: p.danger),
                                  onPressed: () =>
                                      store.deleteSubRecipe('${sub['id']}'),
                                ),
                              ],
                            ),
                          );
                        },
                      ))
                : (dishes.isEmpty
                    ? Center(
                        child: Text(
                          'Ajoutez d\'abord vos plats et ingrédients dans "Menu, Familles & Suppléments".',
                          style: TextStyle(color: p.textMuted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: dishes.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final d = dishes[idx];
                          final cost = dishFoodCost(d);
                          final priceHt = d.priceMru - (d.priceMru * 16 / 116);
                          final marginMru = priceHt - cost;
                          final foodCostPct =
                              priceHt > 0 ? (cost / priceHt * 100) : 0.0;
                          final lines = store.recipesBom
                              .where((r) =>
                                  r.productId == d.id || r.productSku == d.sku)
                              .toList();
                          final badgeColor = foodCostPct <= 32
                              ? p.success
                              : (foodCostPct <= 42 ? p.warning : p.danger);
                          final meta = store.recipeTechSheets[d.id];
                          final allergens =
                              ((meta?['allergens'] as List?) ?? const [])
                                  .map((e) => '$e')
                                  .toList();

                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    // Col 1: Nom du plat (largeur flexible)
                                    Expanded(
                                      flex: 3,
                                      child: Text(
                                        '${d.icon} ${d.nameFr}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5,
                                            color: p.textPrimary),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    // Col 2: Vente TTC (largeur fixe alignée)
                                    SizedBox(
                                      width: 98,
                                      child: _kpiChip(
                                          'TTC',
                                          '${d.priceMru.toStringAsFixed(0)} MRU',
                                          p.primary,
                                          p),
                                    ),
                                    const SizedBox(width: 6),
                                    // Col 3: Coût Matière (largeur fixe alignée)
                                    SizedBox(
                                      width: 102,
                                      child: _kpiChip(
                                          'Coût',
                                          '${cost.toStringAsFixed(1)} MRU',
                                          p.warning,
                                          p),
                                    ),
                                    const SizedBox(width: 6),
                                    // Col 4: Marge HT & Food Cost % (largeur fixe alignée)
                                    SizedBox(
                                      width: 158,
                                      child: _kpiChip(
                                          'Marge',
                                          '${marginMru.toStringAsFixed(0)} MRU (${foodCostPct.toStringAsFixed(0)}%)',
                                          badgeColor,
                                          p),
                                    ),
                                    const SizedBox(width: 8),
                                    // Col 5: Boutons d'action de largeur fixe parfaitement alignés en colonne
                                    SizedBox(
                                      width: 112,
                                      height: 32,
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                        ),
                                        onPressed: () {
                                          if (store.ingredients.isEmpty) {
                                            _openAddMerchandiseDialog(store);
                                          } else {
                                            _openAddRecipeBomDialog(
                                              store,
                                              preselectedProduct: d,
                                            );
                                          }
                                        },
                                        icon: const Icon(Icons.add, size: 14),
                                        label: const Text('Matière',
                                            style: TextStyle(fontSize: 11)),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    SizedBox(
                                      width: 96,
                                      height: 32,
                                      child: lines.isEmpty
                                          ? OutlinedButton.icon(
                                              style: OutlinedButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6),
                                                shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8)),
                                              ),
                                              onPressed: () =>
                                                  _quickLink1to1Merchandise(
                                                      store, d),
                                              icon: const Icon(
                                                  Icons.link_rounded,
                                                  size: 14),
                                              label: const Text('1:1',
                                                  style:
                                                      TextStyle(fontSize: 11)),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                    const SizedBox(width: 6),
                                    SizedBox(
                                      width: 92,
                                      height: 32,
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                        ),
                                        onPressed: () =>
                                            _openTechSheetMetaDialog(store, d),
                                        icon: const Icon(
                                            Icons.edit_note_rounded,
                                            size: 14),
                                        label: Text(
                                            allergens.isNotEmpty
                                                ? 'Étapes (${allergens.length})'
                                                : 'Étapes',
                                            style:
                                                const TextStyle(fontSize: 11)),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    SizedBox(
                                      width: 94,
                                      height: 32,
                                      child: FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8),
                                          backgroundColor: p.primary,
                                          foregroundColor: p.onPrimary,
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                        ),
                                        onPressed: () => _printDishTechSheetA4(
                                            store, d, lines, cost),
                                        icon: const Icon(Icons.print_rounded,
                                            size: 14),
                                        label: const Text('Fiche A4',
                                            style: TextStyle(fontSize: 11)),
                                      ),
                                    ),
                                  ],
                                ),
                                if (lines.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: lines.map((l) {
                                      final ing = store.ingredients
                                          .where((i) =>
                                              i.id == l.ingredientId ||
                                              i.sku == l.ingredientSku)
                                          .firstOrNull;
                                      final ingName =
                                          ing?.nameFr ?? l.ingredientId;
                                      final unit = ing?.unit ?? '';
                                      final lineCost = l.qtyPerUnit *
                                          (ing?.pmpCostMru ?? 0);
                                      return InputChip(
                                        tooltip:
                                            'Cliquer pour modifier la quantité',
                                        avatar: Icon(Icons.edit_outlined,
                                            size: 14, color: p.primary),
                                        label: Text(
                                          '$ingName: ${_formatSmartBomQty(l.qtyPerUnit, unit)} (${lineCost.toStringAsFixed(1)} MRU)',
                                          style:
                                              const TextStyle(fontSize: 11.5),
                                        ),
                                        onPressed: () =>
                                            _openAddRecipeBomDialog(
                                          store,
                                          preselectedProduct: d,
                                          editingLine: l,
                                        ),
                                        onDeleted: () =>
                                            store.deleteRecipeBomLine(l.id),
                                      );
                                    }).toList(),
                                  ),
                                ] else
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Aucune fiche technique définie pour ce plat.',
                                      style: TextStyle(
                                          fontSize: 11.5, color: p.textMuted),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      )))),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuEngineeringView(
    PosStore store,
    List<MenuItem> dishes,
    double Function(MenuItem) dishFoodCost,
    PosPalette p,
  ) {
    if (dishes.isEmpty) {
      return Center(
        child: Text(
          'Aucun article dans le menu.',
          style: TextStyle(color: p.textMuted),
        ),
      );
    }

    // Count sold quantities per dish across completedOrders
    final soldById = <String, int>{};
    for (final ord in store.completedOrders) {
      for (final line in ord.items) {
        soldById[line.item.id] = (soldById[line.item.id] ?? 0) + line.quantity;
      }
    }

    final rows = dishes.map((d) {
      final cost = dishFoodCost(d);
      final priceHt = d.priceMru - (d.priceMru * 16 / 116);
      final marginHt = priceHt - cost;
      final fcPct = priceHt > 0 ? (cost / priceHt * 100.0) : 0.0;
      final sold = soldById[d.id] ?? 0;
      final totalProfit = sold * marginHt;
      return (
        dish: d,
        cost: cost,
        priceHt: priceHt,
        marginHt: marginHt,
        fcPct: fcPct,
        sold: sold,
        totalProfit: totalProfit,
      );
    }).toList();

    final avgMargin =
        rows.fold<double>(0, (s, r) => s + r.marginHt) / rows.length;
    final totalSoldAll = rows.fold<int>(0, (s, r) => s + r.sold);
    final avgSold = totalSoldAll > 0 ? (totalSoldAll / rows.length) : 1.0;

    String classify(({
      MenuItem dish,
      double cost,
      double priceHt,
      double marginHt,
      double fcPct,
      int sold,
      double totalProfit,
    }) r) {
      final highMargin = r.marginHt >= avgMargin;
      final highPop = r.sold >= avgSold;
      if (highMargin && highPop) return 'STAR';
      if (highMargin && !highPop) return 'PUZZLE';
      if (!highMargin && highPop) return 'CASH_COW';
      return 'DOG';
    }

    String actionFor(String q) {
      switch (q) {
        case 'STAR':
          return '⭐ STAR : Mettre en avant (Borne/QR) & garder la recette constante';
        case 'PUZZLE':
          return '❓ ÉNIGME : Forte marge mais peu vendu → Améliorer photo / suggérer en caisse';
        case 'CASH_COW':
          return '🐴 VACHE À LAIT : Fortes ventes → Vendre en Combo + Boisson ou ajuster grammage';
        default:
          return '🐕 POIDS MORT : Faible marge & faibles ventes → Revoir prix/recette ou retirer';
      }
    }

    Color colorFor(String q) {
      switch (q) {
        case 'STAR':
          return p.success;
        case 'PUZZLE':
          return p.accent;
        case 'CASH_COW':
          return p.warning;
        default:
          return p.danger;
      }
    }

    rows.sort((a, b) => b.totalProfit.compareTo(a.totalProfit));
    final stars = rows.where((r) => classify(r) == 'STAR').length;
    final puzzles = rows.where((r) => classify(r) == 'PUZZLE').length;
    final cows = rows.where((r) => classify(r) == 'CASH_COW').length;
    final dogs = rows.where((r) => classify(r) == 'DOG').length;

    void printMatrixA4() {
      final esc = const HtmlEscape();
      final tr = StringBuffer();
      for (final r in rows) {
        final q = classify(r);
        tr.writeln(
          '<tr><td><b>${esc.convert(r.dish.nameFr)}</b></td>'
          '<td class="num">${r.dish.priceMru.toStringAsFixed(0)} MRU</td>'
          '<td class="num">${r.cost.toStringAsFixed(1)} MRU</td>'
          '<td class="num">${r.marginHt.toStringAsFixed(1)} MRU</td>'
          '<td class="num">${r.fcPct.toStringAsFixed(1)} %</td>'
          '<td class="num">${r.sold}</td>'
          '<td>${esc.convert(actionFor(q))}</td></tr>',
        );
      }
      final html = '''
<div class="header">
  <div>
    <h1>MATRICE MENU ENGINEERING (KASAVANA &amp; SMITH)</h1>
    <div class="meta">${esc.convert(store.tenantName)} · Marge Moyenne HT: ${avgMargin.toStringAsFixed(1)} MRU · Volume Moyen: ${avgSold.toStringAsFixed(1)} ventes</div>
  </div>
</div>
<h2>Synthèse des 4 Quadrants</h2>
<p>⭐ Stars : <b>$stars</b> · ❓ Énigmes : <b>$puzzles</b> · 🐴 Vaches à lait : <b>$cows</b> · 🐕 Poids morts : <b>$dogs</b></p>
<h2>Classement des Articles &amp; Recommandations Stratégiques</h2>
<table>
  <thead><tr><th>Article</th><th class="num">Prix TTC</th><th class="num">Coût PMP</th><th class="num">Marge HT</th><th class="num">Food Cost</th><th class="num">Ventes</th><th>Quadrant &amp; Action</th></tr></thead>
  <tbody>$tr</tbody>
</table>
''';
      printReportA4Html('Menu Engineering - ${store.tenantName}', html);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _kpiChip('⭐ Stars (Marge+ / Ventes+)', '$stars', p.success, p),
                _kpiChip('❓ Énigmes (Marge+ / Ventes-)', '$puzzles', p.accent, p),
                _kpiChip('🐴 Vaches à lait (Marge- / Ventes+)', '$cows', p.warning, p),
                _kpiChip('🐕 Poids morts (Marge- / Ventes-)', '$dogs', p.danger, p),
              ],
            ),
            FilledButton.icon(
              onPressed: printMatrixA4,
              icon: const Icon(Icons.print_rounded, size: 17),
              label: const Text('Rapport Menu Engineering A4'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, idx) {
              final r = rows[idx];
              final q = classify(r);
              final col = colorFor(q);
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: col.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${r.dish.icon} ${r.dish.nameFr}',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                                color: p.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            actionFor(q),
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: col),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        _kpiChip('Ventes', '${r.sold}', p.primary, p),
                        _kpiChip('Marge HT/u',
                            '${r.marginHt.toStringAsFixed(0)} MRU', col, p),
                        _kpiChip('Food Cost',
                            '${r.fcPct.toStringAsFixed(1)} %', col, p),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // 4. INVENTAIRE PHYSIQUE, VALORISATION PMP & PERTES / CASSE (WASTE)
  // =========================================================================

  Widget _valuationModeToggle(PosStore store, PosPalette p) {
    final isLast = store.stockValuationMode == 'LAST_PURCHASE';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: p.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ChoiceChip(
            visualDensity: VisualDensity.compact,
            selected: !isLast,
            label: const Text('PMP', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
            onSelected: (_) => store.setStockValuationMode('PMP'),
          ),
          const SizedBox(width: 4),
          ChoiceChip(
            visualDensity: VisualDensity.compact,
            selected: isLast,
            label: const Text('Dernier Prix Achat',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
            onSelected: (_) => store.setStockValuationMode('LAST_PURCHASE'),
          ),
        ],
      ),
    );
  }

  Widget _buildInventoryAndWaste(PosStore store, PosPalette p) {
    final totalStockValue = store.ingredients.fold<double>(
        0, (s, i) => s + i.currentStock * store.effectiveIngredientCost(i));
    final lowCount = store.ingredients.where((i) => i.isLowStock).length;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _kpiChip('Matières Premières',
                      '${store.ingredients.length}', p.primary, p),
                  _kpiChip(
                      'Valorisation (${store.stockValuationShortLabel})',
                      '${totalStockValue.toStringAsFixed(0)} MRU',
                      p.success,
                      p),
                  _kpiChip('Alertes Rupture', '$lowCount',
                      lowCount > 0 ? p.danger : p.success, p),
                  if (_inventoryVarianceLogs.isNotEmpty)
                    _kpiChip('Écarts Inventaire',
                        '${_inventoryVarianceLogs.length} contrôle(s)', p.warning, p),
                  _valuationModeToggle(store, p),
                ],
              ),
              FilledButton.icon(
                onPressed: () => _printInventoryVarianceReportA4(store),
                icon: const Icon(Icons.print_rounded, size: 17),
                label: const Text('Rapport Écarts & Stock A4'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: store.ingredients.isEmpty
                ? Center(
                    child: Text(
                      'Aucun ingrédient en stock. Ajoutez vos ingrédients dans "Menu, Familles & Suppléments".',
                      style: TextStyle(color: p.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: store.ingredients.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final ing = store.ingredients[idx];
                      final unitCost = store.effectiveIngredientCost(ing);
                      final valMru = ing.currentStock * unitCost;
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: ing.isLowStock ? p.danger : p.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(ing.nameFr,
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              color: p.textPrimary)),
                                      if (ing.isLowStock) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: p.danger
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text('STOCK BAS',
                                              style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                  color: p.danger)),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Stock théorique: ${ing.currentStock.toStringAsFixed(2)} ${ing.unit} (Seuil min: ${ing.minStock} ${ing.unit}) · ${store.stockValuationShortLabel}: ${unitCost.toStringAsFixed(1)} MRU/${ing.unit} · Valeur: ${valMru.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                        fontSize: 12, color: p.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            Wrap(
                              spacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => _openInventoryCountDialog(
                                      store, ing,
                                      isWaste: false),
                                  icon: const Icon(Icons.fact_check_outlined,
                                      size: 16),
                                  label: const Text('Inventaire Physique'),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                      foregroundColor: p.danger),
                                  onPressed: () => _openInventoryCountDialog(
                                      store, ing,
                                      isWaste: true),
                                  icon: const Icon(
                                      Icons.delete_sweep_outlined,
                                      size: 16),
                                  label: const Text('Perte / Casse'),
                                ),
                              ],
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

  // =========================================================================
  // 5. COMPTABILITÉ, TVA 16 % DGI, CHARGES & GRAND LIVRE CSV
  // =========================================================================

  Widget _buildAccountingAndExpenses(PosStore store, PosPalette p) {
    final posSalesTtc =
        store.completedOrders.fold<double>(0, (s, o) => s + o.grossTotal);
    final posTvaCollected =
        store.completedOrders.fold<double>(0, (s, o) => s + o.tvaAmountMru);
    final b2bSalesTtc = store.restoInvoices
        .where((i) => !i.isDevis && !i.isConverted)
        .fold<double>(0, (s, i) => s + i.totalTtcMru);
    final b2bTvaCollected = store.restoInvoices
        .where((i) => !i.isDevis && !i.isConverted)
        .fold<double>(0, (s, i) => s + i.tvaMru);

    final totalCaTtc = posSalesTtc + b2bSalesTtc;
    final totalTvaCollected = posTvaCollected + b2bTvaCollected;
    final totalCaHt = totalCaTtc - totalTvaCollected;

    final totalPurchasesTtc =
        store.restoPurchases.fold<double>(0, (s, pur) => s + pur.totalTtcMru);
    final totalPurchasesTva =
        store.restoPurchases.fold<double>(0, (s, pur) => s + pur.tvaMru);
    final totalPurchasesHt = totalPurchasesTtc - totalPurchasesTva;

    final totalExpensesTtc =
        store.restoExpenses.fold<double>(0, (s, e) => s + e.amountMru);
    final totalExpensesTva =
        store.restoExpenses.fold<double>(0, (s, e) => s + e.tvaMru);
    final totalExpensesHt = totalExpensesTtc - totalExpensesTva;

    final totalTvaDeductible = totalPurchasesTva + totalExpensesTva;
    final netTvaDue = totalTvaCollected - totalTvaDeductible;
    final netProfitHt = totalCaHt - totalPurchasesHt - totalExpensesHt;
    final netMarginPct = totalCaHt > 0 ? (netProfitHt / totalCaHt * 100) : 0.0;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    selected: _accountingSubTab == 0,
                    onSelected: (_) => setState(() => _accountingSubTab = 0),
                    label: Text(store.lang == 'ar'
                        ? '📈 حساب النتائج و TVA'
                        : '📈 Résultat & TVA 16 %'),
                  ),
                  ChoiceChip(
                    selected: _accountingSubTab == 4,
                    onSelected: (_) => setState(() => _accountingSubTab = 4),
                    label: Text(store.lang == 'ar'
                        ? '📊 الميزانية (أصول/خصوم)'
                        : '📊 Bilan (Actif / Passif)'),
                  ),
                  ChoiceChip(
                    selected: _accountingSubTab == 5,
                    onSelected: (_) => setState(() => _accountingSubTab = 5),
                    label: Text(store.lang == 'ar'
                        ? '📖 اليومية والقيود (OD)'
                        : '📖 Journal & OD'),
                  ),
                  ChoiceChip(
                    selected: _accountingSubTab == 6,
                    onSelected: (_) => setState(() => _accountingSubTab = 6),
                    label: Text(store.lang == 'ar'
                        ? '⚖️ ميزان المراجعة'
                        : '⚖️ Balance Générale'),
                  ),
                  ChoiceChip(
                    selected: _accountingSubTab == 2,
                    onSelected: (_) => setState(() => _accountingSubTab = 2),
                    label: Text(store.lang == 'ar'
                        ? '📚 الأستاذ والدليل المحاسبي'
                        : '📚 Grand Livre & Plan'),
                  ),
                  ChoiceChip(
                    selected: _accountingSubTab == 1,
                    onSelected: (_) => setState(() => _accountingSubTab = 1),
                    label: Text(store.lang == 'ar'
                        ? '💸 المصاريف (${store.restoExpenses.length})'
                        : '💸 Charges (${store.restoExpenses.length})'),
                  ),
                  ChoiceChip(
                    selected: _accountingSubTab == 3,
                    onSelected: (_) => setState(() => _accountingSubTab = 3),
                    label: Text(store.lang == 'ar'
                        ? '🏦 رأس المال والإهلاك'
                        : '🏦 Capital & Immobilisations'),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _exportAccountingCsv(store),
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: const Text('Exporter CSV'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openExpenseDialog(store),
                    icon: const Icon(Icons.add_card_rounded, size: 17),
                    label: const Text('Ajouter une Charge'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _accountingSubTab == 0
                ? AccountingSuitePanel(store: store, mode: 0)
                : _accountingSubTab == 4
                    ? AccountingSuitePanel(store: store, mode: 1)
                    : _accountingSubTab == 5
                        ? AccountingSuitePanel(store: store, mode: 2)
                        : _accountingSubTab == 6
                            ? AccountingSuitePanel(store: store, mode: 3)
                            : _accountingSubTab == 2
                                ? AccountingSuitePanel(store: store, mode: 4)
                                : _accountingSubTab == 3
                                    ? SingleChildScrollView(
                                        child: AccountingCapitalPanel(store: store),
                                      )
                                    : _accountingSubTab == 99
                                        ? ListView(
                    children: [
                      _accountingCard(
                        title: 'Compte de Résultat Synthétique (MRU)',
                        icon: Icons.trending_up_rounded,
                        p: p,
                        rows: [
                          (
                            'Chiffre d\'Affaires Caisse (TTC)',
                            '${posSalesTtc.toStringAsFixed(0)} MRU',
                            p.textPrimary
                          ),
                          (
                            'Facturation Clients B2B (TTC)',
                            '${b2bSalesTtc.toStringAsFixed(0)} MRU',
                            p.textPrimary
                          ),
                          (
                            'Total Produits / CA Hors Taxes (HT)',
                            '${totalCaHt.toStringAsFixed(0)} MRU',
                            p.primary
                          ),
                          (
                            '(-) Achats Fournisseurs & Matières (HT)',
                            '- ${totalPurchasesHt.toStringAsFixed(0)} MRU',
                            p.warning
                          ),
                          (
                            '(-) Charges d\'Exploitation & Pertes (HT)',
                            '- ${totalExpensesHt.toStringAsFixed(0)} MRU',
                            p.danger
                          ),
                          (
                            '= RÉSULTAT NET D\'EXPLOITATION',
                            '${netProfitHt.toStringAsFixed(0)} MRU (${netMarginPct.toStringAsFixed(1)} %)',
                            netProfitHt >= 0 ? p.success : p.danger
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _accountingCard(
                        title: 'Déclaration TVA Mauritanie — DGI (16 %)',
                        icon: Icons.account_balance_rounded,
                        p: p,
                        rows: [
                          (
                            'TVA Collectée — Ventes Caisse (16 %)',
                            '${posTvaCollected.toStringAsFixed(0)} MRU',
                            p.textPrimary
                          ),
                          (
                            'TVA Collectée — Factures B2B (16 %)',
                            '${b2bTvaCollected.toStringAsFixed(0)} MRU',
                            p.textPrimary
                          ),
                          (
                            'Total TVA Collectée',
                            '${totalTvaCollected.toStringAsFixed(0)} MRU',
                            p.primary
                          ),
                          (
                            '(-) TVA Déductible — Achats Fournisseurs',
                            '- ${totalPurchasesTva.toStringAsFixed(0)} MRU',
                            p.success
                          ),
                          (
                            '(-) TVA Déductible — Charges TTC',
                            '- ${totalExpensesTva.toStringAsFixed(0)} MRU',
                            p.success
                          ),
                          (
                            netTvaDue >= 0
                                ? '= TVA NETTE À PAYER (DGI)'
                                : '= CRÉDIT DE TVA À REPORTER',
                            '${netTvaDue.abs().toStringAsFixed(0)} MRU',
                            netTvaDue >= 0 ? p.warning : p.success
                          ),
                        ],
                      ),
                    ],
                  )
                : _accountingSubTab == 1
                    ? Builder(builder: (_) {
                        final now = DateTime.now();
                        final todayStr =
                            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
                        final q = _expSearchQuery.trim().toLowerCase();
                        final filteredExps = store.restoExpenses.where((exp) {
                          if (q.isNotEmpty) {
                            final hay =
                                '${exp.label} ${exp.category} ${exp.payMethod} ${exp.notes} ${exp.expenseDate}'
                                    .toLowerCase();
                            if (!hay.contains(q)) return false;
                          }
                          if (_expPeriodFilter == 'ALL') return true;
                          final dStr = exp.expenseDate.trim();
                          if (_expPeriodFilter == 'TODAY') {
                            return dStr == todayStr;
                          }
                          if (_expPeriodFilter == 'EXACT' &&
                              _expExactDay != null) {
                            final ex = _expExactDay!;
                            final exStr =
                                '${ex.year}-${ex.month.toString().padLeft(2, '0')}-${ex.day.toString().padLeft(2, '0')}';
                            return dStr == exStr;
                          }
                          final parsed = DateTime.tryParse(dStr);
                          if (parsed == null) return true;
                          final diffDays = now.difference(parsed).inDays;
                          if (_expPeriodFilter == 'WEEK') return diffDays <= 7;
                          if (_expPeriodFilter == 'MONTH') return diffDays <= 30;
                          return true;
                        }).toList();
                        final filteredTotal = filteredExps
                            .where((e) => !e.notes.contains('[ANNULÉE'))
                            .fold<double>(0.0, (s, e) => s + e.amountMru);

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                for (final opt in const [
                                  ('TODAY', 'Aujourd\'hui'),
                                  ('WEEK', '7 jours'),
                                  ('MONTH', '30 jours'),
                                  ('ALL', 'Tout'),
                                ])
                                  ChoiceChip(
                                    selected: _expPeriodFilter == opt.$1,
                                    onSelected: (_) => setState(
                                        () => _expPeriodFilter = opt.$1),
                                    label: Text(opt.$2,
                                        style: const TextStyle(fontSize: 12)),
                                  ),
                                ActionChip(
                                  avatar: const Icon(
                                      Icons.calendar_today_rounded,
                                      size: 14),
                                  backgroundColor: _expPeriodFilter == 'EXACT'
                                      ? p.primary.withValues(alpha: 0.18)
                                      : null,
                                  label: Text(
                                    _expPeriodFilter == 'EXACT' &&
                                            _expExactDay != null
                                        ? '${_expExactDay!.day.toString().padLeft(2, '0')}/${_expExactDay!.month.toString().padLeft(2, '0')}/${_expExactDay!.year}'
                                        : 'Jour précis',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  onPressed: () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: _expExactDay ?? now,
                                      firstDate: DateTime(2024),
                                      lastDate: DateTime(2035),
                                    );
                                    if (picked != null) {
                                      setState(() {
                                        _expExactDay = picked;
                                        _expPeriodFilter = 'EXACT';
                                      });
                                    }
                                  },
                                ),
                                SizedBox(
                                  width: 240,
                                  child: TextField(
                                    onChanged: (v) =>
                                        setState(() => _expSearchQuery = v),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      hintText:
                                          'Rechercher motif, catégorie, mode...',
                                      prefixIcon: Icon(Icons.search_rounded,
                                          size: 18),
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: p.danger.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                        color:
                                            p.danger.withValues(alpha: 0.35)),
                                  ),
                                  child: Text(
                                    '${filteredExps.length} charge(s) · Total : -${filteredTotal.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                      color: p.danger,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Expanded(
                              child: filteredExps.isEmpty
                                  ? Center(
                                      child: Text(
                                        store.restoExpenses.isEmpty
                                            ? 'Aucune charge enregistrée (Loyer, Salaires, SOMELEC, Gaz...).'
                                            : 'Aucune charge trouvée pour ce filtre.',
                                        style: TextStyle(color: p.textMuted),
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: filteredExps.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 8),
                                      itemBuilder: (_, idx) {
                                        final exp = filteredExps[idx];
                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: p.border),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: p.danger
                                                      .withValues(alpha: 0.14),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(exp.category,
                                                    style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: p.danger)),
                                              ),
                                              const SizedBox(width: 8),
                                              if (exp.notes.contains('[ANNULÉE')) ...[
                                                _docStatusBadge(
                                                    '❌ ANNULÉE', Colors.redAccent),
                                                const SizedBox(width: 6),
                                              ],
                                              Text(exp.label,
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      decoration: exp.notes
                                                              .contains(
                                                                  '[ANNULÉE')
                                                          ? TextDecoration
                                                              .lineThrough
                                                          : null,
                                                      color: p.textPrimary)),
                                            ],
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '${exp.expenseDate} · ${exp.payMethod}${exp.tvaMru > 0 ? ' · TVA: ${exp.tvaMru.toStringAsFixed(0)} MRU' : ''}${exp.notes.isNotEmpty ? ' · ${exp.notes}' : ''}',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: exp.notes
                                                        .contains('[ANNULÉE')
                                                    ? Colors.redAccent
                                                    : p.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      exp.notes.contains('[ANNULÉE')
                                          ? '0 MRU (Annulée)'
                                          : '- ${exp.amountMru.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14.5,
                                          color: exp.notes.contains('[ANNULÉE')
                                              ? p.textMuted
                                              : p.danger),
                                    ),
                                    if (!exp.notes.contains('[ANNULÉE')) ...[
                                      const SizedBox(width: 6),
                                      IconButton(
                                        tooltip: 'Modifier cette charge',
                                        icon: Icon(Icons.edit_outlined,
                                            size: 18, color: p.primary),
                                        onPressed: () async {
                                          final lblCtrl = TextEditingController(
                                              text: exp.label);
                                          final amtCtrl = TextEditingController(
                                              text: exp.amountMru
                                                  .toStringAsFixed(0));
                                          final noteCtrl =
                                              TextEditingController(
                                                  text: exp.notes);
                                          final payChoices = <String>{
                                            ..._payMethods,
                                            ...store.activeWallets,
                                            exp.payMethod,
                                          }.toList();
                                          String editCat = exp.category;
                                          String editPay = exp.payMethod;
                                          bool editTva = exp.tvaMru > 0;
                                          final saved = await showDialog<bool>(
                                            context: context,
                                            builder: (c2) => StatefulBuilder(
                                              builder: (c2, setE) => AlertDialog(
                                                title: const Text(
                                                    '✏️ Modifier la Charge'),
                                                content: SizedBox(
                                                  width: 440,
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      TextField(
                                                        controller: lblCtrl,
                                                        decoration:
                                                            const InputDecoration(
                                                          labelText: 'Libellé *',
                                                          border:
                                                              OutlineInputBorder(),
                                                        ),
                                                      ),
                                                      const SizedBox(height: 10),
                                                      TextField(
                                                        controller: amtCtrl,
                                                        keyboardType:
                                                            TextInputType.number,
                                                        decoration:
                                                            const InputDecoration(
                                                          labelText:
                                                              'Montant (MRU) *',
                                                          suffixText: 'MRU',
                                                          border:
                                                              OutlineInputBorder(),
                                                        ),
                                                      ),
                                                      const SizedBox(height: 10),
                                                      DropdownButtonFormField<
                                                          String>(
                                                        initialValue: payChoices
                                                                .contains(
                                                                    editPay)
                                                            ? editPay
                                                            : payChoices.first,
                                                        decoration:
                                                            const InputDecoration(
                                                          labelText:
                                                              'Mode de règlement',
                                                          border:
                                                              OutlineInputBorder(),
                                                        ),
                                                        items: payChoices
                                                            .map((m) =>
                                                                DropdownMenuItem(
                                                                    value: m,
                                                                    child:
                                                                        Text(m)))
                                                            .toList(),
                                                        onChanged: (v) {
                                                          if (v != null) {
                                                            setE(() =>
                                                                editPay = v);
                                                          }
                                                        },
                                                      ),
                                                      const SizedBox(height: 10),
                                                      TextField(
                                                        controller: noteCtrl,
                                                        decoration:
                                                            const InputDecoration(
                                                          labelText:
                                                              'Motif / Notes',
                                                          border:
                                                              OutlineInputBorder(),
                                                        ),
                                                      ),
                                                      SwitchListTile(
                                                        contentPadding:
                                                            EdgeInsets.zero,
                                                        value: editTva,
                                                        onChanged: (v) => setE(
                                                            () => editTva = v),
                                                        title: const Text(
                                                            'Inclure TVA 16 %',
                                                            style: TextStyle(
                                                                fontSize: 13)),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.of(c2)
                                                            .pop(false),
                                                    child:
                                                        const Text('Annuler'),
                                                  ),
                                                  FilledButton(
                                                    onPressed: () =>
                                                        Navigator.of(c2)
                                                            .pop(true),
                                                    child: const Text(
                                                        'Enregistrer'),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                          final newLbl = lblCtrl.text.trim();
                                          final newAmt = double.tryParse(
                                                  amtCtrl.text.trim()) ??
                                              -1;
                                          final newNotes = noteCtrl.text.trim();
                                          lblCtrl.dispose();
                                          amtCtrl.dispose();
                                          noteCtrl.dispose();
                                          if (saved != true ||
                                              newLbl.isEmpty ||
                                              newAmt < 0) {
                                            return;
                                          }
                                          final err =
                                              await store.updateRestoExpense(
                                            id: exp.id,
                                            category: editCat,
                                            label: newLbl,
                                            amountMru: newAmt,
                                            includeTva: editTva,
                                            payMethod: editPay,
                                            notes: newNotes,
                                          );
                                          if (err != null) {
                                            _toast(err, isError: true);
                                          } else {
                                            _toast(
                                                '✏️ Charge modifiée & tracée en audit !');
                                          }
                                        },
                                      ),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.redAccent,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 4),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        icon: const Icon(Icons.undo_rounded,
                                            size: 14),
                                        label: const Text('Annuler',
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800)),
                                        onPressed: () async {
                                          final rCtrl = TextEditingController(
                                              text: 'Erreur de saisie');
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (c2) => AlertDialog(
                                              title: Text(
                                                  '↩️ Annuler la Charge · ${exp.label}'),
                                              content: SizedBox(
                                                width: 400,
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    const Text(
                                                      'La charge passe à 0 MRU avec le badge ❌ ANNULÉE et son motif reste conservé en trace comptable & audit.',
                                                      style: TextStyle(
                                                          fontSize: 12,
                                                          color:
                                                              Colors.blueGrey),
                                                    ),
                                                    const SizedBox(height: 10),
                                                    TextField(
                                                      controller: rCtrl,
                                                      decoration:
                                                          const InputDecoration(
                                                        labelText:
                                                            'Motif d\'annulation *',
                                                        border:
                                                            OutlineInputBorder(),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.of(c2)
                                                          .pop(false),
                                                  child: const Text('Fermer'),
                                                ),
                                                FilledButton(
                                                  style: FilledButton.styleFrom(
                                                      backgroundColor:
                                                          Colors.redAccent),
                                                  onPressed: () =>
                                                      Navigator.of(c2)
                                                          .pop(true),
                                                  child: const Text(
                                                      'Confirmer Annulation'),
                                                ),
                                              ],
                                            ),
                                          );
                                          final motif = rCtrl.text.trim();
                                          rCtrl.dispose();
                                          if (ok != true) return;
                                          final err =
                                              await store.cancelRestoExpense(
                                            exp.id,
                                            reason: motif,
                                          );
                                          if (err != null) {
                                            _toast(err, isError: true);
                                          } else {
                                            _toast(
                                                '↩️ Charge annulée avec trace & motif !');
                                          }
                                        },
                                      ),
                                    ],
                                    if (store.allowModifyValidatedInvoices)
                                      IconButton(
                                        tooltip: 'Supprimer définitivement',
                                        icon: Icon(Icons.delete_outline,
                                            size: 18, color: p.danger),
                                        onPressed: () async {
                                          final err = await store
                                              .deleteRestoExpense(exp.id);
                                          if (err != null) {
                                            _toast(err, isError: true);
                                          }
                                        },
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                            ),
                          ],
                        );
                      })
                    : _buildGeneralLedgerView(store, p),
          ),
        ],
      ),
    );
  }

  List<({String date, String type, String ref, String label, double debit, double credit, String method})>
      _computeLedgerEntries(PosStore store) {
    final entries = <({
      String date,
      String type,
      String ref,
      String label,
      double debit,
      double credit,
      String method
    })>[];

    for (final o in store.completedOrders) {
      final dt = (o.paidAt ?? o.createdAt).toIso8601String().substring(0, 10);
      entries.add((
        date: dt,
        type: 'VENTE_CAISSE',
        ref: o.ticketNumber,
        label: 'Ticket Caisse (${o.serverName ?? o.cashierName ?? o.staffName})',
        debit: 0,
        credit: o.grossTotal,
        method: o.payments.isNotEmpty
            ? o.payments.first.method.name.toUpperCase()
            : 'CASH',
      ));
    }
    for (final inv in store.restoInvoices
        .where((i) => !i.isDevis && !i.isConverted)) {
      final isAvoir = inv.isAvoir || inv.totalTtcMru < 0;
      entries.add((
        date: inv.docDate,
        type: isAvoir ? 'AVOIR_CLIENT' : 'FACTURE_B2B',
        ref: inv.docNumber,
        label: isAvoir
            ? '↩️ Avoir Client ${inv.clientName}'
            : '${inv.docType} Client ${inv.clientName}',
        debit: isAvoir ? inv.totalTtcMru.abs() : 0,
        credit: isAvoir ? 0 : inv.totalTtcMru,
        method: inv.payMethod,
      ));
    }
    for (final pur in store.restoPurchases) {
      entries.add((
        date: pur.docDate,
        type: 'ACHAT_FOURNISSEUR',
        ref: pur.docNumber,
        label: 'Achat ${pur.supplierName}',
        debit: pur.totalTtcMru,
        credit: 0,
        method: pur.payMethod,
      ));
    }
    for (final exp in store.restoExpenses) {
      entries.add((
        date: exp.expenseDate,
        type: 'CHARGE',
        ref: 'CHG-${exp.id}',
        label: '${exp.category} · ${exp.label}',
        debit: exp.amountMru,
        credit: 0,
        method: exp.payMethod,
      ));
    }
    entries.sort((a, b) => b.date.compareTo(a.date));
    return entries;
  }

  Widget _buildGeneralLedgerView(PosStore store, PosPalette p) {
    final entries = _computeLedgerEntries(store);
    if (entries.isEmpty) {
      return Center(
        child: Text('Aucune écriture comptable pour le moment.',
            style: TextStyle(color: p.textMuted)),
      );
    }
    return ListView.separated(
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (_, idx) {
        final e = entries[idx];
        final isCredit = e.credit > 0;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 86,
                child: Text(e.date,
                    style: TextStyle(fontSize: 12, color: p.textMuted)),
              ),
              SizedBox(
                width: 95,
                child: Text(e.ref,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: p.textPrimary)),
              ),
              Expanded(
                child: Text('${e.label} (${e.method})',
                    style: TextStyle(fontSize: 12.5, color: p.textPrimary)),
              ),
              Text(
                isCredit
                    ? '+ ${e.credit.toStringAsFixed(0)} MRU'
                    : '- ${e.debit.toStringAsFixed(0)} MRU',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: isCredit ? p.success : p.danger,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _exportAccountingCsv(PosStore store) async {
    final entries = _computeLedgerEntries(store);
    final buf = StringBuffer(
        'Date;Type;Reference;Libelle;ModePaiement;Debit_MRU;Credit_MRU\n');
    for (final e in entries) {
      buf.writeln(
          '${e.date};${e.type};${e.ref};"${e.label.replaceAll('"', '\'')}";${e.method};${e.debit.toStringAsFixed(0)};${e.credit.toStringAsFixed(0)}');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    _toast(
        'Grand Livre CSV (${entries.length} écritures) copié dans le presse-papiers ! Collez-le dans Excel.');
  }

  // =========================================================================
  // 6. TRÉSORERIE MULTI-COMPTES & CLÔTURES Z
  // =========================================================================

  String _treasuryCodeFor(String acc) {
    if (acc == 'Cash (Tiroir POS)') return '530 · Tiroir Caisse';
    if (acc == 'Caisse Centrale') return '531 · Coffre Direction';
    if (acc == 'Virement Bancaire') return '512 · Banque';
    return '517 · Portefeuille';
  }

  Future<void> _showTreasuryTransferDialog(
      PosStore store, PosPalette p, Map<String, double> balances) async {
    String fromAcc = 'Bankily';
    String toAcc = 'Caisse Centrale';
    final amtCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: const Text('🔄 Virement Inter-Comptes Trésorerie (580)'),
          content: SizedBox(
            width: 470,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: fromAcc,
                    decoration: const InputDecoration(
                        labelText: 'Compte Source (Débité)', isDense: true),
                    items: store.dynamicTreasuryAccounts
                        .map((a) => DropdownMenuItem(
                              value: a,
                              child: Text(
                                  '$a (${(balances[a] ?? 0).toStringAsFixed(0)} MRU)'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => fromAcc = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: toAcc,
                    decoration: const InputDecoration(
                        labelText: 'Compte Destination (Crédité)',
                        isDense: true),
                    items: store.dynamicTreasuryAccounts
                        .map((a) => DropdownMenuItem(
                              value: a,
                              child: Text(
                                  '$a (${(balances[a] ?? 0).toStringAsFixed(0)} MRU)'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => toAcc = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Montant transféré (MRU) *',
                        suffixText: 'MRU',
                        isDense: true),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Motif / Référence transfert (optionnel)',
                        hintText:
                            'Ex: Versement Z coffre, Dépôt banque, Recharge Bankily…',
                        isDense: true),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 12)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler')),
            FilledButton.icon(
              icon: const Icon(Icons.swap_horiz_rounded, size: 17),
              onPressed: () {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                final e = store.recordTreasuryTransfer(
                  fromAccount: fromAcc,
                  toAccount: toAcc,
                  amountMru: amt,
                  reason: reasonCtrl.text.trim(),
                );
                if (e != null) {
                  setD(() => err = e);
                  return;
                }
                Navigator.of(ctx).pop();
                _toast(
                    '🔄 Virement ${amt.toStringAsFixed(0)} MRU ($fromAcc → $toAcc) enregistré.');
              },
              label: const Text('Valider le Virement'),
            ),
          ],
        ),
      ),
    );
    amtCtrl.dispose();
    reasonCtrl.dispose();
  }

  Future<void> _showTreasuryInventoryDialog(
      PosStore store, PosPalette p, Map<String, double> balances,
      {String? initialAccount}) async {
    String selectedAcc = initialAccount ?? 'Caisse Centrale';
    final countedCtrl = TextEditingController(
      text: (balances[selectedAcc] ?? 0).toStringAsFixed(0),
    );
    final reasonCtrl = TextEditingController();
    bool openInvestigation = false;
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final theo = balances[selectedAcc] ?? 0.0;
          final counted = double.tryParse(countedCtrl.text.trim()) ?? theo;
          final diff = counted - theo;
          return AlertDialog(
            backgroundColor: p.surface,
            title: const Text('📋 Inventaire & Contrôle Coffre / Portefeuille'),
            content: SizedBox(
              width: 490,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedAcc,
                      decoration: const InputDecoration(
                          labelText: 'Compte contrôlé', isDense: true),
                      items: store.dynamicTreasuryAccounts
                          .map((a) => DropdownMenuItem(value: a, child: Text(a)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setD(() {
                            selectedAcc = v;
                            countedCtrl.text =
                                (balances[v] ?? 0).toStringAsFixed(0);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Solde Théorique Logiciel :',
                              style: TextStyle(color: p.textMuted)),
                          Text('${theo.toStringAsFixed(0)} MRU',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: p.textPrimary)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: countedCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setD(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Solde Réel Compté (Application / Coffre) *',
                        suffixText: 'MRU',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: (diff.abs() < 0.01
                                ? Colors.green
                                : (openInvestigation
                                    ? Colors.redAccent
                                    : Colors.amber.shade700))
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        diff.abs() < 0.01
                            ? '✅ Écart : 0 MRU (Compte parfaitement conforme)'
                            : 'Écart détecté : ${diff > 0 ? '+' : ''}${diff.toStringAsFixed(0)} MRU',
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 13),
                      ),
                    ),
                    if (diff.abs() >= 0.01) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            selected: !openInvestigation,
                            onSelected: (_) =>
                                setD(() => openInvestigation = false),
                            label: const Text('⚖️ Petit écart : Réajuster le solde',
                                style: TextStyle(fontSize: 12)),
                          ),
                          ChoiceChip(
                            selected: openInvestigation,
                            onSelected: (_) =>
                                setD(() => openInvestigation = true),
                            label: const Text('🚨 Gros écart : Ouvrir une Enquête',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Motif / Observation d\'inventaire *',
                        hintText:
                            'Ex: Frais transfert, Billet manquant à vérifier…',
                        isDense: true,
                      ),
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(err!,
                          style: const TextStyle(
                              color: Colors.redAccent, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler')),
              FilledButton(
                style: openInvestigation
                    ? FilledButton.styleFrom(backgroundColor: Colors.redAccent)
                    : null,
                onPressed: () {
                  if (reasonCtrl.text.trim().isEmpty && diff.abs() >= 0.01) {
                    setD(() => err = 'Indiquez le motif ou l\'observation.');
                    return;
                  }
                  store.recordTreasuryInventoryCheck(
                    account: selectedAcc,
                    countedMru: counted,
                    openInvestigation: openInvestigation && diff.abs() >= 0.01,
                    reason: reasonCtrl.text.trim(),
                  );
                  Navigator.of(ctx).pop();
                  _toast(openInvestigation && diff.abs() >= 0.01
                      ? '🚨 Enquête ouverte sur $selectedAcc (Écart: ${diff.toStringAsFixed(0)} MRU).'
                      : '✅ Inventaire $selectedAcc enregistré.');
                },
                child: Text(openInvestigation && diff.abs() >= 0.01
                    ? '🚨 Ouvrir Enquête'
                    : '✅ Valider Inventaire'),
              ),
            ],
          );
        },
      ),
    );
    countedCtrl.dispose();
    reasonCtrl.dispose();
  }

  void _showTreasuryAccountLedgerDialog(
    PosStore store,
    PosPalette p,
    String account,
    double currentBalance, {
    String terminalFilter = 'ALL',
  }) {
    final entries =
        store.accountLedgerEntries(account, terminalFilter: terminalFilter);
    final totalIn = entries
        .where((e) => e.deltaMru > 0)
        .fold<double>(0.0, (s, e) => s + e.deltaMru);
    final totalOut = entries
        .where((e) => e.deltaMru < 0)
        .fold<double>(0.0, (s, e) => s + (-e.deltaMru));

    ({String filename, String content}) buildLedgerCsvData() {
      final buf = StringBuffer('\uFEFF');
      buf.writeln('Date;Piece;Categorie;Libelle;Entree (MRU);Sortie (MRU)');
      for (final e in entries) {
        final dtStr =
            '${e.date.day.toString().padLeft(2, '0')}/${e.date.month.toString().padLeft(2, '0')}/${e.date.year} ${e.date.hour.toString().padLeft(2, '0')}:${e.date.minute.toString().padLeft(2, '0')}';
        final inc = e.deltaMru >= 0 ? e.deltaMru.toStringAsFixed(0) : '';
        final out = e.deltaMru < 0 ? (-e.deltaMru).toStringAsFixed(0) : '';
        buf.writeln(
            '"$dtStr";"${e.piece}";"${e.category}";"${e.label.replaceAll('"', '""')}";$inc;$out');
      }
      return (
        filename:
            'FullTek_GrandLivre_${account.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')}.csv',
        content: buf.toString(),
      );
    }

    void exportLedgerCsv() {
      final d = buildLedgerCsvData();
      final ok = downloadTextFile(d.filename, d.content);
      _toast(ok ? '📊 Export Excel Grand Livre téléchargé.' : 'Export prêt.');
    }

    String buildLedgerPdfHtml() {
      final rowsHtml = entries.map((e) {
        final dtStr =
            '${e.date.day.toString().padLeft(2, '0')}/${e.date.month.toString().padLeft(2, '0')}/${e.date.year} ${e.date.hour.toString().padLeft(2, '0')}:${e.date.minute.toString().padLeft(2, '0')}';
        final inc = e.deltaMru >= 0
            ? '<span style="color:#059669;font-weight:800">+${e.deltaMru.toStringAsFixed(0)}</span>'
            : '—';
        final out = e.deltaMru < 0
            ? '<span style="color:#dc2626;font-weight:800">-${(-e.deltaMru).toStringAsFixed(0)}</span>'
            : '—';
        return '<tr><td>$dtStr</td><td><b>${e.piece}</b></td><td>${e.category}</td><td>${e.label}</td><td style="text-align:right">$inc</td><td style="text-align:right">$out</td></tr>';
      }).join();
      return '''
        <style>@page { size: A4 portrait; margin: 14mm; }</style>
        <div style="font-family:Arial,sans-serif;color:#0f172a;padding:10px;">
          <h2 style="margin:0;">${store.tenantName} — Grand Livre : $account (${_treasuryCodeFor(account)})</h2>
          <p style="margin:4px 0 10px;color:#475569;font-size:11.5px;">
            Total Entrées : <b style="color:#059669">+${totalIn.toStringAsFixed(0)} MRU</b> ·
            Total Sorties : <b style="color:#dc2626">-${totalOut.toStringAsFixed(0)} MRU</b> ·
            Solde Actuel : <b>${currentBalance.toStringAsFixed(0)} MRU</b>
          </p>
          <table border="1" cellspacing="0" cellpadding="5" style="width:100%;border-collapse:collapse;font-size:10.5px;">
            <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
              <tr><th>Date</th><th>Pièce</th><th>Type</th><th>Détail / Opération</th><th style="text-align:right">Entrée</th><th style="text-align:right">Sortie</th></tr>
            </thead>
            <tbody>${rowsHtml.isNotEmpty ? rowsHtml : '<tr><td colspan="6" style="text-align:center;">Aucun mouvement</td></tr>'}</tbody>
          </table>
        </div>
      ''';
    }

    void exportLedgerPdf() {
      printReportA4Html('Grand Livre $account', buildLedgerPdfHtml());
    }

    String buildLedgerWhatsAppMsg() => '''*Grand Livre · $account (${_treasuryCodeFor(account)})*
${store.tenantName}
• Total Entrées : +${totalIn.toStringAsFixed(0)} MRU
• Total Sorties / Retraits : -${totalOut.toStringAsFixed(0)} MRU
• *Solde Actuel : ${currentBalance.toStringAsFixed(0)} MRU*
• Mouvements : ${entries.length} opération(s)''';

    void shareLedgerWhatsApp() {
      openExternalUrl(
          'https://wa.me/?text=${Uri.encodeComponent(buildLedgerWhatsAppMsg())}');
    }

    String ledgerFilter = 'ALL'; // ALL | IN | OUT | DEPENSE | ACHAT | PAIE | TIERS

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final visibleEntries = entries.where((e) {
            switch (ledgerFilter) {
              case 'IN':
                return e.deltaMru > 0;
              case 'OUT':
                return e.deltaMru < 0;
              case 'DEPENSE':
                return e.category.contains('DÉPENSE');
              case 'ACHAT':
                return e.category.contains('ACHAT');
              case 'PAIE':
                return e.category.contains('PAIE');
              case 'TIERS':
                return e.category.contains('CLIENT') ||
                    e.category.contains('FOURN');
              default:
                return true;
            }
          }).toList();
          return AlertDialog(
            backgroundColor: p.surface,
            title: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.account_balance_wallet_rounded,
                        color: p.primary),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Grand Livre · $account (${_treasuryCodeFor(account)})',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w900)),
                        Text(
                          'Entrées: +${totalIn.toStringAsFixed(0)} MRU · Sorties: -${totalOut.toStringAsFixed(0)} MRU · Solde: ${currentBalance.toStringAsFixed(0)} MRU',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      ],
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: exportLedgerCsv,
                      icon: const Icon(Icons.table_chart_rounded, size: 15),
                      label: const Text('Excel'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: exportLedgerPdf,
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                      label: const Text('PDF A4'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => showWhatsAppShareChooser(
                        context: ctx,
                        title: 'Grand Livre $account',
                        onOpenWhatsApp: shareLedgerWhatsApp,
                        onExportPdf: exportLedgerPdf,
                        onExportCsv: exportLedgerCsv,
                        messageText: buildLedgerWhatsAppMsg(),
                        tenantCode: store.tenantCode,
                        buildPdfHtml: buildLedgerPdfHtml,
                        buildCsvData: buildLedgerCsvData,
                      ),
                      icon: const Icon(Icons.share_rounded, size: 15),
                      label: const Text('WhatsApp'),
                    ),
                  ],
                ),
              ],
            ),
            content: SizedBox(
              width: 800,
              height: 460,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in const [
                        ('ALL', 'Tout'),
                        ('OUT', '↓ Sorties / Retraits'),
                        ('IN', '↑ Entrées'),
                        ('DEPENSE', '💸 Dépenses'),
                        ('ACHAT', '📦 Achats'),
                        ('PAIE', '👥 Paie 421'),
                        ('TIERS', '🤝 Tiers 411/401'),
                      ])
                        ChoiceChip(
                          selected: ledgerFilter == f.$1,
                          label: Text(f.$2,
                              style: const TextStyle(fontSize: 11.5)),
                          onSelected: (_) =>
                              setD(() => ledgerFilter = f.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: visibleEntries.isEmpty
                        ? Center(
                            child: Text(
                              'Aucun mouvement pour ce filtre sur $account.',
                              style: TextStyle(color: p.textMuted),
                            ),
                          )
                        : SingleChildScrollView(
                            child: DataTable(
                              headingRowHeight: 36,
                              dataRowMinHeight: 38,
                              dataRowMaxHeight: 46,
                              columnSpacing: 14,
                              columns: const [
                                DataColumn(
                                    label: Text('Date',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800))),
                                DataColumn(
                                    label: Text('Pièce',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800))),
                                DataColumn(
                                    label: Text('Type',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800))),
                                DataColumn(
                                    label: Text('Opération',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800))),
                                DataColumn(
                                    label: Text('Entrée / Sortie',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800)),
                                    numeric: true),
                              ],
                              rows: visibleEntries.map((e) {
                                final dtStr =
                                    '${e.date.day.toString().padLeft(2, '0')}/${e.date.month.toString().padLeft(2, '0')} ${e.date.hour.toString().padLeft(2, '0')}:${e.date.minute.toString().padLeft(2, '0')}';
                                final isPos = e.deltaMru >= 0;
                                return DataRow(cells: [
                                  DataCell(Text(dtStr,
                                      style: const TextStyle(fontSize: 11.5))),
                                  DataCell(Text(e.piece,
                                      style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700))),
                                  DataCell(Text(e.category,
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800))),
                                  DataCell(ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 280),
                                    child: Text(e.label,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            const TextStyle(fontSize: 11.5)),
                                  )),
                                  DataCell(Text(
                                    '${isPos ? '+' : '-'}${e.deltaMru.abs().toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                      color:
                                          isPos ? p.success : Colors.redAccent,
                                    ),
                                  )),
                                ]);
                              }).toList(),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.fact_check_outlined, size: 17),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _showTreasuryInventoryDialog(
                    store,
                    p,
                    store.computeTreasuryBalances(),
                    initialAccount: account,
                  );
                },
                label: const Text('Inventaire / Contrôler ce compte'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showResolveInvestigationDialog(
    PosStore store,
    PosPalette p,
    TreasuryMovement mv,
  ) async {
    final commentCtrl = TextEditingController();
    final resolutionCtrl = TextEditingController();
    bool applyAdjustment = false; // false = Cas A (Erreur retrouvée), true = Cas B (Perte/Réajustement)
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final live = store.treasuryMovements
              .cast<TreasuryMovement?>()
              .firstWhere((x) => x?.id == mv.id, orElse: () => mv)!;
          return AlertDialog(
            backgroundColor: p.surface,
            title: Text('🔍 Clôture d\'Enquête d\'Écart · ${live.id}'),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Colors.redAccent.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${live.fromAccount} · Théorique: ${live.theoreticalMru.toStringAsFixed(0)} MRU · Compté: ${live.countedMru.toStringAsFixed(0)} MRU → Écart: ${live.amountMru >= 0 ? '+' : ''}${live.amountMru.toStringAsFixed(0)} MRU',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 12.5),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Journal d\'enquête : ${live.reason}',
                            style:
                                TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: commentCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Ajouter une note d\'enquête horodatée',
                              hintText: 'Ex: Preuve Bankily vérifiée avec le livreur…',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () {
                            if (commentCtrl.text.trim().isEmpty) return;
                            store.addTreasuryInvestigationComment(
                                live.id, commentCtrl.text.trim());
                            commentCtrl.clear();
                            setD(() {});
                          },
                          child: const Text('➕ Ajouter'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Décision de clôture :',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          selected: !applyAdjustment,
                          onSelected: (_) =>
                              setD(() => applyAdjustment = false),
                          label: const Text(
                            'Cas A : Erreur retrouvée / Mouvement saisi (Clôturer sans perte)',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                        ChoiceChip(
                          selected: applyAdjustment,
                          onSelected: (_) =>
                              setD(() => applyAdjustment = true),
                          label: const Text(
                            'Cas B : Perte / Manquant confirmé (Réajuster le solde)',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: resolutionCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Motif de clôture / Imputation *',
                        hintText:
                            'Ex: BL fournisseur oublié saisi · ou Perte caisse imputée…',
                        isDense: true,
                      ),
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(err!,
                          style: const TextStyle(
                              color: Colors.redAccent, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Laisser ouverte'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor:
                      applyAdjustment ? Colors.redAccent : p.success,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  if (resolutionCtrl.text.trim().isEmpty) {
                    setD(() => err = 'Indiquez la conclusion de l\'enquête.');
                    return;
                  }
                  store.resolveTreasuryInvestigation(
                    live.id,
                    applyAdjustment: applyAdjustment,
                    resolutionNote: resolutionCtrl.text.trim(),
                  );
                  Navigator.of(ctx).pop();
                  _toast(applyAdjustment
                      ? '✅ Enquête ${live.id} clôturée avec réajustement de solde.'
                      : '✅ Enquête ${live.id} clôturée sans réajustement (erreur retrouvée).');
                },
                child: const Text('Clôturer l\'Enquête'),
              ),
            ],
          );
        },
      ),
    );
    commentCtrl.dispose();
    resolutionCtrl.dispose();
  }

  void _exportTreasuryCsv(PosStore store, Map<String, double> balances) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln('Compte Tresorerie;Classification;Solde Actuel (MRU)');
    for (final e in balances.entries) {
      buf.writeln(
          '"${e.key}";"${_treasuryCodeFor(e.key)}";${e.value.toStringAsFixed(0)}');
    }
    buf.writeln('');
    buf.writeln('Date;Piece;Type;Source;Destination;Montant/Ecart;Statut;Motif');
    for (final m in store.treasuryMovements) {
      buf.writeln(
          '"${m.createdAt.toIso8601String().substring(0, 16)}";"${m.id}";"${m.type}";"${m.fromAccount}";"${m.toAccount}";${m.amountMru.toStringAsFixed(0)};"${m.status}";"${m.reason.replaceAll('"', '""')}"');
    }
    final ok = downloadTextFile('FullTek_Tresorerie_MultiComptes.csv', buf.toString());
    _toast(ok ? '📊 Export Excel Trésorerie téléchargé.' : 'Export prêt sur Web.');
  }

  void _exportTreasuryPdf(PosStore store, Map<String, double> balances) {
    final total = balances.values.fold<double>(0.0, (s, v) => s + v);
    final accRows = balances.entries.map((e) {
      return '<tr><td><b>${_treasuryCodeFor(e.key)}</b></td><td>${e.key}</td><td style="text-align:right;font-weight:900;color:${e.value >= 0 ? '#059669' : '#dc2626'}">${e.value.toStringAsFixed(0)} MRU</td></tr>';
    }).join();
    final movRows = store.treasuryMovements.take(60).map((m) {
      final dt = m.createdAt.toLocal();
      final dtStr =
          '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      final desc = m.type == 'TRANSFER_580'
          ? '${m.fromAccount} → ${m.toAccount}'
          : '${m.fromAccount} (Théor: ${m.theoreticalMru.toStringAsFixed(0)} / Réel: ${m.countedMru.toStringAsFixed(0)})';
      return '<tr><td>$dtStr</td><td><b>${m.id}</b></td><td>${m.type}</td><td>$desc</td><td style="text-align:right;font-weight:800">${m.amountMru >= 0 && m.type != 'TRANSFER_580' ? '+' : ''}${m.amountMru.toStringAsFixed(0)} MRU</td><td>${m.status}</td><td>${m.reason}</td></tr>';
    }).join();
    final html = '''
      <style>@page { size: A4 portrait; margin: 14mm; }</style>
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:12px;">
        <h2 style="margin:0;">${store.tenantName} — Situation Trésorerie Multi-Comptes</h2>
        <p style="margin:4px 0 12px;color:#475569;">Trésorerie Nette Cumulée : <b>${total.toStringAsFixed(0)} MRU</b></p>
        <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:12px;">
          <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
            <tr><th>Classification</th><th>Compte / Portefeuille</th><th style="text-align:right">Solde Actuel</th></tr>
          </thead>
          <tbody>$accRows</tbody>
        </table>
        <h3 style="margin:18px 0 6px;">Journal des Virements Internes (580), Inventaires &amp; Enquêtes</h3>
        <table border="1" cellspacing="0" cellpadding="5" style="width:100%;border-collapse:collapse;font-size:10.5px;">
          <thead style="background:#1e293b;color:#fff;">
            <tr><th>Date</th><th>Pièce</th><th>Type</th><th>Comptes / Contrôle</th><th style="text-align:right">Montant/Écart</th><th>Statut</th><th>Motif</th></tr>
          </thead>
          <tbody>${movRows.isNotEmpty ? movRows : '<tr><td colspan="7" style="text-align:center;">Aucun virement ni inventaire enregistré</td></tr>'}</tbody>
        </table>
      </div>
    ''';
    printReportA4Html('Situation Tresorerie Multi-Comptes', html);
  }

  String _fmtAsOfDateTime(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
  }

  Widget _buildTreasuryAndClosings(PosStore store, PosPalette p) {
    final cashByTerminal = store.computeCashByTerminal(asOf: _treasuryAsOf);
    final terminalCodes = <String>[
      ...cashByTerminal.keys.where((k) => k != 'BACK-OFFICE'),
      if (cashByTerminal.containsKey('BACK-OFFICE')) 'BACK-OFFICE',
    ];
    if (_treasuryTerminalFilter != 'ALL' &&
        !terminalCodes.contains(_treasuryTerminalFilter)) {
      _treasuryTerminalFilter = 'ALL';
    }
    final balances = store.computeTreasuryBalances(
      terminalFilter: _treasuryTerminalFilter,
      asOf: _treasuryAsOf,
    );
    final totalLiquid =
        balances.values.fold<double>(0, (s, v) => s + v);
    final openInvestigations = store.treasuryMovements
        .where((m) => m.status == 'OPEN_INVESTIGATION')
        .length;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    selected: _treasurySubTab == 0,
                    onSelected: (_) => setState(() => _treasurySubTab = 0),
                    label: const Text('Comptes Trésorerie (Cash & Wallets)'),
                  ),
                  ChoiceChip(
                    selected: _treasurySubTab == 1,
                    onSelected: (_) => setState(() => _treasurySubTab = 1),
                    label: const Text('Clôtures de Caisse Z'),
                  ),
                  if (_treasurySubTab == 0) ...[
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        _toast('🔄 Synchronisation Trésorerie & Caisses…');
                        await store.syncPendingToCloud();
                        await store.pushMarketCloudState();
                        await store.fetchMarketCloudState(force: true);
                        await store.fetchBackOfficeData();
                        await store.syncAllForNewPcFromCloud();
                        if (mounted) setState(() {});
                        _toast('✅ Trésorerie & Wallets synchronisés sur tous les postes !');
                      },
                      icon: const Icon(Icons.sync_rounded, size: 16),
                      label: const Text('Sync Multi-Postes'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          _showTreasuryTransferDialog(store, p, balances),
                      icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                      label: const Text('Virement Inter-Comptes (580)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          _showTreasuryInventoryDialog(store, p, balances),
                      icon: const Icon(Icons.fact_check_outlined, size: 17),
                      label: Text(openInvestigations > 0
                          ? 'Inventaire Coffre ($openInvestigations enquête)'
                          : 'Inventaire Coffre / Wallet'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _exportTreasuryCsv(store, balances),
                      icon: const Icon(Icons.table_chart_rounded, size: 16),
                      label: const Text('Excel'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _exportTreasuryPdf(store, balances),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: const Text('PDF'),
                    ),
                  ],
                ],
              ),
              _kpiChip(
                  _treasuryAsOf != null
                      ? 'Trésorerie au ${_fmtAsOfDateTime(_treasuryAsOf!)}'
                      : (_treasuryTerminalFilter == 'ALL'
                          ? 'Trésorerie Nette Cumulée'
                          : 'Encaissements $_treasuryTerminalFilter'),
                  '${totalLiquid.toStringAsFixed(0)} MRU',
                  _treasuryAsOf != null ? const Color(0xFFF59E0B) : p.success,
                  p),
            ],
          ),
          if (_treasurySubTab == 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _treasuryAsOf != null
                    ? const Color(0xFFF59E0B).withValues(alpha: 0.12)
                    : p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _treasuryAsOf != null
                      ? const Color(0xFFF59E0B)
                      : p.border,
                ),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.history_rounded,
                          size: 16,
                          color: _treasuryAsOf != null
                              ? const Color(0xFFD97706)
                              : p.primary),
                      const SizedBox(width: 6),
                      Text(
                        'Contrôle Solde à Date & Heure :',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  ChoiceChip(
                    selected: _treasuryAsOf == null,
                    selectedColor:
                        const Color(0xFF10B981).withValues(alpha: 0.22),
                    checkmarkColor: const Color(0xFF10B981),
                    label: const Text('⚡ Temps Réel',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                    onSelected: (_) => setState(() => _treasuryAsOf = null),
                  ),
                  ChoiceChip(
                    selected: _treasuryAsOf != null &&
                        () {
                          final y = DateTime.now()
                              .subtract(const Duration(days: 1));
                          return _treasuryAsOf!.year == y.year &&
                              _treasuryAsOf!.month == y.month &&
                              _treasuryAsOf!.day == y.day &&
                              _treasuryAsOf!.hour == 23 &&
                              _treasuryAsOf!.minute == 59;
                        }(),
                    selectedColor:
                        const Color(0xFFF59E0B).withValues(alpha: 0.22),
                    checkmarkColor: const Color(0xFFD97706),
                    label: const Text('📅 Hier (23:59)',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                    onSelected: (_) {
                      final y =
                          DateTime.now().subtract(const Duration(days: 1));
                      setState(() => _treasuryAsOf =
                          DateTime(y.year, y.month, y.day, 23, 59, 59));
                    },
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.calendar_month_rounded, size: 15),
                    label: Text(
                      _treasuryAsOf != null
                          ? '🕒 Au ${_fmtAsOfDateTime(_treasuryAsOf!)}'
                          : '📅 Choisir Date & Heure précise',
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                    onPressed: () async {
                      final base = _treasuryAsOf ?? DateTime.now();
                      final pickedDate = await showDatePicker(
                        context: context,
                        initialDate: base,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now(),
                      );
                      if (pickedDate == null || !mounted) return;
                      final pickedTime = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(
                          hour: _treasuryAsOf?.hour ?? 23,
                          minute: _treasuryAsOf?.minute ?? 59,
                        ),
                      );
                      if (!mounted) return;
                      final hh = pickedTime?.hour ?? 23;
                      final mm = pickedTime?.minute ?? 59;
                      setState(() {
                        _treasuryAsOf = DateTime(pickedDate.year,
                            pickedDate.month, pickedDate.day, hh, mm, 59);
                      });
                    },
                  ),
                  if (_treasuryAsOf != null)
                    TextButton.icon(
                      onPressed: () => setState(() => _treasuryAsOf = null),
                      icon: const Icon(Icons.close_rounded, size: 15),
                      label: const Text('Revenir au Temps Réel',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                ],
              ),
            ),
          ],
          if (_treasurySubTab == 0 && terminalCodes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.point_of_sale_rounded,
                          size: 16, color: p.primary),
                      const SizedBox(width: 6),
                      Text(
                        'Filtrer par Caisse & Tiroir Espèces (530) :',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: p.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    selected: _treasuryTerminalFilter == 'ALL',
                    onSelected: (_) =>
                        setState(() => _treasuryTerminalFilter = 'ALL'),
                    label: const Text(
                      '🖥️ Toutes Caisses (Consolidé)',
                      style:
                          TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  ...terminalCodes.map((code) {
                    final drawerCash = cashByTerminal[code] ?? 0.0;
                    final label = code == 'BACK-OFFICE'
                        ? '🏢 Back-Office · Cash ${drawerCash.toStringAsFixed(0)} MRU'
                        : '🗄️ Caisse $code · Cash ${drawerCash.toStringAsFixed(0)} MRU';
                    return ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      selected: _treasuryTerminalFilter == code,
                      onSelected: (_) =>
                          setState(() => _treasuryTerminalFilter = code),
                      label: Text(
                        label,
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Expanded(
            child: _treasurySubTab == 0
                ? ListView(
                    children: [
                      GridView.extent(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        maxCrossAxisExtent: 280,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 1.72,
                        children: balances.entries.map((e) {
                          final posVal = e.value >= 0;
                          final isCashDrawer = e.key == 'Cash (Tiroir POS)';
                          final cardTitle = isCashDrawer &&
                                  _treasuryTerminalFilter != 'ALL'
                              ? 'Cash (Tiroir $_treasuryTerminalFilter)'
                              : e.key;
                          final perDrawerHint = isCashDrawer &&
                                  _treasuryTerminalFilter == 'ALL' &&
                                  cashByTerminal.isNotEmpty
                              ? cashByTerminal.entries
                                  .map((d) =>
                                      '${d.key}: ${d.value.toStringAsFixed(0)}')
                                  .join(' · ')
                              : null;
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _showTreasuryAccountLedgerDialog(
                              store,
                              p,
                              e.key,
                              e.value,
                              terminalFilter: _treasuryTerminalFilter,
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                          Icons
                                              .account_balance_wallet_outlined,
                                          color: p.primary,
                                          size: 19),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          cardTitle,
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              color: p.textPrimary),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Text(
                                        _treasuryCodeFor(e.key).split('·').first.trim(),
                                        style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${e.value.toStringAsFixed(0)} MRU',
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w900,
                                          color: posVal ? p.success : p.danger,
                                        ),
                                      ),
                                      if (perDrawerHint != null &&
                                          perDrawerHint.isNotEmpty)
                                        Text(
                                          perDrawerHint,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: p.textMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '📜 Grand Livre',
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: p.primary),
                                      ),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(6),
                                        onTap: () =>
                                            _showTreasuryInventoryDialog(
                                                store, p, balances,
                                                initialAccount: e.key),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          child: Text(
                                            '📋 Contrôler',
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: p.accent),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 18),
                      Builder(builder: (_) {
                        final filteredMovs =
                            store.treasuryMovements.where((m) {
                          final isOpenInv = m.status == 'OPEN_INVESTIGATION';
                          final isTransfer = m.type == 'TRANSFER_580';
                          if (_treasuryTypeFilter == 'TRANSFER_580' &&
                              !isTransfer) {
                            return false;
                          }
                          if (_treasuryTypeFilter == 'INVENTORY' &&
                              isTransfer) {
                            return false;
                          }
                          if (_treasuryTypeFilter == 'OPEN_INVESTIGATION' &&
                              !isOpenInv) {
                            return false;
                          }
                          if (_treasuryTypeFilter == 'RESOLVED' && isOpenInv) {
                            return false;
                          }
                          final dt = m.createdAt.toLocal();
                          final ymd =
                              '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
                          if (!_matchesDocPeriod(ymd, _treasuryPeriodFilter,
                              exactDay: _treasuryExactDay)) {
                            return false;
                          }
                          return true;
                        }).toList();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Journal des Virements Internes (580), Inventaires & Enquêtes (${filteredMovs.length}/${store.treasuryMovements.length})',
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  color: p.textPrimary),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                for (final item in [
                                  ('ALL', 'Tous', p.primary),
                                  (
                                    'TRANSFER_580',
                                    '🔁 Virements 580',
                                    const Color(0xFF0EA5E9)
                                  ),
                                  (
                                    'INVENTORY',
                                    '📋 Inventaires',
                                    const Color(0xFF14B8A6)
                                  ),
                                  (
                                    'OPEN_INVESTIGATION',
                                    '⚠️ Enquêtes',
                                    const Color(0xFFEF4444)
                                  ),
                                  (
                                    'RESOLVED',
                                    '✅ Validés / Résolus',
                                    const Color(0xFF10B981)
                                  ),
                                ])
                                  ChoiceChip(
                                    selected: _treasuryTypeFilter == item.$1,
                                    selectedColor:
                                        item.$3.withValues(alpha: 0.22),
                                    backgroundColor:
                                        item.$3.withValues(alpha: 0.07),
                                    side: BorderSide(
                                      color: _treasuryTypeFilter == item.$1
                                          ? item.$3
                                          : item.$3.withValues(alpha: 0.35),
                                      width: _treasuryTypeFilter == item.$1
                                          ? 1.5
                                          : 1,
                                    ),
                                    checkmarkColor: item.$3,
                                    label: Text(
                                      item.$2,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: _treasuryTypeFilter == item.$1
                                            ? item.$3
                                            : p.textPrimary,
                                      ),
                                    ),
                                    onSelected: (_) => setState(
                                        () => _treasuryTypeFilter = item.$1),
                                  ),
                                DropdownButton<String>(
                                  value: _treasuryPeriodFilter,
                                  underline: const SizedBox.shrink(),
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary),
                                  items: [
                                    const DropdownMenuItem(
                                        value: 'TODAY',
                                        child: Text("📅 Aujourd'hui")),
                                    const DropdownMenuItem(
                                        value: 'YESTERDAY',
                                        child: Text('📅 Hier')),
                                    const DropdownMenuItem(
                                        value: 'WEEK',
                                        child: Text('📅 7 jours')),
                                    const DropdownMenuItem(
                                        value: 'MONTH',
                                        child: Text('📅 Ce mois')),
                                    const DropdownMenuItem(
                                        value: 'YEAR',
                                        child: Text('📅 Cette année')),
                                    DropdownMenuItem(
                                        value: 'EXACT',
                                        child: Text(_exactDayLabel(
                                            _treasuryExactDay))),
                                    const DropdownMenuItem(
                                        value: 'ALL',
                                        child: Text('📅 Toutes dates')),
                                  ],
                                  onChanged: (v) async {
                                    if (v == null) return;
                                    if (v == 'EXACT') {
                                      final picked = await showDatePicker(
                                        context: context,
                                        initialDate:
                                            _treasuryExactDay ?? DateTime.now(),
                                        firstDate: DateTime(2020),
                                        lastDate: DateTime(2100),
                                      );
                                      if (picked != null && mounted) {
                                        setState(() {
                                          _treasuryExactDay = picked;
                                          _treasuryPeriodFilter = 'EXACT';
                                        });
                                      }
                                      return;
                                    }
                                    setState(() => _treasuryPeriodFilter = v);
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (filteredMovs.isEmpty)
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: p.border),
                                ),
                                child: Text(
                                  store.treasuryMovements.isEmpty
                                      ? 'Aucun virement interne ni inventaire coffre enregistré pour l\'instant.'
                                      : 'Aucun mouvement de trésorerie ne correspond à ces filtres.',
                                  style: TextStyle(color: p.textMuted),
                                ),
                              )
                            else
                              Container(
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: p.border),
                                ),
                                child: Column(
                                  children: filteredMovs.map((m) {
                                    final isOpenInv =
                                        m.status == 'OPEN_INVESTIGATION';
                                    final isTransfer =
                                        m.type == 'TRANSFER_580';
                                    final badgeColor = isOpenInv
                                        ? const Color(0xFFEF4444)
                                        : (isTransfer
                                            ? const Color(0xFF0EA5E9)
                                            : const Color(0xFF14B8A6));
                                    final badgeLabel = isOpenInv
                                        ? 'ENQUÊTE'
                                        : (isTransfer
                                            ? 'VIREMENT 580'
                                            : 'INVENTAIRE');
                                    final dt = m.createdAt.toLocal();
                                    final dtStr =
                                        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                                    return ListTile(
                                      dense: true,
                                      leading: Icon(
                                        isOpenInv
                                            ? Icons.warning_amber_rounded
                                            : (isTransfer
                                                ? Icons.swap_horiz_rounded
                                                : Icons.fact_check_rounded),
                                        color: badgeColor,
                                      ),
                                      title: Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          _docStatusBadge(
                                              badgeLabel, badgeColor),
                                          Text(
                                            isTransfer
                                                ? '${m.id} · ${m.fromAccount} → ${m.toAccount} (${m.amountMru.toStringAsFixed(0)} MRU)'
                                                : '${m.id} · ${m.fromAccount} (Théor.: ${m.theoreticalMru.toStringAsFixed(0)} · Réel: ${m.countedMru.toStringAsFixed(0)} · Écart: ${m.amountMru >= 0 ? '+' : ''}${m.amountMru.toStringAsFixed(0)} MRU)',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12.5,
                                                color: isOpenInv
                                                    ? Colors.redAccent
                                                    : p.textPrimary),
                                          ),
                                        ],
                                      ),
                                      subtitle: Text(
                                        '$dtStr · Par ${m.staffName} · ${m.reason}',
                                        style: TextStyle(
                                            color: p.textMuted, fontSize: 11),
                                      ),
                                      trailing: isOpenInv
                                          ? FilledButton(
                                              style: FilledButton.styleFrom(
                                                  backgroundColor:
                                                      Colors.redAccent),
                                              onPressed: () =>
                                                  _showResolveInvestigationDialog(
                                                      store, p, m),
                                              child: const Text(
                                                  'Enquête / Clôturer',
                                                  style:
                                                      TextStyle(fontSize: 11)),
                                            )
                                          : _docStatusBadge(
                                              m.status == 'RESOLVED'
                                                  ? '✅ RÉSOLU'
                                                  : '✅ VALIDÉ',
                                              const Color(0xFF10B981),
                                            ),
                                    );
                                  }).toList(),
                                ),
                              ),
                          ],
                        );
                      }),
                    ],
                  )
                : ClosingZView(store: store),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 7. ÉQUIPE, ACCÈS BACK-OFFICE & IDENTITÉ FISCALE (NIF / RC)
  // =========================================================================

  Widget _buildTeamAndFiscalSettings(PosStore store, PosPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                selected: _teamSubTab == 0,
                onSelected: (_) => setState(() => _teamSubTab = 0),
                label: const Text('Équipe, Profils & Accès Back-Office'),
              ),
              ChoiceChip(
                selected: _teamSubTab == 1,
                onSelected: (_) => setState(() => _teamSubTab = 1),
                label: Text(
                  'Identité Fiscale ${(store.tenantModule == 'market' || Uri.base.host.toLowerCase().contains('market.')) ? 'Magasin' : ((store.tenantModule == 'hotel' || Uri.base.host.toLowerCase().contains('hotel.')) ? 'Hôtel' : 'Restaurant')} (NIF / RC / Factures)',
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _teamSubTab == 0
              ? TeamProfilesView(store: store, backOfficeMode: true)
              : _buildFiscalIdentityForm(store, p),
        ),
      ],
    );
  }

  Widget _buildFiscalIdentityForm(PosStore store, PosPalette p) {
    return _FiscalIdentityFormCard(
      store: store,
      palette: p,
      onToast: _toast,
    );
  }

  Widget _accountingCard({
    required String title,
    required IconData icon,
    required PosPalette p,
    required List<(String, String, Color)> rows,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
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
              Icon(icon, color: p.primary, size: 20),
              const SizedBox(width: 8),
              Text(title,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: p.textPrimary)),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 8),
          for (int i = 0; i < rows.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      rows[i].$1,
                      style: TextStyle(
                        fontSize: i == rows.length - 1 ? 13.5 : 13,
                        fontWeight: i == rows.length - 1
                            ? FontWeight.w900
                            : FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    rows[i].$2,
                    style: TextStyle(
                      fontSize: i == rows.length - 1 ? 15 : 13.5,
                      fontWeight: FontWeight.w900,
                      color: rows[i].$3,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // =========================================================================
  // 8. DIALOGS PRO (Fournisseur, Relevé, Achat Multi-Lignes PMP, Facture A4, BOM, Inventaire)
  // =========================================================================

  void _showSupplierStatement(PosStore store, RestoSupplier sup) {
    final purchases = store.restoPurchases
        .where((pur) =>
            pur.supplierId == sup.id ||
            pur.supplierName.toLowerCase() == sup.name.toLowerCase())
        .toList();
    final settlements = store.thirdPartySettlements
        .where((st) =>
            st.tierType == 'SUPPLIER_401' &&
            (st.tierRef == '${sup.id}' ||
                st.tierName.trim().toLowerCase() ==
                    sup.name.trim().toLowerCase()))
        .toList();

    final rawMoves =
        <({String date, String ref, String label, double debit, double credit})>[];
    for (final pur in purchases) {
      final isRet = pur.totalTtcMru < 0 ||
          pur.status.toUpperCase() == 'RETURNED' ||
          pur.docNumber.toUpperCase().startsWith('RET-');
      rawMoves.add((
        date: pur.docDateTimeLabel,
        ref: pur.docNumber,
        label: isRet
            ? '↩️ Retour Fournisseur${pur.notes.isNotEmpty ? ' · ${pur.notes}' : ''}'
            : 'Facture / Réception Achat',
        debit: isRet ? pur.totalTtcMru.abs() : 0.0,
        credit: isRet ? 0.0 : pur.totalTtcMru,
      ));
      if (!isRet && pur.paidMru > 0.01) {
        rawMoves.add((
          date: pur.docDateTimeLabel,
          ref: pur.docNumber,
          label: 'Règlement (${pur.payMethod})',
          debit: pur.paidMru,
          credit: 0.0,
        ));
      }
    }
    for (final st in settlements) {
      final dt = st.createdAt;
      final dStr =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      rawMoves.add((
        date: dStr,
        ref: st.id,
        label:
            'Règlement ${st.paymentMethod}${st.note.trim().isNotEmpty ? ' · ${st.note.trim()}' : ''}',
        debit: st.amountMru,
        credit: 0.0,
      ));
    }
    rawMoves.sort((a, b) => a.date.compareTo(b.date));

    double running = 0;
    double totalDebit = 0;
    double totalCredit = 0;
    final ledger = <({
      String date,
      String ref,
      String label,
      double debit,
      double credit,
      double solde,
    })>[];
    for (final mv in rawMoves) {
      totalDebit += mv.debit;
      totalCredit += mv.credit;
      running += (mv.credit - mv.debit);
      ledger.add((
        date: mv.date,
        ref: mv.ref,
        label: mv.label,
        debit: mv.debit,
        credit: mv.credit,
        solde: running,
      ));
    }

    ({String filename, String content}) buildCsvData() {
      final sb = StringBuffer()
        ..writeln(
            '\uFEFFDate;Piece;Libelle;Debit (Regle MRU);Credit (Facture MRU);Solde (MRU)');
      for (final r in ledger) {
        sb.writeln(
            '"${r.date}";"${r.ref}";"${r.label.replaceAll('"', '""')}";${r.debit.toStringAsFixed(0)};${r.credit.toStringAsFixed(0)};${r.solde.toStringAsFixed(0)}');
      }
      sb.writeln(
          '"";"";"TOTAUX";${totalDebit.toStringAsFixed(0)};${totalCredit.toStringAsFixed(0)};${running.toStringAsFixed(0)}');
      final safeName = sup.name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      return (filename: 'releve_fournisseur_$safeName.csv', content: sb.toString());
    }

    void exportCsv() {
      final d = buildCsvData();
      downloadTextFile(d.filename, d.content);
    }

    String buildPdfHtml() {
      final rowsHtml = ledger
          .map((r) => '<tr>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">${r.date}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;font-weight:700;">${r.ref}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">${r.label}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;color:#059669;">${r.debit > 0 ? r.debit.toStringAsFixed(0) : '—'}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;color:#dc2626;">${r.credit > 0 ? r.credit.toStringAsFixed(0) : '—'}</td>'
              '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:800;">${r.solde.toStringAsFixed(0)} MRU</td>'
              '</tr>')
          .join('');
      return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:8px;">
  <div style="display:flex;justify-content:space-between;align-items:flex-end;border-bottom:2px solid #0f172a;padding-bottom:8px;margin-bottom:12px;">
    <div>
      <h2 style="margin:0;">Relevé Compte Fournisseur (401) — ${sup.name}</h2>
      <div style="font-size:11px;color:#475569;margin-top:3px;">${store.tenantName} · Tél: ${sup.phone}</div>
    </div>
    <div style="text-align:right;font-size:12px;">
      <div>Total Crédit (Facturé) : <b>${totalCredit.toStringAsFixed(0)} MRU</b></div>
      <div>Total Débit (Réglé) : <b>${totalDebit.toStringAsFixed(0)} MRU</b></div>
      <div>Solde Dû : <b style="color:#dc2626;">${running.toStringAsFixed(0)} MRU</b></div>
    </div>
  </div>
  <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
      <tr>
        <th style="text-align:left;">Date</th>
        <th style="text-align:left;">Pièce</th>
        <th style="text-align:left;">Libellé</th>
        <th style="text-align:right;">Débit (Réglé)</th>
        <th style="text-align:right;">Crédit (Facturé)</th>
        <th style="text-align:right;">Solde</th>
      </tr>
    </thead>
    <tbody>${rowsHtml.isEmpty ? '<tr><td colspan="6" style="text-align:center;padding:10px;color:#64748b;">Aucun mouvement enregistré</td></tr>' : rowsHtml}</tbody>
    <tfoot style="background:#f1f5f9;font-weight:900;">
      <tr>
        <td colspan="3">TOTAUX GÉNÉRAUX</td>
        <td style="text-align:right;color:#059669;">${totalDebit.toStringAsFixed(0)} MRU</td>
        <td style="text-align:right;color:#dc2626;">${totalCredit.toStringAsFixed(0)} MRU</td>
        <td style="text-align:right;">${running.toStringAsFixed(0)} MRU</td>
      </tr>
    </tfoot>
  </table>
</div>''';
    }

    void exportPdf() {
      printReportA4Html('Relevé Fournisseur — ${sup.name}', buildPdfHtml());
    }

    String buildWhatsappMsg() {
      final sb = StringBuffer()
        ..writeln('*Relevé Fournisseur (401) — ${sup.name}*')
        ..writeln(store.tenantName)
        ..writeln('')
        ..writeln('• Total Crédit (Facturé) : ${totalCredit.toStringAsFixed(0)} MRU')
        ..writeln('• Total Débit (Réglé) : ${totalDebit.toStringAsFixed(0)} MRU')
        ..writeln('• *Solde Dû : ${running.toStringAsFixed(0)} MRU*');
      return sb.toString();
    }

    final supDigits = sup.phone.replaceAll(RegExp(r'[^0-9]'), '');
    final supFullPhone = supDigits.length == 8 ? '222$supDigits' : supDigits;

    void shareWhatsapp() {
      final msg = buildWhatsappMsg();
      final url = supFullPhone.isNotEmpty
          ? 'https://wa.me/$supFullPhone?text=${Uri.encodeComponent(msg)}'
          : 'https://wa.me/?text=${Uri.encodeComponent(msg)}';
      openExternalUrl(url);
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Expanded(
              child: Text('📑 Relevé Fournisseur (401) · ${sup.name}'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.table_chart_rounded, size: 15),
              label: const Text('Excel/CSV',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              onPressed: exportCsv,
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
              label: const Text('PDF',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              onPressed: exportPdf,
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.share_rounded, size: 15),
              label: const Text('WhatsApp',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              onPressed: () => showWhatsAppShareChooser(
                context: ctx,
                title: 'Relevé Fournisseur ${sup.name}',
                onOpenWhatsApp: shareWhatsapp,
                onExportPdf: exportPdf,
                onExportCsv: exportCsv,
                messageText: buildWhatsappMsg(),
                phone: supFullPhone,
                tenantCode: store.tenantCode,
                buildPdfHtml: buildPdfHtml,
                buildCsvData: buildCsvData,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: (MediaQuery.of(ctx).size.width * 0.90).clamp(860.0, 1120.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  Text(
                    'Total Crédit (Facturé) : ${totalCredit.toStringAsFixed(0)} MRU',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: Colors.redAccent),
                  ),
                  Text(
                    'Total Débit (Réglé) : ${totalDebit.toStringAsFixed(0)} MRU',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: Colors.green),
                  ),
                  Text(
                    'Solde Dû : ${running.toStringAsFixed(0)} MRU',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ],
              ),
              const Divider(height: 16),
              if (ledger.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Text('Aucun mouvement enregistré pour ce fournisseur.'),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: SingleChildScrollView(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 36,
                        dataRowMinHeight: 38,
                        dataRowMaxHeight: 48,
                        horizontalMargin: 12,
                        columnSpacing: 18,
                        columns: const [
                          DataColumn(
                              label: Text('Date',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800))),
                          DataColumn(
                              label: Text('Pièce / Libellé',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800))),
                          DataColumn(
                              numeric: true,
                              label: Text('Débit (Réglé / Retour)',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800))),
                          DataColumn(
                              numeric: true,
                              label: Text('Crédit (Facturé)',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800))),
                          DataColumn(
                              numeric: true,
                              label: Text('Solde',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800))),
                        ],
                        rows: [
                          ...ledger.map((r) => DataRow(cells: [
                                DataCell(Text(r.date,
                                    softWrap: false,
                                    maxLines: 1,
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ]))),
                                DataCell(ConstrainedBox(
                                  constraints: const BoxConstraints(
                                      minWidth: 220, maxWidth: 340),
                                  child: Text('${r.ref} · ${r.label}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5)),
                                )),
                                DataCell(Text(
                                  r.debit > 0
                                      ? '${r.debit.toStringAsFixed(0)} MRU'
                                      : '—',
                                  softWrap: false,
                                  maxLines: 1,
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                      color: r.label.startsWith('↩️')
                                          ? Colors.deepOrange
                                          : Colors.green,
                                      fontWeight: FontWeight.w700),
                                )),
                                DataCell(Text(
                                  r.credit > 0
                                      ? '${r.credit.toStringAsFixed(0)} MRU'
                                      : '—',
                                  softWrap: false,
                                  maxLines: 1,
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                      color: Colors.redAccent,
                                      fontWeight: FontWeight.w700),
                                )),
                                DataCell(Text(
                                  '${r.solde.toStringAsFixed(0)} MRU',
                                  softWrap: false,
                                  maxLines: 1,
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                      fontWeight: FontWeight.w900),
                                )),
                              ])),
                          DataRow(cells: [
                            const DataCell(Text('TOTAUX',
                                style: TextStyle(fontWeight: FontWeight.w900))),
                            const DataCell(Text('')),
                            DataCell(Text(
                              '${totalDebit.toStringAsFixed(0)} MRU',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: Colors.green),
                            )),
                            DataCell(Text(
                              '${totalCredit.toStringAsFixed(0)} MRU',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: Colors.redAccent),
                            )),
                            DataCell(Text(
                              '${running.toStringAsFixed(0)} MRU',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w900),
                            )),
                          ]),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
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

  Future<void> _showA4InvoicePreview(PosStore store, RestoB2bInvoice inv) {
    final words = restoAmountToFrenchWords(inv.totalTtcMru);
    final previewText = '''
==========================================================
${store.tenantName.toUpperCase()}
${store.storeAddress.isNotEmpty ? store.storeAddress : 'Nouakchott, Mauritanie'}
Tél: ${store.storePhone} ${store.storeNif.isNotEmpty ? '· NIF: ${store.storeNif}' : ''} ${store.storeRc.isNotEmpty ? '· RC: ${store.storeRc}' : ''}
==========================================================
${inv.docType} N° : ${inv.docNumber}
Date       : ${inv.docDateTimeLabel}
Client     : ${inv.clientName} ${inv.clientPhone.isNotEmpty ? '(${inv.clientPhone})' : ''}
${inv.clientNif.isNotEmpty ? 'NIF Client : ${inv.clientNif}\n' : ''}----------------------------------------------------------
DÉSIGNATION                          QTÉ    P.U      TOTAL
----------------------------------------------------------
${inv.items.isNotEmpty ? inv.items.map((l) => '${l.label.padRight(34)} ${l.qty.toStringAsFixed(0).padLeft(4)}  ${_fmtPrice(l.unitPriceMru).padLeft(6)}  ${l.lineTotalMru.toStringAsFixed(0).padLeft(8)} MRU').join('\n') : '${(inv.notes.isNotEmpty ? inv.notes : 'Prestation Restauration / Traiteur').padRight(34)}    1  ${inv.totalTtcMru.toStringAsFixed(0).padLeft(6)}  ${inv.totalTtcMru.toStringAsFixed(0).padLeft(8)} MRU'}
----------------------------------------------------------
Total Hors Taxes (HT) : ${inv.subtotalHtMru.toStringAsFixed(0)} MRU
TVA Mauritanie (16 %) : ${inv.tvaMru.toStringAsFixed(0)} MRU
TOTAL TTC             : ${inv.totalTtcMru.toStringAsFixed(0)} MRU
Montant réglé         : ${inv.paidMru.toStringAsFixed(0)} MRU (${inv.payMethod})
Reste à payer         : ${inv.remainingMru.toStringAsFixed(0)} MRU
----------------------------------------------------------
Arrêté${inv.docType == 'FACTURE' ? 'e la présente facture' : (inv.docType == 'BL' ? ' le présent bordereau de livraison' : (inv.docType == 'AVOIR' ? 'e la présente facture d\'avoir' : ' le présent devis'))} à la somme de :
$words.
==========================================================
''';

    final docTitle = inv.docType == 'DEVIS'
        ? 'DEVIS COMMERCIAL'
        : (inv.docType == 'AVOIR'
            ? 'FACTURE D\'AVOIR'
            : (inv.docType == 'BL' ? 'BORDEREAU DE LIVRAISON' : 'FACTURE DE VENTE'));
    final monogram = store.tenantName.trim().isNotEmpty
        ? store.tenantName.trim().substring(0, 1).toUpperCase()
        : 'F';

    String buildPrintableHtml({bool a5 = false}) {
      const esc = HtmlEscape();
      final mktById = {for (final a in store.market.articles) a.id: a};
      final mktByName = {
        for (final a in store.market.articles) a.nameFr.trim().toLowerCase(): a,
      };
      final rowsHtml = (inv.items.isNotEmpty
              ? inv.items
              : [
                  RestoInvoiceLine(
                    label: inv.notes.isNotEmpty
                        ? inv.notes
                        : 'Prestation Restauration / Traiteur',
                    qty: 1,
                    unitPriceMru: inv.totalTtcMru,
                  )
                ])
          .map((l) {
            final art = (l.articleId.isNotEmpty ? mktById[l.articleId] : null) ??
                mktByName[l.label.trim().toLowerCase()];
            final cb = (art?.primaryBarcode ?? '').trim();
            final sku = (art?.sku ?? '').trim();
            final idParts = <String>[
              if (cb.isNotEmpty) '<b>${esc.convert(cb)}</b>',
              if (sku.isNotEmpty)
                '<span style="color:#64748b;">${esc.convert(sku)}</span>',
            ];
            final idHtml = idParts.isEmpty ? '—' : idParts.join('<br/>');
            return '<tr>'
                '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;font-size:10px;font-family:Consolas,monospace;color:#0f172a;">$idHtml</td>'
                '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;font-weight:700;">${esc.convert(l.label)}</td>'
                '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:center;">${l.qty.toStringAsFixed(0)}</td>'
                '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:right;">${_fmtPrice(l.unitPriceMru)} MRU</td>'
                '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:800;">${l.lineTotalMru.toStringAsFixed(0)} MRU</td>'
                '</tr>';
          })
          .join('');
      final statusBadge = inv.remainingMru <= 0.01
          ? '<span style="background:#dcfce7;color:#166534;padding:3px 10px;border-radius:999px;font-weight:800;font-size:11px;">PAYÉE</span>'
          : (inv.paidMru > 0
              ? '<span style="background:#fef3c7;color:#92400e;padding:3px 10px;border-radius:999px;font-weight:800;font-size:11px;">PARTIELLE</span>'
              : '<span style="background:#fee2e2;color:#991b1b;padding:3px 10px;border-radius:999px;font-weight:800;font-size:11px;">À TERME / IMPAYÉE</span>');
      return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;max-width:${a5 ? '148mm' : '210mm'};margin:0 auto;padding:${a5 ? '8px' : '16px'};font-size:${a5 ? '11px' : '12.5px'};">
  <div style="display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2.5px solid #1e3a8a;padding-bottom:12px;margin-bottom:14px;">
    <div style="display:flex;align-items:center;gap:12px;">
      <div style="width:46px;height:46px;border-radius:12px;background:#1e3a8a;color:#fff;display:flex;align-items:center;justify-content:center;font-size:22px;font-weight:900;">$monogram</div>
      <div>
        <div style="font-size:${a5 ? '16px' : '20px'};font-weight:900;color:#1e3a8a;letter-spacing:0.4px;">${store.tenantName}</div>
        <div style="color:#475569;font-size:11.5px;">${store.storeAddress}${store.storePhone.isNotEmpty ? ' · Tél: ${store.storePhone}' : ''}</div>
        <div style="color:#475569;font-size:11px;">${store.storeNif.isNotEmpty ? 'NIF: ${store.storeNif}' : ''}${store.storeRc.isNotEmpty ? ' · RC: ${store.storeRc}' : ''}</div>
      </div>
    </div>
    <div style="text-align:right;">
      <div style="font-size:${a5 ? '15px' : '18px'};font-weight:900;color:#0f172a;">$docTitle</div>
      <div style="font-size:13px;font-weight:800;color:#1e3a8a;">N° ${inv.docNumber}</div>
      <div style="font-size:11.5px;color:#475569;">Date : ${inv.docDateTimeLabel}</div>
      <div style="margin-top:4px;">$statusBadge</div>
    </div>
  </div>

  <div style="background:#f8fafc;border:1px solid #cbd5e1;border-radius:10px;padding:10px 12px;margin-bottom:14px;display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;">
    <div>
      <div style="font-size:10.5px;text-transform:uppercase;color:#64748b;font-weight:800;">Client / Destinataire</div>
      <div style="font-size:14px;font-weight:900;color:#0f172a;">${inv.clientName}</div>
      ${inv.clientPhone.isNotEmpty ? '<div style="font-size:11.5px;color:#475569;">Tél : ${inv.clientPhone}</div>' : ''}
      ${inv.clientNif.isNotEmpty ? '<div style="font-size:11.5px;color:#475569;">NIF Client : ${inv.clientNif}</div>' : ''}
    </div>
    <div style="text-align:right;">
      <div style="font-size:10.5px;text-transform:uppercase;color:#64748b;font-weight:800;">Conditions de règlement</div>
      <div style="font-size:12.5px;font-weight:800;color:#0f172a;">${inv.payMethod}</div>
      ${inv.notes.isNotEmpty ? '<div style="font-size:11px;color:#475569;margin-top:2px;">${inv.notes}</div>' : ''}
    </div>
  </div>

  <table border="0" cellspacing="0" cellpadding="0" style="width:100%;border-collapse:collapse;margin-bottom:14px;border:1px solid #cbd5e1;">
    <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
      <tr>
        <th style="padding:8px;text-align:left;width:130px;">Code-barres / Réf</th>
        <th style="padding:8px;text-align:left;">Désignation</th>
        <th style="padding:8px;text-align:center;width:60px;">Qté</th>
        <th style="padding:8px;text-align:right;width:110px;">P.U (MRU)</th>
        <th style="padding:8px;text-align:right;width:120px;">Total (MRU)</th>
      </tr>
    </thead>
    <tbody>$rowsHtml</tbody>
  </table>

  <div style="display:flex;justify-content:flex-end;margin-bottom:12px;">
    <table style="width:${a5 ? '230px' : '280px'};border-collapse:collapse;font-size:12px;">
      <tr><td style="padding:4px 6px;color:#475569;">Total Hors Taxes (HT)</td><td style="padding:4px 6px;text-align:right;font-weight:700;">${inv.subtotalHtMru.toStringAsFixed(0)} MRU</td></tr>
      <tr><td style="padding:4px 6px;color:#475569;">TVA Mauritanie (16 %)</td><td style="padding:4px 6px;text-align:right;font-weight:700;">${inv.tvaMru.toStringAsFixed(0)} MRU</td></tr>
      <tr style="background:#e2e8f0;font-weight:900;font-size:14px;"><td style="padding:7px 8px;">TOTAL TTC</td><td style="padding:7px 8px;text-align:right;color:#1e3a8a;">${inv.totalTtcMru.toStringAsFixed(0)} MRU</td></tr>
      <tr><td style="padding:4px 6px;color:#15803d;">Montant réglé</td><td style="padding:4px 6px;text-align:right;font-weight:800;color:#15803d;">${inv.paidMru.toStringAsFixed(0)} MRU</td></tr>
      <tr><td style="padding:4px 6px;color:#b91c1c;font-weight:800;">Reste à payer</td><td style="padding:4px 6px;text-align:right;font-weight:900;color:#b91c1c;">${inv.remainingMru.toStringAsFixed(0)} MRU</td></tr>
    </table>
  </div>

  <div style="padding:9px 12px;background:#f8fafc;border-left:4px solid #1e3a8a;border-radius:6px;margin-bottom:20px;font-size:11.5px;">
    Arrêté${inv.docType == 'FACTURE' ? 'e la présente facture' : (inv.docType == 'BL' ? ' le présent bordereau de livraison' : (inv.docType == 'AVOIR' ? 'e la présente facture d\'avoir' : ' le présent devis'))} à la somme de : <b>$words</b>.
  </div>

  <table style="width:100%;margin-top:22px;font-size:11.5px;">
    <tr>
      <td style="width:50%;text-align:center;"><b>Cachet & Signature (${store.tenantName})</b><br/><br/><br/>___________________</td>
      <td style="width:50%;text-align:center;"><b>Bon pour accord / Réception Client</b><br/><br/><br/>___________________</td>
    </tr>
  </table>
  ${DocumentBarcodeHelper.buildA4DocumentBarcodeStrip(docNumber: inv.docNumber, docType: docTitle, storeName: store.tenantName, totalMru: inv.totalTtcMru)}
</div>''';
    }

    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.description_rounded, color: Colors.blueAccent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$docTitle · ${inv.docNumber}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.blueGrey.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: Colors.blueGrey.withValues(alpha: 0.25)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${store.tenantName} · ${inv.docDateTimeLabel}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 13.5)),
                      Text(
                          'Client : ${inv.clientName}${inv.clientPhone.isNotEmpty ? ' (${inv.clientPhone})' : ''}'),
                      Text('Mode : ${inv.payMethod}${inv.notes.isNotEmpty ? ' · ${inv.notes}' : ''}',
                          style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                ...inv.items.map((l) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text('${l.qty.toStringAsFixed(0)}× ${l.label}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 12.5)),
                          ),
                          Text('${_fmtPrice(l.unitPriceMru)} MRU  →  ',
                              style: const TextStyle(fontSize: 11.5)),
                          Text('${l.lineTotalMru.toStringAsFixed(0)} MRU',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 12.5)),
                        ],
                      ),
                    )),
                const Divider(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('HT : ${inv.subtotalHtMru.toStringAsFixed(0)} MRU · TVA : ${inv.tvaMru.toStringAsFixed(0)} MRU',
                        style: const TextStyle(fontSize: 12)),
                    Text('TTC : ${inv.totalTtcMru.toStringAsFixed(0)} MRU',
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: Colors.blueAccent)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Réglé : ${inv.paidMru.toStringAsFixed(0)} MRU · Reste à payer : ${inv.remainingMru.toStringAsFixed(0)} MRU',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: inv.remainingMru > 0
                          ? Colors.orange
                          : Colors.green),
                ),
                const SizedBox(height: 6),
                Text('Arrêtée à : $words.',
                    style: const TextStyle(
                        fontSize: 11.5, fontStyle: FontStyle.italic)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fermer'),
          ),
          OutlinedButton.icon(
            onPressed: () {
              final wa = '''*$docTitle N° ${inv.docNumber}* — ${store.tenantName}
Client : ${inv.clientName}
Date : ${inv.docDate}
Total TTC : *${inv.totalTtcMru.toStringAsFixed(0)} MRU*
Réglé : ${inv.paidMru.toStringAsFixed(0)} MRU · Reste : *${inv.remainingMru.toStringAsFixed(0)} MRU*
(${inv.payMethod}${inv.notes.isNotEmpty ? ' · ${inv.notes}' : ''})''';
              final invDigits = inv.clientPhone.replaceAll(RegExp(r'[^0-9]'), '');
              final invPhone = invDigits.length == 8 ? '222$invDigits' : invDigits;
              showWhatsAppShareChooser(
                context: ctx,
                title: '$docTitle ${inv.docNumber}',
                onOpenWhatsApp: () => openExternalUrl(invPhone.isNotEmpty
                    ? 'https://wa.me/$invPhone?text=${Uri.encodeComponent(wa)}'
                    : 'https://wa.me/?text=${Uri.encodeComponent(wa)}'),
                onExportPdf: () => printReportA4Html(
                    '${inv.docType} ${inv.docNumber} (A4)',
                    buildPrintableHtml(a5: false)),
                messageText: wa,
                phone: invPhone,
                tenantCode: store.tenantCode,
                buildPdfHtml: () => buildPrintableHtml(a5: false),
              );
            },
            icon: const Icon(Icons.share_rounded, size: 16),
            label: const Text('WhatsApp'),
          ),
          if (inv.paidMru > 0.01 && !inv.isDevis && !inv.isAvoir)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                showPaymentReceiptDialog(
                  ctx,
                  store,
                  isSupplier: false,
                  tierName: inv.clientName,
                  tierPhone: inv.clientPhone,
                  docNumber: inv.docNumber,
                  amountPaidMru: inv.paidMru,
                  totalDocMru: inv.totalTtcMru,
                  previousPaidMru: 0,
                  payMethod: inv.payMethod,
                  reference: inv.notes,
                );
              },
              icon: const Icon(Icons.receipt_long_rounded, size: 16),
              label: Text('Reçu Règlement (${inv.paidMru.toStringAsFixed(0)} MRU)'),
            ),
          OutlinedButton.icon(
            onPressed: () {
              printReportA4Html(
                  '${inv.docType} ${inv.docNumber} (A5)',
                  buildPrintableHtml(a5: true));
            },
            icon: const Icon(Icons.print_outlined, size: 16),
            label: const Text('PDF A5'),
          ),
          FilledButton.icon(
            onPressed: () {
              printReportA4Html(
                  '${inv.docType} ${inv.docNumber} (A4)',
                  buildPrintableHtml(a5: false));
            },
            icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
            label: const Text('Imprimer PDF A4'),
          ),
        ],
      ),
    );
  }

  Future<void> _openPayB2bInvoiceDialog(
      PosStore store, RestoB2bInvoice inv) async {
    RestoB2bInvoice currentInv = inv;
    final amtCtrl =
        TextEditingController(text: currentInv.remainingMru.toStringAsFixed(0));
    final refCtrl = TextEditingController();
    final payChoices = <String>{
      ..._payMethods,
      ...store.activeWallets,
    }.toList();
    String method = payChoices.contains(currentInv.payMethod)
        ? currentInv.payMethod
        : payChoices.first;
    bool saving = false;
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final availAdv = store.availableClientAdvanceForInvoice(currentInv);
          final deductAdv = availAdv >= currentInv.remainingMru
              ? currentInv.remainingMru
              : availAdv;
          final remAfterAdv =
              (currentInv.remainingMru - deductAdv).clamp(0.0, 1e12);
          final advAfterDeduct = (availAdv - deductAdv).clamp(0.0, 1e12);
          return AlertDialog(
          title: Text('💳 Encaisser ${currentInv.docNumber} · ${currentInv.clientName}'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Reste à encaisser : ${currentInv.remainingMru.toStringAsFixed(0)} MRU (Total TTC : ${currentInv.totalTtcMru.toStringAsFixed(0)} MRU)',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
                if (availAdv > 0.01 && currentInv.remainingMru > 0.01) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.55),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '💳 Acompte Client (411) disponible : ${availAdv.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 12.5,
                            color: Color(0xFF14B8A6),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          remAfterAdv <= 0.01
                              ? 'Couvre 100% de ${currentInv.docNumber} (${deductAdv.toStringAsFixed(0)} MRU) · Acompte restant après déduction : ${advAfterDeduct.toStringAsFixed(0)} MRU.'
                              : 'Déduire ${deductAdv.toStringAsFixed(0)} MRU de l\'acompte → Reste à encaisser : ${remAfterAdv.toStringAsFixed(0)} MRU.',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.account_balance_wallet_rounded,
                              size: 16),
                          label: Text(
                            'Déduire ${deductAdv.toStringAsFixed(0)} MRU de l\'acompte',
                          ),
                          onPressed: saving
                              ? null
                              : () async {
                                  setD(() {
                                    saving = true;
                                    err = null;
                                  });
                                  final prevPaid = currentInv.paidMru;
                                  final r = await store
                                      .imputeClientAdvanceOnInvoice(currentInv);
                                  if (r.error != null) {
                                    if (ctx.mounted) {
                                      setD(() {
                                        saving = false;
                                        err = r.error;
                                      });
                                    }
                                    return;
                                  }
                                  final refreshed = store.restoInvoices
                                      .where((x) =>
                                          x.id == currentInv.id ||
                                          x.docNumber == currentInv.docNumber)
                                      .firstOrNull;
                                  if (r.remainingAfterMru <= 0.01) {
                                    if (ctx.mounted) Navigator.of(ctx).pop();
                                    _toast(
                                      '✅ ${currentInv.docNumber} soldée par Acompte Client (-${r.appliedMru.toStringAsFixed(0)} MRU · Acompte restant : ${r.advanceAfterMru.toStringAsFixed(0)} MRU) !',
                                    );
                                    if (mounted) {
                                      showPaymentReceiptDialog(
                                        context,
                                        store,
                                        isSupplier: false,
                                        tierName: currentInv.clientName,
                                        tierPhone: currentInv.clientPhone,
                                        docNumber: currentInv.docNumber,
                                        amountPaidMru: r.appliedMru,
                                        totalDocMru: currentInv.totalTtcMru,
                                        previousPaidMru: prevPaid,
                                        payMethod: 'Imputation Acompte 411',
                                        reference:
                                            'Déduit de l\'acompte client · Reste acompte : ${r.advanceAfterMru.toStringAsFixed(0)} MRU',
                                      );
                                    }
                                  } else {
                                    if (ctx.mounted) {
                                      setD(() {
                                        saving = false;
                                        if (refreshed != null) {
                                          currentInv = refreshed;
                                        }
                                        amtCtrl.text = r.remainingAfterMru
                                            .toStringAsFixed(0);
                                      });
                                    }
                                    _toast(
                                      '✅ ${r.appliedMru.toStringAsFixed(0)} MRU déduit de l\'acompte · Reste à encaisser : ${r.remainingAfterMru.toStringAsFixed(0)} MRU.',
                                    );
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!,
                        style: const TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w700)),
                  ),
                TextField(
                  controller: amtCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setD(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Montant encaissé (MRU) — Total ou Partiel *',
                    suffixText: 'MRU',
                  ),
                ),
                Builder(
                  builder: (_) {
                    final typed = double.tryParse(
                            amtCtrl.text.trim().replaceAll(',', '.')) ??
                        0;
                    final surplus = typed - currentInv.remainingMru;
                    if (surplus <= 0.01) return const SizedBox.shrink();
                    return Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF0D9488).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        '💡 Excédent de +${surplus.toStringAsFixed(0)} MRU → crédité automatiquement en Acompte / Avance sur le compte Client 411 (${currentInv.clientName}).',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration:
                      const InputDecoration(labelText: 'Mode de règlement'),
                  items: payChoices
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setD(() => method = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Référence / N° Virement ou Chèque (optionnel)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 17),
              label: Text(saving ? 'Enregistrement...' : 'Valider Encaissement'),
              onPressed: saving
                  ? null
                  : () async {
                      final amt = double.tryParse(
                              amtCtrl.text.trim().replaceAll(',', '.')) ??
                          0;
                      if (amt <= 0) {
                        setD(() => err = 'Montant invalide (> 0).');
                        return;
                      }
                      setD(() {
                        saving = true;
                        err = null;
                      });
                      final appliedToInv = amt > currentInv.remainingMru
                          ? currentInv.remainingMru
                          : amt;
                      final surplus = (amt - currentInv.remainingMru) > 0.01
                          ? (amt - currentInv.remainingMru)
                          : 0.0;
                      final e = await store.payRestoB2bInvoice(
                        currentInv.id,
                        appliedToInv,
                        payMethod: method,
                      );
                      if (e != null) {
                        if (ctx.mounted) {
                          setD(() {
                            saving = false;
                            err = e;
                          });
                        }
                        return;
                      }
                      final refText = refCtrl.text.trim();
                      if (surplus > 0.01) {
                        final client = store.ensureKarniCustomerForB2b(
                          currentInv.clientName,
                          currentInv.clientPhone,
                        );
                        store.recordClientSettlement(
                          customerId: client.id,
                          amountMru: surplus,
                          paymentMethod: method,
                          source: 'BACKOFFICE',
                          note:
                              'Excédent / Acompte sur règlement ${currentInv.docNumber}${refText.isNotEmpty ? ' · Réf: $refText' : ''}',
                        );
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      _toast(
                        surplus > 0.01
                            ? '✅ ${appliedToInv.toStringAsFixed(0)} MRU sur ${currentInv.docNumber} + ${surplus.toStringAsFixed(0)} MRU crédité en Avance Client 411 !'
                            : '✅ Règlement ${amt.toStringAsFixed(0)} MRU ($method) enregistré sur ${currentInv.docNumber} !',
                      );
                      if (mounted) {
                        showPaymentReceiptDialog(
                          context,
                          store,
                          isSupplier: false,
                          tierName: currentInv.clientName,
                          tierPhone: currentInv.clientPhone,
                          docNumber: currentInv.docNumber,
                          amountPaidMru: amt,
                          totalDocMru: currentInv.totalTtcMru,
                          previousPaidMru: currentInv.paidMru,
                          payMethod: method,
                          reference: surplus > 0.01
                              ? '${refText.isNotEmpty ? '$refText · ' : ''}Excédent +${surplus.toStringAsFixed(0)} MRU crédité en Avance Client 411'
                              : refText,
                        );
                      }
                    },
            ),
          ],
        );
        },
      ),
    );
    amtCtrl.dispose();
    refCtrl.dispose();
  }

  Future<void> _openPayPurchaseDialog(PosStore store, RestoPurchase pur) async {
    RestoPurchase currentPur = pur;
    double curRem() => currentPur.remainingMru > 0
        ? currentPur.remainingMru
        : currentPur.totalTtcMru;
    final amtCtrl = TextEditingController(text: curRem().toStringAsFixed(0));
    final refCtrl = TextEditingController();
    final payMethods = <String>{
      ..._payMethods,
      ...store.activeWallets,
    }.toList();
    String method = payMethods.first;
    bool saving = false;
    String? err;

    String supPhone = '';
    String supRef = '';
    for (final s in store.restoSuppliers) {
      if ((currentPur.supplierId != null && s.id == currentPur.supplierId) ||
          s.name.trim().toLowerCase() ==
              currentPur.supplierName.trim().toLowerCase()) {
        supPhone = s.phone;
        supRef = store.supplierAccountRef(s);
        break;
      }
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final rem = curRem();
          final availSupAdv =
              store.availableSupplierAdvanceForPurchase(currentPur);
          final deductSupAdv = availSupAdv >= rem ? rem : availSupAdv;
          final remAfterSupAdv = (rem - deductSupAdv).clamp(0.0, 1e12);
          final supAdvAfter = (availSupAdv - deductSupAdv).clamp(0.0, 1e12);
          return AlertDialog(
          title: Text('💸 Régler Fournisseur · ${currentPur.docNumber}'),
          content: SizedBox(
            width: 450,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${currentPur.supplierName} · Total : ${currentPur.totalTtcMru.toStringAsFixed(0)} MRU · Reste : ${rem.toStringAsFixed(0)} MRU',
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.blueGrey),
                ),
                if (availSupAdv > 0.01 && rem > 0.01) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.55),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '💳 Avance Fournisseur (401) disponible : ${availSupAdv.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 12.5,
                            color: Color(0xFF14B8A6),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          remAfterSupAdv <= 0.01
                              ? 'Couvre 100% de ${currentPur.docNumber} (${deductSupAdv.toStringAsFixed(0)} MRU) · Avance restante après déduction : ${supAdvAfter.toStringAsFixed(0)} MRU.'
                              : 'Déduire ${deductSupAdv.toStringAsFixed(0)} MRU de l\'avance → Reste à payer : ${remAfterSupAdv.toStringAsFixed(0)} MRU.',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.account_balance_wallet_rounded,
                              size: 16),
                          label: Text(
                            'Déduire ${deductSupAdv.toStringAsFixed(0)} MRU de l\'avance',
                          ),
                          onPressed: saving
                              ? null
                              : () async {
                                  setD(() {
                                    saving = true;
                                    err = null;
                                  });
                                  final prevPaid = currentPur.paidMru;
                                  final r = await store
                                      .imputeSupplierAdvanceOnPurchase(
                                          currentPur);
                                  if (r.error != null) {
                                    if (ctx.mounted) {
                                      setD(() {
                                        saving = false;
                                        err = r.error;
                                      });
                                    }
                                    return;
                                  }
                                  final refreshed = store.restoPurchases
                                      .where((x) =>
                                          x.id == currentPur.id ||
                                          x.docNumber == currentPur.docNumber)
                                      .firstOrNull;
                                  if (r.remainingAfterMru <= 0.01) {
                                    if (ctx.mounted) Navigator.of(ctx).pop();
                                    _toast(
                                      '✅ ${currentPur.docNumber} soldée par Avance Fournisseur (-${r.appliedMru.toStringAsFixed(0)} MRU · Avance restante : ${r.advanceAfterMru.toStringAsFixed(0)} MRU) !',
                                    );
                                    if (mounted) {
                                      showPaymentReceiptDialog(
                                        context,
                                        store,
                                        isSupplier: true,
                                        tierName: currentPur.supplierName,
                                        tierPhone: supPhone,
                                        docNumber: currentPur.docNumber,
                                        amountPaidMru: r.appliedMru,
                                        totalDocMru: currentPur.totalTtcMru,
                                        previousPaidMru: prevPaid,
                                        payMethod: 'Imputation Avance 401',
                                        reference:
                                            'Déduit de l\'avance fournisseur · Reste avance : ${r.advanceAfterMru.toStringAsFixed(0)} MRU',
                                      );
                                    }
                                  } else {
                                    if (ctx.mounted) {
                                      setD(() {
                                        saving = false;
                                        if (refreshed != null) {
                                          currentPur = refreshed;
                                        }
                                        amtCtrl.text = r.remainingAfterMru
                                            .toStringAsFixed(0);
                                      });
                                    }
                                    _toast(
                                      '✅ ${r.appliedMru.toStringAsFixed(0)} MRU déduit de l\'avance · Reste à payer : ${r.remainingAfterMru.toStringAsFixed(0)} MRU.',
                                    );
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: amtCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setD(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Montant versé (total ou partiel) *',
                    suffixText: 'MRU',
                    border: OutlineInputBorder(),
                  ),
                ),
                Builder(
                  builder: (_) {
                    final typed = double.tryParse(
                            amtCtrl.text.trim().replaceAll(',', '.')) ??
                        0;
                    final surplus = typed - rem;
                    if (surplus <= 0.01) return const SizedBox.shrink();
                    return Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF0D9488).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        '💡 Excédent de +${surplus.toStringAsFixed(0)} MRU → enregistré automatiquement en Avance Fournisseur (401) pour ${currentPur.supplierName}.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: payMethods.contains(method)
                      ? method
                      : payMethods.first,
                  decoration: const InputDecoration(
                    labelText: 'Mode de règlement',
                    border: OutlineInputBorder(),
                  ),
                  items: payMethods
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setD(() => method = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Référence / N° Transaction (optionnel)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!,
                      style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_circle_outline, size: 17),
              label: Text(saving ? 'Enregistrement...' : 'Valider & Reçu'),
              onPressed: saving
                  ? null
                  : () async {
                      final amt = double.tryParse(
                              amtCtrl.text.trim().replaceAll(',', '.')) ??
                          0;
                      if (amt <= 0) {
                        setD(() => err = 'Montant invalide (> 0).');
                        return;
                      }
                      setD(() {
                        saving = true;
                        err = null;
                      });
                      final appliedToPur = amt > rem ? rem : amt;
                      final surplus = (amt - rem) > 0.01 ? (amt - rem) : 0.0;
                      final e = await store.payRestoPurchase(
                        currentPur.id,
                        appliedToPur,
                        payMethod: method,
                      );
                      if (e != null) {
                        if (ctx.mounted) {
                          setD(() {
                            saving = false;
                            err = e;
                          });
                        }
                        return;
                      }
                      final refText = refCtrl.text.trim();
                      if (surplus > 0.01) {
                        store.recordSupplierPayment(
                          supplierName: currentPur.supplierName,
                          supplierRef: supRef,
                          amountMru: surplus,
                          paymentMethod: method,
                          source: 'BACKOFFICE',
                          note:
                              'Excédent / Avance sur règlement ${currentPur.docNumber}${refText.isNotEmpty ? ' · Réf: $refText' : ''}',
                        );
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      _toast(
                        surplus > 0.01
                            ? '✅ ${appliedToPur.toStringAsFixed(0)} MRU sur ${currentPur.docNumber} + ${surplus.toStringAsFixed(0)} MRU enregistré en Avance Fournisseur (401) !'
                            : '✅ Règlement fournisseur ${amt.toStringAsFixed(0)} MRU ($method) enregistré !',
                      );
                      if (mounted) {
                        showPaymentReceiptDialog(
                          context,
                          store,
                          isSupplier: true,
                          tierName: currentPur.supplierName,
                          tierPhone: supPhone,
                          docNumber: currentPur.docNumber,
                          amountPaidMru: amt,
                          totalDocMru: currentPur.totalTtcMru,
                          previousPaidMru: currentPur.paidMru,
                          payMethod: method,
                          reference: surplus > 0.01
                              ? '${refText.isNotEmpty ? '$refText · ' : ''}Excédent +${surplus.toStringAsFixed(0)} MRU en Avance Fournisseur (401)'
                              : refText,
                        );
                      }
                    },
            ),
          ],
        );
        },
      ),
    );
    amtCtrl.dispose();
    refCtrl.dispose();
  }

  Future<void> _openAddRecipeBomDialog(
    PosStore store, {
    MenuItem? preselectedProduct,
    RecipeBomLine? editingLine,
  }) async {
    String prodId = preselectedProduct?.id ??
        editingLine?.productId ??
        store.menuItems.first.id;
    if (!store.menuItems.any((m) => m.id == prodId)) {
      prodId = store.menuItems.first.id;
    }
    String ingId = editingLine?.ingredientId ?? store.ingredients.first.id;
    if (!store.ingredients.any((i) => i.id == ingId)) {
      ingId = store.ingredients.first.id;
    }
    final initialIng = store.ingredients.firstWhere((i) => i.id == ingId);
    String inputUnit = _unitOptionsFor(initialIng.unit).first;
    double initialDisplayQty = 150;
    if (editingLine != null) {
      final u = initialIng.unit.trim().toLowerCase();
      if (u == 'kg' && editingLine.qtyPerUnit < 1.0) {
        inputUnit = 'g';
        initialDisplayQty = editingLine.qtyPerUnit * 1000.0;
      } else if ((u == 'l' || u == 'litre' || u == 'litres') &&
          editingLine.qtyPerUnit < 1.0) {
        inputUnit = 'ml';
        initialDisplayQty = editingLine.qtyPerUnit * 1000.0;
      } else {
        inputUnit = initialIng.unit;
        initialDisplayQty = editingLine.qtyPerUnit;
      }
    } else if (inputUnit == 'kg' || inputUnit == 'L' || inputUnit == 'pcs') {
      initialDisplayQty = 1;
    }
    final qtyCtrl = TextEditingController(
      text: initialDisplayQty == initialDisplayQty.roundToDouble()
          ? initialDisplayQty.toStringAsFixed(0)
          : initialDisplayQty.toStringAsFixed(2),
    );
    final yieldCtrl = TextEditingController(text: '100');

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final selIng = store.ingredients
              .where((i) => i.id == ingId)
              .firstOrNull ?? store.ingredients.first;
          final unitOptions = _unitOptionsFor(selIng.unit);
          if (!unitOptions.contains(inputUnit)) {
            inputUnit = unitOptions.first;
          }
          final rawEntered =
              double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.')) ?? 0;
          final yieldPct = (double.tryParse(
                      yieldCtrl.text.trim().replaceAll(',', '.')) ??
                  100.0)
              .clamp(10.0, 100.0);
          final netInStockUnit =
              _convertToStockUnit(rawEntered, inputUnit, selIng.unit);
          final convertedQty = netInStockUnit / (yieldPct / 100.0);
          final previewCost = convertedQty * selIng.pmpCostMru;

          return AlertDialog(
            title: Text(editingLine != null
                ? 'Modifier Quantité · Fiche Technique'
                : 'Ajouter un Ingrédient à la Fiche Technique'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: prodId,
                      decoration:
                          const InputDecoration(labelText: 'Plat du Menu'),
                      items: store.menuItems
                          .map((m) => DropdownMenuItem(
                              value: m.id,
                              child: Text('${m.icon} ${m.nameFr}')))
                          .toList(),
                      onChanged: editingLine != null
                          ? null
                          : (v) {
                              if (v != null) setD(() => prodId = v);
                            },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: ingId,
                      decoration: const InputDecoration(
                          labelText: 'Marchandise / Sous-Recette'),
                      items: store.ingredients
                          .map((i) => DropdownMenuItem(
                              value: i.id,
                              child: Text(
                                  '${i.nameFr} (${i.unit} · PMP ${i.pmpCostMru.toStringAsFixed(0)} MRU)')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          final nextIng =
                              store.ingredients.firstWhere((i) => i.id == v);
                          setD(() {
                            ingId = v;
                            inputUnit = _unitOptionsFor(nextIng.unit).first;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Quantité nette assiette (ex: 150)',
                            ),
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: inputUnit,
                            decoration:
                                const InputDecoration(labelText: 'Unité'),
                            items: unitOptions
                                .map((u) => DropdownMenuItem(
                                    value: u, child: Text(u)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => inputUnit = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: yieldCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                            decoration: const InputDecoration(
                              labelText:
                                  'Rendement Net % (Épluchage / Parage)',
                              isDense: true,
                            ),
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Wrap(
                          spacing: 4,
                          children: [
                            for (final preset in const [
                              ('100%', '100'),
                              ('85% Frites', '85'),
                              ('80% Viande', '80'),
                              ('72% Poulet', '72'),
                            ])
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(preset.$1,
                                    style: const TextStyle(fontSize: 10.5)),
                                onPressed: () =>
                                    setD(() => yieldCtrl.text = preset.$2),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: Colors.teal.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        'Net assiette : ${rawEntered.toStringAsFixed(rawEntered == rawEntered.roundToDouble() ? 0 : 2)} $inputUnit (Rendement ${yieldPct.toStringAsFixed(0)}%) → Brut déduit stock : ${convertedQty.toStringAsFixed(4)} ${selIng.unit} → Coût Réel : ${previewCost.toStringAsFixed(1)} MRU',
                        style: const TextStyle(
                            fontSize: 11.8, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              ElevatedButton(
                onPressed: () async {
                  if (convertedQty <= 0) {
                    _toast('Quantité invalide.', isError: true);
                    return;
                  }
                  final err = editingLine != null
                      ? await store.updateRecipeBomLine(
                          oldLineId: editingLine.id,
                          productId: prodId,
                          ingredientId: ingId,
                          qtyPerUnit: convertedQty,
                        )
                      : await store.saveRecipeBomLine(
                          productId: prodId,
                          ingredientId: ingId,
                          qtyPerUnit: convertedQty,
                        );
                  if (err != null) {
                    _toast(err, isError: true);
                    return;
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  _toast(editingLine != null
                      ? 'Quantité modifiée dans la fiche technique.'
                      : 'Fiche technique mise à jour.');
                },
                child: Text(
                    editingLine != null ? 'Mettre à jour' : 'Enregistrer'),
              ),
            ],
          );
        },
      ),
    );
    qtyCtrl.dispose();
    yieldCtrl.dispose();
  }

  void _printInventoryVarianceReportA4(PosStore store) {
    final esc = const HtmlEscape();
    final rows = StringBuffer();
    double totalVal = 0;
    for (final i in store.ingredients) {
      final val = i.currentStock * i.pmpCostMru;
      totalVal += val;
      final lastLog = _inventoryVarianceLogs
          .where((l) => l['ingredientId'] == i.id)
          .firstOrNull;
      final theo = lastLog != null
          ? (lastLog['theoretical'] as num).toStringAsFixed(2)
          : i.currentStock.toStringAsFixed(2);
      final real = lastLog != null
          ? (lastLog['counted'] as num).toStringAsFixed(2)
          : i.currentStock.toStringAsFixed(2);
      final diff =
          lastLog != null ? (lastLog['diffQty'] as num).toDouble() : 0.0;
      final diffMru =
          lastLog != null ? (lastLog['diffMru'] as num).toDouble() : 0.0;
      final diag = lastLog != null
          ? '${lastLog['diagnostic']}'
          : 'Conforme (non modifié)';
      rows.writeln(
        '<tr><td><b>${esc.convert(i.nameFr)}</b></td>'
        '<td class="num">$theo ${esc.convert(i.unit)}</td>'
        '<td class="num">$real ${esc.convert(i.unit)}</td>'
        '<td class="num">${diff >= 0 ? '+${diff.toStringAsFixed(2)}' : diff.toStringAsFixed(2)} ${esc.convert(i.unit)}</td>'
        '<td class="num">${diffMru >= 0 ? '+${diffMru.toStringAsFixed(0)}' : diffMru.toStringAsFixed(0)} MRU</td>'
        '<td>${esc.convert(diag)}</td></tr>',
      );
    }
    final html = '''
<div class="header">
  <div>
    <h1>RAPPORT D'INVENTAIRE &amp; ANALYSE DES ÉCARTS (VARIANCE)</h1>
    <div class="meta">${esc.convert(store.tenantName)} · Valorisation Stock Totale (PMP) : ${totalVal.toStringAsFixed(0)} MRU</div>
  </div>
</div>
<h2>Comparatif Stock Théorique (Fiches Techniques) vs Stock Réel Compté</h2>
<table>
  <thead><tr><th>Marchandise</th><th class="num">Stock Théorique</th><th class="num">Stock Réel</th><th class="num">Écart Qté</th><th class="num">Impact MRU</th><th>Diagnostic</th></tr></thead>
  <tbody>$rows</tbody>
</table>
''';
    printReportA4Html('Inventaire & Ecarts - ${store.tenantName}', html);
  }

  Future<void> _openInventoryCountDialog(PosStore store, Ingredient ing,
      {required bool isWaste}) async {
    final valCtrl = TextEditingController(
        text: isWaste ? '1' : ing.currentStock.toStringAsFixed(2));
    final reasonCtrl = TextEditingController(
        text: isWaste ? 'Péremption / Casse cuisine' : 'Inventaire physique');

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final entered =
              double.tryParse(valCtrl.text.trim().replaceAll(',', '.')) ?? 0;
          final diffQty = isWaste ? -entered : (entered - ing.currentStock);
          final diffMru = diffQty * ing.pmpCostMru;
          final diag = isWaste
              ? 'Perte / Casse déclarée'
              : (diffQty.abs() <= 0.01
                  ? 'Tolérance normale (< 1%)'
                  : (diffQty < 0
                      ? 'Manquant : Sur-dosage cuisine ou sortie non saisie'
                      : 'Excédent : Livraison non saisie ou erreur comptage'));

          return AlertDialog(
            title: Text(isWaste
                ? 'Déclarer Perte / Casse · ${ing.nameFr}'
                : 'Inventaire Physique & Écart · ${ing.nameFr}'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                      'Stock théorique actuel : ${ing.currentStock.toStringAsFixed(2)} ${ing.unit} (PMP: ${ing.pmpCostMru.toStringAsFixed(1)} MRU)'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: valCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: isWaste
                          ? 'Quantité perdue (${ing.unit}) *'
                          : 'Stock réel compté (${ing.unit}) *',
                    ),
                    onChanged: (_) => setD(() {}),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (diffQty < -0.01 ? Colors.red : Colors.teal)
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Écart : ${diffQty >= 0 ? '+${diffQty.toStringAsFixed(2)}' : diffQty.toStringAsFixed(2)} ${ing.unit} (${diffMru >= 0 ? '+${diffMru.toStringAsFixed(0)}' : diffMru.toStringAsFixed(0)} MRU)\nDiagnostic : $diag',
                      style: const TextStyle(
                          fontSize: 11.8, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Motif / Observation'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              ElevatedButton(
                onPressed: () async {
                  final numVal = double.tryParse(
                          valCtrl.text.trim().replaceAll(',', '.')) ??
                      0;
                  final prevTheo = ing.currentStock;
                  final err = await store.adjustIngredientInventory(
                    ingredientId: ing.id,
                    newStock: isWaste ? null : numVal,
                    wasteQty: isWaste ? numVal : null,
                    reason: reasonCtrl.text,
                    recordAsExpense: true,
                  );
                  if (err != null) {
                    _toast(err, isError: true);
                    return;
                  }
                  if (!isWaste) {
                    _inventoryVarianceLogs.insert(0, {
                      'ingredientId': ing.id,
                      'theoretical': prevTheo,
                      'counted': numVal,
                      'diffQty': numVal - prevTheo,
                      'diffMru': (numVal - prevTheo) * ing.pmpCostMru,
                      'diagnostic': diag,
                    });
                  }
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  _toast(isWaste
                      ? 'Perte déduite du stock et imputée en charges.'
                      : 'Stock ajusté et écart enregistré dans le rapport.');
                },
                child: const Text('Valider'),
              ),
            ],
          );
        },
      ),
    );
    valCtrl.dispose();
    reasonCtrl.dispose();
  }

  Future<void> _openSupplierDialog(PosStore store,
      {RestoSupplier? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final nifCtrl = TextEditingController(text: existing?.nif ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    String cat = existing?.category ?? _supplierCategories.first;
    if (!_supplierCategories.contains(cat)) cat = _supplierCategories.first;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final nextAutoId = existing?.id ??
              (store.restoSuppliers.isEmpty
                  ? 1
                  : (store.restoSuppliers
                          .map((s) => s.id)
                          .reduce((a, b) => a > b ? a : b) +
                      1));
          final autoRef = '401-${nextAutoId.toString().padLeft(4, '0')}';
          return AlertDialog(
          title: Row(
            children: [
              Expanded(
                child: Text(existing == null
                    ? 'Nouveau Fournisseur'
                    : 'Modifier ${existing.name}'),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF0EA5E9).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Réf. $autoRef',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF0284C7),
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Nom / Société *'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: cat,
                    decoration: const InputDecoration(labelText: 'Catégorie'),
                    items: _supplierCategories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setD(() => cat = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(labelText: 'Téléphone'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nifCtrl,
                    decoration: const InputDecoration(labelText: 'NIF / RC'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addrCtrl,
                    decoration: const InputDecoration(labelText: 'Adresse'),
                  ),
                  if (isSaving) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      setD(() => isSaving = true);
                      final err = await store.saveRestoSupplier(
                        existingId: existing?.id,
                        name: nameCtrl.text,
                        phone: phoneCtrl.text,
                        category: cat,
                        nif: nifCtrl.text,
                        address: addrCtrl.text,
                      );
                      if (err != null) {
                        if (ctx.mounted) setD(() => isSaving = false);
                        _toast(err, isError: true);
                        return;
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      _toast('Fournisseur enregistré en base de données.');
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Enregistrer'),
            ),
          ],
        );
        },
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    nifCtrl.dispose();
    addrCtrl.dispose();
  }

  Future<KarniCustomer?> _openQuickNewClient411Dialog(
    BuildContext parentCtx,
    PosStore store,
  ) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final limitCtrl = TextEditingController(text: '50000');
    String? err;
    final created = await showDialog<KarniCustomer>(
      context: parentCtx,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setM) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.person_add_alt_1_rounded, color: Color(0xFF0EA5E9)),
              SizedBox(width: 8),
              Text('Nouveau Client (411) rapide',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            ],
          ),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Nom / Entreprise / Institution *',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Téléphone',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: limitCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Plafond Crédit (MRU)',
                    isDense: true,
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!,
                      style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 17),
              label: const Text('Créer & Sélectionner'),
              onPressed: () {
                final nm = nameCtrl.text.trim();
                if (nm.isEmpty) {
                  setM(() => err = 'Le nom du client est obligatoire.');
                  return;
                }
                final lim =
                    double.tryParse(limitCtrl.text.trim()) ?? 50000.0;
                final cust = store.addQuickKarniCustomer(
                  name: nm,
                  phone: phoneCtrl.text.trim(),
                  creditLimitMru: lim,
                );
                Navigator.of(dCtx).pop(cust);
              },
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    limitCtrl.dispose();
    return created;
  }

  Future<RestoSupplier?> _openQuickNewSupplier401Dialog(
    BuildContext parentCtx,
    PosStore store,
  ) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final catCtrl = TextEditingController(text: 'Alimentaire / Divers');
    String? err;
    bool saving = false;
    final created = await showDialog<RestoSupplier>(
      context: parentCtx,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setM) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.local_shipping_rounded, color: Color(0xFFF59E0B)),
              SizedBox(width: 8),
              Text('Nouveau Fournisseur (401) rapide',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            ],
          ),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Nom du Fournisseur / Société *',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Téléphone',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: catCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catégorie',
                    isDense: true,
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!,
                      style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(dCtx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 17),
              label: Text(saving ? 'Création...' : 'Créer & Sélectionner'),
              onPressed: saving
                  ? null
                  : () async {
                      final nm = nameCtrl.text.trim();
                      if (nm.isEmpty) {
                        setM(() => err = 'Le nom du fournisseur est requis.');
                        return;
                      }
                      setM(() {
                        saving = true;
                        err = null;
                      });
                      final e = await store.saveRestoSupplier(
                        name: nm,
                        phone: phoneCtrl.text.trim(),
                        category: catCtrl.text.trim().isNotEmpty
                            ? catCtrl.text.trim()
                            : 'Alimentaire',
                      );
                      if (!dCtx.mounted) return;
                      if (e != null) {
                        setM(() {
                          saving = false;
                          err = e;
                        });
                        return;
                      }
                      final found = store.restoSuppliers
                          .where((s) =>
                              s.name.trim().toLowerCase() == nm.toLowerCase())
                          .firstOrNull;
                      Navigator.of(dCtx).pop(found);
                    },
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    catCtrl.dispose();
    return created;
  }

  Future<MarketArticle?> _openQuickNewMarketArticleDialog(
    BuildContext parentCtx,
    PosStore store,
  ) async {
    final mkt = store.market;
    final nameCtrl = TextEditingController();
    final eanCtrl = TextEditingController();
    final buyCtrl = TextEditingController(text: '0');
    final sellCtrl = TextEditingController();
    String unit = 'pcs';
    String? famId =
        mkt.famillesOf(null).isNotEmpty ? mkt.famillesOf(null).first.id : null;
    String? err;

    final created = await showDialog<MarketArticle>(
      context: parentCtx,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setM) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.add_box_rounded, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Text('Nouvel Article Market rapide',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Désignation Article *',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: eanCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Code-barres EAN-13 (scan)',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: unit,
                          isDense: true,
                          decoration: const InputDecoration(
                            labelText: 'Unité',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'pcs', child: Text('pcs')),
                            DropdownMenuItem(value: 'kg', child: Text('kg')),
                            DropdownMenuItem(value: 'L', child: Text('L')),
                            DropdownMenuItem(
                                value: 'Pack', child: Text('Pack')),
                            DropdownMenuItem(
                                value: 'Carton', child: Text('Carton')),
                          ],
                          onChanged: (v) => setM(() => unit = v ?? 'pcs'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: buyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Prix Achat HT (MRU)',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: sellCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Prix Vente TTC (MRU) *',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (mkt.famillesOf(null).isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: famId,
                      isExpanded: true,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Famille',
                        isDense: true,
                      ),
                      items: mkt
                          .famillesOf(null)
                          .map((f) => DropdownMenuItem(
                                value: f.id,
                                child: Text(f.nameFr,
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) => setM(() => famId = v),
                    ),
                  ],
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!,
                        style:
                            const TextStyle(color: Colors.red, fontSize: 12)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 17),
              label: const Text('Créer & Retourner'),
              onPressed: () {
                final nm = nameCtrl.text.trim();
                if (nm.isEmpty) {
                  setM(() => err = 'La désignation est obligatoire.');
                  return;
                }
                final ean = eanCtrl.text.trim();
                if (ean.isNotEmpty) {
                  final dup = mkt.articles
                      .where((a) => a.primaryBarcode.trim() == ean)
                      .firstOrNull;
                  if (dup != null) {
                    setM(() => err =
                        'Code-barres « $ean » déjà utilisé par « ${dup.nameFr} » (${dup.sku}).');
                    return;
                  }
                }
                final sell = double.tryParse(
                        sellCtrl.text.trim().replaceAll(',', '.')) ??
                    0;
                final buy = double.tryParse(
                        buyCtrl.text.trim().replaceAll(',', '.')) ??
                    0;
                if (sell <= 0) {
                  setM(() => err = 'Prix de vente TTC > 0 requis.');
                  return;
                }
                final isWeighed = unit == 'kg';
                final art = MarketArticle(
                  id: 'mkt-q-${DateTime.now().microsecondsSinceEpoch}',
                  sku: mkt.nextSku,
                  nameFr: nm,
                  shortTicketLabel: nm.length > 22 ? nm.substring(0, 22) : nm,
                  familleId: famId,
                  articleType: isWeighed ? 'WEIGHED' : 'STANDARD',
                  primaryBarcode: ean,
                  baseUnit: unit,
                  purchasePriceHtMru: buy,
                  pmpCostMru: buy,
                  retailPriceMru: sell,
                  currentStockBaseUnit: 0,
                );
                mkt.upsertArticle(art);
                Navigator.of(dCtx).pop(art);
              },
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    eanCtrl.dispose();
    buyCtrl.dispose();
    sellCtrl.dispose();
    return created;
  }

  Future<void> _openQuickMerchandiseDialog(
    BuildContext parentCtx,
    PosStore store,
  ) async {
    bool isNew = store.ingredients.isEmpty;
    Ingredient? selected =
        store.ingredients.isNotEmpty ? store.ingredients.first : null;
    final searchCtrl = TextEditingController();
    final frCtrl = TextEditingController(text: selected?.nameFr ?? '');
    final arCtrl = TextEditingController(text: selected?.nameAr ?? '');
    final barcodeCtrl = TextEditingController(text: selected?.barcode ?? '');
    final costCtrl = TextEditingController(
        text: selected != null ? selected.pmpCostMru.toStringAsFixed(0) : '');
    final minCtrl = TextEditingController(
        text: selected != null ? selected.minStock.toStringAsFixed(0) : '5');
    String unit = selected?.unit.isNotEmpty == true ? selected!.unit : 'kg';
    const unitOptions = [
      'kg',
      'g',
      'L',
      'ml',
      'pièce',
      'carton',
      'bouteille',
      'pack',
      'sac',
    ];
    if (!unitOptions.contains(unit)) unit = 'kg';
    bool isSaving = false;
    bool isTranslating = false;
    String? err;

    void bindIng(Ingredient ing) {
      isNew = false;
      selected = ing;
      frCtrl.text = ing.nameFr;
      arCtrl.text = ing.nameAr;
      barcodeCtrl.text = ing.barcode;
      costCtrl.text = ing.pmpCostMru.toStringAsFixed(0);
      minCtrl.text = ing.minStock.toStringAsFixed(0);
      unit = unitOptions.contains(ing.unit) ? ing.unit : 'kg';
    }

    void resetForNew() {
      isNew = true;
      selected = null;
      frCtrl.clear();
      arCtrl.clear();
      barcodeCtrl.clear();
      costCtrl.clear();
      minCtrl.text = '5';
      unit = 'kg';
      err = null;
    }

    await showDialog<void>(
      context: parentCtx,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = q.isEmpty
              ? store.ingredients
              : store.ingredients
                  .where((m) =>
                      m.nameFr.toLowerCase().contains(q) ||
                      m.nameAr.toLowerCase().contains(q) ||
                      m.sku.toLowerCase().contains(q) ||
                      m.barcode.toLowerCase().contains(q))
                  .toList();
          if (!isNew &&
              filtered.isNotEmpty &&
              (selected == null || !filtered.any((m) => m.id == selected!.id))) {
            bindIng(filtered.first);
          }

          Future<void> translate(String from, String to, bool force) async {
            if (isTranslating) return;
            final src = (from == 'fr' ? frCtrl.text : arCtrl.text).trim();
            final dst = to == 'ar' ? arCtrl : frCtrl;
            if (src.isEmpty) return;
            if (!force && dst.text.trim().isNotEmpty) return;
            setD(() => isTranslating = true);
            final tr = await store.translateMenuText(
              src,
              sourceLang: from,
              targetLang: to,
            );
            if (!ctx.mounted) return;
            setD(() {
              isTranslating = false;
              if (tr != null && tr.trim().isNotEmpty) {
                dst.text = tr.trim();
              }
            });
          }

          return AlertDialog(
            title: Row(
              children: [
                const Expanded(
                  child: Text(
                      '📦 Fiche Marchandise & Prix Achat (sans quitter le bon)'),
                ),
                TextButton.icon(
                  icon: Icon(
                      isNew ? Icons.edit_rounded : Icons.add_circle_outline,
                      size: 16),
                  label: Text(
                    isNew ? 'Modifier existante' : '+ Nouvelle',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                  onPressed: () {
                    setD(() {
                      if (isNew && store.ingredients.isNotEmpty) {
                        bindIng(store.ingredients.first);
                      } else {
                        resetForNew();
                      }
                    });
                  },
                ),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (err != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(err!,
                            style: const TextStyle(color: Colors.redAccent)),
                      ),
                    if (!isNew && store.ingredients.isNotEmpty) ...[
                      TextField(
                        controller: searchCtrl,
                        onChanged: (_) => setD(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Rechercher une marchandise / matière première',
                          prefixIcon: Icon(Icons.search_rounded, size: 18),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (filtered.isNotEmpty)
                        DropdownButtonFormField<String>(
                          initialValue: selected?.id,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Marchandise à modifier',
                            isDense: true,
                          ),
                          items: filtered
                              .map((m) => DropdownMenuItem(
                                    value: m.id,
                                    child: Text(
                                      '${m.nameFr} (${m.pmpCostMru.toStringAsFixed(0)} MRU / ${m.unit})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ))
                              .toList(),
                          onChanged: (id) {
                            final found = filtered
                                .where((m) => m.id == id)
                                .firstOrNull;
                            if (found != null) {
                              setD(() => bindIng(found));
                            }
                          },
                        ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: frCtrl,
                      onSubmitted: (_) => translate('fr', 'ar', false),
                      decoration: InputDecoration(
                        labelText: 'Nom Marchandise (Français) *',
                        suffixIcon: IconButton(
                          tooltip: 'Traduire IA → Arabe',
                          icon:
                              const Icon(Icons.auto_awesome_rounded, size: 18),
                          onPressed: isTranslating
                              ? null
                              : () => translate('fr', 'ar', true),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: arCtrl,
                      textDirection: TextDirection.rtl,
                      onSubmitted: (_) => translate('ar', 'fr', false),
                      decoration: InputDecoration(
                        labelText: 'Nom Marchandise (Arabe / عربي)',
                        suffixIcon: IconButton(
                          tooltip: 'Traduire IA → Français',
                          icon: const Icon(Icons.translate_rounded, size: 18),
                          onPressed: isTranslating
                              ? null
                              : () => translate('ar', 'fr', true),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: costCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Prix d\'achat / PMP (MRU) *',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: unit,
                            decoration: const InputDecoration(
                              labelText: 'Unité',
                              isDense: true,
                            ),
                            items: unitOptions
                                .map((u) =>
                                    DropdownMenuItem(value: u, child: Text(u)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => unit = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: minCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Seuil alerte stock min',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: barcodeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Code-barres / Réf',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
              FilledButton.icon(
                icon: isSaving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_rounded, size: 16),
                label: Text(isNew
                    ? 'Créer Marchandise'
                    : 'Enregistrer Marchandise'),
                onPressed: isSaving
                    ? null
                    : () async {
                        final cost = double.tryParse(costCtrl.text.trim()) ?? 0;
                        final minT = double.tryParse(minCtrl.text.trim()) ?? 0;
                        if (frCtrl.text.trim().isEmpty || cost < 0) {
                          setD(() =>
                              err = 'Nom et prix d\'achat valides requis.');
                          return;
                        }
                        setD(() {
                          isSaving = true;
                          err = null;
                        });
                        String? res;
                        if (isNew || selected == null) {
                          res = await store.addIngredient(
                            nameFr: frCtrl.text.trim(),
                            nameAr: arCtrl.text.trim(),
                            barcode: barcodeCtrl.text.trim(),
                            unit: unit,
                            currentStock: 0,
                            minThreshold: minT,
                            pmpCostMru: cost,
                          );
                        } else {
                          res = await store.updateIngredient(
                            id: selected!.id,
                            nameFr: frCtrl.text.trim(),
                            nameAr: arCtrl.text.trim(),
                            barcode: barcodeCtrl.text.trim(),
                            unit: unit,
                            currentStock: selected!.currentStock,
                            minThreshold: minT,
                            pmpCostMru: cost,
                          );
                        }
                        if (!ctx.mounted) return;
                        if (res != null) {
                          setD(() {
                            isSaving = false;
                            err = res;
                          });
                          return;
                        }
                        Navigator.of(ctx).pop();
                      },
              ),
            ],
          );
        },
      ),
    );
    searchCtrl.dispose();
    frCtrl.dispose();
    arCtrl.dispose();
    barcodeCtrl.dispose();
    costCtrl.dispose();
    minCtrl.dispose();
  }

  void _openDraftsModal(PosStore store, {required String kind}) {
    final title = kind == 'PURCHASE'
        ? '⏸️ Réceptions / Achats en attente'
        : '⏸️ Devis / BL / Factures B2B en attente';
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final drafts =
              BackOfficeDraftStore.load(store.tenantCode, kind: kind);
          return AlertDialog(
            title: Text(title,
                style: const TextStyle(
                    fontSize: 15.5, fontWeight: FontWeight.w900)),
            content: SizedBox(
              width: 560,
              child: drafts.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text('Aucun document en attente.'),
                      ),
                    )
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 380),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: drafts.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final d = drafts[i];
                          final dt = d.updatedAt.toLocal();
                          final stamp =
                              '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                          return ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              backgroundColor:
                                  Colors.amber.withValues(alpha: 0.2),
                              child: const Icon(
                                Icons.pause_rounded,
                                color: Colors.amber,
                                size: 18,
                              ),
                            ),
                            title: Text(
                              '${d.docType} · ${d.tierName.isNotEmpty ? d.tierName : '(Sans tiers)'}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text(
                              '$stamp · ${d.itemCount} ligne(s) · ${d.totalMru.toStringAsFixed(0)} MRU',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FilledButton.tonalIcon(
                                  icon: const Icon(Icons.play_arrow_rounded,
                                      size: 16),
                                  label: const Text('Reprendre',
                                      style: TextStyle(fontSize: 12)),
                                  onPressed: () {
                                    Navigator.of(ctx).pop();
                                    if (kind == 'PURCHASE') {
                                      _openPurchaseDialog(store,
                                          resumeDraft: d);
                                    } else {
                                      _openInvoiceDialog(
                                        store,
                                        docType: d.docType,
                                        resumeDraft: d,
                                      );
                                    }
                                  },
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: 'Supprimer brouillon',
                                  icon: const Icon(Icons.delete_outline_rounded,
                                      color: Colors.redAccent, size: 18),
                                  onPressed: () {
                                    BackOfficeDraftStore.remove(
                                        store.tenantCode, d.id);
                                    setD(() {});
                                    if (mounted) setState(() {});
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openPurchaseDialog(
    PosStore store, {
    RestoPurchase? initialPurchase,
    BackOfficeDraft? resumeDraft,
  }) async {
    final dp = resumeDraft?.payload;
    int? supId = (dp?['supplierId'] as num?)?.toInt() ??
        initialPurchase?.supplierId ??
        (store.restoSuppliers.isNotEmpty
            ? store.restoSuppliers.first.id
            : null);
    final supNameCtrl = TextEditingController(
        text: dp != null
            ? '${dp['supplierName'] ?? ''}'
            : (initialPurchase?.supplierName ??
                (store.restoSuppliers.isNotEmpty
                    ? store.restoSuppliers.first.name
                    : '')));
    final totalCtrl = TextEditingController(
        text: dp != null
            ? '${dp['total'] ?? ''}'
            : (initialPurchase != null
                ? initialPurchase.totalTtcMru.toStringAsFixed(0)
                : ''));
    final paidCtrl =
        TextEditingController(text: dp != null ? '${dp['paid'] ?? '0'}' : '0');
    final freightCtrl = TextEditingController(
        text: dp != null ? '${dp['freight'] ?? '0'}' : '0');
    final notesCtrl = TextEditingController(
        text: dp != null
            ? '${dp['notes'] ?? ''}'
            : (initialPurchase != null
                ? 'Renouvellement de ${initialPurchase.docNumber}'
                : ''));
    final lineQtyCtrl = TextEditingController(text: '1');
    final lineCostCtrl = TextEditingController(text: '150');
    final lineTotalCtrl = TextEditingController();
    final lineLotCtrl = TextEditingController();
    final lineExpiryCtrl = TextEditingController();
    final lineLotMeta = <({String lotNumber, DateTime? expiryDate})>[];
    DateTime? parseFlexDlc(String raw) {
      final s = raw.trim();
      if (s.isEmpty) return null;
      final iso = DateTime.tryParse(s);
      if (iso != null) return iso;
      final m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})$')
          .firstMatch(s);
      if (m != null) {
        final d = int.tryParse(m.group(1)!) ?? 0;
        final mo = int.tryParse(m.group(2)!) ?? 0;
        var y = int.tryParse(m.group(3)!) ?? 0;
        if (y < 100) y += 2000;
        if (d >= 1 && d <= 31 && mo >= 1 && mo <= 12 && y >= 2000) {
          return DateTime(y, mo, d);
        }
      }
      return null;
    }
    final lineQtyFocus = FocusNode();
    final lineCostFocus = FocusNode();
    final lineTotalFocus = FocusNode();
    bool userOverrodeTotal = dp?['userOverrodeTotal'] == true;
    // true uniquement quand l'utilisateur saisit explicitement "Total Ligne" (mode carton/pack) ;
    // sinon modifier Qté recalcule Total Ligne = Qté × P.U sans jamais écraser le P.U saisi.
    bool lineTotalEditedByUser = false;
    double parseNum(String raw) =>
        double.tryParse(raw.trim().replaceAll(',', '.').replaceAll(' ', '')) ??
        0;
    final purScanCtrl = TextEditingController();
    final purScanFocus = FocusNode();
    final purSearchCtrl = TextEditingController();
    int purSearchMatchIdx = 0;
    String? purScanMsg;
    final isMarketMode = store.tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    final catalogPool = isMarketMode
        ? store.market.articles
            .map((a) => (
                  id: a.id,
                  nameFr: a.nameFr,
                  sku: a.sku,
                  barcode: a.primaryBarcode,
                  unit: a.baseUnit,
                  defaultCostMru: a.effectiveCostMru > 0
                      ? a.effectiveCostMru
                      : a.purchasePriceHtMru,
                ))
            .toList()
        : store.ingredients
            .map((i) => (
                  id: i.id,
                  nameFr: i.nameFr,
                  sku: i.sku,
                  barcode: i.barcode,
                  unit: i.unit,
                  defaultCostMru:
                      store.lastPurchasePriceByIngId[i.id] ?? i.pmpCostMru,
                ))
            .toList();
    String? selectedIngId =
        catalogPool.isNotEmpty ? catalogPool.first.id : null;
    final lines = <RestoPurchaseLine>[
      if (dp != null && dp['lines'] is List)
        ...(dp['lines'] as List).whereType<Map>().map(
              (m) => RestoPurchaseLine(
                ingredientId: '${m['ingredientId'] ?? ''}',
                name: '${m['name'] ?? ''}',
                unit: '${m['unit'] ?? 'u'}',
                qty: (m['qty'] as num?)?.toDouble() ?? 1.0,
                unitCostMru: (m['unitCostMru'] as num?)?.toDouble() ?? 0.0,
              ),
            )
      else if (initialPurchase != null)
        ...initialPurchase.items.map(
          (l) => RestoPurchaseLine(
            ingredientId: l.ingredientId,
            name: l.name,
            unit: l.unit,
            qty: l.qty,
            unitCostMru: l.unitCostMru,
          ),
        ),
    ];
    bool includeTva = initialPurchase != null ? initialPurchase.tvaMru > 0 : false;
    const creditTermLabel = 'À terme (Crédit Fournisseur)';
    final purchasePayMethods = <String>{
      creditTermLabel,
      ..._payMethods,
      ...store.activeWallets,
    }.toList();
    String payMethod = (initialPurchase?.payMethod != null &&
            purchasePayMethods.contains(initialPurchase!.payMethod))
        ? initialPurchase.payMethod
        : creditTermLabel;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final linesSum =
              lines.fold<double>(0, (s, l) => s + l.lineTotalMru);
          final freight = double.tryParse(freightCtrl.text.trim()) ?? 0;
          final computedTotal = linesSum + freight;
          if (lines.isNotEmpty && !userOverrodeTotal) {
            totalCtrl.text = computedTotal.round().toString();
          }
          return AlertDialog(
            title: Row(
              children: [
                const Expanded(
                  child: Text(
                      'Réception Marchandises / Facture Fournisseur (PMP Auto)'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.directions_boat_filled_rounded,
                      size: 16),
                  label: const Text('🚢 Import Conteneur',
                      style: TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w800)),
                  onPressed: () async {
                    final contRes = await showContainerImportAssistantDialog(
                      context: ctx,
                      palette: FullTekThemes.paletteOf(ctx),
                      catalogIngredients: catalogPool
                          .map((i) => (id: i.id, name: i.nameFr, unit: i.unit))
                          .toList(),
                    );
                    if (contRes != null && contRes.lines.isNotEmpty) {
                      setD(() {
                        userOverrodeTotal = false;
                        for (final cl in contRes.lines) {
                          lines.add(RestoPurchaseLine(
                            ingredientId: cl.ingredientId,
                            name: cl.name,
                            unit: cl.unit,
                            qty: cl.qty,
                            unitCostMru: cl.landedUnitCostMru,
                          ));
                        }
                        if (notesCtrl.text.trim().isEmpty) {
                          notesCtrl.text = contRes.summaryNote;
                        } else {
                          notesCtrl.text =
                              '${notesCtrl.text.trim()} · ${contRes.summaryNote}';
                        }
                      });
                    }
                  },
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.inventory_2_outlined, size: 16),
                  label: Text(isMarketMode ? '+ Article' : 'Fiche Marchandise',
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w800)),
                  onPressed: () async {
                    if (isMarketMode) {
                      final art =
                          await _openQuickNewMarketArticleDialog(ctx, store);
                      if (art != null) {
                        final cost = art.effectiveCostMru > 0
                            ? art.effectiveCostMru
                            : art.purchasePriceHtMru;
                        setD(() {
                          catalogPool.insert(0, (
                            id: art.id,
                            nameFr: art.nameFr,
                            sku: art.sku,
                            barcode: art.primaryBarcode,
                            unit: art.baseUnit,
                            defaultCostMru: cost,
                          ));
                          selectedIngId = art.id;
                          lineTotalEditedByUser = false;
                          lineTotalCtrl.clear();
                          if (cost > 0) {
                            lineCostCtrl.text = cost.toStringAsFixed(0);
                          }
                          purScanMsg =
                              '✅ Article "${art.nameFr}" créé et sélectionné.';
                        });
                      }
                    } else {
                      await _openQuickMerchandiseDialog(ctx, store);
                      setD(() {});
                    }
                  },
                ),
              ],
            ),
            content: SizedBox(
              width: 680,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: store.restoSuppliers.isNotEmpty
                              ? DropdownButtonFormField<int>(
                                  initialValue: supId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                      labelText: 'Fournisseur'),
                                  items: store.restoSuppliers
                                      .map((s) => DropdownMenuItem(
                                          value: s.id,
                                          child: Text(s.name,
                                              overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: (v) {
                                    setD(() {
                                      supId = v;
                                      final found = store.restoSuppliers
                                          .where((s) => s.id == v)
                                          .firstOrNull;
                                      if (found != null) {
                                        supNameCtrl.text = found.name;
                                      }
                                    });
                                  },
                                )
                              : TextField(
                                  controller: supNameCtrl,
                                  decoration: const InputDecoration(
                                      labelText: 'Nom du fournisseur *'),
                                ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 10),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.add_business_rounded,
                              size: 16),
                          label: const Text('+ Fourn.',
                              style: TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800)),
                          onPressed: () async {
                            final s = await _openQuickNewSupplier401Dialog(
                                ctx, store);
                            if (s != null) {
                              setD(() {
                                supId = s.id;
                                supNameCtrl.text = s.name;
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    if (catalogPool.isNotEmpty) ...[
                      const Divider(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              isMarketMode
                                  ? 'Lignes Articles Supermarché (Entrée en stock + Recalcul PMP)'
                                  : 'Lignes Matières Premières (Entrée en stock + Recalcul PMP)',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 12.5),
                            ),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.upload_file_rounded, size: 15),
                            label: const Text('Importer CSV/Excel',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w800)),
                            onPressed: () async {
                              final csvCtrl = TextEditingController();
                              final imported = await showDialog<List<RestoPurchaseLine>>(
                                context: ctx,
                                builder: (c2) => AlertDialog(
                                  title: const Text(
                                      '📥 Importer Devis / Bon Fournisseur (CSV / Excel)'),
                                  content: SizedBox(
                                    width: 440,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        const Text(
                                          'Collez vos lignes Excel/CSV (1 ligne par article) :\nFormat : Désignation ou SKU ; Quantité ; Prix Unitaire',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        const SizedBox(height: 8),
                                        TextField(
                                          controller: csvCtrl,
                                          maxLines: 7,
                                          decoration: const InputDecoration(
                                            hintText:
                                                'EAU MINERAL TIJIRIT;20;150\nLAIT;10;120',
                                            border: OutlineInputBorder(),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.of(c2).pop(),
                                      child: const Text('Annuler'),
                                    ),
                                    FilledButton(
                                      onPressed: () {
                                        final parsed = <RestoPurchaseLine>[];
                                        for (final rawLine in csvCtrl.text
                                            .split(RegExp(r'\r?\n'))) {
                                          final trimmed = rawLine.trim();
                                          if (trimmed.isEmpty) continue;
                                          final cols = trimmed.split(
                                              RegExp(r'[;,\t]'));
                                          if (cols.length < 2) continue;
                                          final key = cols[0].trim().toLowerCase();
                                          final qty = double.tryParse(cols[1]
                                                  .trim()
                                                  .replaceAll(',', '.')) ??
                                              0;
                                          final pu = cols.length >= 3
                                              ? (double.tryParse(cols[2]
                                                      .trim()
                                                      .replaceAll(',', '.')) ??
                                                  0)
                                              : 0.0;
                                          if (qty <= 0) continue;
                                          final ing = store.ingredients
                                              .where((i) =>
                                                  i.sku.toLowerCase() == key ||
                                                  i.barcode.toLowerCase() ==
                                                      key ||
                                                  i.nameFr
                                                      .toLowerCase()
                                                      .contains(key))
                                              .firstOrNull;
                                          final effPu = pu > 0
                                              ? pu
                                              : (ing != null
                                                  ? (store.lastPurchasePriceByIngId[
                                                          ing.id] ??
                                                      ing.pmpCostMru)
                                                  : 0.0);
                                          parsed.add(RestoPurchaseLine(
                                            ingredientId: ing?.id ?? '',
                                            name: ing?.nameFr ?? cols[0].trim(),
                                            unit: ing?.unit ?? 'u',
                                            qty: qty,
                                            unitCostMru: effPu,
                                          ));
                                        }
                                        Navigator.of(c2).pop(parsed);
                                      },
                                      child: const Text('Importer les lignes'),
                                    ),
                                  ],
                                ),
                              );
                              csvCtrl.dispose();
                              if (imported != null && imported.isNotEmpty) {
                                setD(() {
                                  lines.addAll(imported);
                                  purScanMsg =
                                      '✅ ${imported.length} ligne(s) importée(s) depuis CSV/Excel !';
                                });
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: purScanCtrl,
                        focusNode: purScanFocus,
                        autofocus: true,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText:
                              '🔫 Scanner Code-barres / SKU → [Entrée] → Qté → [Entrée] → P.U → [Entrée]',
                          prefixIcon:
                              Icon(Icons.qr_code_scanner_rounded, size: 18),
                          isDense: true,
                        ),
                        onSubmitted: (raw) {
                          final q = raw.trim().toLowerCase();
                          if (q.isEmpty) return;
                          final ing = catalogPool.where((i) {
                            final bc = i.barcode.trim().toLowerCase();
                            final sku = i.sku.trim().toLowerCase();
                            return (bc.isNotEmpty && bc == q) ||
                                (sku.isNotEmpty && sku == q) ||
                                i.nameFr.toLowerCase().contains(q);
                          }).firstOrNull;
                          if (ing != null) {
                            final pu = ing.defaultCostMru;
                            setD(() {
                              selectedIngId = ing.id;
                              lineQtyCtrl.text = '1';
                              lineTotalCtrl.clear();
                              lineTotalEditedByUser = false;
                              lineCostCtrl.text =
                                  (pu > 0 ? pu : 100).toStringAsFixed(0);
                              purScanMsg =
                                  '⚡ ${ing.nameFr} (${ing.sku}) → saisissez Qté puis [Entrée]';
                              purScanCtrl.clear();
                            });
                            lineQtyFocus.requestFocus();
                            lineQtyCtrl.selection = TextSelection(
                              baseOffset: 0,
                              extentOffset: lineQtyCtrl.text.length,
                            );
                          } else {
                            setD(() => purScanMsg =
                                '⚠️ Code/Réf "$raw" introuvable dans le stock.');
                            purScanFocus.requestFocus();
                          }
                        },
                      ),
                      if (purScanMsg != null) ...[
                        const SizedBox(height: 4),
                        Text(purScanMsg!,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700)),
                      ],
                      const SizedBox(height: 6),
                      Builder(builder: (_) {
                        final q = purSearchCtrl.text.trim().toLowerCase();
                        final matches = q.isEmpty
                            ? <({
                                String id,
                                String nameFr,
                                String sku,
                                String barcode,
                                String unit,
                                double defaultCostMru,
                              })>[]
                            : (catalogPool.where((i) {
                                return i.nameFr.toLowerCase().contains(q) ||
                                    i.sku.toLowerCase().contains(q) ||
                                    i.barcode.toLowerCase().contains(q);
                              }).toList()
                                ..sort((a, b) {
                                  final aS =
                                      a.nameFr.toLowerCase().startsWith(q)
                                          ? 0
                                          : 1;
                                  final bS =
                                      b.nameFr.toLowerCase().startsWith(q)
                                          ? 0
                                          : 1;
                                  return aS.compareTo(bS);
                                }));
                        final visibleCount =
                            matches.length > 7 ? 7 : matches.length;
                        if (purSearchMatchIdx >= visibleCount) {
                          purSearchMatchIdx = 0;
                        }
                        void pickMatch(int idx) {
                          if (idx < 0 || idx >= visibleCount) return;
                          final ing = matches[idx];
                          final pu = ing.defaultCostMru;
                          setD(() {
                            selectedIngId = ing.id;
                            lineQtyCtrl.text = '1';
                            lineTotalCtrl.clear();
                            lineTotalEditedByUser = false;
                            if (pu > 0) {
                              lineCostCtrl.text = pu.toStringAsFixed(0);
                            }
                            purScanMsg =
                                '⚡ ${ing.nameFr} → saisissez Qté puis [Entrée]';
                            purSearchCtrl.clear();
                            purSearchMatchIdx = 0;
                          });
                          lineQtyFocus.requestFocus();
                          lineQtyCtrl.selection = TextSelection(
                            baseOffset: 0,
                            extentOffset: lineQtyCtrl.text.length,
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Focus(
                              onKeyEvent: (_, ev) {
                                if (ev is! KeyDownEvent || visibleCount == 0) {
                                  return KeyEventResult.ignored;
                                }
                                final lk = ev.logicalKey;
                                if (lk == LogicalKeyboardKey.arrowDown) {
                                  setD(() => purSearchMatchIdx =
                                      (purSearchMatchIdx + 1) % visibleCount);
                                  return KeyEventResult.handled;
                                }
                                if (lk == LogicalKeyboardKey.arrowUp) {
                                  setD(() => purSearchMatchIdx =
                                      (purSearchMatchIdx - 1 + visibleCount) %
                                          visibleCount);
                                  return KeyEventResult.handled;
                                }
                                if (lk == LogicalKeyboardKey.enter ||
                                    lk == LogicalKeyboardKey.numpadEnter) {
                                  pickMatch(purSearchMatchIdx);
                                  return KeyEventResult.handled;
                                }
                                return KeyEventResult.ignored;
                              },
                              child: TextField(
                                controller: purSearchCtrl,
                                onChanged: (_) => setD(() {
                                  purSearchMatchIdx = 0;
                                }),
                                onSubmitted: (_) => pickMatch(purSearchMatchIdx),
                                decoration: const InputDecoration(
                                  labelText:
                                      '🔍 Rechercher par Désignation (↑ ↓ + Entrée ↵ → Qté)',
                                  prefixIcon:
                                      Icon(Icons.search_rounded, size: 17),
                                  isDense: true,
                                ),
                              ),
                            ),
                            if (visibleCount > 0)
                              Container(
                                margin:
                                    const EdgeInsets.only(top: 4, bottom: 4),
                                constraints:
                                    const BoxConstraints(maxHeight: 150),
                                decoration: BoxDecoration(
                                  color: Theme.of(ctx)
                                      .colorScheme
                                      .surfaceContainerHighest
                                      .withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                      color: Theme.of(ctx)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.4)),
                                ),
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: visibleCount,
                                  separatorBuilder: (_, __) =>
                                      const Divider(height: 1),
                                  itemBuilder: (_, idx) {
                                    final ing = matches[idx];
                                    final pu = ing.defaultCostMru;
                                    final isSel = idx == purSearchMatchIdx;
                                    return Container(
                                      color: isSel
                                          ? Theme.of(ctx)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: 0.14)
                                          : null,
                                      child: ListTile(
                                        dense: true,
                                        visualDensity: VisualDensity.compact,
                                        title: Text(ing.nameFr,
                                            style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12,
                                                color: isSel
                                                    ? Theme.of(ctx)
                                                        .colorScheme
                                                        .primary
                                                    : null)),
                                        subtitle: Text(
                                          'Réf: ${ing.sku}${ing.barcode.isNotEmpty ? ' · CB: ${ing.barcode}' : ''} · ${ing.unit} · ${pu.toStringAsFixed(0)} MRU',
                                          style:
                                              const TextStyle(fontSize: 10.5),
                                        ),
                                        onTap: () => pickMatch(idx),
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        );
                      }),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Builder(builder: (_) {
                              final visiblePool = catalogPool.length > 200
                                  ? catalogPool.take(200).toList()
                                  : catalogPool;
                              if (selectedIngId != null &&
                                  !visiblePool
                                      .any((x) => x.id == selectedIngId)) {
                                final sel = catalogPool
                                    .where((x) => x.id == selectedIngId)
                                    .firstOrNull;
                                if (sel != null) {
                                  visiblePool.insert(0, sel);
                                }
                              }
                              return DropdownButtonFormField<String>(
                                key: ValueKey('pur-art-${selectedIngId ?? ''}'),
                                initialValue: selectedIngId,
                                isExpanded: true,
                                isDense: true,
                                decoration: InputDecoration(
                                    labelText: isMarketMode
                                        ? 'Article Market'
                                        : 'Ingrédient'),
                                items: visiblePool
                                    .map((i) => DropdownMenuItem(
                                        value: i.id,
                                        child: Text('${i.nameFr} (${i.unit})',
                                            overflow: TextOverflow.ellipsis)))
                                    .toList(),
                                onChanged: (v) {
                                  final hit = catalogPool
                                      .where((x) => x.id == v)
                                      .firstOrNull;
                                  setD(() {
                                    selectedIngId = v;
                                    lineTotalEditedByUser = false;
                                    lineTotalCtrl.clear();
                                    if (hit != null && hit.defaultCostMru > 0) {
                                      lineCostCtrl.text =
                                          hit.defaultCostMru.toStringAsFixed(0);
                                    }
                                  });
                                  WidgetsBinding.instance.addPostFrameCallback(
                                    (_) {
                                      lineQtyFocus.requestFocus();
                                      lineQtyCtrl.selection = TextSelection(
                                        baseOffset: 0,
                                        extentOffset: lineQtyCtrl.text.length,
                                      );
                                    },
                                  );
                                },
                              );
                            }),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: lineQtyCtrl,
                              focusNode: lineQtyFocus,
                              textInputAction: TextInputAction.next,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'Qté [↵]', isDense: true),
                              onSubmitted: (_) {
                                lineCostFocus.requestFocus();
                                lineCostCtrl.selection = TextSelection(
                                  baseOffset: 0,
                                  extentOffset: lineCostCtrl.text.length,
                                );
                              },
                              onChanged: (v) {
                                final q = parseNum(v);
                                if (lineTotalEditedByUser) {
                                  final lt = parseNum(lineTotalCtrl.text);
                                  if (q > 0 && lt > 0) {
                                    lineCostCtrl.text =
                                        (lt / q).toStringAsFixed(4);
                                  }
                                } else {
                                  final pu = parseNum(lineCostCtrl.text);
                                  if (q > 0 && pu > 0) {
                                    lineTotalCtrl.text =
                                        (q * pu).round().toString();
                                  } else {
                                    lineTotalCtrl.clear();
                                  }
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: lineCostCtrl,
                              focusNode: lineCostFocus,
                              textInputAction: TextInputAction.done,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'P.U MRU [↵]', isDense: true),
                              onSubmitted: (_) {
                                final ing = catalogPool
                                    .where((i) => i.id == selectedIngId)
                                    .firstOrNull;
                                final q = parseNum(lineQtyCtrl.text);
                                final lt = parseNum(lineTotalCtrl.text);
                                final pu = parseNum(lineCostCtrl.text);
                                final c = (lineTotalEditedByUser && lt > 0 && q > 0)
                                    ? (lt / q)
                                    : (pu > 0 ? pu : (lt > 0 && q > 0 ? lt / q : 0.0));
                                if (ing == null || q <= 0 || c <= 0) return;
                                setD(() {
                                  userOverrodeTotal = false;
                                  lineTotalEditedByUser = false;
                                  lines.add(RestoPurchaseLine(
                                    ingredientId: ing.id,
                                    name: ing.nameFr,
                                    unit: ing.unit,
                                    qty: q,
                                    unitCostMru: c,
                                  ));
                                  while (lineLotMeta.length < lines.length - 1) {
                                    lineLotMeta.add((lotNumber: '', expiryDate: null));
                                  }
                                  lineLotMeta.add((
                                    lotNumber: lineLotCtrl.text.trim(),
                                    expiryDate: parseFlexDlc(lineExpiryCtrl.text),
                                  ));
                                  lineTotalCtrl.clear();
                                  lineLotCtrl.clear();
                                  lineExpiryCtrl.clear();
                                  lineQtyCtrl.text = '1';
                                  purScanMsg =
                                      '✅ Ajouté : ${q.toStringAsFixed(q % 1 == 0 ? 0 : 2)}× ${ing.nameFr} — prêt pour article suivant';
                                });
                                purScanFocus.requestFocus();
                              },
                              onChanged: (v) {
                                lineTotalEditedByUser = false;
                                final pu = parseNum(v);
                                final q = parseNum(lineQtyCtrl.text);
                                if (q > 0 && pu > 0) {
                                  lineTotalCtrl.text =
                                      (q * pu).round().toString();
                                } else {
                                  lineTotalCtrl.clear();
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: lineTotalCtrl,
                              focusNode: lineTotalFocus,
                              textInputAction: TextInputAction.done,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'Total Ligne [↵]',
                                  hintText: 'ex: 2300',
                                  isDense: true),
                              onSubmitted: (_) {
                                final ing = catalogPool
                                    .where((i) => i.id == selectedIngId)
                                    .firstOrNull;
                                final q = parseNum(lineQtyCtrl.text);
                                final lt = parseNum(lineTotalCtrl.text);
                                final pu = parseNum(lineCostCtrl.text);
                                final c = (lineTotalEditedByUser && lt > 0 && q > 0)
                                    ? (lt / q)
                                    : (pu > 0 ? pu : (lt > 0 && q > 0 ? lt / q : 0.0));
                                if (ing == null || q <= 0 || c <= 0) return;
                                setD(() {
                                  userOverrodeTotal = false;
                                  lineTotalEditedByUser = false;
                                  lines.add(RestoPurchaseLine(
                                    ingredientId: ing.id,
                                    name: ing.nameFr,
                                    unit: ing.unit,
                                    qty: q,
                                    unitCostMru: c,
                                  ));
                                  while (lineLotMeta.length < lines.length - 1) {
                                    lineLotMeta.add((lotNumber: '', expiryDate: null));
                                  }
                                  lineLotMeta.add((
                                    lotNumber: lineLotCtrl.text.trim(),
                                    expiryDate: parseFlexDlc(lineExpiryCtrl.text),
                                  ));
                                  lineTotalCtrl.clear();
                                  lineLotCtrl.clear();
                                  lineExpiryCtrl.clear();
                                  lineQtyCtrl.text = '1';
                                  purScanMsg =
                                      '✅ Ajouté : ${q.toStringAsFixed(q % 1 == 0 ? 0 : 2)}× ${ing.nameFr} — prêt pour article suivant';
                                });
                                purScanFocus.requestFocus();
                              },
                              onChanged: (v) {
                                lineTotalEditedByUser = v.trim().isNotEmpty;
                                final lt = parseNum(v);
                                final q = parseNum(lineQtyCtrl.text);
                                if (q > 0 && lt > 0) {
                                  lineCostCtrl.text =
                                      (lt / q).toStringAsFixed(4);
                                }
                              },
                            ),
                          ),
                          IconButton.filledTonal(
                            icon: const Icon(Icons.add_rounded),
                            onPressed: () {
                              final ing = catalogPool
                                  .where((i) => i.id == selectedIngId)
                                  .firstOrNull;
                              final q = parseNum(lineQtyCtrl.text);
                              final lt = parseNum(lineTotalCtrl.text);
                              final pu = parseNum(lineCostCtrl.text);
                              final c = (lineTotalEditedByUser && lt > 0 && q > 0)
                                  ? (lt / q)
                                  : (pu > 0 ? pu : (lt > 0 && q > 0 ? lt / q : 0.0));
                              if (ing == null || q <= 0 || c <= 0) return;
                              setD(() {
                                userOverrodeTotal = false;
                                lineTotalEditedByUser = false;
                                lines.add(RestoPurchaseLine(
                                  ingredientId: ing.id,
                                  name: ing.nameFr,
                                  unit: ing.unit,
                                  qty: q,
                                  unitCostMru: c,
                                ));
                                while (lineLotMeta.length < lines.length - 1) {
                                  lineLotMeta.add((lotNumber: '', expiryDate: null));
                                }
                                lineLotMeta.add((
                                  lotNumber: lineLotCtrl.text.trim(),
                                  expiryDate: parseFlexDlc(lineExpiryCtrl.text),
                                ));
                                lineTotalCtrl.clear();
                                lineLotCtrl.clear();
                                lineExpiryCtrl.clear();
                              });
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: lineLotCtrl,
                              decoration: const InputDecoration(
                                labelText: 'N° Lot (optionnel)',
                                hintText: 'ex: LOT-26A',
                                prefixIcon: Icon(Icons.qr_code_2_rounded, size: 17),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: lineExpiryCtrl,
                              decoration: InputDecoration(
                                  labelText: 'Date d’expiration / DLC (JJ/MM/AAAA ou AAAA-MM-JJ)',
                                  hintText: 'ex: 16/05/2027 ou 2027-05-16',
                                  prefixIcon: const Icon(Icons.event_available_rounded, size: 17),
                                  isDense: true,
                                  suffixIcon: IconButton(
                                    tooltip: 'Choisir sur le calendrier',
                                    icon: const Icon(Icons.calendar_month_rounded, size: 18),
                                    onPressed: () async {
                                      final now = DateTime.now();
                                      final picked = await showDatePicker(
                                        context: ctx,
                                        initialDate: parseFlexDlc(lineExpiryCtrl.text) ??
                                            now.add(const Duration(days: 90)),
                                        firstDate: DateTime(now.year - 1),
                                        lastDate: DateTime(now.year + 10),
                                      );
                                      if (picked != null) {
                                        setD(() {
                                          lineExpiryCtrl.text =
                                              '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                                        });
                                      }
                                    },
                                  ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          '💡 Astuce carton/pack : saisissez Qté (ex: 24) + Total Ligne (ex: 2300) → le P.U exact (95.8333) est calculé automatiquement sans perte d\'arrondi.',
                          style: TextStyle(fontSize: 10.5, color: Colors.blueGrey),
                        ),
                      ),
                      if (lines.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Builder(builder: (_) {
                          final poolById = {
                            for (final it in catalogPool) it.id: it,
                          };
                          Future<void> editLineAt(int i) async {
                            final l = lines[i];
                            final qCtrl = TextEditingController(
                                text: l.qty.toStringAsFixed(
                                    l.qty == l.qty.roundToDouble() ? 0 : 2));
                            final pCtrl = TextEditingController(
                                text: l.unitCostMru.toStringAsFixed(2));
                            final tCtrl = TextEditingController(
                                text: l.lineTotalMru.round().toString());
                            bool editTotalByUser = false;
                            final updated =
                                await showDialog<RestoPurchaseLine>(
                              context: ctx,
                              builder: (c2) => AlertDialog(
                                title: Text('✏️ Modifier · ${l.name}',
                                    style: const TextStyle(fontSize: 15)),
                                content: Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: qCtrl,
                                        autofocus: true,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: const InputDecoration(
                                          labelText: 'Qté',
                                          border: OutlineInputBorder(),
                                        ),
                                        onChanged: (v) {
                                          final nq = parseNum(v);
                                          if (editTotalByUser) {
                                            final nt = parseNum(tCtrl.text);
                                            if (nq > 0 && nt > 0) {
                                              pCtrl.text = (nt / nq)
                                                  .toStringAsFixed(4);
                                            }
                                          } else {
                                            final np = parseNum(pCtrl.text);
                                            if (nq > 0 && np > 0) {
                                              tCtrl.text =
                                                  (nq * np).round().toString();
                                            }
                                          }
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: pCtrl,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: const InputDecoration(
                                          labelText: 'P.U (MRU)',
                                          border: OutlineInputBorder(),
                                        ),
                                        onChanged: (v) {
                                          editTotalByUser = false;
                                          final np = parseNum(v);
                                          final nq = parseNum(qCtrl.text);
                                          if (nq > 0 && np > 0) {
                                            tCtrl.text =
                                                (nq * np).round().toString();
                                          }
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: tCtrl,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: const InputDecoration(
                                          labelText: 'Total Ligne',
                                          border: OutlineInputBorder(),
                                        ),
                                        onChanged: (v) {
                                          editTotalByUser = v.trim().isNotEmpty;
                                          final nt = parseNum(v);
                                          final nq = parseNum(qCtrl.text);
                                          if (nq > 0 && nt > 0) {
                                            pCtrl.text = (nt / nq)
                                                .toStringAsFixed(4);
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.of(c2).pop(),
                                    child: const Text('Annuler'),
                                  ),
                                  FilledButton(
                                    onPressed: () {
                                      final nq = parseNum(qCtrl.text);
                                      final nt = parseNum(tCtrl.text);
                                      final pu = parseNum(pCtrl.text);
                                      final np = (editTotalByUser &&
                                              nt > 0 &&
                                              nq > 0)
                                          ? (nt / nq)
                                          : (pu > 0
                                              ? pu
                                              : (nt > 0 && nq > 0
                                                  ? nt / nq
                                                  : 0.0));
                                      if (nq > 0 && np > 0) {
                                        Navigator.of(c2).pop(
                                          RestoPurchaseLine(
                                            ingredientId: l.ingredientId,
                                            name: l.name,
                                            unit: l.unit,
                                            qty: nq,
                                            unitCostMru: np,
                                          ),
                                        );
                                      }
                                    },
                                    child: const Text('Modifier'),
                                  ),
                                ],
                              ),
                            );
                            qCtrl.dispose();
                            pCtrl.dispose();
                            tCtrl.dispose();
                            if (updated != null) {
                              setD(() {
                                userOverrodeTotal = false;
                                lines[i] = updated;
                              });
                            }
                          }

                          final pal = FullTekThemes.paletteOf(ctx);
                          return Container(
                            decoration: BoxDecoration(
                              color: pal.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: pal.border),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: pal.primary.withValues(alpha: 0.08),
                                    borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(9)),
                                  ),
                                  child: Row(
                                    children: [
                                      const SizedBox(
                                        width: 28,
                                        child: Text('#',
                                            style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800)),
                                      ),
                                      const Expanded(
                                        child: Text(
                                          'Désignation · Code-barres / Réf',
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                      const SizedBox(
                                        width: 64,
                                        child: Text('Qté',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800)),
                                      ),
                                      const SizedBox(
                                        width: 60,
                                        child: Text('P.U',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800)),
                                      ),
                                      const SizedBox(
                                        width: 72,
                                        child: Text('Total',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800)),
                                      ),
                                      SizedBox(
                                        width: 50,
                                        child: Text(
                                          '${lines.length} l.',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: pal.primary),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxHeight: 240),
                                  child: ListView.separated(
                                    shrinkWrap: true,
                                    itemCount: lines.length,
                                    separatorBuilder: (_, __) => Divider(
                                        height: 1, color: pal.border),
                                    itemBuilder: (_, i) {
                                      final l = lines[i];
                                      final meta = i < lineLotMeta.length
                                          ? lineLotMeta[i]
                                          : (lotNumber: '', expiryDate: null);
                                      final art = poolById[l.ingredientId];
                                      final cb = art?.barcode.trim() ?? '';
                                      final sku = art?.sku.trim() ?? '';
                                      final dlcTag = meta.expiryDate != null
                                          ? 'DLC ${meta.expiryDate!.day.toString().padLeft(2, '0')}/${meta.expiryDate!.month.toString().padLeft(2, '0')}/${meta.expiryDate!.year}'
                                          : '';
                                      final lotTag = meta.lotNumber.isNotEmpty
                                          ? 'Lot ${meta.lotNumber}'
                                          : '';
                                      final subParts = <String>[
                                        if (cb.isNotEmpty) 'CB: $cb',
                                        if (sku.isNotEmpty) sku,
                                        if (lotTag.isNotEmpty) lotTag,
                                        if (dlcTag.isNotEmpty) dlcTag,
                                      ];
                                      return InkWell(
                                        onTap: () => editLineAt(i),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 6),
                                          child: Row(
                                            children: [
                                              SizedBox(
                                                width: 28,
                                                child: Text(
                                                  '${i + 1}',
                                                  style: TextStyle(
                                                      fontSize: 10.5,
                                                      color: pal.textMuted,
                                                      fontWeight:
                                                          FontWeight.w700),
                                                ),
                                              ),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      l.name,
                                                      style: const TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w800),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                    if (subParts.isNotEmpty)
                                                      Text(
                                                        subParts.join(' · '),
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontFamily:
                                                              'Consolas',
                                                          color: pal.textMuted,
                                                        ),
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                  ],
                                                ),
                                              ),
                                              SizedBox(
                                                width: 64,
                                                child: Text(
                                                  '${l.qty.toStringAsFixed(l.qty == l.qty.roundToDouble() ? 0 : 2)} ${l.unit}',
                                                  textAlign: TextAlign.right,
                                                  style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w700),
                                                ),
                                              ),
                                              SizedBox(
                                                width: 60,
                                                child: Text(
                                                  l.unitCostMru
                                                      .toStringAsFixed(2),
                                                  textAlign: TextAlign.right,
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      color: pal.textMuted),
                                                ),
                                              ),
                                              SizedBox(
                                                width: 72,
                                                child: Text(
                                                  '${l.lineTotalMru.toStringAsFixed(0)} MRU',
                                                  textAlign: TextAlign.right,
                                                  style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w900),
                                                ),
                                              ),
                                              SizedBox(
                                                width: 50,
                                                child: Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.end,
                                                  children: [
                                                    InkWell(
                                                      onTap: () =>
                                                          editLineAt(i),
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .all(3),
                                                        child: Icon(
                                                          Icons.edit_rounded,
                                                          size: 14,
                                                          color: pal.primary,
                                                        ),
                                                      ),
                                                    ),
                                                    InkWell(
                                                      onTap: () => setD(() {
                                                        userOverrodeTotal =
                                                            false;
                                                        lines.removeAt(i);
                                                        if (i <
                                                            lineLotMeta
                                                                .length) {
                                                          lineLotMeta
                                                              .removeAt(i);
                                                        }
                                                      }),
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .all(3),
                                                        child: Icon(
                                                          Icons
                                                              .delete_outline_rounded,
                                                          size: 14,
                                                          color: pal.danger,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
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
                            ),
                          );
                        }),
                      ],
                      const Divider(height: 20),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: freightCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Frais Transport / Approche (MRU)'),
                            onChanged: (_) => setD(() {
                              userOverrodeTotal = false;
                            }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: totalCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Montant Total Facture TTC (MRU) *',
                              helperText:
                                  'Modifiable au montant exact de la facture papier',
                              helperMaxLines: 2,
                            ),
                            onChanged: (_) => setD(() {
                              userOverrodeTotal = true;
                            }),
                          ),
                        ),
                      ],
                    ),
                    Builder(builder: (_) {
                      final cur = double.tryParse(totalCtrl.text.trim()) ?? 0;
                      if (cur <= 0) return const SizedBox.shrink();
                      final nearest100 = ((cur / 100).round() * 100).toDouble();
                      final nearest50 = ((cur / 50).round() * 50).toDouble();
                      final suggested = (nearest100 - cur).abs() > 0 &&
                              (nearest100 - cur).abs() <= 5
                          ? nearest100
                          : ((nearest50 - cur).abs() > 0 &&
                                  (nearest50 - cur).abs() <= 5
                              ? nearest50
                              : 0.0);
                      if (suggested <= 0) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: ActionChip(
                            avatar: const Icon(Icons.auto_fix_high_rounded,
                                size: 15),
                            label: Text(
                              'Arrondir au montant facture : ${suggested.toStringAsFixed(0)} MRU',
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800),
                            ),
                            onPressed: () => setD(() {
                              userOverrodeTotal = true;
                              totalCtrl.text = suggested.toStringAsFixed(0);
                            }),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: paidCtrl,
                            readOnly: payMethod == creditTermLabel,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: payMethod == creditTermLabel
                                  ? 'Montant payé (0 — À terme)'
                                  : 'Montant payé (MRU)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: payMethod,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Mode de paiement'),
                            items: purchasePayMethods
                                .map((m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(m,
                                        overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setD(() {
                                payMethod = v;
                                if (v == creditTermLabel) {
                                  paidCtrl.text = '0';
                                } else {
                                  final curPaid =
                                      double.tryParse(paidCtrl.text.trim()) ??
                                          0;
                                  final curTot =
                                      double.tryParse(totalCtrl.text.trim()) ??
                                          0;
                                  if (curPaid <= 0 && curTot > 0) {
                                    paidCtrl.text = curTot.toStringAsFixed(0);
                                  }
                                }
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: includeTva,
                      onChanged: (v) => setD(() => includeTva = v),
                      title: const Text('Inclure TVA 16 % déductible'),
                    ),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Notes / N° BL Fournisseur'),
                    ),
                    if (isSaving) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                      const SizedBox(height: 4),
                      const Text(
                        'Enregistrement de la réception en cours...',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.pause_circle_outline_rounded, size: 17),
                label: const Text('⏸️ Mettre en attente'),
                onPressed: isSaving
                    ? null
                    : () {
                        final draftId = resumeDraft?.id ??
                            'DRF-PUR-${DateTime.now().millisecondsSinceEpoch}';
                        final totalVal =
                            double.tryParse(totalCtrl.text.trim()) ??
                                computedTotal;
                        BackOfficeDraftStore.upsert(
                          store.tenantCode,
                          BackOfficeDraft(
                            id: draftId,
                            kind: 'PURCHASE',
                            docType: 'ACHAT',
                            tierName: supNameCtrl.text.trim(),
                            itemCount: lines.length,
                            totalMru: totalVal,
                            updatedAt: DateTime.now(),
                            payload: {
                              'supplierId': supId,
                              'supplierName': supNameCtrl.text.trim(),
                              'total': totalCtrl.text.trim(),
                              'paid': paidCtrl.text.trim(),
                              'freight': freightCtrl.text.trim(),
                              'notes': notesCtrl.text.trim(),
                              'payMethod': payMethod,
                              'includeTva': includeTva,
                              'userOverrodeTotal': userOverrodeTotal,
                              'lines': lines
                                  .map((l) => {
                                        'ingredientId': l.ingredientId,
                                        'name': l.name,
                                        'unit': l.unit,
                                        'qty': l.qty,
                                        'unitCostMru': l.unitCostMru,
                                      })
                                  .toList(),
                            },
                          ),
                        );
                        Navigator.of(ctx).pop();
                        if (mounted) setState(() {});
                        _toast(
                            '⏸️ Réception mise en attente (${lines.length} ligne(s)). Reprenez-la quand vous voulez !');
                      },
              ),
              if (isMarketMode && lines.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: isSaving
                      ? null
                      : () => showReceptionBarcodeLabelsDialog(
                            ctx,
                            store,
                            docRef: supNameCtrl.text.trim().isNotEmpty
                                ? 'BR · ${supNameCtrl.text.trim()}'
                                : 'Bon de Réception',
                            lines: lines,
                          ),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                  label: const Text('Étiquettes (Qté)'),
                ),
              ElevatedButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        setD(() => isSaving = true);
                        final fr =
                            double.tryParse(freightCtrl.text.trim()) ?? 0;
                        // Auto-ajoute la ligne saisie si l'utilisateur a oublié de cliquer sur "+"
                        if (lines.isEmpty && selectedIngId != null) {
                          final ing = catalogPool
                              .where((i) => i.id == selectedIngId)
                              .firstOrNull;
                          final q = parseNum(lineQtyCtrl.text);
                          final lt = parseNum(lineTotalCtrl.text);
                          final pu = parseNum(lineCostCtrl.text);
                          final c = (lineTotalEditedByUser && lt > 0 && q > 0)
                              ? (lt / q)
                              : (pu > 0 ? pu : (lt > 0 && q > 0 ? lt / q : 0.0));
                          if (ing != null && q > 0 && c > 0) {
                            lines.add(RestoPurchaseLine(
                              ingredientId: ing.id,
                              name: ing.nameFr,
                              unit: ing.unit,
                              qty: q,
                              unitCostMru: c,
                            ));
                            if (!userOverrodeTotal) {
                              final exactAmt = (lineTotalEditedByUser && lt > 0)
                                  ? lt
                                  : (q * c);
                              totalCtrl.text =
                                  (exactAmt + fr).round().toString();
                            }
                          }
                        }
                        final total = parseNum(totalCtrl.text);
                        final paid = parseNum(paidCtrl.text);
                        final err = await store.createRestoPurchase(
                          supplierId: supId,
                          supplierName: supNameCtrl.text,
                          totalTtcMru: total,
                          paidMru: paid,
                          freightMru: fr,
                          includeTva: includeTva,
                          payMethod: payMethod,
                          notes: notesCtrl.text,
                          items: lines,
                        );
                        if (err != null) {
                          if (ctx.mounted) setD(() => isSaving = false);
                          _toast(err, isError: true);
                          return;
                        }
                        if (isMarketMode && lines.isNotEmpty) {
                          final fallbackLot = lineLotCtrl.text.trim();
                          final fallbackDlc = parseFlexDlc(lineExpiryCtrl.text);
                          final createdDocRef = store.restoPurchases.isNotEmpty
                              ? store.restoPurchases.first.docNumber
                              : '';
                          final invRef = notesCtrl.text.trim().isNotEmpty
                              ? (createdDocRef.isNotEmpty
                                  ? '$createdDocRef · ${notesCtrl.text.trim()}'
                                  : notesCtrl.text.trim())
                              : createdDocRef;
                          store.market.recordGoodsReceipt(
                            supplierId: '${supId ?? ''}',
                            supplierName: supNameCtrl.text.trim(),
                            invoiceRef: invRef,
                            paymentMode: payMethod == creditTermLabel
                                ? 'CREDIT_401'
                                : payMethod,
                            staffName: store.currentStaff?.name ?? 'Gérant',
                            lines: List.generate(lines.length, (i) {
                              final l = lines[i];
                              final meta = i < lineLotMeta.length
                                  ? lineLotMeta[i]
                                  : (lotNumber: '', expiryDate: null);
                              final isLast = i == lines.length - 1;
                              final lotNum = meta.lotNumber.isNotEmpty
                                  ? meta.lotNumber
                                  : (isLast ? fallbackLot : '');
                              final dlc = meta.expiryDate ??
                                  (isLast ? fallbackDlc : null);
                              return MarketGoodsReceiptLine(
                                articleId: l.ingredientId,
                                articleName: l.name,
                                uomLabel: l.unit,
                                conversionFactor: 1.0,
                                qtyUom: l.qty,
                                unitCostUomHtMru: l.unitCostMru,
                                lotNumber: lotNum,
                                expiryDate: dlc,
                              );
                            }),
                          );
                        }
                        if (resumeDraft != null) {
                          BackOfficeDraftStore.remove(
                              store.tenantCode, resumeDraft.id);
                        }
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) setState(() {});
                        _toast(lines.isNotEmpty
                            ? 'Achat enregistré + Stock & PMP mis à jour !'
                            : 'Achat fournisseur enregistré.');
                        if (mounted && store.restoPurchases.isNotEmpty) {
                          final createdPur = store.restoPurchases.first;
                          await _showA4PurchasePreview(store, createdPur);
                          if (mounted && createdPur.paidMru > 0.01) {
                            String createdSupPhone = '';
                            for (final s in store.restoSuppliers) {
                              if ((createdPur.supplierId != null &&
                                      s.id == createdPur.supplierId) ||
                                  s.name.trim().toLowerCase() ==
                                      createdPur.supplierName
                                          .trim()
                                          .toLowerCase()) {
                                createdSupPhone = s.phone;
                                break;
                              }
                            }
                            showPaymentReceiptDialog(
                              context,
                              store,
                              isSupplier: true,
                              tierName: createdPur.supplierName,
                              tierPhone: createdSupPhone,
                              docNumber: createdPur.docNumber,
                              amountPaidMru: createdPur.paidMru,
                              totalDocMru: createdPur.totalTtcMru,
                              previousPaidMru: 0,
                              payMethod: createdPur.payMethod,
                              reference: createdPur.notes,
                            );
                          }
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Valider Réception & Achat'),
              ),
            ],
          );
        },
      ),
    );
    supNameCtrl.dispose();
    totalCtrl.dispose();
    paidCtrl.dispose();
    freightCtrl.dispose();
    notesCtrl.dispose();
    lineQtyCtrl.dispose();
    lineCostCtrl.dispose();
    lineTotalCtrl.dispose();
    lineLotCtrl.dispose();
    lineExpiryCtrl.dispose();
    purScanCtrl.dispose();
    purSearchCtrl.dispose();
    purScanFocus.dispose();
    lineQtyFocus.dispose();
    lineCostFocus.dispose();
    lineTotalFocus.dispose();
  }

  Future<void> _openExpenseDialog(PosStore store) async {
    final customCats = _loadCustomExpenseCategories(store);
    List<String> allCats() => {
          ..._expenseCategories,
          ...customCats,
        }.toList();

    String cat = allCats().first;
    final labelCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final newCatCtrl = TextEditingController();
    final assetQtyCtrl = TextEditingController(text: '1');
    final assetYearsCtrl = TextEditingController(text: '5');
    bool showNewCatInput = false;
    bool linkToAsset = false;
    final payChoices = <String>{
      ..._payMethods,
      ...store.activeWallets,
    }.toList();
    String payMethod = payChoices.first;
    bool includeTva = false;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final cats = allCats();
          if (!cats.contains(cat)) cat = cats.first;

          void addNewCategory() {
            final name = newCatCtrl.text.trim();
            if (name.isEmpty) return;
            if (!cats.any((c) => c.toLowerCase() == name.toLowerCase())) {
              customCats.add(name);
              _saveCustomExpenseCategories(store, customCats);
            }
            final matched = allCats().firstWhere(
              (c) => c.toLowerCase() == name.toLowerCase(),
              orElse: () => name,
            );
            setD(() {
              cat = matched;
              newCatCtrl.clear();
              showNewCatInput = false;
            });
          }

          return AlertDialog(
            title: const Text('Nouvelle Charge d\'Exploitation'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: cat,
                            isExpanded: true,
                            decoration:
                                const InputDecoration(labelText: 'Catégorie'),
                            items: cats
                                .map((c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(c,
                                        overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => cat = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'Ajouter une nouvelle catégorie de charge',
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 14),
                            ),
                            onPressed: () =>
                                setD(() => showNewCatInput = !showNewCatInput),
                            icon: Icon(
                              showNewCatInput
                                  ? Icons.close_rounded
                                  : Icons.add_rounded,
                              size: 17,
                            ),
                            label: const Text('Catégorie',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ),
                      ],
                    ),
                    if (showNewCatInput) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: newCatCtrl,
                              autofocus: true,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText:
                                    'Nouvelle catégorie (ex: Gardiennage, Blanchisserie...)',
                              ),
                              onSubmitted: (_) => addNewCategory(),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton(
                            onPressed: addNewCategory,
                            child: const Text('Ajouter'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: labelCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Libellé (ex: Loyer Novembre) *'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Montant (MRU) *'),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: payMethod,
                      decoration:
                          const InputDecoration(labelText: 'Mode de paiement'),
                      items: payChoices
                          .map(
                              (m) => DropdownMenuItem(value: m, child: Text(m)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => payMethod = v);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: includeTva,
                      onChanged: (v) => setD(() => includeTva = v),
                      title: const Text('Charge avec TVA 16 % déductible'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: linkToAsset,
                      onChanged: (v) => setD(() => linkToAsset = v),
                      title: const Text(
                        '🏗️ Enregistrer aussi en Immobilisation (Contrôle Audit)',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                      subtitle: const Text(
                        'Ajoute automatiquement ce matériel (Qté × PU) au registre Immobilisations pour contrôle propriétaire.',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                    if (linkToAsset) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: assetQtyCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Quantité (pièces)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: assetYearsCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Amortissement (ans)',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (isSaving) ...[
                      const SizedBox(height: 10),
                      const LinearProgressIndicator(),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              ElevatedButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        setD(() => isSaving = true);
                        final amount =
                            double.tryParse(amountCtrl.text.trim()) ?? 0;
                        final err = await store.addRestoExpense(
                          category: cat,
                          label: labelCtrl.text,
                          amountMru: amount,
                          includeTva: includeTva,
                          payMethod: payMethod,
                        );
                        if (err != null) {
                          if (ctx.mounted) setD(() => isSaving = false);
                          _toast(err, isError: true);
                          return;
                        }
                        if (linkToAsset && amount > 0) {
                          final qty =
                              (int.tryParse(assetQtyCtrl.text.trim()) ?? 1)
                                  .clamp(1, 999999);
                          final yrs =
                              (int.tryParse(assetYearsCtrl.text.trim()) ?? 5)
                                  .clamp(1, 50);
                          AccountingCapitalPanel.appendAssetFromCharge(
                            tenantCode: store.tenantCode,
                            name: labelCtrl.text.trim().isNotEmpty
                                ? labelCtrl.text.trim()
                                : cat,
                            category: cat,
                            quantity: qty,
                            totalAmountMru: amount,
                            usefulLifeYears: yrs,
                            sourceRef:
                                'Charge ($cat · ${store.currentStaff?.name ?? 'Staff'})',
                          );
                        }
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        _toast(linkToAsset
                            ? 'Charge enregistrée + ajoutée au registre Immobilisations (Contrôle Audit).'
                            : 'Charge enregistrée en comptabilité.');
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Enregistrer'),
              ),
            ],
          );
        },
      ),
    );
    labelCtrl.dispose();
    amountCtrl.dispose();
    newCatCtrl.dispose();
    assetQtyCtrl.dispose();
    assetYearsCtrl.dispose();
  }

  Future<void> _openInvoiceDialog(
    PosStore store, {
    required String docType,
    RestoB2bInvoice? initialInvoice,
    int? convertSourceId,
    BackOfficeDraft? resumeDraft,
  }) async {
    final dp = resumeDraft?.payload;
    final clientCtrl = TextEditingController(
        text: dp != null
            ? '${dp['clientName'] ?? ''}'
            : (initialInvoice?.clientName ?? ''));
    final phoneCtrl = TextEditingController(
        text: dp != null
            ? '${dp['clientPhone'] ?? ''}'
            : (initialInvoice?.clientPhone ?? ''));
    final nifCtrl = TextEditingController(
        text: dp != null
            ? '${dp['clientNif'] ?? ''}'
            : (initialInvoice?.clientNif ?? ''));
    final totalCtrl = TextEditingController(
        text: dp != null
            ? '${dp['total'] ?? ''}'
            : (initialInvoice != null
                ? initialInvoice.totalTtcMru.toStringAsFixed(0)
                : ''));
    final paidCtrl = TextEditingController(
        text: dp != null
            ? '${dp['paid'] ?? '0'}'
            : ((convertSourceId != null &&
                    initialInvoice != null &&
                    initialInvoice.paidMru > 0)
                ? initialInvoice.paidMru.toStringAsFixed(0)
                : '0'));
    final notesCtrl = TextEditingController(
        text: dp != null
            ? '${dp['notes'] ?? ''}'
            : (initialInvoice != null
                ? 'Issu de ${initialInvoice.docType} ${initialInvoice.docNumber}${initialInvoice.notes.isNotEmpty ? ' · ${initialInvoice.notes}' : ''}'
                : ''));
    final lineLabelCtrl = TextEditingController();
    final lineQtyCtrl = TextEditingController(text: '1');
    final linePriceCtrl = TextEditingController(text: '1500');
    final invScanCtrl = TextEditingController();
    final invScanFocus = FocusNode();
    final invLineLabelFocus = FocusNode();
    final invLineQtyFocus = FocusNode();
    final invLinePriceFocus = FocusNode();
    int invSearchMatchIdx = 0;
    String? invScanMsg;
    MarketArticle? selectedMarketArt;
    double selectedConversionFactor = 1.0;
    String? activeTierBadge;

    void applyTierPricingForQty(double q) {
      final art = selectedMarketArt;
      if (art == null) return;
      if (art.wholesalePriceMru > 0 &&
          art.wholesaleMinQty > 0 &&
          q >= art.wholesaleMinQty) {
        linePriceCtrl.text = art.wholesalePriceMru.toStringAsFixed(0);
        if (art.wholesaleLabel.trim().isNotEmpty) {
          lineLabelCtrl.text = art.wholesaleLabel.trim();
        }
        activeTierBadge =
            '📦 TARIF GROS / CARTON (≥ ${art.wholesaleMinQty.toStringAsFixed(0)}) : ${art.wholesalePriceMru.toStringAsFixed(0)} MRU';
      } else if (art.semiWholesalePriceMru > 0 &&
          art.semiWholesaleMinQty > 0 &&
          q >= art.semiWholesaleMinQty) {
        linePriceCtrl.text = art.semiWholesalePriceMru.toStringAsFixed(0);
        if (art.semiWholesaleLabel.trim().isNotEmpty) {
          lineLabelCtrl.text = art.semiWholesaleLabel.trim();
        }
        activeTierBadge =
            '📦 TARIF DEMI-GROS / PACK (≥ ${art.semiWholesaleMinQty.toStringAsFixed(0)}) : ${art.semiWholesalePriceMru.toStringAsFixed(0)} MRU';
      } else {
        linePriceCtrl.text = art.retailPriceMru.toStringAsFixed(0);
        lineLabelCtrl.text = art.nameFr;
        activeTierBadge = null;
      }
    }
    final lines = <RestoInvoiceLine>[
      if (dp != null && dp['lines'] is List)
        ...(dp['lines'] as List).whereType<Map>().map(
              (m) => RestoInvoiceLine.fromJson(Map<String, dynamic>.from(m)),
            )
      else if (initialInvoice != null)
        ...initialInvoice.items.map(
          (l) => RestoInvoiceLine(
            label: l.label,
            qty: l.qty,
            unitPriceMru: l.unitPriceMru,
            articleId: l.articleId,
            sku: l.sku,
            conversionFactor: l.conversionFactor,
            depotId: l.depotId,
          ),
        ),
    ];
    bool includeTva = initialInvoice != null ? initialInvoice.tvaMru > 0 : false;
    const clientCreditTerm = 'À terme (Crédit Client)';
    final invoicePayChoices = <String>{
      clientCreditTerm,
      ..._payMethods,
      ...store.activeWallets,
    }.toList();
    String payMethod = (initialInvoice?.payMethod != null &&
            invoicePayChoices.contains(initialInvoice!.payMethod))
        ? initialInvoice.payMethod
        : clientCreditTerm;
    final dueDt = DateTime.now().add(const Duration(days: 30));
    final dueDateCtrl = TextEditingController(
      text:
          '${dueDt.year}-${dueDt.month.toString().padLeft(2, '0')}-${dueDt.day.toString().padLeft(2, '0')}',
    );
    bool isSaving = false;
    final isMarketTenant = store.tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    final saleDepotLedger = DepotPosLinkService.load(
      store.tenantCode,
      isMarket: isMarketTenant,
    );
    String selectedSaleDepotId = saleDepotLedger.depots.first.id;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final linesSum =
              lines.fold<double>(0, (s, l) => s + l.lineTotalMru);
          if (lines.isNotEmpty) {
            totalCtrl.text = linesSum.toStringAsFixed(0);
          }
          final seenClients = <String>{};
          final savedClients = <({String key, String name, String phone})>[];
          for (final k in store.karniCustomers) {
            final dedupKey =
                '${k.name.trim().toLowerCase()}|${k.phone.replaceAll(RegExp(r'[^0-9]'), '')}';
            if (seenClients.add(dedupKey)) {
              savedClients.add((key: 'K:${k.id}', name: k.name, phone: k.phone));
            }
          }
          for (final v in store.privilegeCards) {
            final dedupKey =
                '${v.name.trim().toLowerCase()}|${v.phone.replaceAll(RegExp(r'[^0-9]'), '')}';
            if (seenClients.add(dedupKey)) {
              savedClients.add((key: 'V:${v.id}', name: v.name, phone: v.phone));
            }
          }
          return AlertDialog(
            title: Text(docType == 'DEVIS'
                ? 'Nouveau Devis Client (A4)'
                : (docType == 'BL'
                    ? 'Nouveau Bordereau de Livraison (BL)'
                    : 'Nouvelle Facture de Vente (A4)')),
            content: SizedBox(
              width: 680,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (convertSourceId != null && initialInvoice != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.teal.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: Colors.teal.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          '🔄 Conversion depuis ${initialInvoice.docType} ${initialInvoice.docNumber} : vérifiez ou modifiez les lignes, quantités ou le client avant de valider. Le document source restera conservé avec le statut ✓ CONVERTI.',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.teal,
                          ),
                        ),
                      ),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: savedClients.isNotEmpty
                              ? DropdownButtonFormField<String>(
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText:
                                        '👤 Choisir un client déjà enregistré (optionnel)',
                                    isDense: true,
                                  ),
                                  items: savedClients
                                      .map((c) => DropdownMenuItem(
                                            value: c.key,
                                            child: Text(
                                              '${c.name}${c.phone.isNotEmpty ? ' · ${c.phone}' : ''}',
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ))
                                      .toList(),
                                  onChanged: (k) {
                                    final found = savedClients
                                        .where((c) => c.key == k)
                                        .firstOrNull;
                                    if (found != null) {
                                      setD(() {
                                        clientCtrl.text = found.name;
                                        phoneCtrl.text = found.phone;
                                      });
                                    }
                                  },
                                )
                              : const SizedBox.shrink(),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 10),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.person_add_alt_1_rounded,
                              size: 16),
                          label: const Text('+ Client',
                              style: TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800)),
                          onPressed: () async {
                            final cust =
                                await _openQuickNewClient411Dialog(ctx, store);
                            if (cust != null) {
                              setD(() {
                                clientCtrl.text = cust.name;
                                phoneCtrl.text = cust.phone;
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: clientCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Client / Entreprise / Institution *'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            decoration:
                                const InputDecoration(labelText: 'Téléphone'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: nifCtrl,
                            decoration:
                                const InputDecoration(labelText: 'NIF Client'),
                          ),
                        ),
                      ],
                    ),
                    if (docType != 'DEVIS' &&
                        saleDepotLedger.depots.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: saleDepotLedger.depots
                                .any((d) => d.id == selectedSaleDepotId)
                            ? selectedSaleDepotId
                            : saleDepotLedger.depots.first.id,
                        isDense: true,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText:
                              '🏬 Dépôt de sortie Stock (Facture / BL Back-Office)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: saleDepotLedger.depots
                            .map((d) => DropdownMenuItem(
                                  value: d.id,
                                  child: Text(
                                    '${d.iconEmoji} ${d.name}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setD(() => selectedSaleDepotId = v);
                        },
                      ),
                    ],
                    const Divider(height: 20),
                    Text(
                      (store.tenantModule == 'market' ||
                              Uri.base.host.toLowerCase().contains('market.'))
                          ? 'Lignes de Facturation (Articles Supermarché)'
                          : 'Lignes de Facturation (Articles du Menu / Prestations)',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    Builder(builder: (_) {
                      final isMkt = store.tenantModule == 'market' ||
                          Uri.base.host.toLowerCase().contains('market.');
                      final qInv = invScanCtrl.text.trim().toLowerCase();
                      final invMatches = qInv.isEmpty
                          ? <({String label, String ref, double price, MarketArticle? mktArt})>[]
                          : (isMkt
                              ? store.market.articles
                                  .where((a) =>
                                      a.nameFr.toLowerCase().contains(qInv) ||
                                      a.sku.toLowerCase().contains(qInv) ||
                                      a.primaryBarcode
                                          .toLowerCase()
                                          .contains(qInv))
                                  .take(7)
                                  .map((a) => (
                                        label: a.nameFr,
                                        ref: a.primaryBarcode.isNotEmpty
                                            ? a.primaryBarcode
                                            : a.sku,
                                        price: a.retailPriceMru,
                                        mktArt: a as MarketArticle?,
                                      ))
                                  .toList()
                              : store.menuItems
                                  .where((m) => m
                                      .label(store.lang)
                                      .toLowerCase()
                                      .contains(qInv))
                                  .take(7)
                                  .map((m) => (
                                        label: m.label(store.lang),
                                        ref: m.id,
                                        price: m.priceMru,
                                        mktArt: null as MarketArticle?,
                                      ))
                                  .toList());
                      if (invSearchMatchIdx >= invMatches.length) {
                        invSearchMatchIdx = 0;
                      }
                      void pickInvMatch(int idx) {
                        if (idx < 0 || idx >= invMatches.length) return;
                        final hit = invMatches[idx];
                        setD(() {
                          selectedMarketArt = hit.mktArt;
                          selectedConversionFactor = 1.0;
                          lineLabelCtrl.text = hit.label;
                          linePriceCtrl.text = hit.price.toStringAsFixed(0);
                          lineQtyCtrl.text = '1';
                          activeTierBadge = null;
                          invScanMsg =
                              '⚡ ${hit.label} → saisissez Qté [Entrée] → P.U [Entrée]';
                          invScanCtrl.clear();
                          invSearchMatchIdx = 0;
                        });
                        invLineQtyFocus.requestFocus();
                        lineQtyCtrl.selection = TextSelection(
                          baseOffset: 0,
                          extentOffset: lineQtyCtrl.text.length,
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Focus(
                            onKeyEvent: (_, ev) {
                              if (ev is! KeyDownEvent || invMatches.isEmpty) {
                                return KeyEventResult.ignored;
                              }
                              final lk = ev.logicalKey;
                              if (lk == LogicalKeyboardKey.arrowDown) {
                                setD(() => invSearchMatchIdx =
                                    (invSearchMatchIdx + 1) %
                                        invMatches.length);
                                return KeyEventResult.handled;
                              }
                              if (lk == LogicalKeyboardKey.arrowUp) {
                                setD(() => invSearchMatchIdx =
                                    (invSearchMatchIdx - 1 + invMatches.length) %
                                        invMatches.length);
                                return KeyEventResult.handled;
                              }
                              if (lk == LogicalKeyboardKey.enter ||
                                  lk == LogicalKeyboardKey.numpadEnter) {
                                pickInvMatch(invSearchMatchIdx);
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                            child: TextField(
                              controller: invScanCtrl,
                              focusNode: invScanFocus,
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setD(() {
                                invSearchMatchIdx = 0;
                              }),
                              onSubmitted: (_) {
                                if (invMatches.isNotEmpty) {
                                  pickInvMatch(invSearchMatchIdx);
                                } else if (invScanCtrl.text.trim().isNotEmpty) {
                                  setD(() {
                                    lineLabelCtrl.text =
                                        invScanCtrl.text.trim();
                                    invScanCtrl.clear();
                                  });
                                  invLineQtyFocus.requestFocus();
                                }
                              },
                              decoration: const InputDecoration(
                                isDense: true,
                                prefixIcon: Icon(
                                    Icons.qr_code_scanner_rounded,
                                    size: 18),
                                labelText:
                                    '⚡ Scanner EAN / SKU ou Nom (↑ ↓ + Entrée → Qté → P.U → Ajout auto)',
                              ),
                            ),
                          ),
                          if (invScanMsg != null) ...[
                            const SizedBox(height: 3),
                            Text(invScanMsg!,
                                style: const TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700)),
                          ],
                          if (invMatches.isNotEmpty)
                            Container(
                              margin: const EdgeInsets.only(top: 4, bottom: 4),
                              constraints: const BoxConstraints(maxHeight: 140),
                              decoration: BoxDecoration(
                                color: Theme.of(ctx)
                                    .colorScheme
                                    .surfaceContainerHighest
                                    .withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: Theme.of(ctx)
                                        .colorScheme
                                        .primary
                                        .withValues(alpha: 0.4)),
                              ),
                              child: ListView.separated(
                                shrinkWrap: true,
                                itemCount: invMatches.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1),
                                itemBuilder: (_, idx) {
                                  final m = invMatches[idx];
                                  final isSel = idx == invSearchMatchIdx;
                                  return Container(
                                    color: isSel
                                        ? Theme.of(ctx)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.14)
                                        : null,
                                    child: ListTile(
                                      dense: true,
                                      visualDensity: VisualDensity.compact,
                                      title: Text(m.label,
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12,
                                              color: isSel
                                                  ? Theme.of(ctx)
                                                      .colorScheme
                                                      .primary
                                                  : null)),
                                      subtitle: Text(
                                        '${m.ref} · ${m.price.toStringAsFixed(0)} MRU',
                                        style: const TextStyle(fontSize: 10.5),
                                      ),
                                      onTap: () => pickInvMatch(idx),
                                    ),
                                  );
                                },
                              ),
                            ),
                          const SizedBox(height: 8),
                        ],
                      );
                    }),
                    if ((store.tenantModule == 'market' ||
                            Uri.base.host.toLowerCase().contains('market.')) &&
                        store.market.articles.isNotEmpty) ...[
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: '',
                              isExpanded: true,
                              decoration: const InputDecoration(
                                isDense: true,
                                prefixIcon:
                                    Icon(Icons.inventory_2_rounded, size: 18),
                                labelText:
                                    'Choisir un article Market (remplissage auto)',
                              ),
                              items: [
                                const DropdownMenuItem<String>(
                                  value: '',
                                  child: Text(
                                      '— Sélectionner un article Market —'),
                                ),
                                ...store.market.articles.take(200).map((a) =>
                                    DropdownMenuItem<String>(
                                      value: a.id,
                                      child: Text(
                                        '${a.nameFr} (${a.sku}) — ${a.retailPriceMru.toStringAsFixed(0)} MRU',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    )),
                              ],
                              onChanged: (id) {
                                if (id == null || id.isEmpty) return;
                                final a = store.market.articles
                                    .firstWhere((x) => x.id == id);
                                setD(() {
                                  selectedMarketArt = a;
                                  selectedConversionFactor = 1.0;
                                  lineLabelCtrl.text = a.nameFr;
                                  final curQ = double.tryParse(lineQtyCtrl.text
                                          .trim()
                                          .replaceAll(',', '.')) ??
                                      1.0;
                                  applyTierPricingForQty(curQ > 0 ? curQ : 1.0);
                                });
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) {
                                    invLineQtyFocus.requestFocus();
                                    lineQtyCtrl.selection = TextSelection(
                                      baseOffset: 0,
                                      extentOffset: lineQtyCtrl.text.length,
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 10),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.add_box_rounded, size: 16),
                            label: const Text('+ Article',
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800)),
                            onPressed: () async {
                              final art = await _openQuickNewMarketArticleDialog(
                                  ctx, store);
                              if (art != null) {
                                setD(() {
                                  selectedMarketArt = art;
                                  selectedConversionFactor = 1.0;
                                  lineLabelCtrl.text = art.nameFr;
                                  linePriceCtrl.text =
                                      art.retailPriceMru.toStringAsFixed(0);
                                  lineQtyCtrl.text = '1';
                                });
                              }
                            },
                          ),
                        ],
                      ),
                      if (selectedMarketArt != null &&
                          (selectedMarketArt!.semiWholesalePriceMru > 0 ||
                              selectedMarketArt!.wholesalePriceMru > 0 ||
                              selectedMarketArt!.packagings.isNotEmpty)) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            ActionChip(
                              label: Text(
                                'Unité ×1 (${selectedMarketArt!.retailPriceMru.toStringAsFixed(0)} MRU)',
                                style: const TextStyle(fontSize: 11),
                              ),
                              onPressed: () => setD(() {
                                lineQtyCtrl.text = '1';
                                applyTierPricingForQty(1);
                              }),
                            ),
                            if (selectedMarketArt!.semiWholesalePriceMru > 0 &&
                                selectedMarketArt!.semiWholesaleMinQty > 0)
                              ActionChip(
                                backgroundColor: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.14),
                                label: Text(
                                  'Demi-Gros ×${selectedMarketArt!.semiWholesaleMinQty.toStringAsFixed(0)} (${selectedMarketArt!.semiWholesalePriceMru.toStringAsFixed(0)} MRU)',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800),
                                ),
                                onPressed: () => setD(() {
                                  final q =
                                      selectedMarketArt!.semiWholesaleMinQty;
                                  lineQtyCtrl.text = q.toStringAsFixed(0);
                                  applyTierPricingForQty(q);
                                }),
                              ),
                            if (selectedMarketArt!.wholesalePriceMru > 0 &&
                                selectedMarketArt!.wholesaleMinQty > 0)
                              ActionChip(
                                backgroundColor: const Color(0xFF10B981)
                                    .withValues(alpha: 0.14),
                                label: Text(
                                  'Carton/Gros ×${selectedMarketArt!.wholesaleMinQty.toStringAsFixed(0)} (${selectedMarketArt!.wholesalePriceMru.toStringAsFixed(0)} MRU)',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800),
                                ),
                                onPressed: () => setD(() {
                                  final q = selectedMarketArt!.wholesaleMinQty;
                                  lineQtyCtrl.text = q.toStringAsFixed(0);
                                  applyTierPricingForQty(q);
                                }),
                              ),
                            ...selectedMarketArt!.packagings.map((pk) =>
                                ActionChip(
                                  label: Text(
                                    '📦 ${pk.label} (×${pk.conversionFactor.toStringAsFixed(0)} · ${pk.sellingPriceMru.toStringAsFixed(0)} MRU)',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  onPressed: () => setD(() {
                                    lineLabelCtrl.text =
                                        '${selectedMarketArt!.nameFr} (${pk.label})';
                                    selectedConversionFactor =
                                        pk.conversionFactor > 0
                                            ? pk.conversionFactor
                                            : 1.0;
                                    lineQtyCtrl.text = '1';
                                    linePriceCtrl.text =
                                        pk.sellingPriceMru.toStringAsFixed(0);
                                    activeTierBadge =
                                        '📦 Conditionnement ${pk.label} : ${pk.sellingPriceMru.toStringAsFixed(0)} MRU';
                                  }),
                                )),
                          ],
                        ),
                      ],
                      if (activeTierBadge != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          activeTierBadge!,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF059669),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                    ] else if (store.menuItems.isNotEmpty) ...[
                      DropdownButtonFormField<String>(
                        initialValue: '',
                        isExpanded: true,
                        decoration: const InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.restaurant_menu_rounded, size: 18),
                          labelText: 'Choisir un article du catalogue (remplissage auto)',
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: '',
                            child: Text('— Sélectionner un article / plat —'),
                          ),
                          ...store.menuItems.map((m) => DropdownMenuItem<String>(
                                value: m.id,
                                child: Text(
                                  '${m.label(store.lang)} — ${m.priceMru.toStringAsFixed(0)} MRU',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              )),
                        ],
                        onChanged: (id) {
                          if (id == null || id.isEmpty) return;
                          final m = store.menuItems.firstWhere((x) => x.id == id);
                          setD(() {
                            lineLabelCtrl.text = m.label(store.lang);
                            linePriceCtrl.text = m.priceMru.toStringAsFixed(0);
                          });
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: TextField(
                            controller: lineLabelCtrl,
                            focusNode: invLineLabelFocus,
                            textInputAction: TextInputAction.next,
                            onSubmitted: (_) {
                              invLineQtyFocus.requestFocus();
                              lineQtyCtrl.selection = TextSelection(
                                baseOffset: 0,
                                extentOffset: lineQtyCtrl.text.length,
                              );
                            },
                            decoration: InputDecoration(
                                labelText: (store.tenantModule == 'market' ||
                                        Uri.base.host
                                            .toLowerCase()
                                            .contains('market.'))
                                    ? 'Désignation article [↵]'
                                    : 'Désignation (ex: Buffet VIP) [↵]',
                                isDense: true),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: lineQtyCtrl,
                            focusNode: invLineQtyFocus,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.number,
                            onChanged: (v) {
                              if (selectedMarketArt != null) {
                                final q = double.tryParse(
                                        v.trim().replaceAll(',', '.')) ??
                                    0;
                                if (q > 0) {
                                  setD(() => applyTierPricingForQty(q));
                                }
                              }
                            },
                            onSubmitted: (_) {
                              invLinePriceFocus.requestFocus();
                              linePriceCtrl.selection = TextSelection(
                                baseOffset: 0,
                                extentOffset: linePriceCtrl.text.length,
                              );
                            },
                            decoration: const InputDecoration(
                                labelText: 'Qté [↵]', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: linePriceCtrl,
                            focusNode: invLinePriceFocus,
                            textInputAction: TextInputAction.done,
                            keyboardType: TextInputType.number,
                            onSubmitted: (_) {
                              final lbl = lineLabelCtrl.text.trim();
                              final q = double.tryParse(lineQtyCtrl.text
                                      .trim()
                                      .replaceAll(',', '.')) ??
                                  0;
                              final pr = double.tryParse(linePriceCtrl.text
                                      .trim()
                                      .replaceAll(',', '.')) ??
                                  0;
                              if (lbl.isEmpty || q <= 0 || pr <= 0) return;
                              setD(() {
                                lines.add(RestoInvoiceLine(
                                  label: lbl,
                                  qty: q,
                                  unitPriceMru: pr,
                                  articleId: selectedMarketArt?.id ?? '',
                                  sku: selectedMarketArt?.sku ?? '',
                                  conversionFactor: selectedConversionFactor,
                                  depotId: selectedSaleDepotId,
                                ));
                                selectedMarketArt = null;
                                selectedConversionFactor = 1.0;
                                lineLabelCtrl.clear();
                                lineQtyCtrl.text = '1';
                                invScanMsg =
                                    '✅ Ajouté : ${q.toStringAsFixed(q % 1 == 0 ? 0 : 2)}× $lbl — prêt pour article suivant';
                              });
                              invScanFocus.requestFocus();
                            },
                            decoration: const InputDecoration(
                                labelText: 'P.U MRU [↵]', isDense: true),
                          ),
                        ),
                        IconButton.filledTonal(
                          icon: const Icon(Icons.add_rounded),
                          onPressed: () {
                            final lbl = lineLabelCtrl.text.trim();
                            final q = double.tryParse(lineQtyCtrl.text
                                    .trim()
                                    .replaceAll(',', '.')) ??
                                0;
                            final pr = double.tryParse(linePriceCtrl.text
                                    .trim()
                                    .replaceAll(',', '.')) ??
                                0;
                            if (lbl.isEmpty || q <= 0 || pr <= 0) return;
                            setD(() {
                              lines.add(RestoInvoiceLine(
                                label: lbl,
                                qty: q,
                                unitPriceMru: pr,
                                articleId: selectedMarketArt?.id ?? '',
                                sku: selectedMarketArt?.sku ?? '',
                                conversionFactor: selectedConversionFactor,
                                depotId: selectedSaleDepotId,
                              ));
                              selectedMarketArt = null;
                              selectedConversionFactor = 1.0;
                              lineLabelCtrl.clear();
                              lineQtyCtrl.text = '1';
                              invScanMsg =
                                  '✅ Ajouté : ${q.toStringAsFixed(q % 1 == 0 ? 0 : 2)}× $lbl';
                            });
                            invScanFocus.requestFocus();
                          },
                        ),
                      ],
                    ),
                    if (lines.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Builder(builder: (_) {
                        final mktById = {
                          for (final a in store.market.articles) a.id: a,
                        };
                        final mktByName = {
                          for (final a in store.market.articles)
                            a.nameFr.trim().toLowerCase(): a,
                        };
                        Future<void> editInvLineAt(int i) async {
                          final l = lines[i];
                          final qCtrl = TextEditingController(
                              text: l.qty.toStringAsFixed(
                                  l.qty == l.qty.roundToDouble() ? 0 : 2));
                          final pCtrl = TextEditingController(
                              text: _fmtPrice(l.unitPriceMru));
                          final updated = await showDialog<RestoInvoiceLine>(
                            context: ctx,
                            builder: (c2) => AlertDialog(
                              title: Text('✏️ Modifier · ${l.label}',
                                  style: const TextStyle(fontSize: 15)),
                              content: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: qCtrl,
                                      autofocus: true,
                                      keyboardType: const TextInputType
                                          .numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Quantité',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: pCtrl,
                                      keyboardType: const TextInputType
                                          .numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'P.U (MRU)',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(c2).pop(),
                                  child: const Text('Annuler'),
                                ),
                                FilledButton(
                                  onPressed: () {
                                    final nq =
                                        double.tryParse(qCtrl.text.trim()) ?? 0;
                                    final np =
                                        double.tryParse(pCtrl.text.trim()) ?? 0;
                                    if (nq > 0 && np >= 0) {
                                      Navigator.of(c2).pop(RestoInvoiceLine(
                                        label: l.label,
                                        qty: nq,
                                        unitPriceMru: np,
                                        articleId: l.articleId,
                                        sku: l.sku,
                                        conversionFactor: l.conversionFactor,
                                        depotId: l.depotId,
                                      ));
                                    }
                                  },
                                  child: const Text('Modifier'),
                                ),
                              ],
                            ),
                          );
                          qCtrl.dispose();
                          pCtrl.dispose();
                          if (updated != null) {
                            setD(() => lines[i] = updated);
                          }
                        }

                        final pal = FullTekThemes.paletteOf(ctx);
                        return Container(
                          decoration: BoxDecoration(
                            color: pal.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: pal.border),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: pal.primary.withValues(alpha: 0.08),
                                  borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(9)),
                                ),
                                child: Row(
                                  children: [
                                    const SizedBox(
                                      width: 28,
                                      child: Text('#',
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800)),
                                    ),
                                    const Expanded(
                                      child: Text(
                                        'Désignation · Code-barres / Réf',
                                        style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                    const SizedBox(
                                      width: 58,
                                      child: Text('Qté',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800)),
                                    ),
                                    const SizedBox(
                                      width: 66,
                                      child: Text('P.U',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800)),
                                    ),
                                    const SizedBox(
                                      width: 78,
                                      child: Text('Total',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800)),
                                    ),
                                    SizedBox(
                                      width: 50,
                                      child: Text(
                                        '${lines.length} l.',
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: pal.primary),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxHeight: 240),
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: lines.length,
                                  separatorBuilder: (_, __) =>
                                      Divider(height: 1, color: pal.border),
                                  itemBuilder: (_, i) {
                                    final l = lines[i];
                                    final art = (l.articleId.isNotEmpty
                                            ? mktById[l.articleId]
                                            : null) ??
                                        mktByName[
                                            l.label.trim().toLowerCase()];
                                    final cb =
                                        (art?.primaryBarcode ?? '').trim();
                                    final sku = (l.sku.isNotEmpty
                                            ? l.sku
                                            : (art?.sku ?? ''))
                                        .trim();
                                    final subParts = <String>[
                                      if (cb.isNotEmpty) 'CB: $cb',
                                      if (sku.isNotEmpty) sku,
                                    ];
                                    return InkWell(
                                      onTap: () => editInvLineAt(i),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: 28,
                                              child: Text(
                                                '${i + 1}',
                                                style: TextStyle(
                                                    fontSize: 10.5,
                                                    color: pal.textMuted,
                                                    fontWeight:
                                                        FontWeight.w700),
                                              ),
                                            ),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    l.label,
                                                    style: const TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w800),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                  if (subParts.isNotEmpty)
                                                    Text(
                                                      subParts.join(' · '),
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontFamily: 'Consolas',
                                                        color: pal.textMuted,
                                                      ),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                ],
                                              ),
                                            ),
                                            SizedBox(
                                              width: 58,
                                              child: Text(
                                                l.qty.toStringAsFixed(
                                                    l.qty ==
                                                            l.qty
                                                                .roundToDouble()
                                                        ? 0
                                                        : 2),
                                                textAlign: TextAlign.right,
                                                style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight:
                                                        FontWeight.w700),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 66,
                                              child: Text(
                                                _fmtPrice(l.unitPriceMru),
                                                textAlign: TextAlign.right,
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color: pal.textMuted),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 78,
                                              child: Text(
                                                '${l.lineTotalMru.toStringAsFixed(0)} MRU',
                                                textAlign: TextAlign.right,
                                                style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight:
                                                        FontWeight.w900),
                                              ),
                                            ),
                                            SizedBox(
                                              width: 50,
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.end,
                                                children: [
                                                  InkWell(
                                                    onTap: () =>
                                                        editInvLineAt(i),
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                              3),
                                                      child: Icon(
                                                        Icons.edit_rounded,
                                                        size: 14,
                                                        color: pal.primary,
                                                      ),
                                                    ),
                                                  ),
                                                  InkWell(
                                                    onTap: () => setD(
                                                        () => lines.removeAt(i)),
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                              3),
                                                      child: Icon(
                                                        Icons
                                                            .delete_outline_rounded,
                                                        size: 14,
                                                        color: pal.danger,
                                                      ),
                                                    ),
                                                  ),
                                                ],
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
                          ),
                        );
                      }),
                    ],
                    const Divider(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: totalCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Montant Total TTC (MRU) *'),
                          ),
                        ),
                        if (docType == 'FACTURE') ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: paidCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                  labelText: 'Acompte payé (MRU)'),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: payMethod,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'Mode de règlement'),
                      items: invoicePayChoices
                          .map((m) => DropdownMenuItem(
                              value: m,
                              child: Text(m, overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setD(() {
                          payMethod = v;
                          if (v == clientCreditTerm) {
                            paidCtrl.text = '0';
                          } else {
                            final curPaid =
                                double.tryParse(paidCtrl.text.trim()) ?? 0;
                            final curTot =
                                double.tryParse(totalCtrl.text.trim()) ?? 0;
                            if (curPaid <= 0 && curTot > 0) {
                              paidCtrl.text = curTot.toStringAsFixed(0);
                            }
                          }
                        });
                      },
                    ),
                    if (payMethod == clientCreditTerm) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: dueDateCtrl,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Date d\'échéance (AAAA-MM-JJ)',
                                prefixIcon: Icon(Icons.event_rounded, size: 17),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ...[15, 30, 45, 60].map((d) => Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: ActionChip(
                                  label: Text('${d}j',
                                      style: const TextStyle(fontSize: 11)),
                                  onPressed: () {
                                    final dt = DateTime.now()
                                        .add(Duration(days: d));
                                    dueDateCtrl.text =
                                        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
                                    setD(() {});
                                  },
                                ),
                              )),
                        ],
                      ),
                    ],
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: includeTva,
                      onChanged: (v) => setD(() => includeTva = v),
                      title:
                          const Text('Appliquer TVA 16 % (DGI Mauritanie)'),
                    ),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Conditions / Notes'),
                    ),
                    if (isSaving) ...[
                      const SizedBox(height: 10),
                      const LinearProgressIndicator(),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.pause_circle_outline_rounded, size: 17),
                label: const Text('⏸️ Mettre en attente'),
                onPressed: isSaving
                    ? null
                    : () {
                        final draftId = resumeDraft?.id ??
                            'DRF-INV-${DateTime.now().millisecondsSinceEpoch}';
                        final totalVal =
                            double.tryParse(totalCtrl.text.trim()) ??
                                lines.fold<double>(
                                    0, (s, l) => s + l.lineTotalMru);
                        BackOfficeDraftStore.upsert(
                          store.tenantCode,
                          BackOfficeDraft(
                            id: draftId,
                            kind: 'INVOICE',
                            docType: docType,
                            tierName: clientCtrl.text.trim(),
                            itemCount: lines.length,
                            totalMru: totalVal,
                            updatedAt: DateTime.now(),
                            payload: {
                              'docType': docType,
                              'clientName': clientCtrl.text.trim(),
                              'clientPhone': phoneCtrl.text.trim(),
                              'clientNif': nifCtrl.text.trim(),
                              'total': totalCtrl.text.trim(),
                              'paid': paidCtrl.text.trim(),
                              'notes': notesCtrl.text.trim(),
                              'payMethod': payMethod,
                              'dueDate': dueDateCtrl.text.trim(),
                              'includeTva': includeTva,
                              'lines': lines
                                  .map((l) => {
                                        'label': l.label,
                                        'qty': l.qty,
                                        'unitPriceMru': l.unitPriceMru,
                                      })
                                  .toList(),
                            },
                          ),
                        );
                        Navigator.of(ctx).pop();
                        if (mounted) setState(() {});
                        _toast(
                            '⏸️ $docType mis en attente (${lines.length} ligne(s)). Reprenez-le quand vous voulez !');
                      },
              ),
              ElevatedButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        setD(() => isSaving = true);
                        final total =
                            double.tryParse(totalCtrl.text.trim()) ?? 0;
                        final paid = payMethod == clientCreditTerm
                            ? 0.0
                            : (double.tryParse(paidCtrl.text.trim()) ?? 0);
                        final dueNote = (payMethod == clientCreditTerm &&
                                dueDateCtrl.text.trim().isNotEmpty)
                            ? 'Échéance : ${dueDateCtrl.text.trim()}'
                            : '';
                        final chosenDepot = saleDepotLedger.depots.firstWhere(
                          (d) => d.id == selectedSaleDepotId,
                          orElse: () => saleDepotLedger.depots.first,
                        );
                        final combinedNotes = [
                          if (docType != 'DEVIS')
                            'Dépôt : ${chosenDepot.name}',
                          if (dueNote.isNotEmpty) dueNote,
                          if (notesCtrl.text.trim().isNotEmpty)
                            notesCtrl.text.trim(),
                        ].join(' · ');
                        final err = await store.createRestoB2bInvoice(
                          docType: docType,
                          clientName: clientCtrl.text,
                          clientPhone: phoneCtrl.text,
                          clientNif: nifCtrl.text,
                          totalTtcMru: total,
                          paidMru: paid,
                          includeTva: includeTva,
                          payMethod: payMethod,
                          notes: combinedNotes,
                          items: lines,
                          sourceInvoiceId: convertSourceId,
                          depotId: chosenDepot.id,
                        );
                        if (err != null) {
                          if (ctx.mounted) setD(() => isSaving = false);
                          _toast(err, isError: true);
                          return;
                        }
                        if (resumeDraft != null) {
                          BackOfficeDraftStore.remove(
                              store.tenantCode, resumeDraft.id);
                        }
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) setState(() {});
                        _toast('$docType enregistré en base de données.');
                        if (mounted && store.restoInvoices.isNotEmpty) {
                          final createdInv = store.restoInvoices.first;
                          await _showA4InvoicePreview(store, createdInv);
                          if (mounted &&
                              createdInv.paidMru > 0.01 &&
                              !createdInv.isDevis &&
                              !createdInv.isAvoir) {
                            showPaymentReceiptDialog(
                              context,
                              store,
                              isSupplier: false,
                              tierName: createdInv.clientName,
                              tierPhone: createdInv.clientPhone,
                              docNumber: createdInv.docNumber,
                              amountPaidMru: createdInv.paidMru,
                              totalDocMru: createdInv.totalTtcMru,
                              previousPaidMru: 0,
                              payMethod: createdInv.payMethod,
                              reference: createdInv.notes,
                            );
                          }
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Enregistrer'),
              ),
            ],
          );
        },
      ),
    );
    clientCtrl.dispose();
    phoneCtrl.dispose();
    nifCtrl.dispose();
    totalCtrl.dispose();
    paidCtrl.dispose();
    notesCtrl.dispose();
    dueDateCtrl.dispose();
    lineLabelCtrl.dispose();
    lineQtyCtrl.dispose();
    linePriceCtrl.dispose();
    invScanCtrl.dispose();
    invScanFocus.dispose();
    invLineLabelFocus.dispose();
    invLineQtyFocus.dispose();
    invLinePriceFocus.dispose();
  }

  // =========================================================================
  // 9. JOURNAL DES VENTES CAISSE
  // =========================================================================

  String _orderPosteCode(PosOrder o) {
    final tk = o.ticketNumber.trim().toUpperCase();
    final m = RegExp(r'^([A-Z]+\d+)-').firstMatch(tk);
    if (m != null) return m.group(1)!;
    final dash = tk.indexOf('-');
    if (dash > 0 && dash <= 8) return tk.substring(0, dash);
    return 'C1';
  }

  Widget _buildSalesJournal(PosStore store, PosPalette p) {
    final q = _salesQuery.trim().toLowerCase();
    final posteSet = <String>{};
    for (final o in store.completedOrders) {
      posteSet.add(_orderPosteCode(o));
    }
    final postes = posteSet.toList()..sort();
    if (_salesPosteFilter != 'ALL' && !posteSet.contains(_salesPosteFilter)) {
      _salesPosteFilter = 'ALL';
    }

    final orders = store.completedOrders.where((o) {
      if (_salesPosteFilter != 'ALL' &&
          _orderPosteCode(o) != _salesPosteFilter) {
        return false;
      }
      final dt = (o.paidAt ?? o.createdAt).toLocal();
      final ymd =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      if (!_matchesDocPeriod(ymd, _salesPeriodFilter,
          exactDay: _salesExactDay)) {
        return false;
      }
      if (q.isEmpty) return true;
      return o.ticketNumber.toLowerCase().contains(q) ||
          (o.tableCode ?? '').toLowerCase().contains(q) ||
          (o.serverName ?? '').toLowerCase().contains(q) ||
          (o.cashierName ?? '').toLowerCase().contains(q) ||
          o.staffName.toLowerCase().contains(q);
    }).toList();

    final totalCa = orders.fold<double>(0, (s, o) => s + o.grossTotal);
    final totalTva = orders.fold<int>(0, (s, o) => s + o.tvaAmountMru);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Barre de filtres Date + Poste / Caisse ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final item in [
                  ('ALL', '🖥️ Tous postes', p.primary),
                  ...postes.map((code) => (
                        code,
                        '🖥️ $code',
                        code == 'C1'
                            ? const Color(0xFF0EA5E9)
                            : (code == 'C2'
                                ? const Color(0xFF10B981)
                                : (code == 'C3'
                                    ? const Color(0xFF8B5CF6)
                                    : const Color(0xFFF59E0B))),
                      )),
                ])
                  ChoiceChip(
                    selected: _salesPosteFilter == item.$1,
                    selectedColor: item.$3.withValues(alpha: 0.22),
                    backgroundColor: item.$3.withValues(alpha: 0.07),
                    side: BorderSide(
                      color: _salesPosteFilter == item.$1
                          ? item.$3
                          : item.$3.withValues(alpha: 0.35),
                      width: _salesPosteFilter == item.$1 ? 1.5 : 1,
                    ),
                    checkmarkColor: item.$3,
                    label: Text(
                      item.$2,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _salesPosteFilter == item.$1
                            ? item.$3
                            : p.textPrimary,
                      ),
                    ),
                    onSelected: (_) =>
                        setState(() => _salesPosteFilter = item.$1),
                  ),
                const SizedBox(width: 4),
                DropdownButton<String>(
                  value: _salesPeriodFilter,
                  underline: const SizedBox.shrink(),
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary),
                  items: [
                    const DropdownMenuItem(
                        value: 'TODAY', child: Text("📅 Aujourd'hui")),
                    const DropdownMenuItem(
                        value: 'YESTERDAY', child: Text('📅 Hier')),
                    const DropdownMenuItem(
                        value: 'WEEK', child: Text('📅 7 jours')),
                    const DropdownMenuItem(
                        value: 'MONTH', child: Text('📅 Ce mois')),
                    const DropdownMenuItem(
                        value: 'YEAR', child: Text('📅 Cette année')),
                    DropdownMenuItem(
                        value: 'EXACT',
                        child: Text(_exactDayLabel(_salesExactDay))),
                    const DropdownMenuItem(
                        value: 'ALL', child: Text('📅 Toutes dates')),
                  ],
                  onChanged: (v) async {
                    if (v == null) return;
                    if (v == 'EXACT') {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _salesExactDay ?? DateTime.now(),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _salesExactDay = picked;
                          _salesPeriodFilter = 'EXACT';
                        });
                      }
                      return;
                    }
                    setState(() => _salesPeriodFilter = v);
                  },
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  _kpiChip('Tickets', '${orders.length}', p.primary, p),
                  _kpiChip('CA TTC', '${totalCa.toStringAsFixed(0)} MRU',
                      p.success, p),
                  _kpiChip('TVA 16 %', '$totalTva MRU', p.accent, p),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const Key('sales_journal_export_csv_btn'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    icon: const Icon(Icons.table_chart_rounded, size: 16),
                    label: const Text('Excel / CSV',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                    onPressed: () {
                      final sb = StringBuffer()
                        ..writeln(
                            '\uFEFFTicket;Date;Table/Mode;Caissier;Serveur;Paiements;Total TTC (MRU);TVA (MRU)');
                      for (final o in orders) {
                        final dt = o.paidAt ?? o.createdAt;
                        final dtStr =
                            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                        final pays = o.payments
                            .map((pm) =>
                                '${pm.displayLabel}:${pm.amountMru.toStringAsFixed(0)}')
                            .join(' + ');
                        sb.writeln(
                            '"${o.ticketNumber}";"$dtStr";"${o.tableCode ?? o.serviceMode.name}";"${o.cashierName ?? o.staffName}";"${o.serverName ?? ''}";"$pays";${o.grossTotal.toStringAsFixed(0)};${o.tvaAmountMru}');
                      }
                      downloadTextFile(
                        'journal_ventes_caisse_${store.tenantCode}.csv',
                        sb.toString(),
                      );
                    },
                  ),
                  OutlinedButton.icon(
                    key: const Key('sales_journal_export_pdf_btn'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                    label: const Text('PDF',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                    onPressed: () {
                      final rows = orders.take(200).map((o) {
                        final dt = o.paidAt ?? o.createdAt;
                        final dtStr =
                            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                        final pays = o.payments
                            .map((pm) => pm.displayLabel)
                            .join(' / ');
                        return '<tr><td style="padding:5px;border-bottom:1px solid #e2e8f0;font-weight:700;">${o.ticketNumber}</td>'
                            '<td style="padding:5px;border-bottom:1px solid #e2e8f0;">$dtStr</td>'
                            '<td style="padding:5px;border-bottom:1px solid #e2e8f0;">${o.tableCode ?? o.serviceMode.name}</td>'
                            '<td style="padding:5px;border-bottom:1px solid #e2e8f0;">${o.cashierName ?? o.staffName}</td>'
                            '<td style="padding:5px;border-bottom:1px solid #e2e8f0;">$pays</td>'
                            '<td style="padding:5px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:700;">${o.grossTotal.toStringAsFixed(0)} MRU</td></tr>';
                      }).join('');
                      final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:8px;">
  <h2 style="margin:0 0 6px;color:#1e3a8a;">Journal des Ventes Caisse — ${store.tenantName}</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:12px;">Tickets : <b>${orders.length}</b> · CA TTC : <b>${totalCa.toStringAsFixed(0)} MRU</b> · TVA : <b>$totalTva MRU</b></div>
  <table style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead><tr style="background:#e2e8f0;"><th style="text-align:left;padding:6px;">Ticket</th><th style="text-align:left;padding:6px;">Date</th><th style="text-align:left;padding:6px;">Table/Mode</th><th style="text-align:left;padding:6px;">Caissier</th><th style="text-align:left;padding:6px;">Paiement</th><th style="text-align:right;padding:6px;">Total TTC</th></tr></thead>
    <tbody>$rows</tbody>
  </table>
</div>''';
                      printReportA4Html(
                          'Journal Ventes — ${store.tenantName}', html);
                    },
                  ),
                  FilledButton.icon(
                    key: const Key('sales_journal_export_whatsapp_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text('WhatsApp',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                    onPressed: () {
                      final sb = StringBuffer()
                        ..writeln(
                            '🧾 *Journal des Ventes Caisse — ${store.tenantName}*')
                        ..writeln('• Tickets : ${orders.length}')
                        ..writeln('• CA TTC : ${totalCa.toStringAsFixed(0)} MRU')
                        ..writeln('• TVA : $totalTva MRU')
                        ..writeln('')
                        ..writeln('📋 *Derniers tickets :*');
                      for (final o in orders.take(10)) {
                        sb.writeln(
                            '  - ${o.ticketNumber} (${o.cashierName ?? o.staffName}) : ${o.grossTotal.toStringAsFixed(0)} MRU');
                      }
                      openExternalUrl(
                          'https://wa.me/?text=${Uri.encodeComponent(sb.toString())}');
                    },
                  ),
                  SizedBox(
                    width: 240,
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                        hintText: 'Rechercher ticket, table, serveur...',
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _salesQuery = v),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: orders.isEmpty
                ? Center(
                    child: Text(
                      'Aucune vente encaissée pour le moment.',
                      style: TextStyle(color: p.textMuted, fontSize: 14),
                    ),
                  )
                : ListView.separated(
                    itemCount: orders.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final o = orders[idx];
                      final dt = (o.paidAt ?? o.createdAt).toLocal();
                      final hm =
                          '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                      final hasMixed = o.items.any((l) => l.isTakeaway) &&
                          o.items.any((l) => !l.isTakeaway);
                      final modeLabel = hasMixed
                          ? '🍽/🥡 Mixte'
                          : '${o.serviceMode.emoji} ${o.serviceMode.label(store.lang)}';
                      final serverOrCashier = (o.serverName != null &&
                              o.serverName!.trim().isNotEmpty)
                          ? 'Serveur: ${o.serverName}'
                          : 'Caissier: ${o.cashierName ?? o.staffName}';
                      final pays = o.payments
                          .map((pe) =>
                              '${pe.method.name.toUpperCase()} (${pe.amountMru.toStringAsFixed(0)})')
                          .join(' + ');
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        o.ticketNumber,
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            color: p.textPrimary),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        o.tableCode != null
                                            ? 'Table ${o.tableCode}'
                                            : modeLabel,
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: p.primary),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        hm,
                                        style: TextStyle(
                                            fontSize: 11.5, color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '$serverOrCashier · ${o.items.length} article(s) · $pays',
                                    style: TextStyle(
                                        fontSize: 12, color: p.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '${o.grossTotal.toStringAsFixed(0)} MRU',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                color: p.success,
                              ),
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

  Widget _kpiChip(String label, String value, Color accent, PosPalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label : ',
              style: TextStyle(fontSize: 12, color: p.textMuted)),
          Text(value,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w900, color: accent)),
        ],
      ),
    );
  }
}

class _FiscalIdentityFormCard extends StatefulWidget {
  final PosStore store;
  final PosPalette palette;
  final void Function(String msg, {bool isError}) onToast;

  const _FiscalIdentityFormCard({
    required this.store,
    required this.palette,
    required this.onToast,
  });

  @override
  State<_FiscalIdentityFormCard> createState() =>
      _FiscalIdentityFormCardState();
}

class _FiscalIdentityFormCardState extends State<_FiscalIdentityFormCard> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _arCtrl;
  late final TextEditingController _addrCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _nifCtrl;
  late final TextEditingController _rcCtrl;
  late final TextEditingController _footerCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final s = widget.store;
    _nameCtrl = TextEditingController(text: s.tenantName);
    _arCtrl = TextEditingController(text: s.storeNameAr);
    _addrCtrl = TextEditingController(text: s.storeAddress);
    _phoneCtrl = TextEditingController(text: s.storePhone);
    _nifCtrl = TextEditingController(text: s.storeNif);
    _rcCtrl = TextEditingController(text: s.storeRc);
    _footerCtrl = TextEditingController(text: s.receiptFooter);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _arCtrl.dispose();
    _addrCtrl.dispose();
    _phoneCtrl.dispose();
    _nifCtrl.dispose();
    _rcCtrl.dispose();
    _footerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = widget.palette;
    final isMarket = store.tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    final isHotel = store.tenantModule == 'hotel' ||
        Uri.base.host.toLowerCase().contains('hotel.');
    final frLabel = isMarket
        ? 'Nom du Magasin / Supermarché (FR)'
        : (isHotel ? 'Nom de l\'Hôtel (FR)' : 'Nom du Restaurant (FR)');
    final arLabel = isMarket
        ? 'Nom du Magasin / Supermarché (AR)'
        : (isHotel ? 'Nom de l\'Hôtel (AR)' : 'Nom du Restaurant (AR)');

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Coordonnées Légales & En-tête Factures A4 / Tickets 80mm',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _nameCtrl,
                decoration: InputDecoration(labelText: frLabel),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _arCtrl,
                decoration: InputDecoration(labelText: arLabel),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nifCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Numéro NIF (DGI Mauritanie)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _rcCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Registre de Commerce (RC)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _phoneCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Téléphone'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _addrCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Adresse / Quartier'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _footerCtrl,
                decoration: const InputDecoration(
                    labelText: 'Message pied de ticket 80mm & Facture A4'),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: store.allowModifyValidatedInvoices,
                onChanged: (v) {
                  store.setAllowModifyValidatedInvoices(v);
                  setState(() {});
                },
                title: const Text(
                  '🔓 Autoriser la suppression de factures validées (Mode Souple)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  store.allowModifyValidatedInvoices
                      ? 'Activé : suppression directe autorisée sur factures validées.'
                      : 'Désactivé (Recommandé · Conformité Fiscale) : les factures validées ne se suppriment pas, utilisez Facture d\'Avoir (AVO-xxx).',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _saving
                    ? null
                    : () async {
                        setState(() => _saving = true);
                        final err = await store.updateRestaurantInfo(
                          name: _nameCtrl.text,
                          nameAr: _arCtrl.text,
                          address: _addrCtrl.text,
                          phone: _phoneCtrl.text,
                          nif: _nifCtrl.text,
                          rc: _rcCtrl.text,
                          footer: _footerCtrl.text,
                        );
                        if (mounted) setState(() => _saving = false);
                        if (err != null) {
                          widget.onToast(err, isError: true);
                        } else {
                          widget.onToast(
                              'Identité fiscale enregistrée sur le serveur !');
                        }
                      },
                icon: const Icon(Icons.save_rounded),
                label: Text(_saving
                    ? 'Enregistrement...'
                    : 'Enregistrer l\'Identité Fiscale'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
