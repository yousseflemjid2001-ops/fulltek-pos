import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/backoffice_models.dart';
import '../models/market_models.dart';
import '../services/depot_pos_link_service.dart';
import '../services/export_helper.dart';
import '../services/market_csv_replenish_service.dart';
import '../services/market_label_scale_service.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/network_scales_panel.dart';
import '../widgets/pricing_assistants.dart';
import '../widgets/social_promo_studio_dialog.dart';

/// Full·Tek Market M1 + M2 + M3 Operations Hub:
/// - Tab 1: Réceptions & Achats (BR) — Scan EAN-13, Multi-UoM, Auto-PMP, Lots/DLC, 401
/// - Tab 2: Alertes Lots & DLC (FEFO) — Expirés, Expirent bientôt, Rotation FEFO
/// - Tab 3: Ventes par Article, Marges & Carte de Stock (Journal des Mouvements)
/// - Tab 4: Étiquettes Gondoles / Code-Barres (A4 & Thermique) & Export PLU Balances (Dibal / Rongta / Aclas)
class MarketOperationsView extends StatefulWidget {
  final PosStore store;
  final int initialTabIndex;
  const MarketOperationsView({
    super.key,
    required this.store,
    this.initialTabIndex = 0,
  });

  @override
  State<MarketOperationsView> createState() => _MarketOperationsViewState();
}

class _MarketOperationsViewState extends State<MarketOperationsView> {
  late int _tabIndex; // 0: BR, 1: FEFO DLC, 2: Stats & Carte, 3: Étiquettes, 4: Promos/Inv, 5: Import/Réassort

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTabIndex.clamp(0, 5);
  }

  @override
  void didUpdateWidget(covariant MarketOperationsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTabIndex != widget.initialTabIndex) {
      setState(() => _tabIndex = widget.initialTabIndex.clamp(0, 5));
    }
  }
  String _stockCardArticleFilter = 'ALL';
  String _stockCardTypeFilter = 'ALL'; // ALL | RECEPTION | SALE | ADJUSTMENT

  // M3 State — Labels & Scales
  String _labelFormat = 'A4_GONDOLA'; // A4_GONDOLA | A4_PROMO | A4_STICKERS_40 | THERMAL_40X30 | THERMAL_50X30 | THERMAL_58X40 | THERMAL_60X40
  String _labelRayonFilter = 'ALL';
  String _labelModeFilter = 'ALL'; // ALL | SELECTED | NO_EAN | PRICE_CHANGED | WITH_PACKS
  String _labelSearchQuery = '';
  final TextEditingController _labelSearchCtrl = TextEditingController();
  int _labelDefaultCopies = 1;
  bool _labelShowPrice = true;
  bool _labelShowDlc = true;
  bool _labelIncludePacks = false;
  double _labelPromoDiscountPct = 15.0;
  final Map<String, int> _labelCopies = {}; // articleId -> copies (>=1 selected)
  String _scaleBrand = 'DIBAL'; // DIBAL | RONGTA | ACLAS
  int _scalePrefix = 22;

  // M5 State — Replenishment Min/Max
  bool _replenishIncludeBelowMax = false;
  final Map<String, double> _replenishSelectedQty = {}; // articleId -> qtyBase
  int _poSeq = 1001;

  MarketStore get _mkt => widget.store.market;

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            isError ? const Color(0xFFDC2626) : const Color(0xFF059669),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _fmtDateTime(DateTime d) =>
      '${_fmtDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _fmtQty(double q) =>
      q % 1 == 0 ? q.toStringAsFixed(0) : q.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    return AnimatedBuilder(
      animation: _mkt,
      builder: (context, _) {
        final expired = _mkt.expiredLotsCount;
        final soon = _mkt.expiringSoonLotsCount;
        final alertTotal = expired + soon;

        return Focus(
          onKeyEvent: (_, ev) {
            if (ev is! KeyDownEvent) return KeyEventResult.ignored;
            if (ModalRoute.of(context)?.isCurrent == false) {
              return KeyEventResult.ignored;
            }
            final primary = FocusManager.instance.primaryFocus;
            final fCtx = primary?.context;
            final editing = fCtx != null &&
                (fCtx.widget is EditableText ||
                    fCtx.findAncestorWidgetOfExactType<EditableText>() != null);
            if (editing) return KeyEventResult.ignored;
            final lk = ev.logicalKey;
            final pk = ev.physicalKey;
            if (lk == LogicalKeyboardKey.arrowRight ||
                pk == PhysicalKeyboardKey.arrowRight) {
              setState(() => _tabIndex = (_tabIndex + 1) % 6);
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.arrowLeft ||
                pk == PhysicalKeyboardKey.arrowLeft) {
              setState(() => _tabIndex = (_tabIndex + 5) % 6);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            // Header + Segmented Tabs
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.local_shipping_rounded,
                            color: Color(0xFF10B981), size: 22),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Réceptions (BR), Lots FEFO & Statistiques Articles',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            'PMP automatique · Traçabilité DLC/FEFO · Carte de Stock & Marges réalisées',
                            style: TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _tabChip(
                        p: p,
                        index: 0,
                        icon: Icons.inventory_rounded,
                        label: 'Réceptions BR (${_mkt.receipts.length})',
                      ),
                      _tabChip(
                        p: p,
                        index: 1,
                        icon: Icons.event_available_rounded,
                        label: 'Lots & DLC (${_mkt.activeLotsSortedFefo.length})',
                        badgeCount: alertTotal,
                        badgeDanger: expired > 0,
                      ),
                      _tabChip(
                        p: p,
                        index: 2,
                        icon: Icons.bar_chart_rounded,
                        label: 'Ventes, Marges & Carte Stock',
                      ),
                      _tabChip(
                        p: p,
                        index: 3,
                        icon: Icons.qr_code_2_rounded,
                        label: 'Étiquettes & Balances PLU',
                      ),
                      _tabChip(
                        p: p,
                        index: 4,
                        icon: Icons.campaign_rounded,
                        label: 'Promos & Inventaire',
                      ),
                      _tabChip(
                        p: p,
                        index: 5,
                        icon: Icons.sync_alt_rounded,
                        label: 'Import/Export & Réassort',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: switch (_tabIndex) {
                0 => _buildReceiptsTab(p),
                1 => _buildLotsFefoTab(p),
                2 => _buildAnalyticsAndStockCardTab(p),
                3 => _buildLabelsAndScalesTab(p),
                4 => _buildPromosAndInventoryTab(p),
                _ => _buildImportAndReplenishTab(p),
              },
            ),
          ],
          ),
        );
      },
    );
  }

  Widget _tabChip({
    required PosPalette p,
    required int index,
    required IconData icon,
    required String label,
    int badgeCount = 0,
    bool badgeDanger = false,
  }) {
    final active = _tabIndex == index;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => _tabIndex = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF10B981) : p.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? const Color(0xFF059669) : p.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? Colors.white : p.textPrimary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: active ? Colors.white : p.textPrimary,
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: badgeDanger
                      ? const Color(0xFFDC2626)
                      : const Color(0xFFF59E0B),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$badgeCount',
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
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 1 — RÉCEPTIONS & ACHATS FOURNISSEURS (BR)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildReceiptsTab(PosPalette p) {
    final totalBrMru =
        _mkt.receipts.fold<double>(0.0, (s, r) => s + r.totalHtMru);
    final credit401Mru = _mkt.receipts
        .where((r) => r.paymentMode == 'CREDIT_401')
        .fold<double>(0.0, (s, r) => s + r.totalHtMru);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top KPI + CTA Row
        Row(
          children: [
            Expanded(
              child: _kpiCard(
                p,
                icon: Icons.receipt_long_rounded,
                color: const Color(0xFF10B981),
                label: 'Bons de Réception (BR)',
                value: '${_mkt.receipts.length}',
                sub: 'Total achats HT : ${totalBrMru.toStringAsFixed(0)} MRU',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiCard(
                p,
                icon: Icons.account_balance_wallet_rounded,
                color: const Color(0xFFF59E0B),
                label: 'Encours Crédit Fournisseur (401)',
                value: '${credit401Mru.toStringAsFixed(0)} MRU',
                sub: 'Réceptions à crédit enregistrées',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiCard(
                p,
                icon: Icons.autorenew_rounded,
                color: const Color(0xFF0EA5E9),
                label: 'Valorisation PMP Auto',
                value: '${_mkt.articles.length} articles',
                sub: 'Recalcul PMP à chaque réception',
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 54,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0EA5E9),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _openContainerImportToReceipt,
                icon: const Icon(Icons.directions_boat_rounded, size: 20),
                label: const Text(
                  'Import Conteneur → BR',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 54,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _openNewGoodsReceiptDialog,
                icon: const Icon(Icons.add_box_rounded, size: 20),
                label: const Text(
                  'Nouveau BR',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Receipts List
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: _mkt.receipts.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.local_shipping_outlined,
                            size: 46, color: p.textMuted.withValues(alpha: 0.5)),
                        const SizedBox(height: 10),
                        Text(
                          'Aucun Bon de Réception enregistré.',
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                              fontSize: 14),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Cliquez sur « Nouveau Bon de Réception (BR) » pour réceptionner une livraison fournisseur,\nmettre à jour le stock, recalculer le PMP et créer les lots DLC.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.textMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(10),
                    itemCount: _mkt.receipts.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final br = _mkt.receipts[idx];
                      final isCredit = br.paymentMode == 'CREDIT_401';
                      return Container(
                        decoration: BoxDecoration(
                          color: p.surfaceAlt.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: ExpansionTile(
                          tilePadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 4),
                          leading: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              br.id,
                              style: const TextStyle(
                                color: Color(0xFF059669),
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  br.supplierName,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13.5,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: (isCredit
                                          ? const Color(0xFFF59E0B)
                                          : const Color(0xFF10B981))
                                      .withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _paymentModeLabel(br.paymentMode),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: isCredit
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF059669),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                '${br.totalHtMru.toStringAsFixed(0)} MRU HT',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  color: p.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          subtitle: Text(
                            '${_fmtDateTime(br.receivedAt)} · ${br.lines.length} ligne(s)${br.invoiceRef.isNotEmpty ? ' · Fact/BL : ${br.invoiceRef}' : ''} · Par ${br.staffName}',
                            style: TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                          children: [
                            Divider(height: 1, color: p.border),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                children: br.lines.map((l) {
                                  return Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 4),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 3,
                                          child: Text(
                                            l.articleName,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12.5,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            '${_fmtQty(l.qtyUom)} ${l.uomLabel} (+${_fmtQty(l.addedBaseUnits)} base)',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: p.textMuted),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            'Coût : ${l.unitCostUomHtMru.toStringAsFixed(1)} MRU/${l.uomLabel}',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: p.textMuted),
                                          ),
                                        ),
                                        Expanded(
                                          flex: 2,
                                          child: Text(
                                            l.expiryDate != null
                                                ? 'Lot ${l.lotNumber.isEmpty ? 'AUTO' : l.lotNumber} · DLC ${_fmtDate(l.expiryDate!)}'
                                                : (l.lotNumber.isNotEmpty
                                                    ? 'Lot ${l.lotNumber}'
                                                    : 'Sans DLC'),
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: l.expiryDate != null
                                                  ? const Color(0xFF0EA5E9)
                                                  : p.textMuted,
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 110,
                                          child: Text(
                                            '${l.lineTotalHtMru.toStringAsFixed(0)} MRU',
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      setState(() {
                                        _labelCopies.clear();
                                        for (final l in br.lines) {
                                          _labelCopies[l.articleId] = 1;
                                        }
                                        _labelFormat = 'A4_GONDOLA';
                                        _labelModeFilter = 'ALL';
                                        _tabIndex = 3;
                                      });
                                      _toast(
                                          '🏷️ ${br.lines.length} article(s) du ${br.id} chargés pour impression Gondoles.');
                                    },
                                    icon: const Icon(Icons.local_offer_outlined,
                                        size: 16),
                                    label: const Text('🏷️ Étiquettes Prix (×1)'),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF10B981),
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _labelCopies.clear();
                                        for (final l in br.lines) {
                                          final q = (l.qtyUom * l.conversionFactor)
                                              .round()
                                              .clamp(1, 200);
                                          _labelCopies[l.articleId] = q;
                                        }
                                        _labelFormat = 'THERMAL_50X30';
                                        _labelModeFilter = 'ALL';
                                        _tabIndex = 3;
                                      });
                                      _toast(
                                          '🏷️ Étiquettes Code-Barres pré-remplies avec les quantités reçues du ${br.id}.');
                                    },
                                    icon: const Icon(Icons.qr_code_2_rounded,
                                        size: 16),
                                    label: const Text('Autocollants (Qté BR)'),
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
        ),
      ],
    );
  }

  String _paymentModeLabel(String mode) {
    return switch (mode) {
      'CREDIT_401' => 'Crédit Fournisseur 401',
      'CASH' => 'Espèces',
      'BANKILY' => 'Bankily / Wallet',
      'VIREMENT' => 'Virement Bancaire',
      _ => mode,
    };
  }

  Future<void> _openContainerImportToReceipt() async {
    if (_mkt.articles.isEmpty) {
      _toast('Créez au moins un article avant un import conteneur.',
          isError: true);
      return;
    }
    final p = FullTekThemes.paletteOf(context);
    final res = await showContainerImportAssistantDialog(
      context: context,
      palette: p,
      catalogIngredients: _mkt.articles
          .map((a) => (id: a.id, name: '${a.sku} · ${a.nameFr}', unit: a.baseUnit))
          .toList(),
    );
    if (res == null || res.lines.isEmpty) return;

    final brLines = <MarketGoodsReceiptLine>[];
    for (final line in res.lines) {
      MarketArticle? art =
          _mkt.articles.where((a) => a.id == line.ingredientId).firstOrNull;
      if (art == null) {
        // Auto-create MarketArticle if user typed a new product name inside the container assistant
        final newArt = MarketArticle(
          id: 'mkt-imp-${DateTime.now().microsecondsSinceEpoch}-${brLines.length}',
          sku: _mkt.nextSku,
          nameFr: line.name,
          baseUnit: line.unit.isNotEmpty ? line.unit : 'pcs',
          purchasePriceHtMru: line.landedUnitCostMru,
          pmpCostMru: line.landedUnitCostMru,
          retailPriceMru: (line.landedUnitCostMru * 1.20).ceilToDouble(),
          currentStockBaseUnit: 0,
        );
        art = _mkt.upsertArticle(newArt);
      }
      brLines.add(
        MarketGoodsReceiptLine(
          articleId: art.id,
          articleName: art.nameFr,
          uomLabel: art.baseUnit,
          conversionFactor: 1.0,
          qtyUom: line.qty,
          unitCostUomHtMru: line.landedUnitCostMru,
        ),
      );
    }

    final br = _mkt.recordGoodsReceipt(
      supplierName: 'Import Conteneur (FOB + Douane + Transit)',
      invoiceRef: res.summaryNote.length > 60
          ? res.summaryNote.substring(0, 60)
          : res.summaryNote,
      paymentMode: 'CREDIT_401',
      lines: brLines,
      staffName: widget.store.currentStaff?.name ?? 'Gérant',
    );
    _toast(
      '🚢 ${br.id} créé depuis Import Conteneur — ${brLines.length} article(s), Coût rendu ${res.totalLandedMru.toStringAsFixed(0)} MRU (PMP & Stock mis à jour).',
    );
  }

  Future<void> _openNewGoodsReceiptDialog() async {
    if (_mkt.articles.isEmpty) {
      _toast('Créez au moins un article dans le catalogue avant de réceptionner.',
          isError: true);
      return;
    }

    final p = FullTekThemes.paletteOf(context);
    final supplierCtrl = TextEditingController();
    final invoiceCtrl = TextEditingController();
    final scanCtrl = TextEditingController();
    final scanFocus = FocusNode();
    final qtyFocus = FocusNode();
    final costFocus = FocusNode();
    final lotFocus = FocusNode();
    String paymentMode = 'CREDIT_401';
    final depotLedger =
        DepotPosLinkService.load(widget.store.tenantCode, isMarket: true);
    String selectedDepotId = depotLedger.receiptDepotId;

    MarketArticle selectedArticle = _mkt.articles.first;
    // Packaging options: null = Base Unit, or a MarketPackagingUnit
    MarketPackagingUnit? selectedPack;
    final qtyCtrl = TextEditingController(text: '1');
    final costCtrl = TextEditingController(
        text: selectedArticle.purchasePriceHtMru.toStringAsFixed(1));
    final lotCtrl = TextEditingController();
    DateTime? selectedExpiry;

    final draftLines = <MarketGoodsReceiptLine>[];

    void syncDefaultCostForSelection(MarketArticle art, MarketPackagingUnit? pk) {
      final baseCost = art.effectiveCostMru;
      final factor = pk?.conversionFactor ?? 1.0;
      costCtrl.text = (baseCost * factor).toStringAsFixed(1);
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) {
            final totalDraftHt = draftLines.fold<double>(
                0.0, (s, l) => s + l.lineTotalHtMru);

            void addDraftLine() {
              final q = double.tryParse(qtyCtrl.text.replaceAll(',', '.')) ?? 0;
              final c = double.tryParse(costCtrl.text.replaceAll(',', '.')) ?? 0;
              if (q <= 0) return;
              final uomLabel = selectedPack?.label ?? selectedArticle.baseUnit;
              final factor = selectedPack?.conversionFactor ?? 1.0;
              setDlg(() {
                draftLines.insert(
                  0,
                  MarketGoodsReceiptLine(
                    articleId: selectedArticle.id,
                    articleName: selectedArticle.nameFr,
                    uomLabel: uomLabel,
                    conversionFactor: factor,
                    qtyUom: q,
                    unitCostUomHtMru: c < 0 ? 0 : c,
                    lotNumber: lotCtrl.text.trim(),
                    expiryDate: selectedExpiry,
                  ),
                );
                qtyCtrl.text = '1';
                lotCtrl.clear();
                selectedExpiry = null;
              });
              scanCtrl.clear();
              scanFocus.requestFocus();
            }

            void focusAndSelect(FocusNode node, TextEditingController ctrl) {
              node.requestFocus();
              ctrl.selection =
                  TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
            }

            return AlertDialog(
              backgroundColor: p.surface,
              title: Row(
                children: [
                  const Icon(Icons.local_shipping_rounded,
                      color: Color(0xFF10B981)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Nouveau Bon de Réception (${_mkt.nextReceiptNumber})',
                      style: TextStyle(
                          fontWeight: FontWeight.w900, color: p.textPrimary),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 820,
                height: 540,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Supplier + Invoice + Payment Mode
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: widget.store.restoSuppliers.isNotEmpty
                              ? Builder(builder: (_) {
                                  final sups = widget.store.restoSuppliers;
                                  if (supplierCtrl.text.trim().isEmpty) {
                                    supplierCtrl.text = sups.first.name;
                                  }
                                  final matched = sups
                                      .where((s) =>
                                          s.name == supplierCtrl.text.trim())
                                      .firstOrNull;
                                  return DropdownButtonFormField<String>(
                                    initialValue: matched?.name ?? sups.first.name,
                                    isExpanded: true,
                                    isDense: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Fournisseur (Compte 401) *',
                                      prefixIcon:
                                          Icon(Icons.business_rounded, size: 18),
                                      isDense: true,
                                    ),
                                    items: sups
                                        .map((s) => DropdownMenuItem<String>(
                                              value: s.name,
                                              child: Text(
                                                '401-${s.id.toString().padLeft(4, '0')} · ${s.name}',
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ))
                                        .toList(),
                                    onChanged: (v) {
                                      if (v != null) {
                                        setDlg(() => supplierCtrl.text = v);
                                      }
                                    },
                                  );
                                })
                              : TextField(
                                  controller: supplierCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Fournisseur (Compte 401) *',
                                    hintText: 'Ex: MauriGrossiste / Importateur',
                                    prefixIcon:
                                        Icon(Icons.business_rounded, size: 18),
                                    isDense: true,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: invoiceCtrl,
                            decoration: const InputDecoration(
                              labelText: 'N° Facture / BL',
                              hintText: 'Ex: FAC-2026-089',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            initialValue: paymentMode,
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Règlement',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                  value: 'CREDIT_401',
                                  child: Text('Crédit 401')),
                              DropdownMenuItem(
                                  value: 'CASH', child: Text('Espèces')),
                              DropdownMenuItem(
                                  value: 'BANKILY', child: Text('Bankily')),
                              DropdownMenuItem(
                                  value: 'VIREMENT', child: Text('Virement')),
                            ],
                            onChanged: (v) {
                              if (v != null) setDlg(() => paymentMode = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            initialValue: depotLedger.depots
                                    .any((d) => d.id == selectedDepotId)
                                ? selectedDepotId
                                : depotLedger.depots.first.id,
                            isDense: true,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Dépôt d’entrée (Stock)',
                              isDense: true,
                            ),
                            items: depotLedger.depots
                                .map((d) => DropdownMenuItem(
                                      value: d.id,
                                      child: Text(
                                        '${d.iconEmoji} ${d.name}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setDlg(() => selectedDepotId = v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Quick Scan EAN-13 + Line Builder Box
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                const Icon(Icons.bolt_rounded,
                                    size: 14, color: Color(0xFF059669)),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    'Saisie rapide 100 % Clavier (100–200 articles sans souris) : Scan/Nom [Entrée] → Qté [Entrée] → Coût HT [Entrée] = Ligne ajoutée & retour au Scan',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: scanCtrl,
                                  focusNode: scanFocus,
                                  autofocus: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Scan EAN-13 / Pack / Nom [Entrée]',
                                    prefixIcon: Icon(Icons.qr_code_scanner,
                                        size: 18),
                                    isDense: true,
                                  ),
                                  onSubmitted: (val) {
                                    final raw = val.trim();
                                    if (raw.isEmpty) {
                                      focusAndSelect(qtyFocus, qtyCtrl);
                                      return;
                                    }
                                    final hit = _mkt.decodeAndResolveScan(raw);
                                    if (hit != null) {
                                      setDlg(() {
                                        selectedArticle = hit.article;
                                        selectedPack = hit.packaging;
                                        syncDefaultCostForSelection(
                                            selectedArticle, selectedPack);
                                        scanCtrl.clear();
                                      });
                                      focusAndSelect(qtyFocus, qtyCtrl);
                                      return;
                                    }
                                    final byName = _mkt
                                        .searchArticlesFast(raw, limit: 1)
                                        .items;
                                    if (byName.isNotEmpty) {
                                      setDlg(() {
                                        selectedArticle = byName.first;
                                        selectedPack = null;
                                        syncDefaultCostForSelection(
                                            selectedArticle, null);
                                        scanCtrl.clear();
                                      });
                                      focusAndSelect(qtyFocus, qtyCtrl);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  initialValue: selectedArticle.id,
                                  isExpanded: true,
                                  isDense: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Article',
                                    isDense: true,
                                  ),
                                  items: _mkt.articles
                                      .map((a) => DropdownMenuItem(
                                            value: a.id,
                                            child: Text(
                                              '${a.sku} · ${a.nameFr}',
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ))
                                      .toList(),
                                  onChanged: (id) {
                                    if (id == null) return;
                                    final found = _mkt.articles
                                        .where((a) => a.id == id)
                                        .firstOrNull;
                                    if (found != null) {
                                      setDlg(() {
                                        selectedArticle = found;
                                        selectedPack = null;
                                        syncDefaultCostForSelection(found, null);
                                      });
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: DropdownButtonFormField<String>(
                                  initialValue: selectedPack?.barcode ?? '__BASE__',
                                  isExpanded: true,
                                  isDense: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Conditionnement',
                                    isDense: true,
                                  ),
                                  items: [
                                    DropdownMenuItem(
                                      value: '__BASE__',
                                      child: Text(
                                          'Unité (${selectedArticle.baseUnit}) ×1'),
                                    ),
                                    ...selectedArticle.packagings.map(
                                      (pk) => DropdownMenuItem(
                                        value: pk.barcode,
                                        child: Text(
                                          '${pk.label} (×${_fmtQty(pk.conversionFactor)})',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: (code) {
                                    setDlg(() {
                                      if (code == '__BASE__' || code == null) {
                                        selectedPack = null;
                                      } else {
                                        selectedPack = selectedArticle.packagings
                                            .where((pk) => pk.barcode == code)
                                            .firstOrNull;
                                      }
                                      syncDefaultCostForSelection(
                                          selectedArticle, selectedPack);
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              SizedBox(
                                width: 95,
                                child: TextField(
                                  controller: qtyCtrl,
                                  focusNode: qtyFocus,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  textInputAction: TextInputAction.next,
                                  onSubmitted: (_) =>
                                      focusAndSelect(costFocus, costCtrl),
                                  decoration: const InputDecoration(
                                    labelText: 'Qté [↵]',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: costCtrl,
                                  focusNode: costFocus,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => addDraftLine(),
                                  decoration: const InputDecoration(
                                    labelText: 'Coût Achat HT [↵ Ajoute]',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: lotCtrl,
                                  focusNode: lotFocus,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => addDraftLine(),
                                  decoration: const InputDecoration(
                                    labelText: 'N° Lot (Optionnel) [↵]',
                                    hintText: 'Auto si vide',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final picked = await showDatePicker(
                                    context: ctx,
                                    initialDate: selectedExpiry ??
                                        DateTime.now()
                                            .add(const Duration(days: 60)),
                                    firstDate: DateTime.now()
                                        .subtract(const Duration(days: 30)),
                                    lastDate: DateTime.now()
                                        .add(const Duration(days: 3650)),
                                  );
                                  if (picked != null) {
                                    setDlg(() => selectedExpiry = picked);
                                  }
                                },
                                icon: const Icon(Icons.event_rounded, size: 16),
                                label: Text(
                                  selectedExpiry == null
                                      ? 'Date DLC'
                                      : _fmtDate(selectedExpiry!),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF0EA5E9),
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: addDraftLine,
                                icon: const Icon(Icons.add_rounded, size: 17),
                                label: const Text('Ajouter'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Draft Lines List
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: draftLines.isEmpty
                            ? Center(
                                child: Text(
                                  'Ajoutez une ou plusieurs lignes de marchandises à réceptionner.',
                                  style: TextStyle(
                                      color: p.textMuted, fontSize: 12.5),
                                ),
                              )
                            : ListView.separated(
                                itemCount: draftLines.length,
                                separatorBuilder: (_, __) =>
                                    Divider(height: 1, color: p.border),
                                itemBuilder: (_, i) {
                                  final l = draftLines[i];
                                  return ListTile(
                                    dense: true,
                                    title: Text(
                                      l.articleName,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5),
                                    ),
                                    subtitle: Text(
                                      '${_fmtQty(l.qtyUom)} ${l.uomLabel} (+${_fmtQty(l.addedBaseUnits)} unités base) × ${l.unitCostUomHtMru.toStringAsFixed(1)} MRU'
                                      '${l.expiryDate != null ? ' · DLC ${_fmtDate(l.expiryDate!)}' : ''}',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '${l.lineTotalHtMru.toStringAsFixed(0)} MRU',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 12.5),
                                        ),
                                        IconButton(
                                          icon: Icon(Icons.close_rounded,
                                              size: 16, color: p.danger),
                                          onPressed: () => setDlg(
                                              () => draftLines.removeAt(i)),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${draftLines.length} ligne(s) · Recalcul PMP & Lots FEFO automatique',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                        Text(
                          'Total BR HT : ${totalDraftHt.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF10B981),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: draftLines.isEmpty
                      ? null
                      : () async {
                          final supName = supplierCtrl.text.trim().isEmpty
                              ? 'Fournisseur Général'
                              : supplierCtrl.text.trim();
                          final matchedSup = widget.store.restoSuppliers
                              .where((s) =>
                                  s.name.trim().toLowerCase() ==
                                  supName.toLowerCase())
                              .firstOrNull;
                          final br = _mkt.recordGoodsReceipt(
                            supplierId: matchedSup != null
                                ? '${matchedSup.id}'
                                : '',
                            supplierName: supName,
                            invoiceRef: invoiceCtrl.text.trim(),
                            paymentMode: paymentMode,
                            lines: List<MarketGoodsReceiptLine>.from(draftLines),
                            staffName:
                                widget.store.currentStaff?.name ?? 'Gérant',
                            destinationDepotId: selectedDepotId,
                          );
                          await widget.store.createRestoPurchase(
                            supplierId: matchedSup?.id,
                            supplierName: supName,
                            totalTtcMru: br.totalHtMru,
                            paidMru: paymentMode == 'CREDIT_401'
                                ? 0
                                : br.totalHtMru,
                            freightMru: 0,
                            includeTva: false,
                            payMethod: paymentMode == 'CREDIT_401'
                                ? 'À terme (Crédit Fournisseur)'
                                : paymentMode,
                            notes:
                                '${br.id}${invoiceCtrl.text.trim().isNotEmpty ? ' · ${invoiceCtrl.text.trim()}' : ''}',
                            items: draftLines
                                .map((l) => RestoPurchaseLine(
                                      ingredientId: l.articleId,
                                      name: l.articleName,
                                      unit: l.uomLabel,
                                      qty: l.qtyUom * l.conversionFactor,
                                      unitCostMru: l.unitCostBaseHtMru,
                                    ))
                                .toList(),
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          _toast(
                              '✅ ${br.id} validé — Stock, PMP, Lots FEFO & Compte Fournisseur 401 mis à jour (${br.totalHtMru.toStringAsFixed(0)} MRU).');
                        },
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label: const Text('Valider Réception & Mettre à jour Stock'),
                ),
              ],
            );
          },
        );
      },
    );

    supplierCtrl.dispose();
    invoiceCtrl.dispose();
    scanCtrl.dispose();
    scanFocus.dispose();
    qtyFocus.dispose();
    costFocus.dispose();
    lotFocus.dispose();
    qtyCtrl.dispose();
    costCtrl.dispose();
    lotCtrl.dispose();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 2 — ALERTES LOTS & DLC (ROTATION FEFO)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildLotsFefoTab(PosPalette p) {
    final activeLots = _mkt.activeLotsSortedFefo;
    final expiredCount = _mkt.expiredLotsCount;
    final soonCount = _mkt.expiringSoonLotsCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _kpiCard(
                p,
                icon: Icons.dangerous_rounded,
                color: const Color(0xFFDC2626),
                label: 'Lots Expirés (À retirer)',
                value: '$expiredCount',
                sub: 'DLC dépassée — blocage recommandé',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiCard(
                p,
                icon: Icons.warning_amber_rounded,
                color: const Color(0xFFF59E0B),
                label: 'Expirent Sous Peu (DLC)',
                value: '$soonCount',
                sub: 'Dans la fenêtre d’alerte article',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiCard(
                p,
                icon: Icons.verified_rounded,
                color: const Color(0xFF10B981),
                label: 'Lots Actifs en Stock (FEFO)',
                value: '${activeLots.length}',
                sub: 'Triés par date d’expiration la plus proche',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                // Table Header
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(11)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                          flex: 3,
                          child: Text('Article',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                      Expanded(
                          flex: 2,
                          child: Text('N° Lot · Réf BR',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                      Expanded(
                          flex: 2,
                          child: Text('Fournisseur',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                      Expanded(
                          flex: 1,
                          child: Text('Restant',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                      Expanded(
                          flex: 2,
                          child: Text('Date DLC · Statut FEFO',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                    ],
                  ),
                ),
                Expanded(
                  child: activeLots.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun lot actif en stock.',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: activeLots.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: p.border),
                          itemBuilder: (_, idx) {
                            final lot = activeLots[idx];
                            final art = _mkt.articles
                                .where((a) => a.id == lot.articleId)
                                .firstOrNull;
                            final alertDays = art?.expiryAlertDays ?? 15;
                            final isExp = lot.isExpired;
                            final isSoon = lot.isExpiringSoon(alertDays);
                            final statusColor = isExp
                                ? const Color(0xFFDC2626)
                                : (isSoon
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF10B981));
                            final days = lot.daysUntilExpiry;
                            final badgeText = lot.expiryDate == null
                                ? 'Sans DLC'
                                : (isExp
                                    ? 'EXPIRÉ (${days ?? 0}j)'
                                    : 'J-${days ?? 0} · ${_fmtDate(lot.expiryDate!)}');

                            return Container(
                              color: idx.isOdd
                                  ? p.surfaceAlt.withValues(alpha: 0.35)
                                  : Colors.transparent,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          art?.nameFr ?? lot.articleId,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12.5,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        if (art != null)
                                          Text(
                                            '${art.sku} · Coût ${lot.unitCostHtMru.toStringAsFixed(1)} MRU',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: p.textMuted),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      '${lot.lotNumber}${lot.receiptRef.isNotEmpty ? ' · ${lot.receiptRef}' : ''}',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                          color: p.textPrimary),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      lot.supplierName.isEmpty
                                          ? '—'
                                          : lot.supplierName,
                                      style: TextStyle(
                                          fontSize: 12, color: p.textMuted),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 1,
                                    child: Center(
                                      child: Text(
                                        '${_fmtQty(lot.remainingQtyBase)} / ${_fmtQty(lot.initialQtyBase)}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 9, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: statusColor.withValues(
                                              alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border.all(
                                              color: statusColor.withValues(
                                                  alpha: 0.35)),
                                        ),
                                        child: Text(
                                          badgeText,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                            color: statusColor,
                                          ),
                                        ),
                                      ),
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
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 3 — VENTES PAR ARTICLE, MARGES RÉALISÉES & CARTE DE STOCK
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildAnalyticsAndStockCardTab(PosPalette p) {
    final totalRev = _mkt.totalSalesRevenueMru;
    final totalMargin = _mkt.totalSalesMarginMru;
    final marginPct = totalRev > 0 ? (totalMargin / totalRev) * 100.0 : 0.0;
    final topArticles = _mkt.topSellingArticles();
    final byRayon = _mkt.salesByRayon();

    final filteredMovements = _mkt.movements.where((m) {
      if (_stockCardArticleFilter != 'ALL' &&
          m.articleId != _stockCardArticleFilter) {
        return false;
      }
      if (_stockCardTypeFilter != 'ALL' && m.type != _stockCardTypeFilter) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // KPI Strip
        Row(
          children: [
            Expanded(
              child: _kpiCard(
                p,
                icon: Icons.point_of_sale_rounded,
                color: const Color(0xFF10B981),
                label: 'CA Articles Vendus (TTC)',
                value: '${totalRev.toStringAsFixed(0)} MRU',
                sub: '${_mkt.saleRecords.length} ligne(s) vendue(s) en caisse',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiCard(
                p,
                icon: Icons.trending_up_rounded,
                color: const Color(0xFF0EA5E9),
                label: 'Marge Réalisée (PMP)',
                value: '${totalMargin.toStringAsFixed(0)} MRU',
                sub: 'Taux moyen : ${marginPct.toStringAsFixed(1)} %',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _kpiCard(
                p,
                icon: Icons.swap_vert_rounded,
                color: const Color(0xFF8B5CF6),
                label: 'Mouvements Carte de Stock',
                value: '${_mkt.movements.length}',
                sub: 'Entrées BR + Sorties Caisse FEFO',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Two-panel body: Left = Top Ventes + CA par Rayon, Right = Carte de Stock
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // LEFT: Top Ventes & CA par Rayon
              Expanded(
                flex: 5,
                child: Column(
                  children: [
                    // Top Selling Articles
                    Expanded(
                      flex: 6,
                      child: Container(
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: p.surfaceAlt,
                                borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(11)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.emoji_events_rounded,
                                      size: 16, color: Color(0xFFF59E0B)),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Top Ventes & Marges par Article',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12.5,
                                        color: p.textPrimary),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: topArticles.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Aucune vente caisse enregistrée.\nEncaissez un panier dans Caisse Market pour voir le Top Ventes.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            color: p.textMuted, fontSize: 12),
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: topArticles.length,
                                      separatorBuilder: (_, __) =>
                                          Divider(height: 1, color: p.border),
                                      itemBuilder: (_, i) {
                                        final t = topArticles[i];
                                        final pct = t.revenueMru > 0
                                            ? (t.marginMru / t.revenueMru) * 100
                                            : 0.0;
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 8),
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 24,
                                                height: 24,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF10B981)
                                                      .withValues(alpha: 0.14),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  '${i + 1}',
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w900,
                                                    fontSize: 11,
                                                    color: Color(0xFF059669),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      t.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        fontSize: 12,
                                                        color: p.textPrimary,
                                                      ),
                                                    ),
                                                    Text(
                                                      '${t.sku} · Qté : ${_fmtQty(t.qtyBase)} · Coût PMP : ${t.costMru.toStringAsFixed(0)} MRU',
                                                      style: TextStyle(
                                                          fontSize: 10.5,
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
                                                    '${t.revenueMru.toStringAsFixed(0)} MRU',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      fontSize: 12.5,
                                                      color: p.textPrimary,
                                                    ),
                                                  ),
                                                  Text(
                                                    'Marge +${t.marginMru.toStringAsFixed(0)} (${pct.toStringAsFixed(0)}%)',
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: t.marginMru >= 0
                                                          ? const Color(
                                                              0xFF10B981)
                                                          : p.danger,
                                                    ),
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
                    ),
                    const SizedBox(height: 10),
                    // CA par Rayon
                    Expanded(
                      flex: 4,
                      child: Container(
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: p.surfaceAlt,
                                borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(11)),
                              ),
                              child: Text(
                                'CA & Marge par Rayon',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12.5,
                                    color: p.textPrimary),
                              ),
                            ),
                            Expanded(
                              child: byRayon.isEmpty
                                  ? Center(
                                      child: Text(
                                        'En attente de ventes...',
                                        style: TextStyle(
                                            color: p.textMuted, fontSize: 12),
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: byRayon.length,
                                      separatorBuilder: (_, __) =>
                                          Divider(height: 1, color: p.border),
                                      itemBuilder: (_, i) {
                                        final r = byRayon[i];
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 7),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  r.rayonName,
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 12,
                                                      color: p.textPrimary),
                                                ),
                                              ),
                                              Text(
                                                '${r.revenueMru.toStringAsFixed(0)} MRU',
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w900,
                                                    fontSize: 12,
                                                    color: p.textPrimary),
                                              ),
                                              const SizedBox(width: 10),
                                              Text(
                                                '+${r.marginMru.toStringAsFixed(0)}',
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 11.5,
                                                    color: Color(0xFF10B981)),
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
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // RIGHT: Carte de Stock (Journal des Mouvements)
              Expanded(
                flex: 7,
                child: Container(
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(11)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.history_rounded,
                                size: 17, color: Color(0xFF0EA5E9)),
                            const SizedBox(width: 6),
                            Text(
                              'Carte de Stock (${filteredMovements.length})',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12.5,
                                  color: p.textPrimary),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _stockCardArticleFilter,
                                  isDense: true,
                                  isExpanded: true,
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textPrimary),
                                  items: [
                                    const DropdownMenuItem(
                                        value: 'ALL',
                                        child: Text('Tous les articles')),
                                    ..._mkt.articles.map((a) => DropdownMenuItem(
                                          value: a.id,
                                          child: Text(
                                            '${a.sku} · ${a.nameFr}',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        )),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(
                                          () => _stockCardArticleFilter = v);
                                    }
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _stockCardTypeFilter,
                                isDense: true,
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textPrimary),
                                items: const [
                                  DropdownMenuItem(
                                      value: 'ALL', child: Text('Tous types')),
                                  DropdownMenuItem(
                                      value: 'RECEPTION',
                                      child: Text('Réceptions (+)')),
                                  DropdownMenuItem(
                                      value: 'SALE', child: Text('Ventes (-)')),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _stockCardTypeFilter = v);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: filteredMovements.isEmpty
                            ? Center(
                                child: Text(
                                  'Aucun mouvement sur cette sélection.',
                                  style: TextStyle(
                                      color: p.textMuted, fontSize: 12),
                                ),
                              )
                            : ListView.separated(
                                itemCount: filteredMovements.length,
                                separatorBuilder: (_, __) =>
                                    Divider(height: 1, color: p.border),
                                itemBuilder: (_, i) {
                                  final mv = filteredMovements[i];
                                  final isIn = mv.qtyDeltaBase >= 0;
                                  final c = isIn
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFEF4444);
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 78,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 3),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: c.withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            mv.type == 'RECEPTION'
                                                ? 'ENTRÉE'
                                                : (mv.type == 'SALE'
                                                    ? 'VENTE'
                                                    : mv.type),
                                            style: TextStyle(
                                              color: c,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                mv.articleName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 12,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                              Text(
                                                '${_fmtDateTime(mv.createdAt)} · ${mv.refDoc}${mv.lotNumber.isNotEmpty ? ' · ${mv.lotNumber}' : ''} · ${mv.note}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontSize: 10.5,
                                                    color: p.textMuted),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              '${isIn ? '+' : ''}${_fmtQty(mv.qtyDeltaBase)}',
                                              style: TextStyle(
                                                color: c,
                                                fontWeight: FontWeight.w900,
                                                fontSize: 13,
                                              ),
                                            ),
                                            Text(
                                              'Stock : ${_fmtQty(mv.stockAfterBase)} · PMP ${mv.unitCostMru.toStringAsFixed(1)}',
                                              style: TextStyle(
                                                  fontSize: 10.5,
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
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kpiCard(
    PosPalette p, {
    required IconData icon,
    required Color color,
    required String label,
    required String value,
    required String sub,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.textMuted),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: p.textPrimary),
                ),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: p.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 4 — M3 : ÉTIQUETTES GONDOLES / CODE-BARRES & EXPORT PLU BALANCES
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildLabelsAndScalesTab(PosPalette p) {
    final noEanCount = _mkt.articles
        .where((a) => !a.isWeighed && a.primaryBarcode.trim().isEmpty)
        .length;
    final artIdSet = <String>{for (final a in _mkt.articles) a.id};
    final priceChangedIds = _mkt.pendingPriceLabelArticleIds
        .where(artIdSet.contains)
        .toSet();
    final withPacksCount =
        _mkt.articles.where((a) => a.packagings.isNotEmpty).length;
    final qLbl = _labelSearchQuery.trim().toLowerCase();

    final filteredArticles = _mkt.articles.where((a) {
      if (_labelModeFilter == 'SELECTED' && (_labelCopies[a.id] ?? 0) <= 0) {
        return false;
      }
      if (_labelRayonFilter != 'ALL' &&
          a.rayonId != _labelRayonFilter &&
          a.familleId != _labelRayonFilter) {
        return false;
      }
      if (_labelModeFilter == 'NO_EAN' &&
          (a.isWeighed || a.primaryBarcode.trim().isNotEmpty)) {
        return false;
      }
      if (_labelModeFilter == 'PRICE_CHANGED' &&
          !priceChangedIds.contains(a.id)) {
        return false;
      }
      if (_labelModeFilter == 'WITH_PACKS' && a.packagings.isEmpty) {
        return false;
      }
      if (qLbl.isNotEmpty) {
        final match = a.nameFr.toLowerCase().contains(qLbl) ||
            a.nameAr.toLowerCase().contains(qLbl) ||
            a.sku.toLowerCase().contains(qLbl) ||
            a.primaryBarcode.toLowerCase().contains(qLbl) ||
            a.pluCode.toLowerCase().contains(qLbl) ||
            a.packagings.any((pk) => pk.barcode.toLowerCase().contains(qLbl));
        if (!match) return false;
      }
      return true;
    }).toList();

    final selectedEntries =
        <({MarketArticle article, int copies, double? promoPriceMru})>[];
    for (final a in _mkt.articles) {
      final qty = _labelCopies[a.id] ?? 0;
      if (qty > 0) {
        double? promoPrice;
        if (_labelFormat == 'A4_PROMO') {
          final hit = _mkt.bestPromoForLine(
            article: a,
            qty: 1,
            unitPriceMru: a.retailPriceMru,
          );
          if (hit != null && hit.discountMru > 0.01) {
            promoPrice =
                (a.retailPriceMru - hit.discountMru).clamp(0.0, a.retailPriceMru);
          } else {
            promoPrice =
                (a.retailPriceMru * (1 - _labelPromoDiscountPct / 100.0))
                    .roundToDouble();
          }
        }
        selectedEntries.add(
          (article: a, copies: qty, promoPriceMru: promoPrice),
        );
      }
    }
    final totalLabelsCount =
        selectedEntries.fold<int>(0, (s, e) => s + e.copies);

    final weighedArticles = _mkt.articles
        .where((a) => a.isWeighed || a.pluCode.trim().isNotEmpty)
        .toList();

    final storeName = widget.store.tenantName.trim().isNotEmpty
        ? widget.store.tenantName.trim()
        : 'Full·Tek Market';

    void printOrDownloadLabels({required bool downloadOnly}) {
      if (selectedEntries.isEmpty) {
        _toast('Cochez au moins un article pour générer les étiquettes.',
            isError: true);
        return;
      }
      final html = MarketLabelScaleService.buildShelfLabelsHtml(
        items: selectedEntries,
        format: _labelFormat,
        storeName: storeName,
        rayonResolver: (a) =>
            _mkt.nodeById(a.familleId)?.nameFr ??
            _mkt.nodeById(a.rayonId)?.nameFr ??
            '',
        expiryResolver: (a) => _mkt.nextExpiryForArticle(a.id),
        promoEndDateResolver: (a) {
          final hit = _mkt.bestPromoForLine(
            article: a,
            qty: 1,
            unitPriceMru: a.retailPriceMru,
          );
          final end = hit?.promo.endDate;
          return end != null ? _fmtDate(end) : null;
        },
        showPrice: _labelShowPrice,
        showDlc: _labelShowDlc,
        includePackagings: _labelIncludePacks,
      );
      final title = switch (_labelFormat) {
        'THERMAL_40X30' => 'Autocollants Thermiques 40×30 — $storeName',
        'THERMAL_50X30' => 'Autocollants Thermiques 50×30 — $storeName',
        'THERMAL_58X40' => 'Étiquettes Thermiques 58×40 — $storeName',
        'THERMAL_60X40' => 'Étiquettes Thermiques 60×40 — $storeName',
        'A4_STICKERS_40' => 'Planche A4 Autocollants Code-Barres (×40) — $storeName',
        'A4_PROMO' => 'Étiquettes Promo A4 Prix Barré — $storeName',
        _ => 'Planche Étiquettes Gondoles A4 (70×37mm) — $storeName',
      };
      if (downloadOnly) {
        final ok = downloadTextFile(
          'etiquettes_${_labelFormat.toLowerCase()}.html',
          '<!DOCTYPE html><html><head><meta charset="utf-8"><title>$title</title></head><body>$html</body></html>',
          mimeType: 'text/html;charset=utf-8',
        );
        if (ok) {
          _mkt.clearPendingPriceLabels(
              selectedEntries.map((e) => e.article.id));
        }
        _toast(ok
            ? '✅ Fichier HTML téléchargé ($totalLabelsCount étiquettes).'
            : 'Téléchargement HTML non supporté sur cette plateforme.',
            isError: !ok);
      } else {
        final ok = printReportA4Html(title, html);
        if (ok) {
          _mkt.clearPendingPriceLabels(
              selectedEntries.map((e) => e.article.id));
        }
        _toast(ok
            ? '🖨️ Fenêtre d’impression ouverte ($totalLabelsCount étiquettes).'
            : 'Impression navigateur non disponible.',
            isError: !ok);
      }
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // LEFT: Étiquettes Gondoles & Code-Barres EAN-13
        Expanded(
          flex: 6,
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Toolbar
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(11)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.local_offer_rounded,
                              size: 18, color: Color(0xFF10B981)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Étiquettes Prix & Codes-Barres Internes ($totalLabelsCount sélect.)',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  color: p.textPrimary),
                            ),
                          ),
                          if (noEanCount > 0)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFF59E0B),
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () {
                                  final n = _mkt
                                      .generateMissingInternalBarcodes();
                                  _toast(n > 0
                                      ? '✅ $n code(s)-barres EAN-13 interne (29…) généré(s) et synchronisé(s) !'
                                      : 'Tous les articles ont déjà un code-barres.');
                                },
                                icon: const Icon(Icons.bolt_rounded, size: 15),
                                label: Text(
                                    'Générer EAN-13 (29…) [$noEanCount]',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800)),
                              ),
                            ),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                for (final a in filteredArticles.take(200)) {
                                  _labelCopies[a.id] =
                                      (_labelCopies[a.id] ?? 0) > 0
                                          ? _labelCopies[a.id]!
                                          : _labelDefaultCopies;
                                }
                              });
                            },
                            child: const Text('Tout cocher'),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => _labelCopies.clear()),
                            child: const Text('Vider'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // Barre de Scan Code-Barres / Recherche Article unique + Exemplaires rapides
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 36,
                              child: TextField(
                                controller: _labelSearchCtrl,
                                style: const TextStyle(fontSize: 12),
                                decoration: InputDecoration(
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                  prefixIcon: const Icon(
                                      Icons.qr_code_scanner_rounded,
                                      size: 17),
                                  hintText:
                                      'Scanner code-barres EAN-13 ou chercher 1 article (Nom / SKU)...',
                                  suffixIcon: _labelSearchQuery.isNotEmpty
                                      ? IconButton(
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(Icons.clear_rounded,
                                              size: 16),
                                          onPressed: () {
                                            _labelSearchCtrl.clear();
                                            setState(
                                                () => _labelSearchQuery = '');
                                          },
                                        )
                                      : null,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onChanged: (v) =>
                                    setState(() => _labelSearchQuery = v),
                                onSubmitted: (v) {
                                  final code = v.trim();
                                  if (code.isEmpty) return;
                                  final hit = _mkt.findByBarcode(code);
                                  final target = hit?.article ??
                                      (filteredArticles.length == 1
                                          ? filteredArticles.first
                                          : null);
                                  if (target != null) {
                                    setState(() {
                                      _labelCopies[target.id] =
                                          _labelDefaultCopies;
                                    });
                                    _toast(
                                        '✅ ${target.nameFr} sélectionné (×$_labelDefaultCopies étiquette(s))');
                                  }
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Tooltip(
                            message:
                                'Nombre d\'exemplaires appliqué automatiquement au scan / clic',
                            child: DropdownButtonHideUnderline(
                              child: Container(
                                height: 36,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: p.border),
                                ),
                                child: DropdownButton<int>(
                                  value: _labelDefaultCopies,
                                  isDense: true,
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 1, child: Text('Qté scan : ×1')),
                                    DropdownMenuItem(
                                        value: 5, child: Text('Qté scan : ×5')),
                                    DropdownMenuItem(
                                        value: 10,
                                        child: Text('Qté scan : ×10')),
                                    DropdownMenuItem(
                                        value: 20,
                                        child: Text('Qté scan : ×20')),
                                    DropdownMenuItem(
                                        value: 30,
                                        child: Text('Qté scan : ×30')),
                                    DropdownMenuItem(
                                        value: 50,
                                        child: Text('Qté scan : ×50')),
                                    DropdownMenuItem(
                                        value: 100,
                                        child: Text('Qté scan : ×100')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _labelDefaultCopies = v);
                                    }
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // Smart Filters: Tous | Sélectionnés | Sans EAN | Prix Modifiés | Avec Cartons
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text('Tous (${_mkt.articles.length})',
                                style: const TextStyle(fontSize: 11)),
                            selected: _labelModeFilter == 'ALL',
                            onSelected: (_) =>
                                setState(() => _labelModeFilter = 'ALL'),
                          ),
                          if (_labelCopies.isNotEmpty)
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                  '✅ Sélectionnés (${_labelCopies.length})',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800)),
                              selected: _labelModeFilter == 'SELECTED',
                              onSelected: (_) =>
                                  setState(() => _labelModeFilter = 'SELECTED'),
                            ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text('⚠️ Sans EAN ($noEanCount)',
                                style: const TextStyle(fontSize: 11)),
                            selected: _labelModeFilter == 'NO_EAN',
                            onSelected: (_) =>
                                setState(() => _labelModeFilter = 'NO_EAN'),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                                '🔄 Prix Modifiés (${priceChangedIds.length})',
                                style: const TextStyle(fontSize: 11)),
                            selected: _labelModeFilter == 'PRICE_CHANGED',
                            onSelected: (_) => setState(
                                () => _labelModeFilter = 'PRICE_CHANGED'),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text('📦 Avec Cartons ($withPacksCount)',
                                style: const TextStyle(fontSize: 11)),
                            selected: _labelModeFilter == 'WITH_PACKS',
                            onSelected: (_) =>
                                setState(() => _labelModeFilter = 'WITH_PACKS'),
                          ),
                          SizedBox(
                            width: 165,
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _labelRayonFilter,
                                isDense: true,
                                isExpanded: true,
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textPrimary),
                                items: [
                                  const DropdownMenuItem(
                                      value: 'ALL',
                                      child: Text('Toutes Familles / Rayons')),
                                  ..._mkt.taxonomy
                                      .where((t) => t.level == 2)
                                      .map((f) => DropdownMenuItem(
                                        value: f.id,
                                        child: Text('📁 ${f.nameFr}',
                                            overflow: TextOverflow.ellipsis),
                                      )),
                                  ..._mkt.rayons.map((r) => DropdownMenuItem(
                                        value: r.id,
                                        child: Text('🏷️ ${r.nameFr}',
                                            overflow: TextOverflow.ellipsis),
                                      )),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _labelRayonFilter = v);
                                  }
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // Format selector (7 formats from PDF)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('Gondole A4 (70×37)',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelFormat == 'A4_GONDOLA',
                            onSelected: (_) =>
                                setState(() => _labelFormat = 'A4_GONDOLA'),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('🔥 Promo A4 (Prix Barré)',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelFormat == 'A4_PROMO',
                            onSelected: (_) =>
                                setState(() => _labelFormat = 'A4_PROMO'),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('Autocollants A4 (×40)',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelFormat == 'A4_STICKERS_40',
                            onSelected: (_) =>
                                setState(() => _labelFormat = 'A4_STICKERS_40'),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('Therm. 40×30',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelFormat == 'THERMAL_40X30',
                            onSelected: (_) =>
                                setState(() => _labelFormat = 'THERMAL_40X30'),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('Therm. 50×30',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelFormat == 'THERMAL_50X30',
                            onSelected: (_) =>
                                setState(() => _labelFormat = 'THERMAL_50X30'),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('Therm. 58×40',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelFormat == 'THERMAL_58X40',
                            onSelected: (_) =>
                                setState(() => _labelFormat = 'THERMAL_58X40'),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('Therm. 60×40',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelFormat == 'THERMAL_60X40',
                            onSelected: (_) =>
                                setState(() => _labelFormat = 'THERMAL_60X40'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // Options toggles
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilterChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('Prix MRU',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelShowPrice,
                            onSelected: (v) =>
                                setState(() => _labelShowPrice = v),
                          ),
                          FilterChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('DLC / Lot FEFO',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelShowDlc,
                            onSelected: (v) =>
                                setState(() => _labelShowDlc = v),
                          ),
                          FilterChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('📦 +Étiquettes Cartons',
                                style: TextStyle(fontSize: 11)),
                            selected: _labelIncludePacks,
                            onSelected: (v) =>
                                setState(() => _labelIncludePacks = v),
                          ),
                          if (_labelFormat == 'A4_PROMO')
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Remise par défaut :',
                                    style: TextStyle(
                                        fontSize: 11, color: p.textMuted)),
                                const SizedBox(width: 4),
                                DropdownButton<double>(
                                  value: _labelPromoDiscountPct,
                                  isDense: true,
                                  items: const [
                                    DropdownMenuItem(
                                        value: 5.0, child: Text('-5%')),
                                    DropdownMenuItem(
                                        value: 10.0, child: Text('-10%')),
                                    DropdownMenuItem(
                                        value: 15.0, child: Text('-15%')),
                                    DropdownMenuItem(
                                        value: 20.0, child: Text('-20%')),
                                    DropdownMenuItem(
                                        value: 30.0, child: Text('-30%')),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(
                                          () => _labelPromoDiscountPct = v);
                                    }
                                  },
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                // Article Checklist (capped to 200 displayed rows for instant 15k-150k performance)
                Expanded(
                  child: ListView.separated(
                    itemCount: filteredArticles.length > 200
                        ? 200
                        : filteredArticles.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: p.border),
                    itemBuilder: (_, idx) {
                      final a = filteredArticles[idx];
                      final copies = _labelCopies[a.id] ?? 0;
                      final selected = copies > 0;
                      final ean = MarketLabelScaleService.normalizeToEan13(
                        a.primaryBarcode.trim().isNotEmpty
                            ? a.primaryBarcode.trim()
                            : a.sku,
                      );
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        child: Row(
                          children: [
                            Checkbox(
                              value: selected,
                              activeColor: const Color(0xFF10B981),
                              onChanged: (v) {
                                setState(() {
                                  if (v == true) {
                                    _labelCopies[a.id] = _labelDefaultCopies;
                                  } else {
                                    _labelCopies.remove(a.id);
                                  }
                                });
                              },
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    a.nameFr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                        color: p.textPrimary),
                                  ),
                                  Text(
                                    '${a.sku} · EAN-13 : $ean · ${a.retailPriceMru.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                        fontSize: 11, color: p.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            if (selected)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final preset in const [10, 20, 50])
                                    Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(6),
                                        onTap: () => setState(
                                            () => _labelCopies[a.id] = preset),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: copies == preset
                                                ? const Color(0xFF10B981)
                                                : p.surfaceAlt,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(color: p.border),
                                          ),
                                          child: Text(
                                            '×$preset',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: copies == preset
                                                  ? Colors.white
                                                  : p.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                        Icons.remove_circle_outline,
                                        size: 18),
                                    onPressed: () {
                                      setState(() {
                                        if (copies <= 1) {
                                          _labelCopies.remove(a.id);
                                        } else {
                                          _labelCopies[a.id] = copies - 1;
                                        }
                                      });
                                    },
                                  ),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () async {
                                      final ctrl = TextEditingController(
                                          text: '$copies');
                                      final val = await showDialog<int>(
                                        context: context,
                                        builder: (dCtx) => AlertDialog(
                                          title: Text(
                                              'Nombre d\'étiquettes — ${a.nameFr}',
                                              style: const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w800)),
                                          content: TextField(
                                            controller: ctrl,
                                            autofocus: true,
                                            keyboardType: TextInputType.number,
                                            decoration: const InputDecoration(
                                              labelText:
                                                  'Exemplaires à imprimer (ex: 50)',
                                              border: OutlineInputBorder(),
                                            ),
                                            onSubmitted: (s) =>
                                                Navigator.of(dCtx).pop(
                                                    int.tryParse(s.trim())),
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.of(dCtx).pop(),
                                              child: const Text('Annuler'),
                                            ),
                                            FilledButton(
                                              onPressed: () =>
                                                  Navigator.of(dCtx).pop(
                                                      int.tryParse(
                                                          ctrl.text.trim())),
                                              child: const Text('Valider'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (val != null) {
                                        setState(() {
                                          if (val <= 0) {
                                            _labelCopies.remove(a.id);
                                          } else {
                                            _labelCopies[a.id] =
                                                val.clamp(1, 5000);
                                          }
                                        });
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: p.surfaceAlt,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                            color: const Color(0xFF10B981)),
                                      ),
                                      child: Text(
                                        '$copies',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            color: p.textPrimary),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.add_circle_outline,
                                        size: 18),
                                    onPressed: () => setState(
                                        () => _labelCopies[a.id] = copies + 1),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                // Bottom Print / Download Bar
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(11)),
                    border: Border(top: BorderSide(color: p.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Code-barres vectoriels EAN-13 ISO/IEC 15420 scannables.',
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () =>
                            printOrDownloadLabels(downloadOnly: true),
                        icon: const Icon(Icons.download_rounded, size: 17),
                        label: const Text('HTML'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () =>
                            printOrDownloadLabels(downloadOnly: false),
                        icon: const Icon(Icons.print_rounded, size: 17),
                        label: Text('Imprimer ($totalLabelsCount)'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // RIGHT: Export PLU Balances (Dibal · Rongta · Aclas)
        Expanded(
          flex: 5,
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(11)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.scale_rounded,
                              size: 18, color: Color(0xFF0EA5E9)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Export PLU Balances (${weighedArticles.length} articles)',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  color: p.textPrimary),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ChoiceChip(
                            label: const Text('Dibal (D-900/M-500)'),
                            selected: _scaleBrand == 'DIBAL',
                            onSelected: (_) =>
                                setState(() => _scaleBrand = 'DIBAL'),
                          ),
                          ChoiceChip(
                            label: const Text('Rongta (RLS1000/1100)'),
                            selected: _scaleBrand == 'RONGTA',
                            onSelected: (_) =>
                                setState(() => _scaleBrand = 'RONGTA'),
                          ),
                          ChoiceChip(
                            label: const Text('Aclas (LS2/LS2X)'),
                            selected: _scaleBrand == 'ACLAS',
                            onSelected: (_) =>
                                setState(() => _scaleBrand = 'ACLAS'),
                          ),
                          ChoiceChip(
                            label: const Text('Suprema (Divon)'),
                            selected: _scaleBrand == 'SUPREMA',
                            onSelected: (_) =>
                                setState(() => _scaleBrand = 'SUPREMA'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _openScaleBarcodeSettingsDialog(p),
                            icon: const Icon(Icons.qr_code_scanner_rounded,
                                size: 15),
                            label: Text(
                              'Param. CAB (${_mkt.scaleBarcodePrefix} · PLU ${_mkt.scaleBarcodePluDigits} · ${_mkt.scaleBarcodeContainsWeight ? 'Poids' : 'Montant'})',
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Préfixe EAN :',
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textMuted)),
                              const SizedBox(width: 4),
                              DropdownButton<int>(
                                value: _scalePrefix,
                                isDense: true,
                                items: [20, 21, 22, 23, 24, 25, 26, 27, 28, 29]
                                    .map((px) => DropdownMenuItem(
                                          value: px,
                                          child: Text('$px'),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _scalePrefix = v);
                                  }
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: weighedArticles.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(
                              'Aucun article pesé (ou avec code PLU).\nDéfinissez un article en type « Pesé (Balance) » dans Rayons & Articles.',
                              textAlign: TextAlign.center,
                              style:
                                  TextStyle(color: p.textMuted, fontSize: 12),
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: weighedArticles.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: p.border),
                          itemBuilder: (_, idx) {
                            final a = weighedArticles[idx];
                            final pluDisplay =
                                MarketLabelScaleService.formatPluNumber(
                              a.pluCode,
                              fallbackIndex: idx + 1,
                            );
                            final sampleBarcode = MarketLabelScaleService
                                .generateSampleScaleBarcode(
                              pluCode: pluDisplay,
                              weightKg: 1.250,
                              prefix: _scalePrefix,
                            );
                            return ListTile(
                              dense: true,
                              leading: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0EA5E9)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  'PLU $pluDisplay',
                                  style: const TextStyle(
                                    color: Color(0xFF0284C7),
                                    fontWeight: FontWeight.w900,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              title: Text(
                                '${a.nameFr} — ${a.retailPriceMru.toStringAsFixed(0)} MRU/${a.baseUnit}',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                    color: p.textPrimary),
                              ),
                              subtitle: Text(
                                'Test étiquette 1.250 kg : $sampleBarcode',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    color: p.textMuted),
                              ),
                              trailing: IconButton(
                                tooltip:
                                    'Copier code-barres test (à scanner en caisse)',
                                icon: const Icon(Icons.copy_rounded, size: 17),
                                onPressed: () {
                                  Clipboard.setData(
                                      ClipboardData(text: sampleBarcode));
                                  _toast(
                                      '📋 Code balance $sampleBarcode copié (testable en Caisse Market).');
                                },
                              ),
                            );
                          },
                        ),
                ),
                // Direct Network Scales (Dibal TCP 3000/3001 & DWS HTTP)
                NetworkScalesPanel(
                  store: widget.store,
                  weighedArticles: weighedArticles,
                  defaultBrand: _scaleBrand,
                  defaultEanPrefix: '$_scalePrefix',
                ),
                // Bottom Export Bar
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(11)),
                    border: Border(top: BorderSide(color: p.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Prêt pour Dibal DFS, Rongta RLS1000 & Aclas LS2.',
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final csv = MarketLabelScaleService.exportScalePluCsv(
                            articles: _mkt.articles,
                            scaleBrand: _scaleBrand,
                            barcodePrefix: _scalePrefix,
                          );
                          Clipboard.setData(ClipboardData(text: csv));
                          _toast('📋 CSV $_scaleBrand copié dans le presse-papiers.');
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Copier CSV'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0EA5E9),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () {
                          final csv = MarketLabelScaleService.exportScalePluCsv(
                            articles: _mkt.articles,
                            scaleBrand: _scaleBrand,
                            barcodePrefix: _scalePrefix,
                          );
                          final filename =
                              'fulltek_plu_${_scaleBrand.toLowerCase()}.csv';
                          final ok = downloadTextFile(filename, csv);
                          _toast(
                            ok
                                ? '✅ Fichier $filename téléchargé (${weighedArticles.length} PLU).'
                                : 'Téléchargement CSV non supporté sur cette plateforme.',
                            isError: !ok,
                          );
                        },
                        icon: const Icon(Icons.download_rounded, size: 17),
                        label: Text('Exporter $_scaleBrand'),
                      ),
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

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 5 — M4 : PROMOTIONS SUPERMARCHÉ (2+1 / -X% / PRIX CHOC) & INVENTAIRE
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildPromosAndInventoryTab(PosPalette p) {
    final activePromosCount =
        _mkt.promotions.where((pr) => pr.isActiveNow()).length;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // LEFT: Promotions Supermarché
        Expanded(
          flex: 5,
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(11)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.campaign_rounded,
                          size: 18, color: Color(0xFF10B981)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Promotions Auto Caisse ($activePromosCount actives)',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  color: p.textPrimary),
                            ),
                            Text(
                              '2+1 offert · -X% Article ou Rayon · Prix Choc',
                              style:
                                  TextStyle(fontSize: 11, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEC4899),
                          side: const BorderSide(color: Color(0xFFEC4899)),
                        ),
                        onPressed: () => openSocialPromoStudioDialog(
                          context,
                          store: widget.store,
                        ),
                        icon: const Icon(Icons.share_rounded, size: 16),
                        label: const Text('📲 Réseaux Sociaux'),
                      ),
                      const SizedBox(width: 6),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _openNewPromotionDialog(),
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text('Nouvelle Promo'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _mkt.promotions.isEmpty
                      ? Center(
                          child: Text(
                            'Aucune promotion configurée.\nCréez une offre 2+1 ou une remise par rayon.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted, fontSize: 12),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _mkt.promotions.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: p.border),
                          itemBuilder: (_, idx) {
                            final pr = _mkt.promotions[idx];
                            final targetName = pr.targetScope == 'RAYON'
                                ? 'Rayon : ${_mkt.nodeById(pr.targetId)?.nameFr ?? pr.targetId}'
                                : 'Article : ${_mkt.articles.where((a) => a.id == pr.targetId).firstOrNull?.nameFr ?? pr.targetId}';
                            final isLive = pr.isActiveNow();
                            final periodLabel = () {
                              if (pr.startDate != null && pr.endDate != null) {
                                final s = _fmtDate(pr.startDate!);
                                final e = _fmtDate(pr.endDate!);
                                return s == e ? ' · Le $s' : ' · Du $s au $e';
                              }
                              if (pr.startDate != null) {
                                return ' · Dès le ${_fmtDate(pr.startDate!)}';
                              }
                              if (pr.endDate != null) {
                                return ' · Jusqu’au ${_fmtDate(pr.endDate!)}';
                              }
                              return '';
                            }();
                            return ListTile(
                              dense: true,
                              leading: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 5),
                                decoration: BoxDecoration(
                                  color: (isLive
                                          ? const Color(0xFF10B981)
                                          : Colors.blueGrey)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  pr.shortRuleBadge,
                                  style: TextStyle(
                                    color: isLive
                                        ? const Color(0xFF059669)
                                        : Colors.blueGrey,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ),
                              title: Text(
                                pr.name,
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                    color: p.textPrimary),
                              ),
                              subtitle: Text(
                                '$targetName · ${pr.includePackagings ? '📦 +Cartons/Packs' : 'Unité seule'}$periodLabel',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11, color: p.textMuted),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Modifier cette promotion',
                                    icon: Icon(Icons.edit_outlined,
                                        size: 18, color: p.accent),
                                    onPressed: () =>
                                        _openNewPromotionDialog(existing: pr),
                                  ),
                                  Switch(
                                    value: pr.active,
                                    activeThumbColor: const Color(0xFF10B981),
                                    onChanged: (_) =>
                                        _mkt.togglePromotion(pr.id),
                                  ),
                                  IconButton(
                                    tooltip: 'Supprimer',
                                    icon: Icon(Icons.delete_outline_rounded,
                                        size: 18, color: p.danger),
                                    onPressed: () {
                                      _mkt.deletePromotion(pr.id);
                                      _toast('🗑️ Promotion supprimée.');
                                    },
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
        ),
        const SizedBox(width: 12),
        // RIGHT: Inventaire Tournant au Scan & Démarque (Casse / Périmé / Vol)
        Expanded(
          flex: 6,
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(11)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.fact_check_rounded,
                          size: 18, color: Color(0xFF0EA5E9)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Inventaire au Scan & Démarque (${_mkt.inventorySessions.length})',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  color: p.textPrimary),
                            ),
                            Text(
                              'Démarque totale cumulée : ${_mkt.totalShrinkageValueMru.toStringAsFixed(0)} MRU (PMP) · Dépôt CASSE ET AVARIES : ${_mkt.casseAvariesSessions.length} bon(s) · ${_mkt.casseAvariesTotalValueMru.toStringAsFixed(0)} MRU',
                              style:
                                  TextStyle(fontSize: 11, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFBE123C),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _openBackOfficeLossVoucherDialog,
                        icon: const Icon(Icons.report_problem_rounded, size: 17),
                        label: const Text('+ Bon de Passage en Perte'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _openForcedStockAdjustmentDialog,
                        icon: const Icon(Icons.tune_rounded, size: 17),
                        label: const Text('+ Bon de Réajustement (Forçage)'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0EA5E9),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _openNewInventoryDialog,
                        icon: const Icon(Icons.qr_code_scanner_rounded,
                            size: 17),
                        label: const Text('Nouvel Inventaire / Casse'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _mkt.inventorySessions.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun inventaire ou déclaration de démarque enregistré.\nCliquez sur « Nouvel Inventaire / Casse » pour compter au scan.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted, fontSize: 12),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(10),
                          itemCount: _mkt.inventorySessions.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final inv = _mkt.inventorySessions[idx];
                            final varVal = inv.totalVarianceValueMru;
                            final isNeg = varVal < -0.01;
                            return Container(
                              decoration: BoxDecoration(
                                color: p.surfaceAlt.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: p.border),
                              ),
                              child: ExpansionTile(
                                tilePadding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 2),
                                leading: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0EA5E9)
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    inv.id,
                                    style: const TextStyle(
                                      color: Color(0xFF0284C7),
                                      fontWeight: FontWeight.w900,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        inv.note.isNotEmpty
                                            ? inv.note
                                            : 'Inventaire Tournant (${inv.lines.length} art.)',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12.5,
                                            color: p.textPrimary),
                                      ),
                                    ),
                                    Text(
                                      '${varVal >= 0 ? '+' : ''}${varVal.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13,
                                        color: isNeg
                                            ? const Color(0xFFDC2626)
                                            : const Color(0xFF10B981),
                                      ),
                                    ),
                                    if (inv.isLossVoucher || isNeg) ...[
                                      const SizedBox(width: 6),
                                      IconButton(
                                        tooltip:
                                            'Imprimer Bon de Passage en Perte A4',
                                        icon: const Icon(Icons.print_rounded,
                                            size: 18,
                                            color: Color(0xFFBE123C)),
                                        onPressed: () {
                                          printReportA4Html(
                                            'Bon de Passage en Perte ${inv.id}',
                                            _mkt.formatLossVoucherA4Html(
                                              inv,
                                              storeName:
                                                  widget.store.tenantName,
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                                subtitle: Text(
                                  '${_fmtDateTime(inv.countedAt)} · ${inv.lines.length} ligne(s) · Par ${inv.staffName}'
                                  '${inv.destDepot.isNotEmpty ? ' · Dépôt ${inv.sourceDepot} → ${inv.destDepot}' : ''}',
                                  style: TextStyle(
                                      fontSize: 11, color: p.textMuted),
                                ),
                                children: [
                                  Divider(height: 1, color: p.border),
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Column(
                                      children: inv.lines.map((l) {
                                        final v = l.varianceQty;
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 3),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                flex: 3,
                                                child: Text(
                                                  '${l.sku} · ${l.articleName}',
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 12,
                                                      color: p.textPrimary),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 2,
                                                child: Text(
                                                  'Théo ${_fmtQty(l.expectedQtyBase)} → Réel ${_fmtQty(l.countedQtyBase)}',
                                                  style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: p.textMuted),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 1,
                                                child: Text(
                                                  l.reason,
                                                  style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: p.textMuted),
                                                ),
                                              ),
                                              SizedBox(
                                                width: 95,
                                                child: Text(
                                                  '${v >= 0 ? '+' : ''}${_fmtQty(v)} (${l.varianceValueMru.toStringAsFixed(0)} MRU)',
                                                  textAlign: TextAlign.right,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w900,
                                                    color: v < 0
                                                        ? const Color(
                                                            0xFFDC2626)
                                                        : const Color(
                                                            0xFF10B981),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      }).toList(),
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
          ),
        ),
      ],
    );
  }

  Future<void> _openNewPromotionDialog({MarketPromotion? existing}) async {
    if (_mkt.articles.isEmpty && existing == null) return;
    final p = FullTekThemes.paletteOf(context);
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    String type = existing?.type ?? 'BUY_X_GET_Y';
    String scope = existing?.targetScope ?? 'ARTICLE';
    String targetId = existing?.targetId ?? (_mkt.articles.firstOrNull?.id ?? '');
    if (scope == 'RAYON' && !_mkt.rayons.any((r) => r.id == targetId)) {
      targetId = _mkt.rayons.firstOrNull?.id ?? '';
    } else if (scope == 'ARTICLE' &&
        !_mkt.articles.any((a) => a.id == targetId)) {
      targetId = _mkt.articles.firstOrNull?.id ?? '';
    }
    final buyCtrl =
        TextEditingController(text: '${existing?.buyQty ?? 2}');
    final freeCtrl =
        TextEditingController(text: '${existing?.freeQty ?? 1}');
    final pctCtrl = TextEditingController(
        text: existing != null
            ? (existing.discountPercent % 1 == 0
                ? existing.discountPercent.toStringAsFixed(0)
                : existing.discountPercent.toString())
            : '15');
    final fixedCtrl = TextEditingController(
        text: existing != null
            ? (existing.fixedUnitPriceMru % 1 == 0
                ? existing.fixedUnitPriceMru.toStringAsFixed(0)
                : existing.fixedUnitPriceMru.toString())
            : '20');
    DateTime? startDate = existing?.startDate;
    DateTime? endDate = existing?.endDate;
    bool includePackagings = existing?.includePackagings ?? false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: p.surface,
          title: Text(isEdit
              ? '✏️ Modifier la Promotion'
              : '🎁 Nouvelle Promotion Supermarché'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nom de la promotion *',
                    hintText: 'Ex: Promo Ramadan 2+1 / -15% Boissons',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: type,
                        isDense: true,
                        decoration: const InputDecoration(
                            labelText: 'Type d’offre', isDense: true),
                        items: const [
                          DropdownMenuItem(
                              value: 'BUY_X_GET_Y',
                              child: Text('Achetés + Offerts (2+1)')),
                          DropdownMenuItem(
                              value: 'PERCENT_OFF',
                              child: Text('Remise Pourcentage (-X%)')),
                          DropdownMenuItem(
                              value: 'FIXED_PRICE',
                              child: Text('Prix Choc Fixe (MRU)')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDlg(() => type = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: scope,
                        isDense: true,
                        decoration: const InputDecoration(
                            labelText: 'Cible', isDense: true),
                        items: const [
                          DropdownMenuItem(
                              value: 'ARTICLE', child: Text('Un Article')),
                          DropdownMenuItem(
                              value: 'RAYON', child: Text('Tout un Rayon')),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setDlg(() {
                              scope = v;
                              targetId = scope == 'RAYON'
                                  ? (_mkt.rayons.firstOrNull?.id ?? '')
                                  : (_mkt.articles.firstOrNull?.id ?? '');
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: targetId,
                  isExpanded: true,
                  isDense: true,
                  decoration: InputDecoration(
                    labelText:
                        scope == 'RAYON' ? 'Rayon concerné' : 'Article concerné',
                    isDense: true,
                  ),
                  items: scope == 'RAYON'
                      ? _mkt.rayons
                          .map((r) => DropdownMenuItem(
                              value: r.id, child: Text(r.nameFr)))
                          .toList()
                      : _mkt.articles
                          .map((a) => DropdownMenuItem(
                                value: a.id,
                                child: Text('${a.sku} · ${a.nameFr}',
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => targetId = v);
                  },
                ),
                const SizedBox(height: 10),
                if (type == 'BUY_X_GET_Y')
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: buyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Qté Achetée (ex: 2)', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: freeCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Qté Offerte (ex: 1)', isDense: true),
                        ),
                      ),
                    ],
                  )
                else if (type == 'PERCENT_OFF')
                  TextField(
                    controller: pctCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'Remise (%)', suffixText: '%', isDense: true),
                  )
                else
                  TextField(
                    controller: fixedCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'Prix Unitaire Promo (MRU)',
                        suffixText: 'MRU',
                        isDense: true),
                  ),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: includePackagings
                          ? const Color(0xFF10B981).withValues(alpha: 0.5)
                          : p.border,
                    ),
                  ),
                  child: CheckboxListTile(
                    dense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    activeColor: const Color(0xFF10B981),
                    value: includePackagings,
                    onChanged: (v) =>
                        setDlg(() => includePackagings = v ?? false),
                    title: Text(
                      '📦 Inclure la vente par Carton / Pack',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: p.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      includePackagings
                          ? 'Activé : la promo s’applique aussi aux cartons et packs.'
                          : 'Désactivé : la promo s’applique uniquement à l’unité (détail).',
                      style: TextStyle(fontSize: 11, color: p.textMuted),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Période de validité (Aujourd’hui ou Intervalle)',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: p.textMuted),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.today_rounded, size: 15),
                      label: const Text('Aujourd’hui',
                          style: TextStyle(fontSize: 11.5)),
                      onPressed: () {
                        final now = DateTime.now();
                        final today = DateTime(now.year, now.month, now.day);
                        setDlg(() {
                          startDate = today;
                          endDate = today;
                        });
                      },
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('7 jours',
                          style: TextStyle(fontSize: 11.5)),
                      onPressed: () {
                        final now = DateTime.now();
                        final today = DateTime(now.year, now.month, now.day);
                        setDlg(() {
                          startDate = today;
                          endDate = today.add(const Duration(days: 6));
                        });
                      },
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('15 jours',
                          style: TextStyle(fontSize: 11.5)),
                      onPressed: () {
                        final now = DateTime.now();
                        final today = DateTime(now.year, now.month, now.day);
                        setDlg(() {
                          startDate = today;
                          endDate = today.add(const Duration(days: 14));
                        });
                      },
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('Sans limite',
                          style: TextStyle(fontSize: 11.5)),
                      onPressed: () => setDlg(() {
                        startDate = null;
                        endDate = null;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final now = DateTime.now();
                          final today = DateTime(now.year, now.month, now.day);
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: startDate ?? today,
                            firstDate:
                                today.subtract(const Duration(days: 365)),
                            lastDate: today.add(const Duration(days: 730)),
                          );
                          if (picked != null) {
                            setDlg(() {
                              startDate = picked;
                              if (endDate != null &&
                                  endDate!.isBefore(picked)) {
                                endDate = picked;
                              }
                            });
                          }
                        },
                        icon: const Icon(Icons.play_arrow_rounded, size: 16),
                        label: Text(
                          startDate == null
                              ? 'Début (Opt.)'
                              : 'Du : ${_fmtDate(startDate!)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (startDate != null)
                      IconButton(
                        tooltip: 'Retirer la date de début',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close_rounded, size: 16),
                        onPressed: () => setDlg(() => startDate = null),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final now = DateTime.now();
                          final today = DateTime(now.year, now.month, now.day);
                          final minEnd = startDate ?? today;
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: (endDate != null &&
                                    !endDate!.isBefore(minEnd))
                                ? endDate!
                                : minEnd.add(const Duration(days: 7)),
                            firstDate: minEnd,
                            lastDate: today.add(const Duration(days: 730)),
                          );
                          if (picked != null) setDlg(() => endDate = picked);
                        },
                        icon: const Icon(Icons.event_rounded, size: 16),
                        label: Text(
                          endDate == null
                              ? 'Fin (Opt.)'
                              : 'Au : ${_fmtDate(endDate!)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (endDate != null)
                      IconButton(
                        tooltip: 'Retirer la date de fin',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close_rounded, size: 16),
                        onPressed: () => setDlg(() => endDate = null),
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
                child: const Text('Annuler')),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (targetId.isEmpty) return;
                final promo = MarketPromotion(
                  id: existing?.id ??
                      'promo-${DateTime.now().millisecondsSinceEpoch}',
                  name: nameCtrl.text.trim().isEmpty
                      ? 'Offre Spéciale'
                      : nameCtrl.text.trim(),
                  type: type,
                  targetScope: scope,
                  targetId: targetId,
                  buyQty: int.tryParse(buyCtrl.text.trim()) ?? 2,
                  freeQty: int.tryParse(freeCtrl.text.trim()) ?? 1,
                  discountPercent:
                      double.tryParse(pctCtrl.text.replaceAll(',', '.')) ?? 0,
                  fixedUnitPriceMru:
                      double.tryParse(fixedCtrl.text.replaceAll(',', '.')) ?? 0,
                  startDate: startDate,
                  endDate: endDate,
                  active: existing?.active ?? true,
                  includePackagings: includePackagings,
                );
                _mkt.upsertPromotion(promo);
                Navigator.of(ctx).pop();
                _toast(isEdit
                    ? '✅ Promotion « ${promo.name} » modifiée.'
                    : '✅ Promotion « ${promo.name} » activée en caisse.');
              },
              child: Text(
                  isEdit ? 'Enregistrer Modifications' : 'Activer Promotion'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    buyCtrl.dispose();
    freeCtrl.dispose();
    pctCtrl.dispose();
    fixedCtrl.dispose();
  }

  /// Saisie directe d'un Bon de Passage en Perte (BPP-XXXX · Dépôt CENTRAL → CASSE ET AVARIES) depuis le Back-Office ERP.
  Future<void> _openBackOfficeLossVoucherDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final Map<String, ({MarketArticle article, double qtyBase})> lossItems = {};
    String selectedReason = 'CASSE';
    String sourceDepot = 'CENTRAL';
    bool printBonA4 = true;
    final searchCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String searchQuery = '';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = searchQuery.trim().toLowerCase();
          final matches = q.isEmpty
              ? const <MarketArticle>[]
              : _mkt.articles
                  .where((a) =>
                      a.nameFr.toLowerCase().contains(q) ||
                      a.nameAr.toLowerCase().contains(q) ||
                      a.sku.toLowerCase().contains(q) ||
                      a.primaryBarcode.toLowerCase().contains(q) ||
                      a.aliasBarcodes.any((b) => b.toLowerCase().contains(q)))
                  .take(6)
                  .toList();

          void addArticle(MarketArticle art, {double delta = 1.0}) {
            setDlg(() {
              final prev = lossItems[art.id];
              final next = ((prev?.qtyBase ?? 0.0) + delta).clamp(0.0, 1e9);
              if (next <= 0.0001) {
                lossItems.remove(art.id);
              } else {
                lossItems[art.id] = (article: art, qtyBase: next);
              }
            });
          }

          final totalPmp = lossItems.values.fold<double>(
            0.0,
            (s, e) => s + (e.qtyBase * e.article.effectiveCostMru),
          );

          return AlertDialog(
            backgroundColor: p.surface,
            title: const Row(
              children: [
                Icon(Icons.report_problem_rounded, color: Color(0xFFBE123C)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bon de Passage en Perte (Back-Office → CASSE ET AVARIES)',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: sourceDepot,
                            isDense: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Dépôt Source',
                            ),
                            items: const [
                              DropdownMenuItem(
                                  value: 'CENTRAL',
                                  child: Text('CENTRAL (Magasin)')),
                              DropdownMenuItem(
                                  value: 'DEPOT_RESERVE',
                                  child: Text('DÉPÔT RÉSERVE')),
                              DropdownMenuItem(
                                  value: 'RAYON_FRAIS',
                                  child: Text('RAYON FRAIS / CHAMBRE FROIDE')),
                            ],
                            onChanged: (v) {
                              if (v != null) setDlg(() => sourceDepot = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Dépôt Destination',
                            ),
                            child: const Text(
                              'CASSE ET AVARIES',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                color: Color(0xFFBE123C),
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final m in const [
                          ('CASSE', '💥 Casse / Abîmé'),
                          ('PERIME', '📅 Périmé (DLC)'),
                          ('VOL_DEMARQUE', '🚨 Vol / Démarque'),
                          ('CONSO_INTERNE', '☕ Conso. Interne'),
                        ])
                          ChoiceChip(
                            label: Text(m.$2,
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700)),
                            selected: selectedReason == m.$1,
                            selectedColor:
                                const Color(0xFFBE123C).withValues(alpha: 0.22),
                            onSelected: (_) =>
                                setDlg(() => selectedReason = m.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.qr_code_scanner_rounded,
                            size: 18),
                        hintText:
                            'Scanner code-barres EAN-13 ou rechercher par nom/SKU...',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onChanged: (v) => setDlg(() => searchQuery = v),
                      onSubmitted: (raw) {
                        final code = raw.trim();
                        if (code.isEmpty) return;
                        final found = _mkt.findByBarcode(code)?.article ??
                            _mkt.articles
                                .where((a) =>
                                    a.sku.toLowerCase() == code.toLowerCase())
                                .firstOrNull;
                        if (found != null) {
                          addArticle(found, delta: 1.0);
                          searchCtrl.clear();
                          setDlg(() => searchQuery = '');
                        } else if (matches.length == 1) {
                          addArticle(matches.first, delta: 1.0);
                          searchCtrl.clear();
                          setDlg(() => searchQuery = '');
                        }
                      },
                    ),
                    if (matches.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          children: matches
                              .map((a) => ListTile(
                                    dense: true,
                                    visualDensity: VisualDensity.compact,
                                    title: Text(a.nameFr,
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: p.textPrimary)),
                                    subtitle: Text(
                                      '${a.sku} · Stock: ${a.currentStockBaseUnit.toStringAsFixed(0)} ${a.baseUnit} · PMP: ${a.effectiveCostMru.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                          fontSize: 10.5, color: p.textMuted),
                                    ),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.add_circle_rounded,
                                          color: Color(0xFFBE123C)),
                                      onPressed: () {
                                        addArticle(a, delta: 1.0);
                                        searchCtrl.clear();
                                        setDlg(() => searchQuery = '');
                                      },
                                    ),
                                  ))
                              .toList(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 200),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: lossItems.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                'Scannez ou recherchez les articles à passer en perte.',
                                textAlign: TextAlign.center,
                                style:
                                    TextStyle(color: p.textMuted, fontSize: 12),
                              ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              children: lossItems.values.map((entry) {
                                final art = entry.article;
                                final step = art.isWeighed ? 0.5 : 1.0;
                                return ListTile(
                                  dense: true,
                                  title: Text(art.nameFr,
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800)),
                                  subtitle: Text(
                                    'Coût PMP : ${(entry.qtyBase * art.effectiveCostMru).toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                        fontSize: 10.5, color: p.textMuted),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(
                                            Icons.remove_circle_outline,
                                            size: 19),
                                        onPressed: () =>
                                            addArticle(art, delta: -step),
                                      ),
                                      SizedBox(
                                        width: 84,
                                        child: TextFormField(
                                          key: ValueKey(
                                              'bo_loss_qty_${art.id}_${entry.qtyBase}'),
                                          initialValue: entry.qtyBase
                                              .toStringAsFixed(
                                                  art.isWeighed ? 2 : 0),
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13,
                                            color: Color(0xFFBE123C),
                                          ),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 6, vertical: 6),
                                            suffixText: art.baseUnit,
                                            suffixStyle:
                                                const TextStyle(fontSize: 10),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                          ),
                                          onChanged: (s) {
                                            final v = double.tryParse(s
                                                .trim()
                                                .replaceAll(',', '.'));
                                            if (v != null && v > 0) {
                                              lossItems[art.id] = (
                                                article: art,
                                                qtyBase: v,
                                              );
                                            }
                                          },
                                          onEditingComplete: () =>
                                              setDlg(() {}),
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                            Icons.add_circle_outline,
                                            size: 19),
                                        onPressed: () =>
                                            addArticle(art, delta: step),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: noteCtrl,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Notes / Observations',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Checkbox(
                          value: printBonA4,
                          onChanged: (v) =>
                              setDlg(() => printBonA4 = v ?? true),
                        ),
                        const Text('Imprimer Bon A4',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFFBE123C).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Valeur Totale Perte (${lossItems.length} article(s)) :',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '${totalPmp.toStringAsFixed(0)} MRU',
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFFBE123C)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Annuler'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFBE123C),
                  foregroundColor: Colors.white,
                ),
                onPressed: lossItems.isEmpty
                    ? null
                    : () => Navigator.of(ctx).pop(true),
                icon: const Icon(Icons.check_circle_rounded, size: 17),
                label: const Text('Valider Bon de Perte'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed == true && lossItems.isNotEmpty) {
      final staff = widget.store.currentStaff?.name ?? 'Back-Office';
      final lines = lossItems.values.map((e) {
        final art = e.article;
        final expected = art.currentStockBaseUnit;
        final counted = (expected - e.qtyBase).clamp(0.0, 1e9);
        return MarketInventoryCountLine(
          articleId: art.id,
          sku: art.sku,
          articleName: art.nameFr,
          expectedQtyBase: expected,
          countedQtyBase: counted,
          unitCostMru: art.effectiveCostMru,
          reason: selectedReason,
        );
      }).toList();
      final inv = _mkt.recordInventorySession(
        lines: lines,
        note: noteCtrl.text.trim().isEmpty
            ? 'Bon de passage en perte (Back-Office)'
            : noteCtrl.text.trim(),
        staffName: staff,
        isLossVoucher: true,
        sourceDepot: sourceDepot,
        destDepot: 'CASSE ET AVARIES',
      );
      widget.store.logAuditEvent(
        action: 'PASSAGE EN PERTE ($selectedReason)',
        ticketNumber: inv.id,
        comment:
            'Back-Office · $sourceDepot → CASSE ET AVARIES · ${lines.length} art.',
      );
      if (printBonA4) {
        printReportA4Html(
          'Bon de Passage en Perte ${inv.id}',
          _mkt.formatLossVoucherA4Html(
            inv,
            storeName: widget.store.tenantName,
          ),
        );
      }
      if (mounted) {
        setState(() {});
        _toast(
            '✅ Bon de Passage en Perte ${inv.id} enregistré ($sourceDepot → CASSE ET AVARIES).');
      }
    }
    searchCtrl.dispose();
    noteCtrl.dispose();
  }

  /// Saisie d'un Bon de Réajustement Stock par Forçage (Stock Système → Stock Réel Forcé)
  /// avec impression A4 officielle pour classement et traçabilité complète dans l'audit.
  Future<void> _openForcedStockAdjustmentDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final Map<String, ({MarketArticle article, double forcedQtyBase})> adjItems =
        {};
    final Map<String, TextEditingController> qtyCtrls = {};
    final searchCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    bool printBonA4 = true;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void addArticle(MarketArticle art) {
            setDlg(() {
              if (!adjItems.containsKey(art.id)) {
                adjItems[art.id] = (
                  article: art,
                  forcedQtyBase: art.currentStockBaseUnit,
                );
                qtyCtrls[art.id] = TextEditingController(
                  text: art.currentStockBaseUnit
                      .toStringAsFixed(art.isWeighed ? 2 : 0),
                );
              }
              searchCtrl.clear();
            });
          }

          final q = searchCtrl.text.trim().toLowerCase();
          final matches = q.isEmpty
              ? const <MarketArticle>[]
              : _mkt.articles
                  .where((a) =>
                      a.nameFr.toLowerCase().contains(q) ||
                      a.sku.toLowerCase().contains(q) ||
                      a.primaryBarcode.contains(q))
                  .take(6)
                  .toList();

          final totalDeltaValue = adjItems.values.fold<double>(0.0, (s, e) {
            final diff = e.forcedQtyBase - e.article.currentStockBaseUnit;
            return s + (diff * e.article.effectiveCostMru);
          });

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.tune_rounded, color: Color(0xFF7C3AED)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bon de Réajustement Stock par Forçage',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 600,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                        hintText:
                            'Scanner EAN-13 ou rechercher un article à réajuster...',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onChanged: (_) => setDlg(() {}),
                      onSubmitted: (val) {
                        final clean = val.trim();
                        if (clean.isEmpty) return;
                        final exact = _mkt.articles
                            .where((a) =>
                                a.primaryBarcode == clean ||
                                a.sku.toLowerCase() == clean.toLowerCase())
                            .firstOrNull;
                        if (exact != null) {
                          addArticle(exact);
                        } else if (matches.isNotEmpty) {
                          addArticle(matches.first);
                        }
                      },
                    ),
                    if (matches.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          children: matches
                              .map((a) => ListTile(
                                    dense: true,
                                    title: Text(a.nameFr,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12.5)),
                                    subtitle: Text(
                                      'SKU: ${a.sku} · Stock actuel : ${a.currentStockBaseUnit.toStringAsFixed(a.isWeighed ? 2 : 0)} ${a.baseUnit}',
                                      style: TextStyle(
                                          fontSize: 11, color: p.textMuted),
                                    ),
                                    trailing: const Icon(
                                        Icons.add_circle_rounded,
                                        color: Color(0xFF7C3AED)),
                                    onTap: () => addArticle(a),
                                  ))
                              .toList(),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 240),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: adjItems.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(18),
                              child: Text(
                                'Recherchez ou scannez un article, puis saisissez son Stock Réel exact.',
                                textAlign: TextAlign.center,
                                style:
                                    TextStyle(color: p.textMuted, fontSize: 12),
                              ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              children: adjItems.values.map((entry) {
                                final art = entry.article;
                                final sys = art.currentStockBaseUnit;
                                final diff = entry.forcedQtyBase - sys;
                                return ListTile(
                                  dense: true,
                                  title: Text(art.nameFr,
                                      style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800)),
                                  subtitle: Text(
                                    'Stock système : ${sys.toStringAsFixed(art.isWeighed ? 2 : 0)} ${art.baseUnit} · Écart : ${diff >= 0 ? '+' : ''}${diff.toStringAsFixed(art.isWeighed ? 2 : 0)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: diff == 0
                                          ? p.textMuted
                                          : (diff > 0
                                              ? const Color(0xFF059669)
                                              : const Color(0xFFDC2626)),
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 110,
                                        child: TextField(
                                          controller: qtyCtrls[art.id],
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13,
                                            color: Color(0xFF7C3AED),
                                          ),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            labelText: 'Stock Réel',
                                            suffixText: art.baseUnit,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 6, vertical: 8),
                                            border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8)),
                                          ),
                                          onChanged: (s) {
                                            final v = double.tryParse(s
                                                .trim()
                                                .replaceAll(',', '.'));
                                            if (v != null && v >= 0) {
                                              setDlg(() {
                                                adjItems[art.id] = (
                                                  article: art,
                                                  forcedQtyBase: v,
                                                );
                                              });
                                            }
                                          },
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 18,
                                            color: Color(0xFFDC2626)),
                                        onPressed: () {
                                          setDlg(() {
                                            adjItems.remove(art.id);
                                            qtyCtrls.remove(art.id)?.dispose();
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: reasonCtrl,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Motif du réajustement (obligatoire) *',
                              hintText:
                                  'Ex: Correction double entrée, inventaire physique...',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Checkbox(
                          value: printBonA4,
                          onChanged: (v) =>
                              setDlg(() => printBonA4 = v ?? true),
                        ),
                        const Text('Imprimer Bon A4',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7C3AED).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Valeur Écart PMP (${adjItems.length} article(s)) :',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '${totalDeltaValue >= 0 ? '+' : ''}${totalDeltaValue.toStringAsFixed(0)} MRU',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF7C3AED),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Annuler'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  foregroundColor: Colors.white,
                ),
                onPressed: adjItems.isEmpty
                    ? null
                    : () => Navigator.of(ctx).pop(true),
                icon: const Icon(Icons.check_circle_rounded, size: 17),
                label: const Text('Valider Réajustement par Forçage'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed == true && adjItems.isNotEmpty) {
      final staff = widget.store.currentStaff?.name ?? 'Back-Office';
      final reason = reasonCtrl.text.trim().isEmpty
          ? 'Réajustement stock par forçage'
          : reasonCtrl.text.trim();
      final lines = adjItems.values.map((e) {
        final art = e.article;
        return MarketInventoryCountLine(
          articleId: art.id,
          sku: art.sku,
          articleName: art.nameFr,
          expectedQtyBase: art.currentStockBaseUnit,
          countedQtyBase: e.forcedQtyBase,
          unitCostMru: art.effectiveCostMru,
          reason: 'FORÇAGE',
        );
      }).toList();
      final inv = _mkt.recordInventorySession(
        lines: lines,
        note: 'FORÇAGE STOCK : $reason',
        staffName: staff,
        isLossVoucher: false,
        sourceDepot: 'CENTRAL',
        destDepot: 'RÉAJUSTEMENT FORÇAGE',
      );
      widget.store.logAuditEvent(
        action: 'RÉAJUSTEMENT STOCK PAR FORÇAGE',
        ticketNumber: inv.id,
        comment: '$reason · ${lines.length} article(s) · par $staff',
      );
      if (printBonA4) {
        final dt = DateTime.now();
        final dtStr =
            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        final rowsHtml = lines.map((l) {
          final diff = l.countedQtyBase - l.expectedQtyBase;
          final val = diff * l.unitCostMru;
          return '<tr>'
              '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;"><b>${l.articleName}</b><br/><span style="font-size:10px;color:#64748b;">${l.sku}</span></td>'
              '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:right;">${l.expectedQtyBase.toStringAsFixed(2)}</td>'
              '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:900;color:#6d28d9;">${l.countedQtyBase.toStringAsFixed(2)}</td>'
              '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:800;color:${diff >= 0 ? '#059669' : '#dc2626'};">${diff >= 0 ? '+' : ''}${diff.toStringAsFixed(2)}</td>'
              '<td style="padding:7px 8px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:800;">${val >= 0 ? '+' : ''}${val.toStringAsFixed(0)} MRU</td>'
              '</tr>';
        }).join('');
        final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:12px;">
  <div style="display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2.5px solid #6d28d9;padding-bottom:10px;margin-bottom:14px;">
    <div>
      <div style="font-size:18px;font-weight:900;color:#6d28d9;">BON DE RÉAJUSTEMENT STOCK PAR FORÇAGE</div>
      <div style="font-size:12px;color:#475569;margin-top:2px;">${widget.store.tenantName}</div>
    </div>
    <div style="text-align:right;font-size:12px;">
      <div><b>N° Bon :</b> ${inv.id}</div>
      <div><b>Date :</b> $dtStr</div>
      <div><b>Opérateur :</b> $staff</div>
    </div>
  </div>
  <div style="background:#f5f3ff;border:1px solid #ddd6fe;border-radius:8px;padding:9px 12px;margin-bottom:14px;font-size:12px;">
    <b>Motif / Justification :</b> $reason
  </div>
  <table style="width:100%;border-collapse:collapse;font-size:12px;margin-bottom:24px;">
    <thead>
      <tr style="background:#1e1b4b;color:#ffffff;">
        <th style="padding:8px;text-align:left;">Article / SKU</th>
        <th style="padding:8px;text-align:right;">Stock Avant</th>
        <th style="padding:8px;text-align:right;">Stock Réel Forcé</th>
        <th style="padding:8px;text-align:right;">Écart</th>
        <th style="padding:8px;text-align:right;">Valeur Écart (PMP)</th>
      </tr>
    </thead>
    <tbody>$rowsHtml</tbody>
  </table>
  <div style="display:flex;justify-content:space-between;margin-top:32px;font-size:12px;">
    <div><b>Signature Responsable Stock</b><br/><br/><br/>_________________________</div>
    <div><b>Visa Direction / Gérant</b><br/><br/><br/>_________________________</div>
  </div>
</div>''';
        printReportA4Html('Bon Réajustement Forçage ${inv.id}', html);
      }
      if (mounted) {
        setState(() {});
        _toast(
            '✅ Bon de Réajustement par Forçage ${inv.id} enregistré (${lines.length} article(s)).');
      }
    }
    searchCtrl.dispose();
    reasonCtrl.dispose();
    for (final c in qtyCtrls.values) {
      c.dispose();
    }
  }

  Future<void> _openNewInventoryDialog() async {
    if (_mkt.articles.isEmpty) return;
    final p = FullTekThemes.paletteOf(context);
    final noteCtrl = TextEditingController();
    final scanCtrl = TextEditingController();
    MarketArticle selectedArt = _mkt.articles.first;
    final countedCtrl = TextEditingController(
        text: selectedArt.currentStockBaseUnit.toStringAsFixed(0));
    String reason = 'INVENTAIRE';
    final draftLines = <MarketInventoryCountLine>[];

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final totalVarMru =
              draftLines.fold<double>(0.0, (s, l) => s + l.varianceValueMru);

          void addCountLine() {
            final counted =
                double.tryParse(countedCtrl.text.replaceAll(',', '.')) ?? 0;
            setDlg(() {
              draftLines.removeWhere((l) => l.articleId == selectedArt.id);
              draftLines.add(
                MarketInventoryCountLine(
                  articleId: selectedArt.id,
                  sku: selectedArt.sku,
                  articleName: selectedArt.nameFr,
                  expectedQtyBase: selectedArt.currentStockBaseUnit,
                  countedQtyBase: counted < 0 ? 0 : counted,
                  unitCostMru: selectedArt.effectiveCostMru,
                  reason: reason,
                ),
              );
            });
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Text(
                '📋 Nouvel Inventaire / Démarque (${_mkt.nextInventoryNumber})'),
            content: SizedBox(
              width: 760,
              height: 490,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Libellé / Zone (ex: Inventaire Rayon Boissons)',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.surfaceAlt.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: scanCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Scan EAN-13 / SKU',
                                  prefixIcon:
                                      Icon(Icons.qr_code_scanner, size: 18),
                                  isDense: true,
                                ),
                                onSubmitted: (val) {
                                  final hit = _mkt.decodeAndResolveScan(val);
                                  if (hit != null) {
                                    setDlg(() {
                                      selectedArt = hit.article;
                                      countedCtrl.text = selectedArt
                                          .currentStockBaseUnit
                                          .toStringAsFixed(0);
                                      scanCtrl.clear();
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String>(
                                initialValue: selectedArt.id,
                                isExpanded: true,
                                isDense: true,
                                decoration: const InputDecoration(
                                    labelText: 'Article', isDense: true),
                                items: _mkt.articles
                                    .map((a) => DropdownMenuItem(
                                          value: a.id,
                                          child: Text(
                                            '${a.sku} · ${a.nameFr} (Théo: ${_fmtQty(a.currentStockBaseUnit)})',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ))
                                    .toList(),
                                onChanged: (id) {
                                  final f = _mkt.articles
                                      .where((a) => a.id == id)
                                      .firstOrNull;
                                  if (f != null) {
                                    setDlg(() {
                                      selectedArt = f;
                                      countedCtrl.text = f.currentStockBaseUnit
                                          .toStringAsFixed(0);
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            SizedBox(
                              width: 130,
                              child: TextField(
                                controller: countedCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: InputDecoration(
                                  labelText:
                                      'Stock Réel (${selectedArt.baseUnit})',
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: reason,
                                isDense: true,
                                decoration: const InputDecoration(
                                    labelText: 'Motif Écart', isDense: true),
                                items: const [
                                  DropdownMenuItem(
                                      value: 'INVENTAIRE',
                                      child: Text('Inventaire Tournant')),
                                  DropdownMenuItem(
                                      value: 'CASSE',
                                      child: Text('Casse / Avarie')),
                                  DropdownMenuItem(
                                      value: 'PERIME',
                                      child: Text('Périmé (DLC dépassée)')),
                                  DropdownMenuItem(
                                      value: 'VOL_DEMARQUE',
                                      child: Text('Vol / Démarque inconnue')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setDlg(() => reason = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0EA5E9),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: addCountLine,
                              icon: const Icon(Icons.add_rounded, size: 17),
                              label: const Text('Ajouter'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: draftLines.isEmpty
                          ? Center(
                              child: Text(
                                'Scannez ou sélectionnez les articles comptés.',
                                style:
                                    TextStyle(color: p.textMuted, fontSize: 12),
                              ),
                            )
                          : ListView.separated(
                              itemCount: draftLines.length,
                              separatorBuilder: (_, __) =>
                                  Divider(height: 1, color: p.border),
                              itemBuilder: (_, i) {
                                final l = draftLines[i];
                                final v = l.varianceQty;
                                return ListTile(
                                  dense: true,
                                  title: Text(
                                    '${l.sku} · ${l.articleName}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5),
                                  ),
                                  subtitle: Text(
                                    'Théorique : ${_fmtQty(l.expectedQtyBase)} → Compté : ${_fmtQty(l.countedQtyBase)} · Motif : ${l.reason}',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${v >= 0 ? '+' : ''}${_fmtQty(v)} (${l.varianceValueMru.toStringAsFixed(0)} MRU)',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                          color: v < 0
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFF10B981),
                                        ),
                                      ),
                                      IconButton(
                                        icon: Icon(Icons.close_rounded,
                                            size: 16, color: p.danger),
                                        onPressed: () => setDlg(
                                            () => draftLines.removeAt(i)),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${draftLines.length} article(s) compté(s)',
                          style: TextStyle(fontSize: 12, color: p.textMuted)),
                      Text(
                        'Écart valorisé PMP : ${totalVarMru >= 0 ? '+' : ''}${totalVarMru.toStringAsFixed(0)} MRU',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          color: totalVarMru < 0
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler')),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                ),
                onPressed: draftLines.isEmpty
                    ? null
                    : () {
                        final inv = _mkt.recordInventorySession(
                          lines: List<MarketInventoryCountLine>.from(draftLines),
                          note: noteCtrl.text.trim(),
                          staffName:
                              widget.store.currentStaff?.name ?? 'Gérant',
                        );
                        Navigator.of(ctx).pop();
                        _toast(
                            '✅ ${inv.id} validé — Stock & Carte de Stock ajustés.');
                      },
                icon: const Icon(Icons.check_circle_rounded, size: 18),
                label: const Text('Valider Inventaire & Ajuster Stock'),
              ),
            ],
          );
        },
      ),
    );
    noteCtrl.dispose();
    scanCtrl.dispose();
    countedCtrl.dispose();
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 6 — M5 : IMPORT / EXPORT EXCEL CSV & RÉAPPROVISIONNEMENT AUTO MIN/MAX
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildImportAndReplenishTab(PosPalette p) {
    final suggestions = MarketCsvReplenishService.computeReplenishmentSuggestions(
      _mkt,
      includeBelowMax: _replenishIncludeBelowMax,
    );
    final rupturesCount =
        suggestions.where((s) => s.urgency == 'RUPTURE').length;
    final lowCount =
        suggestions.where((s) => s.urgency == 'CRITIQUE').length;

    final selectedLines = <({MarketArticle article, double qtyBase})>[];
    double selectedEstHt = 0;
    for (final s in suggestions) {
      final q = _replenishSelectedQty[s.article.id];
      if (q != null && q > 0) {
        selectedLines.add((article: s.article, qtyBase: q));
        selectedEstHt += q * s.article.effectiveCostMru;
      }
    }

    final storeName = widget.store.tenantName.trim().isNotEmpty
        ? widget.store.tenantName.trim()
        : 'Full·Tek Market';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // LEFT: Import / Export Catalogue Excel CSV en Masse
        Expanded(
          flex: 4,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(Icons.table_view_rounded,
                          color: Color(0xFF10B981), size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Import / Export Catalogue Excel (CSV)',
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                                color: p.textPrimary),
                          ),
                          Text(
                            '${_mkt.articles.length} articles · UTF-8 BOM compatible Excel FR',
                            style:
                                TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: () {
                    final csv =
                        MarketCsvReplenishService.exportCatalogCsv(_mkt);
                    final ok = downloadTextFile(
                        'fulltek_market_catalogue.csv', csv);
                    _toast(
                      ok
                          ? '✅ Catalogue exporté (${_mkt.articles.length} articles) pour Excel.'
                          : 'Téléchargement non disponible sur cette plateforme.',
                      isError: !ok,
                    );
                  },
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Exporter Catalogue Complet (.CSV Excel)',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () {
                    final tpl =
                        MarketCsvReplenishService.buildImportTemplateCsv();
                    final ok = downloadTextFile(
                        'modele_import_fulltek_market.csv', tpl);
                    _toast(
                      ok
                          ? '✅ Modèle CSV vierge téléchargé (2 exemples inclus).'
                          : 'Téléchargement non disponible sur cette plateforme.',
                      isError: !ok,
                    );
                  },
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('Télécharger Modèle Vierge (.CSV)'),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: () => _openCsvImportDialog(entity: 'ARTICLES'),
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: const Text('Importer / Mettre à jour Articles (CSV)',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: p.border),
                const SizedBox(height: 10),
                Text(
                  'Migration Clients (411 + Soldes) & Fournisseurs (401)',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                      color: p.textPrimary),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          final csv = MarketCsvReplenishService.exportClientsCsv(
                              widget.store);
                          final ok = downloadTextFile(
                              'fulltek_clients_411.csv', csv);
                          _toast(
                            ok
                                ? '✅ ${widget.store.karniCustomers.length} clients exportés (.CSV).'
                                : 'Téléchargement non disponible.',
                            isError: !ok,
                          );
                        },
                        icon: const Icon(Icons.people_outline_rounded, size: 16),
                        label: const Text('Export Clients',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () =>
                            _openCsvImportDialog(entity: 'CLIENTS'),
                        icon: const Icon(Icons.person_add_alt_1_rounded,
                            size: 16),
                        label: const Text('Import Clients 411',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          final csv =
                              MarketCsvReplenishService.exportSuppliersCsv(
                                  widget.store);
                          final ok = downloadTextFile(
                              'fulltek_fournisseurs_401.csv', csv);
                          _toast(
                            ok
                                ? '✅ ${widget.store.restoSuppliers.length} fournisseurs exportés (.CSV).'
                                : 'Téléchargement non disponible.',
                            isError: !ok,
                          );
                        },
                        icon: const Icon(Icons.local_shipping_outlined,
                            size: 16),
                        label: const Text('Export Fourn.',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFD97706),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () =>
                            _openCsvImportDialog(entity: 'SUPPLIERS'),
                        icon: const Icon(Icons.add_business_rounded, size: 16),
                        label: const Text('Import Fourn. 401',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    'Colonnes reconnues automatiquement :\n'
                    'SKU, NOM_FR, NOM_AR, EAN13, PLU, TYPE, UNITE, RAYON, MARQUE, PRIX_ACHAT_HT, PMP_HT, TVA_PCT, PRIX_DETAIL_TTC, PRIX_DEMI_GROS, PRIX_GROS, STOCK_ACTUEL, STOCK_MIN, STOCK_MAX, ALLEE.\n\n'
                    '• Si le SKU ou l’EAN-13 existe déjà → mise à jour automatique sans doublon.\n'
                    '• Si le Rayon ou la Marque n’existe pas → création automatique.',
                    style: TextStyle(
                        fontSize: 11.5, color: p.textMuted, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // RIGHT: Réapprovisionnement Automatique Min/Max & Bon de Commande Fournisseur
        Expanded(
          flex: 7,
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(11)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.auto_graph_rounded,
                              size: 18, color: Color(0xFFF59E0B)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Réapprovisionnement Auto Min/Max (${suggestions.length} à commander)',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  color: p.textPrimary),
                            ),
                          ),
                          if (rupturesCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDC2626)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '$rupturesCount RUPTURE',
                                style: const TextStyle(
                                    color: Color(0xFFDC2626),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900),
                              ),
                            ),
                          if (lowCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '$lowCount SEUIL MIN',
                                style: const TextStyle(
                                    color: Color(0xFFD97706),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          ChoiceChip(
                            label: const Text('Sous Seuil Min'),
                            selected: !_replenishIncludeBelowMax,
                            onSelected: (_) => setState(
                                () => _replenishIncludeBelowMax = false),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text('Tous sous Stock Max'),
                            selected: _replenishIncludeBelowMax,
                            onSelected: (_) => setState(
                                () => _replenishIncludeBelowMax = true),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                for (final s in suggestions) {
                                  _replenishSelectedQty[s.article.id] =
                                      s.suggestedQtyBase;
                                }
                              });
                            },
                            child: const Text('Tout sélectionner'),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => _replenishSelectedQty.clear()),
                            child: const Text('Vider'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: suggestions.isEmpty
                      ? Center(
                          child: Text(
                            '✅ Tous vos articles sont au-dessus de leur seuil minimum !\nActivez « Tous sous Stock Max » pour anticiper un réassort.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted, fontSize: 12),
                          ),
                        )
                      : ListView.separated(
                          itemCount: suggestions.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: p.border),
                          itemBuilder: (_, idx) {
                            final s = suggestions[idx];
                            final a = s.article;
                            final curQty = _replenishSelectedQty[a.id];
                            final checked = curQty != null && curQty > 0;
                            final qtyToOrder = curQty ?? s.suggestedQtyBase;
                            final urgColor = s.urgency == 'RUPTURE'
                                ? const Color(0xFFDC2626)
                                : (s.urgency == 'CRITIQUE'
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF0EA5E9));
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              child: Row(
                                children: [
                                  Checkbox(
                                    value: checked,
                                    activeColor: const Color(0xFF10B981),
                                    onChanged: (v) {
                                      setState(() {
                                        if (v == true) {
                                          _replenishSelectedQty[a.id] =
                                              s.suggestedQtyBase;
                                        } else {
                                          _replenishSelectedQty.remove(a.id);
                                        }
                                      });
                                    },
                                  ),
                                  Container(
                                    width: 72,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 3),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: urgColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      s.urgency,
                                      style: TextStyle(
                                          color: urgColor,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${a.sku} · ${a.nameFr}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                              color: p.textPrimary),
                                        ),
                                        Text(
                                          'Stock : ${_fmtQty(a.currentStockBaseUnit)} (Min ${_fmtQty(a.minStockAlert)} / Max ${_fmtQty(a.maxStockTarget)}) · ${s.supplierName}',
                                          style: TextStyle(
                                              fontSize: 11, color: p.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(
                                            Icons.remove_circle_outline,
                                            size: 18),
                                        onPressed: () {
                                          setState(() {
                                            final next = qtyToOrder - 1;
                                            if (next <= 0) {
                                              _replenishSelectedQty
                                                  .remove(a.id);
                                            } else {
                                              _replenishSelectedQty[a.id] =
                                                  next;
                                            }
                                          });
                                        },
                                      ),
                                      Text(
                                        '${_fmtQty(qtyToOrder)} ${a.baseUnit}',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12,
                                            color: p.textPrimary),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(
                                            Icons.add_circle_outline,
                                            size: 18),
                                        onPressed: () => setState(() =>
                                            _replenishSelectedQty[a.id] =
                                                qtyToOrder + 1),
                                      ),
                                    ],
                                  ),
                                  SizedBox(
                                    width: 82,
                                    child: Text(
                                      '${(qtyToOrder * a.effectiveCostMru).toStringAsFixed(0)} MRU',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                          color: p.textPrimary),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                // Bottom Action Bar
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(11)),
                    border: Border(top: BorderSide(color: p.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${selectedLines.length} art. · Coût Est. HT : ${selectedEstHt.toStringAsFixed(0)} MRU',
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: p.textPrimary),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: selectedLines.isEmpty
                            ? null
                            : () {
                                final poNo = 'BC-${_poSeq++}';
                                final html = MarketCsvReplenishService
                                    .buildPurchaseOrderHtml(
                                  poNumber: poNo,
                                  storeName: storeName,
                                  supplierName: 'Fournisseur Principal',
                                  lines: selectedLines,
                                );
                                final ok = printReportA4Html(
                                    'Bon de Commande $poNo', html);
                                _toast(
                                  ok
                                      ? '🖨️ Bon de Commande $poNo prêt à imprimer.'
                                      : 'Impression navigateur non disponible.',
                                  isError: !ok,
                                );
                              },
                        icon: const Icon(Icons.print_rounded, size: 17),
                        label: const Text('Imprimer BC A4'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: selectedLines.isEmpty
                            ? null
                            : () {
                                final br = _mkt.recordGoodsReceipt(
                                  supplierName: 'Réassort Auto Fournisseur',
                                  invoiceRef: 'AUTO-MINMAX',
                                  paymentMode: 'CREDIT_401',
                                  lines: selectedLines
                                      .map((l) => MarketGoodsReceiptLine(
                                            articleId: l.article.id,
                                            articleName: l.article.nameFr,
                                            uomLabel: l.article.baseUnit,
                                            conversionFactor: 1.0,
                                            qtyUom: l.qtyBase,
                                            unitCostUomHtMru:
                                                l.article.effectiveCostMru,
                                          ))
                                      .toList(),
                                  staffName:
                                      widget.store.currentStaff?.name ?? 'Gérant',
                                );
                                setState(() => _replenishSelectedQty.clear());
                                _toast(
                                    '✅ ${br.id} créé en 1 clic — Stock & PMP mis à jour (${br.totalHtMru.toStringAsFixed(0)} MRU HT).');
                              },
                        icon: const Icon(Icons.bolt_rounded, size: 17),
                        label: const Text('Réceptionner → BR'),
                      ),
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

  Future<void> _openCsvImportDialog({String entity = 'ARTICLES'}) async {
    final p = FullTekThemes.paletteOf(context);
    final csvCtrl = TextEditingController();
    final title = switch (entity) {
      'CLIENTS' => '👥 Importer Clients & Soldes Initiaux (Compte 411 CSV)',
      'SUPPLIERS' => '🏭 Importer Fournisseurs (Compte 401 CSV)',
      _ => '📥 Importer Catalogue Articles CSV (Excel)',
    };
    final hint = switch (entity) {
      'CLIENTS' =>
        'COMPTE_411;NOM_CLIENT;TELEPHONE;TYPE_COMPTE;SOLDE_DU_MRU;PLAFOND_CREDIT_MRU\n411001;Mohamed Ould Ahmed;36112233;POSTPAID;12500;50000',
      'SUPPLIERS' =>
        'NOM_FOURNISSEUR;TELEPHONE;CATEGORIE;NIF;ADRESSE;NOTES_SOLDE_401\nMauriGrossiste;45250011;Boissons;NIF-001;Nouakchott;Solde 401: 85000 MRU',
      _ =>
        'SKU;NOM_FR;EAN13;PRIX_ACHAT_HT;PRIX_DETAIL_TTC;STOCK_ACTUEL\nART-00200;Sucre 1kg;6130009000200;35;45;100',
    };

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(title),
        content: SizedBox(
          width: 680,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Collez ci-dessous le contenu de votre fichier CSV (séparateur ; ou ,) avec la ligne d’en-tête :',
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: csvCtrl,
                maxLines: 12,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                decoration: InputDecoration(
                  hintText: hint,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              csvCtrl.text = switch (entity) {
                'CLIENTS' => MarketCsvReplenishService.buildClientsTemplateCsv()
                    .replaceFirst('\uFEFF', ''),
                'SUPPLIERS' =>
                  MarketCsvReplenishService.buildSuppliersTemplateCsv()
                      .replaceFirst('\uFEFF', ''),
                _ => MarketCsvReplenishService.buildImportTemplateCsv()
                    .replaceFirst('\uFEFF', ''),
              };
            },
            child: const Text('Insérer Exemple'),
          ),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler')),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final res = switch (entity) {
                'CLIENTS' => MarketCsvReplenishService.importClientsCsv(
                    widget.store, csvCtrl.text),
                'SUPPLIERS' => MarketCsvReplenishService.importSuppliersCsv(
                    widget.store, csvCtrl.text),
                _ => MarketCsvReplenishService.importCatalogCsv(
                    _mkt, csvCtrl.text),
              };
              Navigator.of(ctx).pop();
              if (res.created == 0 && res.updated == 0) {
                _toast(
                    res.errors.isNotEmpty
                        ? res.errors.first
                        : 'Aucune ligne importée.',
                    isError: true);
              } else {
                _toast(
                    '✅ Import terminé : ${res.created} créé(s), ${res.updated} mis à jour${res.skipped > 0 ? ', ${res.skipped} ignoré(s)' : ''}.');
              }
            },
            icon: const Icon(Icons.check_rounded, size: 17),
            label: const Text('Importer maintenant'),
          ),
        ],
      ),
    );
    csvCtrl.dispose();
  }

  Future<void> _openScaleBarcodeSettingsDialog(PosPalette p) async {
    final prefixCtrl = TextEditingController(text: _mkt.scaleBarcodePrefix);
    int pluDigits = _mkt.scaleBarcodePluDigits;
    int valueDigits = _mkt.scaleBarcodeValueDigits;
    bool containsWeight = _mkt.scaleBarcodeContainsWeight;
    bool inverseQty = _mkt.scaleBarcodeInverseQty;
    int amountDecimals = _mkt.scaleBarcodeAmountDecimals;
    String roundingMode = _mkt.cashRoundingMode;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final cleanPref = prefixCtrl.text.replaceAll(RegExp(r'\D'), '');
          final pref = cleanPref.isEmpty ? '22' : cleanPref;
          final samplePlu = '1'.padLeft(pluDigits, '0');
          final sampleVal = containsWeight
              ? '130'.padLeft(valueDigits, '0')
              : '15600'.padLeft(valueDigits, '0');
          final rawBody = '$pref$samplePlu$sampleVal';
          final previewEan = rawBody.length >= 12
              ? MarketLabelScaleService.normalizeToEan13(
                  rawBody.substring(0, 12))
              : rawBody;
          final totalLen = pref.length + pluDigits + valueDigits + 1;

          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.qr_code_scanner_rounded, color: p.primary, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Paramétrage Ticket Code-Barres Balance (CAB)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 470,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: prefixCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setDlg(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Préfixe ticket (ex: 22, 25, 216)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: pluDigits,
                            decoration: const InputDecoration(
                              labelText: 'Nbr car. PLU',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(value: 4, child: Text('4 caractères')),
                              DropdownMenuItem(value: 5, child: Text('5 caractères')),
                              DropdownMenuItem(value: 6, child: Text('6 caractères')),
                            ],
                            onChanged: (v) {
                              if (v != null) setDlg(() => pluDigits = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: valueDigits,
                            decoration: const InputDecoration(
                              labelText: 'Long. Poids/Montant',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(value: 4, child: Text('4 chiffres')),
                              DropdownMenuItem(value: 5, child: Text('5 chiffres')),
                              DropdownMenuItem(value: 6, child: Text('6 chiffres')),
                            ],
                            onChanged: (v) {
                              if (v != null) setDlg(() => valueDigits = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: amountDecimals,
                            decoration: const InputDecoration(
                              labelText: 'Décimales Montant',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(value: 0, child: Text('0 (MRU entier)')),
                              DropdownMenuItem(value: 2, child: Text('2 décimales')),
                              DropdownMenuItem(value: 3, child: Text('3 décimales')),
                            ],
                            onChanged: containsWeight
                                ? null
                                : (v) {
                                    if (v != null) {
                                      setDlg(() => amountDecimals = v);
                                    }
                                  },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: containsWeight,
                      onChanged: (v) =>
                          setDlg(() => containsWeight = v ?? true),
                      title: const Text(
                        'Le CAB contient le poids (et non le montant)',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        containsWeight
                            ? 'Ex: 00130 = 0.130 kg → Caisse calcule Poids × Prix/kg'
                            : 'Ex: montant encodé dans le code-barres de la balance',
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: inverseQty,
                      onChanged: containsWeight
                          ? null
                          : (v) => setDlg(() => inverseQty = v ?? true),
                      title: const Text(
                        'Calculer la Qté à l\'inverse (Montant ÷ Prix/kg)',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        'Déduit automatiquement le poids exact du stock à partir du montant scanné',
                        style: TextStyle(fontSize: 11, color: p.textMuted),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: roundingMode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText:
                            'Arrondi Caisse MRU (Articles pesés / décimales)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'FLOOR',
                          child: Text(
                              '🛡️ Arrondi inférieur — Faveur Client / Zéro Tatfif (42,6 → 42)',
                              overflow: TextOverflow.ellipsis),
                        ),
                        DropdownMenuItem(
                          value: 'EXACT',
                          child: Text(
                              '📏 Montant exact avec décimales (42,60 MRU)',
                              overflow: TextOverflow.ellipsis),
                        ),
                        DropdownMenuItem(
                          value: 'NEAREST',
                          child: Text(
                              '⚖️ Arrondi mathématique classique (42,6 → 43)',
                              overflow: TextOverflow.ellipsis),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setDlg(() => roundingMode = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Aperçu structure ($totalLen chiffres) : [$pref] + [PLU:$samplePlu] + [${containsWeight ? 'Poids' : 'Montant'}:$sampleVal] + [Clé]',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Exemple EAN-13 : $previewEan',
                            style: TextStyle(
                                fontSize: 12,
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w900,
                                color: p.primary),
                          ),
                        ],
                      ),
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
                onPressed: () {
                  _mkt.setScaleBarcodeSettings(
                    prefix: pref,
                    pluDigits: pluDigits,
                    valueDigits: valueDigits,
                    containsWeight: containsWeight,
                    inverseQty: inverseQty,
                    amountDecimals: amountDecimals,
                    roundingMode: roundingMode,
                  );
                  Navigator.of(ctx).pop();
                  setState(() {});
                  _toast(
                      '✅ Paramétrage CAB Balance enregistré (Préfixe $pref · PLU $pluDigits car.).');
                },
                icon: const Icon(Icons.check_rounded, size: 17),
                label: const Text('Enregistrer'),
              ),
            ],
          );
        },
      ),
    );
    prefixCtrl.dispose();
  }
}
