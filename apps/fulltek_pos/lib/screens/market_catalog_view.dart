import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/backoffice_models.dart';
import '../models/market_models.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/market_csv_replenish_service.dart';
import '../services/web_file_picker.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/dish_image.dart';
import '../widgets/pricing_assistants.dart';
import '../widgets/stock_diagnostic_repair_dialog.dart';
import '../widgets/permission_pin_guard.dart';
import 'menu_stock_view.dart';

/// Full·Tek Market — Étape 1 (Rayons / Familles / Sous-Familles / Marques / TVA)
/// & Étape 2 (Fiche Article Supermarché Pro MDM en 5 Onglets).
class MarketCatalogView extends StatefulWidget {
  final PosStore store;
  final int initialTab; // 1 = Familles/Rayons/Marques (en premier), 0 = Articles Pro
  final bool launchDraftsModalOnly;
  const MarketCatalogView({
    super.key,
    required this.store,
    this.initialTab = 1,
    this.launchDraftsModalOnly = false,
  });

  @override
  State<MarketCatalogView> createState() => _MarketCatalogViewState();
}

class _MarketCatalogViewState extends State<MarketCatalogView> {
  late int _topTab; // 1 = Familles/Rayons/Marques, 0 = Articles MDM Pro
  String _search = '';
  String _filterRayonId = 'ALL';
  String _filterBrandId = 'ALL';
  String _filterType = 'ALL'; // ALL | STANDARD | WEIGHED | SERVICE
  int _page = 0;
  static const int _kPageSize = 100;

  // Taxonomy Explorer selection (Tab 1)
  String? _selectedRayonId;
  String? _selectedFamilleId;

  MarketStore get _mkt => widget.store.market;

  @override
  void initState() {
    super.initState();
    _topTab = widget.initialTab;
    _mkt.bindTenant(widget.store.tenantCode);
    _mkt.addListener(_onChanged);
    if (_mkt.famillesOf(null).isNotEmpty) {
      _selectedFamilleId = _mkt.famillesOf(null).first.id;
    }
    if (widget.launchDraftsModalOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _openDraftOrdersReserveDialog();
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  @override
  void dispose() {
    _mkt.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFFDC2626) : null,
        duration: Duration(seconds: isError ? 5 : 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.launchDraftsModalOnly) {
      return const SizedBox.shrink();
    }
    final p = FullTekThemes.paletteOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header & Top Tabs
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '🛒 Full·Tek Market — Catalogue & Fiche Article Supermarché Pro',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Étape 1 : Rayons › Familles › Sous-Familles · Marques · TVA   |   Étape 2 : Fiche Article MDM 5 Onglets (EAN-13, PLU Balances, Multi-Packs, DLC)',
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: 1,
                  icon: const Icon(Icons.account_tree_rounded, size: 16),
                  label: Text(
                      'Familles & Rayons (${_mkt.rayons.length} R · ${_mkt.taxonomy.where((t) => t.level == 2).length} F)'),
                ),
                ButtonSegment(
                  value: 0,
                  icon: const Icon(Icons.inventory_2_rounded, size: 16),
                  label: Text('Articles (${_mkt.articles.length})'),
                ),
              ],
              selected: {_topTab},
              onSelectionChanged: (s) => setState(() => _topTab = s.first),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _topTab == 0
              ? _buildArticlesTab(p)
              : _buildTaxonomyBrandsTab(p),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 0 — ARTICLES SUPERMARCHÉ (MDM PRO)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildArticlesTab(PosPalette p) {
    final q = _search.trim().toLowerCase();
    final filtered = _mkt.articles.where((a) {
      if (_filterRayonId != 'ALL' && a.rayonId != _filterRayonId) return false;
      if (_filterBrandId != 'ALL' && a.brandId != _filterBrandId) return false;
      if (_filterType != 'ALL' && a.articleType != _filterType) return false;
      if (q.isEmpty) return true;
      return a.nameFr.toLowerCase().contains(q) ||
          a.nameAr.toLowerCase().contains(q) ||
          a.sku.toLowerCase().contains(q) ||
          a.primaryBarcode.toLowerCase().contains(q) ||
          a.pluCode.toLowerCase().contains(q) ||
          a.packagings.any((pk) => pk.barcode.toLowerCase().contains(q));
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // KPI Strip
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            _kpiCard(p, 'Articles Actifs', '${_mkt.articles.length}',
                Icons.qr_code_2_rounded, p.primary),
            _kpiCard(p, 'Pesés (Balances PLU)', '${_mkt.weighedArticlesCount}',
                Icons.scale_rounded, Colors.teal),
            _kpiCard(p, 'Périssables (DLC)', '${_mkt.perishableArticlesCount}',
                Icons.event_available_rounded, Colors.orange),
            _kpiCard(
                p,
                'Alertes Stock Bas',
                '${_mkt.lowStockArticlesCount}',
                Icons.warning_amber_rounded,
                _mkt.lowStockArticlesCount > 0 ? p.danger : p.success),
            _kpiCard(
                p,
                'Vente à Perte',
                '${_mkt.sellingAtLossCount}',
                Icons.trending_down_rounded,
                _mkt.sellingAtLossCount > 0 ? p.danger : p.success),
          ],
        ),
        const SizedBox(height: 10),
        // Filter & Action Toolbar
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextField(
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                  hintText: 'Nom, SKU, EAN-13, PLU...',
                ),
                onChanged: (v) => setState(() {
                  _search = v;
                  _page = 0;
                }),
              ),
            ),
            SizedBox(
              width: 190,
              child: DropdownButtonFormField<String>(
                initialValue: _filterRayonId,
                isDense: true,
                decoration: const InputDecoration(
                    labelText: 'Rayon', isDense: true),
                items: [
                  const DropdownMenuItem(value: 'ALL', child: Text('Tous Rayons')),
                  ..._mkt.rayons.map((r) => DropdownMenuItem(
                        value: r.id,
                        child: Text(r.nameFr, overflow: TextOverflow.ellipsis),
                      )),
                ],
                onChanged: (v) => setState(() {
                  _filterRayonId = v ?? 'ALL';
                  _page = 0;
                }),
              ),
            ),
            SizedBox(
              width: 165,
              child: DropdownButtonFormField<String>(
                initialValue: _filterBrandId,
                isDense: true,
                decoration: const InputDecoration(
                    labelText: 'Marque', isDense: true),
                items: [
                  const DropdownMenuItem(
                      value: 'ALL', child: Text('Toutes Marques')),
                  ..._mkt.brands.map((b) => DropdownMenuItem(
                        value: b.id,
                        child: Text(b.name, overflow: TextOverflow.ellipsis),
                      )),
                ],
                onChanged: (v) =>
                    setState(() => _filterBrandId = v ?? 'ALL'),
              ),
            ),
            SizedBox(
              width: 155,
              child: DropdownButtonFormField<String>(
                initialValue: _filterType,
                isDense: true,
                decoration: const InputDecoration(
                    labelText: 'Type', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('Tous Types')),
                  DropdownMenuItem(value: 'STANDARD', child: Text('Standard')),
                  DropdownMenuItem(
                      value: 'WEIGHED', child: Text('Pesé (PLU)')),
                  DropdownMenuItem(
                      value: 'SERVICE', child: Text('Service / Recharge')),
                ],
                onChanged: (v) => setState(() => _filterType = v ?? 'ALL'),
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('Export Excel'),
              onPressed: () {
                final csv = MarketCsvReplenishService.exportCatalogCsv(_mkt);
                final ok =
                    downloadTextFile('fulltek_market_articles.csv', csv);
                _toast(
                  ok
                      ? '✅ ${_mkt.articles.length} article(s) exporté(s) (.CSV Excel).'
                      : 'Téléchargement non supporté sur cette plateforme.',
                  isError: !ok,
                );
              },
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0EA5E9),
                side: const BorderSide(color: Color(0xFF0EA5E9)),
              ),
              icon: const Icon(Icons.upload_file_rounded, size: 17),
              label: const Text('Import Articles'),
              onPressed: () => _openCsvImportDialog(isFamilies: false),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFD97706),
                side: const BorderSide(color: Color(0xFFD97706)),
              ),
              icon: const Icon(Icons.exposure_zero_rounded, size: 18),
              label: const Text('Mise à zéro Stock'),
              onPressed: () => showPurgeDatabaseDialog(context, widget.store),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: p.danger,
                side: BorderSide(color: p.danger),
              ),
              icon: const Icon(Icons.delete_forever_rounded, size: 18),
              label: const Text('Purge Totale / Options'),
              onPressed: () => showPurgeDatabaseDialog(context, widget.store),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0EA5E9),
                side: const BorderSide(color: Color(0xFF0EA5E9)),
              ),
              icon: const Icon(Icons.health_and_safety_rounded, size: 18),
              label: Text(
                widget.store.canCurrent(PosPermission.runDiagnosticRepair)
                    ? 'Diagnostic Stock'
                    : '🔒 Diagnostic Stock (PIN)',
              ),
              onPressed: () async {
                final ok = await ensurePermissionOrPin(
                  context,
                  widget.store,
                  permission: PosPermission.runDiagnosticRepair,
                  actionTitle: 'Diagnostic & Réparation Stock',
                );
                if (!ok || !context.mounted) return;
                await showStockDiagnosticRepairDialog(context, widget.store);
                if (mounted) setState(() {});
              },
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: _mkt.reserveStockOnDraftInvoices
                    ? const Color(0xFF0EA5E9)
                    : p.textPrimary,
                side: BorderSide(
                  color: _mkt.reserveStockOnDraftInvoices
                      ? const Color(0xFF0EA5E9)
                      : p.border,
                ),
              ),
              icon: Icon(
                _mkt.reserveStockOnDraftInvoices
                    ? Icons.lock_clock_rounded
                    : Icons.assignment_outlined,
                size: 18,
              ),
              label: Text(
                  'BL/Fact. Ouverts (${_mkt.openDraftOrders.length})${_mkt.reserveStockOnDraftInvoices ? ' · Réserv. ON' : ''}'),
              onPressed: _openDraftOrdersReserveDialog,
            ),
            FilledButton.icon(
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Nouvel Article Pro'),
              onPressed: () => _openArticleEditorDialog(null),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Aligned ERP Table
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(11)),
                    border: Border(bottom: BorderSide(color: p.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                          flex: 3,
                          child: Text('Article · SKU · Emplacement',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                      Expanded(
                          flex: 2,
                          child: Text('Rayon › Famille · Marque',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                      Expanded(
                          flex: 2,
                          child: Text('EAN-13 / PLU / Packs',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                      Expanded(
                          flex: 2,
                          child: Text('Prix Détail · Marge · TVA',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                      Expanded(
                          flex: 1,
                          child: Text('Stock',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.textPrimary))),
                      const SizedBox(width: 118),
                    ],
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun article trouvé. Cliquez sur « Nouvel Article Pro ».',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : Builder(
                          builder: (_) {
                            final totalPages =
                                (filtered.length / _kPageSize).ceil().clamp(1, 999999);
                            final safePage = _page.clamp(0, totalPages - 1);
                            final start = safePage * _kPageSize;
                            final end = (start + _kPageSize).clamp(0, filtered.length);
                            final pageItems = filtered.sublist(start, end);
                            return Column(
                              children: [
                                Expanded(
                                  child: ListView.separated(
                                    itemCount: pageItems.length,
                                    separatorBuilder: (_, __) =>
                                        Divider(height: 1, color: p.border),
                                    itemBuilder: (_, idx) {
                                      final a = pageItems[idx];
                            final brand = _mkt.brandById(a.brandId);
                            final targetM = _mkt.targetMarginForArticle(a);
                            final marginColor = a.isSellingAtLoss
                                ? p.danger
                                : (a.grossMarginPercent < targetM
                                    ? Colors.orange
                                    : p.success);
                            return Container(
                              color: idx.isOdd
                                  ? p.surfaceAlt.withValues(alpha: 0.35)
                                  : Colors.transparent,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 9),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                a.nameFr,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 12.5,
                                                    color: p.textPrimary),
                                              ),
                                            ),
                                            if (a.isPerishable) ...[
                                              const SizedBox(width: 5),
                                              _miniBadge('DLC', Colors.orange),
                                            ],
                                            if (a.isWeighed) ...[
                                              const SizedBox(width: 5),
                                              _miniBadge('PESÉ', Colors.teal),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          '${a.sku}${a.nameAr.isNotEmpty ? ' · ${a.nameAr}' : ''}${a.aisleLocation.isNotEmpty ? ' · 📍 ${a.aisleLocation}' : ''}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              color: p.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _mkt.fullCategoryPath(a),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: p.textPrimary),
                                        ),
                                        Text(
                                          brand != null
                                              ? '🏷️ ${brand.name}'
                                              : 'Sans marque',
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              color: p.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          a.isWeighed
                                              ? '⚖️ PLU ${a.pluCode.trim().isEmpty ? '—' : (int.tryParse(a.pluCode.replaceAll(RegExp(r'\D'), ''))?.toString() ?? a.pluCode.trim())}'
                                              : (a.primaryBarcode.isEmpty
                                                  ? 'Sans EAN'
                                                  : a.primaryBarcode),
                                          style: TextStyle(
                                              fontFamily: 'monospace',
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: p.primary),
                                        ),
                                        Text(
                                          a.packagings.isEmpty
                                              ? 'Unité : ${a.baseUnit}'
                                              : '${a.baseUnit} + ${a.packagings.length} pack(s)',
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              color: p.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          '${a.retailPriceMru.toStringAsFixed(0)} MRU / ${a.baseUnit}',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 12.5,
                                              color: p.textPrimary),
                                        ),
                                        Text(
                                          'Marge ${a.grossMarginPercent.toStringAsFixed(1)}% · TVA ${a.vatPercent.toStringAsFixed(0)}%',
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: marginColor),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 1,
                                    child: Builder(builder: (_) {
                                      final resQty =
                                          _mkt.reservedQtyForArticle(a.id);
                                      final avail =
                                          _mkt.availableStockForArticle(a);
                                      final isLow = a.trackStock &&
                                          avail <= a.minStockAlert;
                                      return Center(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: (!a.trackStock
                                                    ? Colors.blueGrey
                                                    : (isLow
                                                        ? p.danger
                                                        : (resQty > 0
                                                            ? const Color(
                                                                0xFFF59E0B)
                                                            : p.success)))
                                                .withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                a.trackStock
                                                    ? (resQty > 0
                                                        ? 'Dispo ${avail.toStringAsFixed(avail % 1 == 0 ? 0 : 1)}'
                                                        : a.currentStockBaseUnit
                                                            .toStringAsFixed(a
                                                                        .currentStockBaseUnit %
                                                                    1 ==
                                                                0
                                                            ? 0
                                                            : 1))
                                                    : '∞',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: !a.trackStock
                                                      ? Colors.blueGrey
                                                      : (isLow
                                                          ? p.danger
                                                          : (resQty > 0
                                                              ? const Color(
                                                                  0xFFD97706)
                                                              : p.success)),
                                                ),
                                              ),
                                              if (resQty > 0)
                                                Text(
                                                  'Phys ${a.currentStockBaseUnit.toStringAsFixed(0)} · Rés ${resQty.toStringAsFixed(0)}',
                                                  style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: p.textMuted,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                  SizedBox(
                                    width: 118,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        IconButton(
                                          tooltip: 'Carte de Stock & Lots FEFO',
                                          icon: const Icon(
                                              Icons.history_rounded,
                                              size: 18,
                                              color: Color(0xFF0EA5E9)),
                                          onPressed: () =>
                                              _openArticleStockCardDialog(a),
                                        ),
                                        IconButton(
                                          tooltip: 'Modifier Fiche Pro',
                                          icon: Icon(Icons.edit_rounded,
                                              size: 18, color: p.primary),
                                          onPressed: () =>
                                              _openArticleEditorDialog(a),
                                        ),
                                        IconButton(
                                          tooltip: 'Supprimer',
                                          icon: Icon(
                                              Icons.delete_outline_rounded,
                                              size: 18,
                                              color: p.danger),
                                          onPressed: () {
                                            final err = _mkt.deleteArticle(a.id);
                                            if (err != null) {
                                              _toast(err, isError: true);
                                            } else {
                                              _toast('✅ Article « ${a.nameFr} » (${a.sku}) supprimé.');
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
                                if (filtered.length > _kPageSize)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: p.surfaceAlt,
                                      border: Border(
                                          top: BorderSide(color: p.border)),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          'Affichage ${start + 1}–$end sur ${filtered.length} articles (Page ${safePage + 1} / $totalPages)',
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: p.textMuted),
                                        ),
                                        Row(
                                          children: [
                                            OutlinedButton.icon(
                                              onPressed: safePage > 0
                                                  ? () => setState(
                                                      () => _page = safePage - 1)
                                                  : null,
                                              icon: const Icon(
                                                  Icons.chevron_left_rounded,
                                                  size: 18),
                                              label: const Text('Précédent'),
                                            ),
                                            const SizedBox(width: 8),
                                            OutlinedButton.icon(
                                              onPressed: safePage + 1 < totalPages
                                                  ? () => setState(
                                                      () => _page = safePage + 1)
                                                  : null,
                                              icon: const Icon(
                                                  Icons.chevron_right_rounded,
                                                  size: 18),
                                              label: const Text('Suivant'),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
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
  // TAB 1 — ÉTAPE 1 : ARBORESCENCE 3 NIVEAUX, MARQUES & TVA MAURITANIE
  // ═══════════════════════════════════════════════════════════════════════════

  Future<void> _openCsvImportDialog({required bool isFamilies}) async {
    final p = FullTekThemes.paletteOf(context);
    final csvCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(isFamilies
            ? '📥 Importer une liste de Familles (Excel / CSV)'
            : '📥 Importer une liste d’Articles (Excel / CSV)'),
        content: SizedBox(
          width: 620,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isFamilies
                    ? 'Colonnes : CODE;NOM_FR;NOM_AR;TVA_PCT;MARGE_CIBLE_PCT;RAYON\n💡 Arabe sur Excel FR : copiez-collez directement depuis Excel (Ctrl+C → Ctrl+V) OU enregistrez en « CSV UTF-8 » / « Texte Unicode ».'
                    : 'Colonnes : SKU;NOM_FR;NOM_AR;EAN13;PLU;TYPE;UNITE;FAMILLE;RAYON;MARQUE;PRIX_ACHAT_HT;PMP_HT;TVA_PCT;PRIX_DETAIL_TTC;PRIX_DEMI_GROS;PRIX_GROS;STOCK_ACTUEL;STOCK_MIN;STOCK_MAX;ALLEE\n💡 Arabe sur Excel FR : copiez-collez directement depuis Excel (Ctrl+C → Ctrl+V) OU enregistrez en « CSV UTF-8 » / « Texte Unicode ».',
                style: TextStyle(fontSize: 11, color: p.textMuted),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0EA5E9),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.folder_open_rounded, size: 17),
                    label: const Text('Choisir fichier .CSV sur PC'),
                    onPressed: () async {
                      final txt = await pickCsvTextFile();
                      if (txt != null && txt.trim().isNotEmpty) {
                        csvCtrl.text = txt;
                      }
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.description_outlined, size: 17),
                    label: const Text('Télécharger Modèle Excel (.CSV)'),
                    onPressed: () {
                      final tpl = isFamilies
                          ? MarketCsvReplenishService.buildFamiliesTemplateCsv()
                          : MarketCsvReplenishService.buildImportTemplateCsv();
                      final fname = isFamilies
                          ? 'modele_familles_fulltek.csv'
                          : 'modele_articles_fulltek.csv';
                      final ok = downloadTextFile(fname, tpl);
                      _toast(
                        ok
                            ? '✅ Modèle $fname téléchargé.'
                            : 'Téléchargement non disponible.',
                        isError: !ok,
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: csvCtrl,
                maxLines: 10,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                decoration: const InputDecoration(
                  hintText:
                      'Choisissez un fichier .CSV ci-dessus ou collez directement vos lignes Excel / CSV ici...',
                  border: OutlineInputBorder(),
                ),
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
            icon: const Icon(Icons.check_circle_rounded, size: 17),
            label: Text(
                isFamilies ? 'Importer Familles' : 'Importer Articles'),
            onPressed: () async {
              final rawText = csvCtrl.text;
              final res = isFamilies
                  ? MarketCsvReplenishService.importFamiliesCsv(_mkt, rawText)
                  : MarketCsvReplenishService.importCatalogCsv(_mkt, rawText);
              Navigator.of(ctx).pop();
              if (res.created == 0 && res.updated == 0) {
                _toast(
                  res.errors.isNotEmpty
                      ? '❌ ${res.errors.first}'
                      : 'Aucune ligne importée.',
                  isError: true,
                );
                return;
              }
              // Si connecté au Cloud, attendre & afficher la progression réelle d'enregistrement Cloud
              // pour éviter que l'utilisateur ne ferme la fenêtre avant la fin des lots !
              final hasCloud = (widget.store.cloudJwtToken ?? '').isNotEmpty &&
                  !widget.store.accountOffline;
              if (!hasCloud || !mounted) {
                _toast(
                  '✅ Import local réussi : ${res.created} créé(s), ${res.updated} mis à jour.',
                );
                return;
              }
              await showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (pCtx) {
                  int sentArts = 0;
                  int totalArts = res.created + res.updated;
                  int curChunk = 0;
                  int totChunks = 1;
                  bool uploading = true;
                  bool doneOk = false;
                  String statusLine =
                      'Préparation de l\'enregistrement Cloud (${res.created + res.updated} éléments)...';
                  bool started = false;

                  Future<void> runUpload(
                      void Function(void Function()) setP) async {
                    setP(() {
                      uploading = true;
                      doneOk = false;
                      statusLine =
                          '☁️ Envoi sécurisé vers le Cloud en cours... Ne fermez pas la fenêtre.';
                    });
                    final ok = await widget.store.pushMarketCloudState(
                      waitIfInFlight: true,
                      onChunkProgress: (s, t, ci, tc) {
                        if (!pCtx.mounted) return;
                        setP(() {
                          sentArts = s;
                          totalArts = t;
                          curChunk = ci;
                          totChunks = tc;
                          statusLine =
                              '☁️ Envoi Cloud : $s / $t articles (Lot $ci / $tc) — Ne fermez pas la fenêtre !';
                        });
                      },
                    );
                    if (!pCtx.mounted) return;
                    setP(() {
                      uploading = false;
                      doneOk = ok;
                      statusLine = ok
                          ? '✅ Enregistrement Cloud confirmé ! ${res.created} créé(s), ${res.updated} mis à jour (${_mkt.articles.length} articles au total sur le Cloud).'
                          : '❌ Échec de sauvegarde Cloud : ${widget.store.lastMarketCloudError ?? 'Connexion interrompue'}. Cliquez sur Réessayer.';
                    });
                  }

                  return StatefulBuilder(
                    builder: (pCtx, setP) {
                      if (!started) {
                        started = true;
                        Future.microtask(() => runUpload(setP));
                      }
                      final ratio = totalArts > 0
                          ? (sentArts / totalArts).clamp(0.0, 1.0)
                          : 0.0;
                      return AlertDialog(
                        backgroundColor: p.surface,
                        title: Row(
                          children: [
                            Icon(
                              uploading
                                  ? Icons.cloud_upload_rounded
                                  : (doneOk
                                      ? Icons.cloud_done_rounded
                                      : Icons.cloud_off_rounded),
                              color: uploading
                                  ? const Color(0xFF0EA5E9)
                                  : (doneOk ? p.success : p.danger),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                uploading
                                    ? 'Sauvegarde Cloud en cours...'
                                    : (doneOk
                                        ? 'Import & Sauvegarde Cloud réussis !'
                                        : 'Erreur Sauvegarde Cloud'),
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w900),
                              ),
                            ),
                          ],
                        ),
                        content: SizedBox(
                          width: 440,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                statusLine,
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary),
                              ),
                              const SizedBox(height: 14),
                              if (uploading)
                                LinearProgressIndicator(
                                  value: curChunk > 0 ? ratio : null,
                                  minHeight: 8,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              if (uploading) ...[
                                const SizedBox(height: 8),
                                Text(
                                  '⚠️ Attendez 100 % avant de fermer l\'application pour garantir la synchronisation sur tous vos postes (C1, C2, C3).',
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textMuted),
                                ),
                              ],
                            ],
                          ),
                        ),
                        actions: [
                          if (!uploading && !doneOk)
                            FilledButton.icon(
                              onPressed: () => runUpload(setP),
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                              label: const Text('Réessayer l\'envoi Cloud'),
                            ),
                          if (!uploading)
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor:
                                    doneOk ? p.success : p.textMuted,
                              ),
                              onPressed: () => Navigator.of(pCtx).pop(),
                              child: Text(doneOk ? 'Terminer' : 'Fermer'),
                            ),
                        ],
                      );
                    },
                  );
                },
              );
            },
          ),
        ],
      ),
    );
    csvCtrl.dispose();
  }

  /// Dialogue de gestion des Factures / BL Ouverts (Clients 411 réels) + Option Stock Réservé + Historique Factures Validées A4.
  Future<void> _openDraftOrdersReserveDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final store = widget.store;
    final noteCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final unitPriceCtrl = TextEditingController(text: '');
    final docScanCtrl = TextEditingController();
    final initBlCtrl =
        TextEditingController(text: _mkt.initialBlNumber.toString());
    final initQuoteCtrl =
        TextEditingController(text: _mkt.initialQuoteNumber.toString());
    final initInvCtrl =
        TextEditingController(text: _mkt.initialInvoiceNumber.toString());
    final lowMarginCtrl = TextEditingController(
      text: _mkt.lowMarginThresholdPercent.toStringAsFixed(0),
    );
    String docScanQuery = '';
    String? selectedClientId =
        store.karniCustomers.isNotEmpty ? store.karniCustomers.first.id : null;
    String? pickArtId;
    String validatePayMode = 'CREDIT_411';
    bool blShowPrices = true;
    final newLines = <MarketDraftOrderLine>[];

    Future<void> openDimensionsCalculatorDialog(
      BuildContext parentCtx,
      void Function(void Function()) setParentDlg,
    ) async {
      String dimMode = 'M2'; // M2 | M3 | CARTON
      final lCtrl = TextEditingController(text: '1');
      final wCtrl = TextEditingController(text: '1');
      final hCtrl = TextEditingController(text: '1');
      final pcsCtrl = TextEditingController(text: '1');
      final surfNeedCtrl = TextEditingController(text: '25');
      final m2PerBoxCtrl = TextEditingController(text: '1.44');
      bool roundFullBox = true;

      final calcResult = await showDialog<double>(
        context: parentCtx,
        builder: (c2) => StatefulBuilder(
          builder: (c2, setC) {
            final l = double.tryParse(lCtrl.text.trim().replaceAll(',', '.')) ?? 0;
            final w = double.tryParse(wCtrl.text.trim().replaceAll(',', '.')) ?? 0;
            final h = double.tryParse(hCtrl.text.trim().replaceAll(',', '.')) ?? 0;
            final pcs = double.tryParse(pcsCtrl.text.trim().replaceAll(',', '.')) ?? 1;
            final surfNeed =
                double.tryParse(surfNeedCtrl.text.trim().replaceAll(',', '.')) ?? 0;
            final m2Box =
                double.tryParse(m2PerBoxCtrl.text.trim().replaceAll(',', '.')) ?? 1;

            double computedQty = 0;
            String summary = '';
            if (dimMode == 'M2') {
              computedQty = l * w * pcs;
              summary = 'Superficie calculée : ${computedQty.toStringAsFixed(2)} m²';
            } else if (dimMode == 'M3') {
              computedQty = l * w * h * pcs;
              summary = 'Volume calculé : ${computedQty.toStringAsFixed(3)} m³';
            } else {
              final rawBoxes = m2Box > 0 ? (surfNeed / m2Box) : 0.0;
              final boxes = roundFullBox ? rawBoxes.ceilToDouble() : rawBoxes;
              final billedM2 = boxes * m2Box;
              computedQty = boxes;
              summary =
                  '${boxes.toStringAsFixed(roundFullBox ? 0 : 2)} carton(s) · Surface facturée : ${billedM2.toStringAsFixed(2)} m²';
            }

            return AlertDialog(
              backgroundColor: p.surface,
              title: const Row(
                children: [
                  Icon(Icons.straighten_rounded, color: Color(0xFF0EA5E9)),
                  SizedBox(width: 8),
                  Text('Calculette Dimensions (m² / m³ / Carton)',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                ],
              ),
              content: SizedBox(
                width: 430,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          selected: dimMode == 'M2',
                          label: const Text('Superficie (m²)'),
                          onSelected: (_) => setC(() => dimMode = 'M2'),
                        ),
                        ChoiceChip(
                          selected: dimMode == 'M3',
                          label: const Text('Volume (m³)'),
                          onSelected: (_) => setC(() => dimMode = 'M3'),
                        ),
                        ChoiceChip(
                          selected: dimMode == 'CARTON',
                          label: const Text('Carrelage / Carton'),
                          onSelected: (_) => setC(() => dimMode = 'CARTON'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (dimMode == 'M2' || dimMode == 'M3') ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: lCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                  isDense: true, labelText: 'Longueur (m)'),
                              onChanged: (_) => setC(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: wCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                  isDense: true, labelText: 'Largeur (m)'),
                              onChanged: (_) => setC(() {}),
                            ),
                          ),
                          if (dimMode == 'M3') ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: hCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(
                                    isDense: true, labelText: 'Hauteur (m)'),
                                onChanged: (_) => setC(() {}),
                              ),
                            ),
                          ],
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 72,
                            child: TextField(
                              controller: pcsCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                  isDense: true, labelText: 'Nb pcs'),
                              onChanged: (_) => setC(() {}),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: surfNeedCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                  isDense: true, labelText: 'Surface demandée (m²)'),
                              onChanged: (_) => setC(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: m2PerBoxCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                  isDense: true, labelText: 'm² par Carton (ex: 1.44)'),
                              onChanged: (_) => setC(() {}),
                            ),
                          ),
                        ],
                      ),
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                            'Arrondir au carton entier (interdire vente au carreau près)',
                            style: TextStyle(fontSize: 11.5)),
                        value: roundFullBox,
                        onChanged: (v) => setC(() => roundFullBox = v ?? true),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0EA5E9).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        summary,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            color: Color(0xFF0284C7)),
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
                  onPressed: computedQty <= 0
                      ? null
                      : () => Navigator.of(c2).pop(computedQty),
                  child: const Text('Appliquer à Qté'),
                ),
              ],
            );
          },
        ),
      );
      lCtrl.dispose();
      wCtrl.dispose();
      hCtrl.dispose();
      pcsCtrl.dispose();
      surfNeedCtrl.dispose();
      m2PerBoxCtrl.dispose();
      if (calcResult != null && calcResult > 0) {
        setParentDlg(() {
          qtyCtrl.text = calcResult == calcResult.roundToDouble()
              ? calcResult.toStringAsFixed(0)
              : calcResult.toStringAsFixed(2);
        });
      }
    }

    void printDraftA4(MarketDraftOrder d, {bool showPrices = true}) {
      final matchedClient = d.customerId.isNotEmpty
          ? store.karniCustomers
              .where((c) => c.id == d.customerId)
              .firstOrNull
          : store.karniCustomers
              .where(
                  (c) => c.name.toLowerCase() == d.customerName.toLowerCase())
              .firstOrNull;
      printReportA4Html(
        '${d.isValidated ? 'Facture' : 'BL'} ${d.docNumber} - ${d.customerName}',
        _mkt.formatDraftInvoiceA4Html(
          d,
          storeName: store.tenantName,
          address: store.storeAddress,
          phone: store.storePhone,
          nif: store.storeNif,
          rc: store.storeRc,
          showPrices: d.isValidated ? true : showPrices,
          clientBalanceMru: matchedClient?.balanceDueMru,
        ),
      );
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final clients = store.karniCustomers;
          if (selectedClientId != null &&
              !clients.any((c) => c.id == selectedClientId)) {
            selectedClientId = clients.isNotEmpty ? clients.first.id : null;
          }
          final dq = docScanQuery.trim().toLowerCase();
          final openDrafts = _mkt.openDraftOrders.where((d) {
            if (dq.isEmpty) return true;
            return d.docNumber.toLowerCase().contains(dq) ||
                d.customerName.toLowerCase().contains(dq);
          }).toList();

          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                const Icon(Icons.lock_clock_rounded, color: Color(0xFF0EA5E9)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'BL / Factures Ouverts (Clients 411) & Stock Réservé',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 680,
              height: 520,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Options de gouvernance déplacées exclusivement dans Paramétrage Général (accès restreint)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0EA5E9).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF0EA5E9).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _mkt.reserveStockOnDraftInvoices
                                ? Icons.lock_rounded
                                : Icons.lock_open_rounded,
                            size: 16,
                            color: _mkt.reserveStockOnDraftInvoices
                                ? const Color(0xFF0EA5E9)
                                : p.textMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _mkt.reserveStockOnDraftInvoices
                                  ? '🔒 Réservation stock : ACTIVE — Le stock des BL/Factures ouverts est bloqué jusqu’à validation ou annulation.'
                                  : '🔓 Réservation stock : INACTIVE — Activez ici pour réserver automatiquement le stock des BL/Factures ouverts.',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Switch.adaptive(
                            value: _mkt.reserveStockOnDraftInvoices,
                            onChanged: (v) {
                              _mkt.setReserveStockOnDraftInvoices(v);
                              setDlg(() {});
                              if (mounted) setState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Formulaire rapide : Nouveau BL / Facture Ouvert lié à un vrai Client 411
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            '+ Nouveau BL / Facture Ouvert (Client 411 enregistré)',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  value: selectedClientId,
                                  isDense: true,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Client 411 (Liste réelle) *',
                                  ),
                                  hint: const Text(
                                      'Aucun client — créez un client via + Client'),
                                  items: clients
                                      .map((c) => DropdownMenuItem(
                                            value: c.id,
                                            child: Text(
                                              '${c.name}${c.phone.isNotEmpty ? ' · ${c.phone}' : ''} (Solde: ${c.balanceDueMru.toStringAsFixed(0)} MRU)',
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  const TextStyle(fontSize: 12),
                                            ),
                                          ))
                                      .toList(),
                                  onChanged: (v) =>
                                      setDlg(() => selectedClientId = v),
                                ),
                              ),
                              const SizedBox(width: 6),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final nc = TextEditingController();
                                  final pc = TextEditingController();
                                  final created = await showDialog<bool>(
                                    context: ctx,
                                    builder: (c2) => AlertDialog(
                                      backgroundColor: p.surface,
                                      title: const Text('Nouveau Client 411'),
                                      content: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          TextField(
                                            controller: nc,
                                            autofocus: true,
                                            decoration: const InputDecoration(
                                              labelText:
                                                  'Nom Client / Restaurant *',
                                              isDense: true,
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          TextField(
                                            controller: pc,
                                            decoration: const InputDecoration(
                                              labelText: 'Téléphone',
                                              isDense: true,
                                            ),
                                          ),
                                        ],
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.of(c2).pop(false),
                                          child: const Text('Annuler'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.of(c2).pop(true),
                                          child: const Text('Créer'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (created == true &&
                                      nc.text.trim().isNotEmpty) {
                                    final cust = store.addQuickKarniCustomer(
                                      name: nc.text.trim(),
                                      phone: pc.text.trim(),
                                    );
                                    setDlg(() => selectedClientId = cust.id);
                                  }
                                  nc.dispose();
                                  pc.dispose();
                                },
                                icon: const Icon(Icons.person_add_alt_1_rounded,
                                    size: 16),
                                label: const Text('+ Client'),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: noteCtrl,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Note',
                                    hintText: 'Ex: Validation demain',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  value: pickArtId,
                                  isDense: true,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Article à facturer / réserver',
                                  ),
                                  items: _mkt.articles
                                      .take(200)
                                      .map((a) => DropdownMenuItem(
                                            value: a.id,
                                            child: Text(
                                              '${a.nameFr} (${a.retailPriceMru.toStringAsFixed(0)} MRU · Dispo: ${_mkt.availableStockForArticle(a).toStringAsFixed(0)} ${a.baseUnit})',
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  const TextStyle(fontSize: 12),
                                            ),
                                          ))
                                      .toList(),
                                  onChanged: (v) {
                                    setDlg(() {
                                      pickArtId = v;
                                      final a = v == null
                                          ? null
                                          : _mkt.articleById(v);
                                      if (a != null) {
                                        unitPriceCtrl.text =
                                            a.retailPriceMru.toStringAsFixed(0);
                                      }
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 64,
                                child: TextField(
                                  controller: qtyCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Qté',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Tooltip(
                                message:
                                    'Calculette Dimensions (m² / m³ / Carrelage Carton)',
                                child: IconButton.outlined(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.straighten_rounded,
                                      size: 17, color: Color(0xFF0EA5E9)),
                                  onPressed: () =>
                                      openDimensionsCalculatorDialog(
                                          ctx, setDlg),
                                ),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 88,
                                child: TextField(
                                  controller: unitPriceCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'P.U. MRU',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              FilledButton(
                                onPressed: pickArtId == null
                                    ? null
                                    : () {
                                        final art =
                                            _mkt.articleById(pickArtId!);
                                        final q = double.tryParse(qtyCtrl.text
                                                .trim()
                                                .replaceAll(',', '.')) ??
                                            0;
                                        final pu = double.tryParse(
                                                unitPriceCtrl.text
                                                    .trim()
                                                    .replaceAll(',', '.')) ??
                                            (art?.retailPriceMru ?? 0);
                                        if (art == null || q <= 0 || pu < 0) {
                                          return;
                                        }
                                        setDlg(() {
                                          final existingIdx = _mkt
                                                  .enableDuplicateArticleCheck
                                              ? newLines.indexWhere((l) =>
                                                  l.articleId == art.id)
                                              : -1;
                                          if (existingIdx != -1) {
                                            final prev = newLines[existingIdx];
                                            newLines[existingIdx] =
                                                MarketDraftOrderLine(
                                              articleId: prev.articleId,
                                              sku: prev.sku,
                                              articleName: prev.articleName,
                                              baseUnit: prev.baseUnit,
                                              qtyBase: prev.qtyBase + q,
                                              unitPriceMru: pu,
                                            );
                                            _toast(
                                                'ℹ️ Doublon fusionné : ${art.nameFr} → Qté cumulée ${(prev.qtyBase + q).toStringAsFixed(0)} ${prev.baseUnit}');
                                          } else {
                                            newLines.add(MarketDraftOrderLine(
                                              articleId: art.id,
                                              sku: art.sku,
                                              articleName: art.nameFr,
                                              baseUnit: art.baseUnit,
                                              qtyBase: q,
                                              unitPriceMru: pu,
                                            ));
                                          }
                                          pickArtId = null;
                                          qtyCtrl.text = '1';
                                          unitPriceCtrl.clear();
                                        });
                                      },
                                child: const Text('+ Ligne'),
                              ),
                            ],
                          ),
                          if (newLines.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            ...newLines.map((l) => ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  title: Text(
                                    '${l.qtyBase.toStringAsFixed(l.qtyBase == l.qtyBase.roundToDouble() ? 0 : 2)} ${l.baseUnit} × ${l.articleName}  @ ${l.unitPriceMru.toStringAsFixed(0)} MRU',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${l.lineTotalMru.toStringAsFixed(0)} MRU',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w900,
                                            color: Color(0xFF0F766E)),
                                      ),
                                      IconButton(
                                        icon: Icon(Icons.close_rounded,
                                            size: 16, color: p.danger),
                                        onPressed: () =>
                                            setDlg(() => newLines.remove(l)),
                                      ),
                                    ],
                                  ),
                                )),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              margin: const EdgeInsets.only(top: 4, bottom: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F766E)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'TOTAL FACTURE / BL (${newLines.length} ligne(s)) :',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        color: p.textPrimary),
                                  ),
                                  Text(
                                    '${newLines.fold<double>(0.0, (s, l) => s + l.lineTotalMru).toStringAsFixed(0)} MRU',
                                    style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF0F766E)),
                                  ),
                                ],
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.icon(
                                icon: const Icon(Icons.save_rounded, size: 16),
                                label: const Text('Enregistrer BL Ouvert'),
                                onPressed: () {
                                  final selClient = selectedClientId == null
                                      ? null
                                      : clients
                                          .where(
                                              (c) => c.id == selectedClientId)
                                          .firstOrNull;
                                  if (selClient == null) {
                                    _toast(
                                        'Sélectionnez ou créez un Client 411 d’abord.',
                                        isError: true);
                                    return;
                                  }
                                  final created = _mkt.createDraftOrder(
                                    customerId: selClient.id,
                                    customerName: selClient.name,
                                    customerPhone: selClient.phone,
                                    lines: List.of(newLines),
                                    note: noteCtrl.text.trim(),
                                    staffName:
                                        store.currentStaff?.name ?? 'Gérant',
                                  );
                                  newLines.clear();
                                  noteCtrl.clear();
                                  setDlg(() {});
                                  if (mounted) setState(() {});
                                  _toast(
                                      '✅ ${created.docNumber} créé pour ${selClient.name} (${_mkt.reserveStockOnDraftInvoices ? 'Stock réservé' : 'En attente'}).');
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_mkt.enableBarcodeDocAccess) ...[
                      TextField(
                        controller: docScanCtrl,
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.qr_code_scanner_rounded,
                              size: 18, color: Color(0xFF0EA5E9)),
                          hintText:
                              'Scanner Code-Barres BL / Facture (ex: BL-1002) ou filtrer par client...',
                          suffixIcon: docScanQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 16),
                                  onPressed: () {
                                    docScanCtrl.clear();
                                    setDlg(() => docScanQuery = '');
                                  },
                                )
                              : null,
                        ),
                        onChanged: (v) => setDlg(() => docScanQuery = v),
                        onSubmitted: (v) {
                          final code = v.trim().toUpperCase();
                          if (code.isEmpty) return;
                          final hit = _mkt.draftOrders
                              .where(
                                  (d) => d.docNumber.toUpperCase() == code)
                              .firstOrNull;
                          if (hit != null) {
                            printDraftA4(hit, showPrices: blShowPrices);
                            _toast(
                                '🔎 Document $code trouvé (${hit.customerName} · ${hit.totalMru.toStringAsFixed(0)} MRU)');
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '📋 BL / Factures Ouverts (${openDrafts.length})',
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5,
                                color: p.textPrimary),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: blShowPrices,
                              visualDensity: VisualDensity.compact,
                              onChanged: (v) =>
                                  setDlg(() => blShowPrices = v ?? true),
                            ),
                            const Text('Prix sur BL',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700)),
                          ],
                        ),
                        const SizedBox(width: 8),
                        const Text('Règlement : ',
                            style: TextStyle(fontSize: 11)),
                        DropdownButton<String>(
                          value: validatePayMode,
                          isDense: true,
                          items: const [
                            DropdownMenuItem(
                                value: 'CREDIT_411',
                                child: Text('Compte Client 411 (Crédit)',
                                    style: TextStyle(fontSize: 11.5))),
                            DropdownMenuItem(
                                value: 'Espèces',
                                child: Text('Espèces',
                                    style: TextStyle(fontSize: 11.5))),
                            DropdownMenuItem(
                                value: 'Bankily',
                                child: Text('Bankily',
                                    style: TextStyle(fontSize: 11.5))),
                            DropdownMenuItem(
                                value: 'Virement',
                                child: Text('Virement',
                                    style: TextStyle(fontSize: 11.5))),
                          ],
                          onChanged: (v) {
                            if (v != null) setDlg(() => validatePayMode = v);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (openDrafts.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(
                          'Aucun BL / facture ouvert en attente.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.textMuted, fontSize: 12),
                        ),
                      )
                    else
                      ...openDrafts.map((d) => Card(
                            color: p.surfaceAlt,
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              title: Text(
                                '${d.docNumber} · ${d.customerName} (${d.totalMru.toStringAsFixed(0)} MRU)',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                    color: p.textPrimary),
                              ),
                              subtitle: Text(
                                '${d.lines.map((l) => '${l.qtyBase.toStringAsFixed(0)}× ${l.articleName}').join(', ')}'
                                '${d.note.isNotEmpty ? ' · ${d.note}' : ''}',
                                style:
                                    TextStyle(fontSize: 11, color: p.textMuted),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Modifier lignes / quantités',
                                    icon: Icon(Icons.edit_rounded,
                                        size: 18, color: p.primary),
                                    onPressed: () async {
                                      final editLines =
                                          List<MarketDraftOrderLine>.from(
                                              d.lines);
                                      final editNoteCtrl =
                                          TextEditingController(text: d.note);
                                      String? addArtId = _mkt.articles.isNotEmpty
                                          ? _mkt.articles.first.id
                                          : null;
                                      final addQtyCtrl =
                                          TextEditingController(text: '1');
                                      final addPuCtrl = TextEditingController(
                                        text: _mkt.articles.isNotEmpty
                                            ? _mkt.articles.first.retailPriceMru
                                                .toStringAsFixed(0)
                                            : '',
                                      );
                                      await showDialog<void>(
                                        context: ctx,
                                        builder: (cEdit) => StatefulBuilder(
                                          builder: (cEdit, setE) {
                                            final tot = editLines.fold<double>(
                                                0, (s, l) => s + l.lineTotalMru);
                                            return AlertDialog(
                                              backgroundColor: p.surface,
                                              title: Text(
                                                '✏️ Modifier ${d.docNumber} · ${d.customerName}',
                                                style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight:
                                                        FontWeight.w900),
                                              ),
                                              content: SizedBox(
                                                width: 560,
                                                child: SingleChildScrollView(
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      TextField(
                                                        controller:
                                                            editNoteCtrl,
                                                        decoration:
                                                            const InputDecoration(
                                                          labelText: 'Note',
                                                          isDense: true,
                                                        ),
                                                      ),
                                                      const SizedBox(
                                                          height: 10),
                                                      ...editLines
                                                          .asMap()
                                                          .entries
                                                          .map((entry) {
                                                        final idx = entry.key;
                                                        final ln = entry.value;
                                                        return Container(
                                                          margin:
                                                              const EdgeInsets
                                                                  .only(
                                                                  bottom: 6),
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                                  horizontal: 8,
                                                                  vertical: 6),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: p.surfaceAlt,
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        8),
                                                            border: Border.all(
                                                                color:
                                                                    p.border),
                                                          ),
                                                          child: Row(
                                                            children: [
                                                              Expanded(
                                                                flex: 4,
                                                                child: Text(
                                                                  ln.articleName,
                                                                  style: const TextStyle(
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w800,
                                                                      fontSize:
                                                                          12),
                                                                ),
                                                              ),
                                                              SizedBox(
                                                                width: 72,
                                                                child:
                                                                    TextFormField(
                                                                  key: ValueKey(
                                                                      'ed-q-${ln.articleId}-$idx'),
                                                                  initialValue: ln
                                                                      .qtyBase
                                                                      .toStringAsFixed(ln.qtyBase % 1 == 0
                                                                          ? 0
                                                                          : 2),
                                                                  keyboardType: const TextInputType
                                                                      .numberWithOptions(
                                                                      decimal:
                                                                          true),
                                                                  decoration:
                                                                      const InputDecoration(
                                                                    labelText:
                                                                        'Qté',
                                                                    isDense:
                                                                        true,
                                                                  ),
                                                                  onChanged:
                                                                      (v) {
                                                                    final q = double.tryParse(v
                                                                            .trim()
                                                                            .replaceAll(',', '.')) ??
                                                                        0;
                                                                    if (q > 0) {
                                                                      setE(() {
                                                                        editLines[idx] =
                                                                            MarketDraftOrderLine(
                                                                          articleId:
                                                                              ln.articleId,
                                                                          articleName:
                                                                              ln.articleName,
                                                                          sku: ln
                                                                              .sku,
                                                                          qtyBase:
                                                                              q,
                                                                          unitPriceMru:
                                                                              ln.unitPriceMru,
                                                                        );
                                                                      });
                                                                    }
                                                                  },
                                                                ),
                                                              ),
                                                              const SizedBox(
                                                                  width: 6),
                                                              SizedBox(
                                                                width: 82,
                                                                child:
                                                                    TextFormField(
                                                                  key: ValueKey(
                                                                      'ed-p-${ln.articleId}-$idx'),
                                                                  initialValue: ln
                                                                      .unitPriceMru
                                                                      .toStringAsFixed(
                                                                          0),
                                                                  keyboardType: const TextInputType
                                                                      .numberWithOptions(
                                                                      decimal:
                                                                          true),
                                                                  decoration:
                                                                      const InputDecoration(
                                                                    labelText:
                                                                        'P.U',
                                                                    isDense:
                                                                        true,
                                                                  ),
                                                                  onChanged:
                                                                      (v) {
                                                                    final pu = double.tryParse(v
                                                                            .trim()
                                                                            .replaceAll(',', '.')) ??
                                                                        0;
                                                                    if (pu >=
                                                                        0) {
                                                                      setE(() {
                                                                        editLines[idx] =
                                                                            MarketDraftOrderLine(
                                                                          articleId:
                                                                              ln.articleId,
                                                                          articleName:
                                                                              ln.articleName,
                                                                          sku: ln
                                                                              .sku,
                                                                          qtyBase:
                                                                              ln.qtyBase,
                                                                          unitPriceMru:
                                                                              pu,
                                                                        );
                                                                      });
                                                                    }
                                                                  },
                                                                ),
                                                              ),
                                                              const SizedBox(
                                                                  width: 6),
                                                              SizedBox(
                                                                width: 78,
                                                                child: Text(
                                                                  '${ln.lineTotalMru.toStringAsFixed(0)} MRU',
                                                                  textAlign:
                                                                      TextAlign
                                                                          .right,
                                                                  style: const TextStyle(
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w800,
                                                                      fontSize:
                                                                          11.5),
                                                                ),
                                                              ),
                                                              IconButton(
                                                                tooltip:
                                                                    'Retirer cet article',
                                                                icon: Icon(
                                                                    Icons
                                                                        .delete_outline_rounded,
                                                                    size: 18,
                                                                    color: p
                                                                        .danger),
                                                                onPressed: () =>
                                                                    setE(() =>
                                                                        editLines
                                                                            .removeAt(idx)),
                                                              ),
                                                            ],
                                                          ),
                                                        );
                                                      }),
                                                      const Divider(height: 16),
                                                      Row(
                                                        children: [
                                                          Expanded(
                                                            flex: 4,
                                                            child:
                                                                DropdownButtonFormField<
                                                                    String>(
                                                              initialValue:
                                                                  addArtId,
                                                              isExpanded: true,
                                                              isDense: true,
                                                              decoration:
                                                                  const InputDecoration(
                                                                labelText:
                                                                    '+ Ajouter article',
                                                              ),
                                                              items: _mkt
                                                                  .articles
                                                                  .map((a) =>
                                                                      DropdownMenuItem(
                                                                        value: a
                                                                            .id,
                                                                        child: Text(
                                                                            a.nameFr,
                                                                            overflow:
                                                                                TextOverflow.ellipsis),
                                                                      ))
                                                                  .toList(),
                                                              onChanged: (id) {
                                                                final f = _mkt
                                                                    .articles
                                                                    .where((a) =>
                                                                        a.id ==
                                                                        id)
                                                                    .firstOrNull;
                                                                setE(() {
                                                                  addArtId = id;
                                                                  if (f !=
                                                                      null) {
                                                                    addPuCtrl
                                                                        .text = f
                                                                            .retailPriceMru
                                                                            .toStringAsFixed(0);
                                                                  }
                                                                });
                                                              },
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                              width: 6),
                                                          SizedBox(
                                                            width: 64,
                                                            child: TextField(
                                                              controller:
                                                                  addQtyCtrl,
                                                              keyboardType: const TextInputType
                                                                  .numberWithOptions(
                                                                  decimal:
                                                                      true),
                                                              decoration:
                                                                  const InputDecoration(
                                                                labelText:
                                                                    'Qté',
                                                                isDense: true,
                                                              ),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                              width: 6),
                                                          SizedBox(
                                                            width: 72,
                                                            child: TextField(
                                                              controller:
                                                                  addPuCtrl,
                                                              keyboardType: const TextInputType
                                                                  .numberWithOptions(
                                                                  decimal:
                                                                      true),
                                                              decoration:
                                                                  const InputDecoration(
                                                                labelText:
                                                                    'P.U',
                                                                isDense: true,
                                                              ),
                                                            ),
                                                          ),
                                                          IconButton(
                                                            tooltip:
                                                                'Ajouter ligne',
                                                            icon: Icon(
                                                                Icons
                                                                    .add_circle_rounded,
                                                                color:
                                                                    p.primary),
                                                            onPressed: () {
                                                              final a = _mkt
                                                                  .articles
                                                                  .where((x) =>
                                                                      x.id ==
                                                                      addArtId)
                                                                  .firstOrNull;
                                                              final q = double.tryParse(addQtyCtrl
                                                                      .text
                                                                      .trim()
                                                                      .replaceAll(
                                                                          ',',
                                                                          '.')) ??
                                                                  0;
                                                              final pu = double.tryParse(addPuCtrl
                                                                      .text
                                                                      .trim()
                                                                      .replaceAll(
                                                                          ',',
                                                                          '.')) ??
                                                                  (a?.retailPriceMru ??
                                                                      0);
                                                              if (a == null ||
                                                                  q <= 0) {
                                                                return;
                                                              }
                                                              setE(() {
                                                                editLines.add(
                                                                  MarketDraftOrderLine(
                                                                    articleId:
                                                                        a.id,
                                                                    articleName:
                                                                        a.nameFr,
                                                                    sku: a.sku,
                                                                    qtyBase: q,
                                                                    unitPriceMru:
                                                                        pu,
                                                                  ),
                                                                );
                                                                addQtyCtrl
                                                                    .text = '1';
                                                              });
                                                            },
                                                          ),
                                                        ],
                                                      ),
                                                      const SizedBox(
                                                          height: 10),
                                                      Align(
                                                        alignment: Alignment
                                                            .centerRight,
                                                        child: Text(
                                                          'Nouveau Total : ${tot.toStringAsFixed(0)} MRU (${editLines.length} article(s))',
                                                          style: TextStyle(
                                                            fontWeight:
                                                                FontWeight.w900,
                                                            fontSize: 13.5,
                                                            color: p.primary,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.of(cEdit).pop(),
                                                  child: const Text('Annuler'),
                                                ),
                                                FilledButton.icon(
                                                  icon: const Icon(
                                                      Icons.save_rounded,
                                                      size: 16),
                                                  label: const Text(
                                                      'Enregistrer'),
                                                  onPressed: editLines.isEmpty
                                                      ? null
                                                      : () {
                                                          _mkt.updateDraftOrder(
                                                            d.id,
                                                            lines: editLines,
                                                            note: editNoteCtrl
                                                                .text,
                                                          );
                                                          Navigator.of(cEdit)
                                                              .pop();
                                                          setDlg(() {});
                                                          if (mounted) {
                                                            setState(() {});
                                                          }
                                                          _toast(
                                                              '✅ ${d.docNumber} mis à jour (${editLines.length} ligne(s)).');
                                                        },
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                      );
                                      editNoteCtrl.dispose();
                                      addQtyCtrl.dispose();
                                      addPuCtrl.dispose();
                                    },
                                  ),
                                  IconButton(
                                    tooltip: blShowPrices
                                        ? 'Imprimer BL A4 (avec prix)'
                                        : 'Imprimer BL A4 (sans prix)',
                                    icon: const Icon(Icons.print_outlined,
                                        size: 18, color: Color(0xFF0EA5E9)),
                                    onPressed: () => printDraftA4(d,
                                        showPrices: blShowPrices),
                                  ),
                                  FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF10B981),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 4),
                                    ),
                                    onPressed: () async {
                                      final staff =
                                          store.currentStaff?.name ?? 'Gérant';
                                      final isCredit411 =
                                          validatePayMode == 'CREDIT_411';
                                      // 1. Crée UNE SEULE vraie FACTURE officielle séquentielle dans Ventes & Clients -> Facturation Ventes
                                      //    (qui déduit le stock UNE SEULE FOIS via SALE_B2B et impute le Crédit 411 UNE SEULE FOIS sous le vrai nom client !)
                                      final invErr =
                                          await store.createRestoB2bInvoice(
                                        docType: 'FACTURE',
                                        clientName: d.customerName,
                                        clientPhone: d.customerPhone,
                                        totalTtcMru: d.totalMru,
                                        paidMru: isCredit411 ? 0 : d.totalMru,
                                        includeTva: false,
                                        payMethod: isCredit411
                                            ? 'À terme (Crédit Client)'
                                            : validatePayMode,
                                        notes:
                                            'Issu de ${d.docNumber}${d.note.isNotEmpty ? ' · ${d.note}' : ''}',
                                        items: d.lines
                                            .map((l) => RestoInvoiceLine(
                                                  articleId: l.articleId,
                                                  label: l.articleName,
                                                  qty: l.qtyBase,
                                                  unitPriceMru: l.unitPriceMru,
                                                ))
                                            .toList(),
                                      );
                                      if (invErr != null) {
                                        _toast(invErr, isError: true);
                                        return;
                                      }
                                      final assignedNum =
                                          store.restoInvoices.isNotEmpty
                                              ? store
                                                  .restoInvoices.first.docNumber
                                              : null;
                                      // 2. Marque le BL ouvert comme VALIDÉ sans double-déduction stock ni double vente/crédit !
                                      final validated = _mkt.validateDraftOrder(
                                        d.id,
                                        staffName: staff,
                                        paymentMode: validatePayMode,
                                        deductStockAndSales: false,
                                        assignedDocNumber: assignedNum,
                                      );

                                      setDlg(() {});
                                      if (mounted) setState(() {});
                                      if (validated != null) {
                                        printDraftA4(validated);
                                        _toast(
                                            '✅ Facture ${validated.docNumber} validée (${validated.totalMru.toStringAsFixed(0)} MRU) → visible dans Facturation Ventes & Compte Client 411.');
                                      }
                                    },
                                    child: const Text('Valider',
                                        style: TextStyle(fontSize: 11.5)),
                                  ),
                                  const SizedBox(width: 4),
                                  IconButton(
                                    tooltip: 'Annuler et libérer le stock',
                                    icon: Icon(Icons.cancel_outlined,
                                        size: 18, color: p.danger),
                                    onPressed: () {
                                      _mkt.cancelDraftOrder(d.id);
                                      setDlg(() {});
                                      if (mounted) setState(() {});
                                      _toast(
                                          '🔓 ${d.docNumber} annulé — Stock réservé libéré.');
                                    },
                                  ),
                                ],
                              ),
                            ),
                          )),
                  ],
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
    noteCtrl.dispose();
    qtyCtrl.dispose();
    unitPriceCtrl.dispose();
    docScanCtrl.dispose();
    initBlCtrl.dispose();
    initQuoteCtrl.dispose();
    initInvCtrl.dispose();
    lowMarginCtrl.dispose();
  }

  Widget _buildTaxonomyBrandsTab(PosPalette p) {
    final rayons = _mkt.rayons;
    final familles = _mkt.famillesOf(_selectedRayonId);
    final sousFamilles = _mkt.sousFamillesOf(_selectedFamilleId);
    final allFamillesCount = _mkt.famillesOf(null).length;
    final selectedRayonObj = _selectedRayonId == null
        ? null
        : rayons.where((r) => r.id == _selectedRayonId).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.download_rounded, size: 17),
                label: const Text('Export Familles (Excel)'),
                onPressed: () {
                  final csv =
                      MarketCsvReplenishService.exportFamiliesCsv(_mkt);
                  final ok =
                      downloadTextFile('fulltek_market_familles.csv', csv);
                  _toast(
                    ok
                        ? '✅ ${familles.length} famille(s) exportée(s) (.CSV Excel).'
                        : 'Téléchargement non disponible.',
                    isError: !ok,
                  );
                },
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0EA5E9),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.upload_file_rounded, size: 17),
                label: const Text('Import Familles (CSV)'),
                onPressed: () => _openCsvImportDialog(isFamilies: true),
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
        // Column 1: Familles (toujours créables directement, SANS obligation de Rayon !)
        Expanded(
          flex: 3,
          child: _taxonomyColumn(
            p: p,
            title: selectedRayonObj == null
                ? '1. Familles (${familles.length})'
                : '1. Familles (${familles.length} / $allFamillesCount · ${selectedRayonObj.nameFr})',
            onAdd: () =>
                _openTaxonomyDialog(level: 2, parentId: _selectedRayonId),
            items: familles,
            selectedId: _selectedFamilleId,
            onSelect: (id) => setState(() => _selectedFamilleId = id),
          ),
        ),
        const SizedBox(width: 10),
        // Column 2: Sous-Familles (Optionnel)
        Expanded(
          flex: 3,
          child: _taxonomyColumn(
            p: p,
            title: 'Sous-Familles (Optionnel · ${sousFamilles.length})',
            onAdd: _selectedFamilleId == null
                ? null
                : () => _openTaxonomyDialog(
                    level: 3, parentId: _selectedFamilleId),
            items: sousFamilles,
            selectedId: null,
            onSelect: (_) {},
          ),
        ),
        const SizedBox(width: 10),
        // Column 3: Rayons (100 % Optionnel — cliquer un rayon filtre ses familles, re-cliquer affiche toutes les familles)
        Expanded(
          flex: 3,
          child: _taxonomyColumn(
            p: p,
            title: 'Rayons (Optionnel · ${rayons.length})',
            onAdd: () => _openTaxonomyDialog(level: 1, parentId: null),
            items: rayons,
            selectedId: _selectedRayonId,
            onSelect: (id) {
              setState(() {
                _selectedRayonId = _selectedRayonId == id ? null : id;
                final fams = _mkt.famillesOf(_selectedRayonId);
                _selectedFamilleId = fams.isNotEmpty ? fams.first.id : null;
              });
            },
          ),
        ),
        const SizedBox(width: 10),
        // Column 4: Marques & Référentiel TVA RIM
        Expanded(
          flex: 3,
          child: Container(
            padding: const EdgeInsets.all(12),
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
                    Expanded(
                      child: Text(
                        '🏷️ Marques (Optionnel · ${_mkt.brands.length})',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            color: p.textPrimary),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Nouvelle Marque',
                      icon: Icon(Icons.add_circle_rounded,
                          color: p.primary, size: 22),
                      onPressed: () => _openBrandDialog(null),
                    ),
                  ],
                ),
                const Divider(height: 10),
                Expanded(
                  child: ListView.separated(
                    itemCount: _mkt.brands.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: p.border),
                    itemBuilder: (_, idx) {
                      final b = _mkt.brands[idx];
                      final cnt = _mkt.articleCountForBrand(b.id);
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(b.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12.5)),
                        subtitle: Text(
                            '${b.origin.isEmpty ? 'Origine N/A' : b.origin} · $cnt article(s)',
                            style:
                                TextStyle(fontSize: 11, color: p.textMuted)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit_rounded, size: 16),
                              onPressed: () => _openBrandDialog(b),
                            ),
                            IconButton(
                              icon: Icon(Icons.delete_outline_rounded,
                                  size: 16, color: p.danger),
                              onPressed: () {
                                final err = _mkt.deleteBrand(b.id);
                                if (err != null) {
                                  _toast(err, isError: true);
                                } else {
                                  _toast('✅ Marque « ${b.name} » supprimée.');
                                }
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const Divider(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('🇲🇷 Groupes TVA Mauritanie',
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 11.5,
                              color: p.textPrimary)),
                      const SizedBox(height: 4),
                      Text(
                        '• 0 % Exonéré : Riz, Huile, Sucre, Lait, Pain\n• 16 % Normal : Sodas, Hygiène, Importés',
                        style: TextStyle(fontSize: 10.5, color: p.textMuted),
                      ),
                    ],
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

  Widget _taxonomyColumn({
    required PosPalette p,
    required String title,
    required VoidCallback? onAdd,
    required List<MarketTaxonomyNode> items,
    required String? selectedId,
    required ValueChanged<String> onSelect,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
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
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: p.textPrimary),
                ),
              ),
              IconButton(
                tooltip: 'Ajouter',
                icon: Icon(Icons.add_circle_rounded,
                    color: onAdd != null ? p.primary : p.textMuted, size: 22),
                onPressed: onAdd,
              ),
            ],
          ),
          const Divider(height: 10),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text('Aucun élément',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                  )
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (_, idx) {
                      final n = items[idx];
                      final isSel = n.id == selectedId;
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onSelect(n.id),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: isSel
                                ? p.primary.withValues(alpha: 0.14)
                                : p.surfaceAlt,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isSel ? p.primary : p.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      n.nameFr,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                          color: p.textPrimary),
                                    ),
                                    Text(
                                      '${n.code} · TVA ${n.defaultVatPercent.toStringAsFixed(0)}% · Marge ${n.targetMarginPercent.toStringAsFixed(0)}%',
                                      style: TextStyle(
                                          fontSize: 10, color: p.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(4),
                                icon: const Icon(Icons.edit_rounded, size: 15),
                                onPressed: () => _openTaxonomyDialog(
                                  level: n.level,
                                  parentId: n.parentId,
                                  existing: n,
                                ),
                              ),
                              IconButton(
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(4),
                                icon: Icon(Icons.delete_outline_rounded,
                                    size: 15, color: p.danger),
                                onPressed: () {
                                  final err = _mkt.deleteTaxonomyNode(n.id);
                                  if (err != null) {
                                    _toast(err, isError: true);
                                  } else {
                                    _toast('✅ « ${n.nameFr} » supprimé.');
                                  }
                                },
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
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // DIALOGS : TAXONOMY, BRAND & 5-TAB SUPERMARKET ARTICLE MDM EDITOR
  // ═══════════════════════════════════════════════════════════════════════════

  Future<void> _openTaxonomyDialog({
    required int level,
    required String? parentId,
    MarketTaxonomyNode? existing,
  }) async {
    final p = FullTekThemes.paletteOf(context);
    final labelLvl =
        level == 1 ? 'Rayon' : (level == 2 ? 'Famille' : 'Sous-Famille');
    final codeCtrl = TextEditingController(
      text: existing?.code ?? _mkt.nextTaxonomyCode(level),
    );
    final frCtrl = TextEditingController(text: existing?.nameFr ?? '');
    final arCtrl = TextEditingController(text: existing?.nameAr ?? '');
    bool translating = false;
    double vat = existing?.defaultVatPercent ??
        (_mkt.nodeById(parentId)?.defaultVatPercent ?? 0.0);
    final marginCtrl = TextEditingController(
      text: (existing?.targetMarginPercent ??
              _mkt.nodeById(parentId)?.targetMarginPercent ??
              15.0)
          .toStringAsFixed(0),
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> translateTax({required bool toAr}) async {
            final src = toAr ? frCtrl.text.trim() : arCtrl.text.trim();
            if (src.isEmpty || translating) return;
            setD(() => translating = true);
            final res = await widget.store.translateMenuText(
              src,
              sourceLang: toAr ? 'fr' : 'ar',
              targetLang: toAr ? 'ar' : 'fr',
            );
            if (!ctx.mounted) return;
            setD(() {
              translating = false;
              if (res != null && res.isNotEmpty) {
                if (toAr) {
                  arCtrl.text = res;
                } else {
                  frCtrl.text = res;
                }
              }
            });
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Text(existing == null
                ? (level == 1
                    ? 'Nouveau Rayon (Optionnel)'
                    : (level == 2
                        ? 'Nouvelle Famille'
                        : 'Nouvelle Sous-Famille (Optionnel)'))
                : 'Modifier $labelLvl · ${existing.code}'),
            content: SizedBox(
              width: 450,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: codeCtrl,
                    decoration: InputDecoration(
                      labelText: 'Référence $labelLvl (auto) *',
                      prefixIcon: const Icon(Icons.tag_rounded, size: 18),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: frCtrl,
                          autofocus: true,
                          decoration: InputDecoration(
                              labelText: 'Nom $labelLvl (FR) *',
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'Traduire automatiquement FR → AR (IA)',
                        child: IconButton.filledTonal(
                          onPressed: translating
                              ? null
                              : () => translateTax(toAr: true),
                          icon: translating
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.auto_awesome_rounded,
                                  size: 18),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: arCtrl,
                          textDirection: TextDirection.rtl,
                          decoration: InputDecoration(
                              labelText: 'Nom $labelLvl (AR)', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'Traduire automatiquement AR → FR (IA)',
                        child: IconButton.filledTonal(
                          onPressed: translating
                              ? null
                              : () => translateTax(toAr: false),
                          icon: const Icon(Icons.translate_rounded, size: 18),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<double>(
                          initialValue: (vat == 0 || vat == 16) ? vat : 0,
                          isDense: true,
                          decoration: const InputDecoration(
                              labelText: 'TVA par défaut', isDense: true),
                          items: const [
                            DropdownMenuItem(
                                value: 0.0, child: Text('0 % (Exonéré RIM)')),
                            DropdownMenuItem(
                                value: 16.0, child: Text('16 % (Normal RIM)')),
                          ],
                          onChanged: (v) => setD(() => vat = v ?? 0.0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: marginCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Marge cible (%)',
                            suffixText: '%',
                            isDense: true,
                          ),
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
              FilledButton(
                onPressed: () {
                  if (frCtrl.text.trim().isEmpty) return;
                  _mkt.upsertTaxonomyNode(
                    existingId: existing?.id,
                    code: codeCtrl.text.trim(),
                    nameFr: frCtrl.text.trim(),
                    nameAr: arCtrl.text.trim(),
                    level: level,
                    parentId: parentId,
                    defaultVatPercent: vat,
                    targetMarginPercent:
                        double.tryParse(marginCtrl.text.trim()) ?? 15.0,
                  );
                  Navigator.of(ctx).pop();
                  _toast('✅ $labelLvl (${codeCtrl.text.trim()}) enregistré.');
                },
                child: const Text('Enregistrer'),
              ),
            ],
          );
        },
      ),
    );
    codeCtrl.dispose();
    frCtrl.dispose();
    arCtrl.dispose();
    marginCtrl.dispose();
  }

  Future<void> _openBrandDialog(MarketBrand? existing) async {
    final p = FullTekThemes.paletteOf(context);
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final origCtrl =
        TextEditingController(text: existing?.origin ?? 'Mauritanie');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(existing == null
            ? '🏷️ Nouvelle Marque'
            : 'Modifier Marque · ${existing.name}'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                    labelText: 'Nom de la marque *', isDense: true),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: origCtrl,
                decoration: const InputDecoration(
                    labelText: 'Origine / Pays', isDense: true),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              _mkt.upsertBrand(
                existingId: existing?.id,
                name: nameCtrl.text.trim(),
                origin: origCtrl.text.trim(),
              );
              Navigator.of(ctx).pop();
              _toast('✅ Marque enregistrée.');
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    origCtrl.dispose();
  }

  /// Complete 5-Tab Supermarket Product Master Data (Fiche Article Pro) Dialog.
  Future<void> _openArticleEditorDialog(MarketArticle? existing) async {
    final p = FullTekThemes.paletteOf(context);

    // Tab 1 controllers
    final skuCtrl = TextEditingController(text: existing?.sku ?? _mkt.nextSku);
    final nameFrCtrl = TextEditingController(text: existing?.nameFr ?? '');
    final nameArCtrl = TextEditingController(text: existing?.nameAr ?? '');
    final initNameFr = (existing?.nameFr ?? '').trim();
    final initAutoShort =
        initNameFr.length > 24 ? initNameFr.substring(0, 24) : initNameFr;
    final shortCtrl = TextEditingController(
      text: (existing?.shortTicketLabel.trim().isNotEmpty ?? false)
          ? existing!.shortTicketLabel
          : initAutoShort,
    );
    bool shortManuallyEdited = existing != null &&
        existing.shortTicketLabel.trim().isNotEmpty &&
        existing.shortTicketLabel.trim() != initAutoShort;
    final photoCtrl =
        TextEditingController(text: existing?.photoUrl ?? '');
    String? rayonId = existing?.rayonId ??
        (_mkt.rayons.isNotEmpty ? _mkt.rayons.first.id : null);
    String? familleId = existing?.familleId;
    String? sousFamilleId = existing?.sousFamilleId;
    String? brandId = existing?.brandId;
    String articleType = existing?.articleType ?? 'STANDARD';
    String status = existing?.status ?? 'ACTIVE';

    // Tab 2 controllers (Barcodes, PLU, Multi-UoM)
    final eanCtrl =
        TextEditingController(text: existing?.primaryBarcode ?? '');
    final aliasCtrl =
        TextEditingController(text: existing?.aliasBarcodes.join(', ') ?? '');
    final pluCtrl = TextEditingController(text: existing?.pluCode ?? '');
    String baseUnit = existing?.baseUnit ?? 'pcs';
    final packagings = List<MarketPackagingUnit>.from(
        existing?.packagings ?? const <MarketPackagingUnit>[]);

    // Tab 3 controllers (Pricing, Margin, VAT, Wholesale)
    final buyCtrl = TextEditingController(
        text: existing != null && existing.purchasePriceHtMru > 0
            ? existing.purchasePriceHtMru.toStringAsFixed(0)
            : '0');
    final pmpCtrl = TextEditingController(
        text: existing != null && existing.pmpCostMru > 0
            ? existing.pmpCostMru.toStringAsFixed(0)
            : '0');
    final vatCtrl = TextEditingController(
        text: (existing?.vatPercent ??
                _mkt.nodeById(rayonId)?.defaultVatPercent ??
                0.0)
            .toStringAsFixed(0));
    final retailCtrl = TextEditingController(
        text: existing != null ? existing.retailPriceMru.toStringAsFixed(0) : '');
    final semiPriceCtrl = TextEditingController(
        text: existing != null && existing.semiWholesalePriceMru > 0
            ? existing.semiWholesalePriceMru.toStringAsFixed(0)
            : '0');
    final semiQtyCtrl = TextEditingController(
        text: (existing?.semiWholesaleMinQty ?? 6).toStringAsFixed(0));
    final wholePriceCtrl = TextEditingController(
        text: existing != null && existing.wholesalePriceMru > 0
            ? existing.wholesalePriceMru.toStringAsFixed(0)
            : '0');
    final wholeQtyCtrl = TextEditingController(
        text: (existing?.wholesaleMinQty ?? 24).toStringAsFixed(0));
    final semiLabelCtrl =
        TextEditingController(text: existing?.semiWholesaleLabel ?? '');
    final wholeLabelCtrl =
        TextEditingController(text: existing?.wholesaleLabel ?? '');
    bool allowOpenPrice = existing?.allowOpenPrice ?? false;
    bool allowDiscount = existing?.allowDiscount ?? true;

    // Tab 4 controllers (Stock, DLC, Shelf)
    bool trackStock = existing?.trackStock ?? true;
    final stockCtrl = TextEditingController(
        text: (existing?.currentStockBaseUnit ?? 0).toStringAsFixed(0));
    final minStockCtrl = TextEditingController(
        text: (existing?.minStockAlert ?? 5).toStringAsFixed(0));
    final maxStockCtrl = TextEditingController(
        text: (existing?.maxStockTarget ?? 50).toStringAsFixed(0));
    final aisleCtrl =
        TextEditingController(text: existing?.aisleLocation ?? '');
    String storageZone = existing?.storageZone ?? 'AMBIENT';
    bool isPerishable = existing?.isPerishable ?? false;
    final expiryDaysCtrl = TextEditingController(
        text: '${existing?.expiryAlertDays ?? 15}');
    final existingLots =
        existing != null ? _mkt.lotsForArticle(existing.id) : const [];
    DateTime? selectedExpiryDate = existing?.defaultExpiryDate ??
        (existingLots.isNotEmpty ? existingLots.first.expiryDate : null);
    final initialLotCtrl = TextEditingController(
        text: existingLots.isNotEmpty ? existingLots.first.lotNumber : '');

    // Tab 5 (Suppliers)
    final suppliers = List<MarketSupplierLink>.from(
        existing?.suppliers ?? const <MarketSupplierLink>[]);

    // Tab 6 (Liens entre Articles : Kit / Consigne / Dégroupage / Vente Croisée)
    final linkedArticles = List<MarketArticleLink>.from(
        existing?.linkedArticles ?? const <MarketArticleLink>[]);
    String newLinkType = 'KIT';
    String? newLinkTargetId;
    final newLinkQtyCtrl = TextEditingController(text: '1');

    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final fams = _mkt.famillesOf(rayonId);
          if (familleId != null && !fams.any((f) => f.id == familleId)) {
            familleId = null;
          }
          final sFams = _mkt.sousFamillesOf(familleId);
          if (sousFamilleId != null &&
              !sFams.any((sf) => sf.id == sousFamilleId)) {
            sousFamilleId = null;
          }

          final curBuy = double.tryParse(buyCtrl.text.trim()) ?? 0;
          final curPmp = double.tryParse(pmpCtrl.text.trim()) ?? 0;
          final effCost = curPmp > 0 ? curPmp : curBuy;
          final curVat = double.tryParse(vatCtrl.text.trim()) ?? 0;
          final curRetail = double.tryParse(retailCtrl.text.trim()) ?? 0;
          final retailHt =
              curVat > 0 ? curRetail / (1 + curVat / 100.0) : curRetail;
          final marginMru = retailHt - effCost;
          final marginPct =
              retailHt > 0 ? (marginMru / retailHt) * 100.0 : 0.0;
          final atLoss = effCost > 0 && retailHt < effCost - 0.001;
          final targetM = _mkt.nodeById(sousFamilleId)?.targetMarginPercent ??
              _mkt.nodeById(familleId)?.targetMarginPercent ??
              _mkt.nodeById(rayonId)?.targetMarginPercent ??
              12.0;

          return DefaultTabController(
            length: 6,
            child: Builder(
              builder: (tabCtx) => Focus(
                onKeyEvent: (_, ev) {
                  if (ev is! KeyDownEvent) return KeyEventResult.ignored;
                  final lk = ev.logicalKey;
                  final pk = ev.physicalKey;
                  if (lk == LogicalKeyboardKey.escape ||
                      pk == PhysicalKeyboardKey.escape) {
                    Navigator.of(ctx).pop();
                    return KeyEventResult.handled;
                  }
                  final alt = HardwareKeyboard.instance.isAltPressed;
                  final ctrl = HardwareKeyboard.instance.isControlPressed;
                  final tc = DefaultTabController.maybeOf(tabCtx);
                  if (tc != null && (alt || ctrl)) {
                    if (lk == LogicalKeyboardKey.arrowRight ||
                        pk == PhysicalKeyboardKey.arrowRight) {
                      tc.animateTo((tc.index + 1) % 6);
                      return KeyEventResult.handled;
                    }
                    if (lk == LogicalKeyboardKey.arrowLeft ||
                        pk == PhysicalKeyboardKey.arrowLeft) {
                      tc.animateTo((tc.index + 5) % 6);
                      return KeyEventResult.handled;
                    }
                    if (alt && !ctrl) {
                      if (pk == PhysicalKeyboardKey.digit1 ||
                          lk == LogicalKeyboardKey.digit1) {
                        tc.animateTo(0);
                        return KeyEventResult.handled;
                      }
                      if (pk == PhysicalKeyboardKey.digit2 ||
                          lk == LogicalKeyboardKey.digit2) {
                        tc.animateTo(1);
                        return KeyEventResult.handled;
                      }
                      if (pk == PhysicalKeyboardKey.digit3 ||
                          lk == LogicalKeyboardKey.digit3) {
                        tc.animateTo(2);
                        return KeyEventResult.handled;
                      }
                      if (pk == PhysicalKeyboardKey.digit4 ||
                          lk == LogicalKeyboardKey.digit4) {
                        tc.animateTo(3);
                        return KeyEventResult.handled;
                      }
                      if (pk == PhysicalKeyboardKey.digit5 ||
                          lk == LogicalKeyboardKey.digit5) {
                        tc.animateTo(4);
                        return KeyEventResult.handled;
                      }
                      if (pk == PhysicalKeyboardKey.digit6 ||
                          lk == LogicalKeyboardKey.digit6) {
                        tc.animateTo(5);
                        return KeyEventResult.handled;
                      }
                    }
                  }
                  return KeyEventResult.ignored;
                },
                child: AlertDialog(
              backgroundColor: p.surface,
              title: Row(
                children: [
                  Icon(Icons.inventory_2_rounded, color: p.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      existing == null
                          ? 'Nouvelle Fiche Article Supermarché Pro'
                          : 'Fiche Article · ${existing.sku} (${existing.nameFr})',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 660,
                height: 450,
                child: Column(
                  children: [
                    TabBar(
                      isScrollable: true,
                      labelColor: p.primary,
                      unselectedLabelColor: p.textMuted,
                      indicatorColor: p.primary,
                      tabs: const [
                        Tab(text: '1. Identification'),
                        Tab(text: '2. Codes-Barres & Packs'),
                        Tab(text: '3. Prix, Marges & TVA'),
                        Tab(text: '4. Stock, DLC & Rayon'),
                        Tab(text: '5. Fournisseurs'),
                        Tab(text: '6. Liens & Kits'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: TabBarView(
                        children: [
                          // ── TAB 1 : IDENTIFICATION ──────────────────────
                          SingleChildScrollView(
                            padding: const EdgeInsets.only(top: 10),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
                                      child: TextField(
                                        controller: skuCtrl,
                                        readOnly: existing != null,
                                        decoration: InputDecoration(
                                          labelText: existing != null
                                              ? 'Réf. SKU (verrouillée)'
                                              : 'Code SKU *',
                                          suffixIcon: existing != null
                                              ? const Icon(Icons.lock_rounded,
                                                  size: 16)
                                              : null,
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 3,
                                      child: DropdownButtonFormField<String>(
                                        initialValue: articleType,
                                        isDense: true,
                                        decoration: const InputDecoration(
                                            labelText: 'Type Article',
                                            isDense: true),
                                        items: const [
                                          DropdownMenuItem(
                                              value: 'STANDARD',
                                              child: Text(
                                                  'Standard (Code-Barres)')),
                                          DropdownMenuItem(
                                              value: 'WEIGHED',
                                              child: Text(
                                                  'Pesé (Balance PLU / Kg)')),
                                          DropdownMenuItem(
                                              value: 'SERVICE',
                                              child: Text(
                                                  'Service / Recharge / Consigne')),
                                        ],
                                        onChanged: (v) => setD(() {
                                          articleType = v ?? 'STANDARD';
                                          if (articleType == 'WEIGHED') {
                                            baseUnit = 'kg';
                                          }
                                        }),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 2,
                                      child: DropdownButtonFormField<String>(
                                        initialValue: status,
                                        isDense: true,
                                        decoration: const InputDecoration(
                                            labelText: 'Statut', isDense: true),
                                        items: const [
                                          DropdownMenuItem(
                                              value: 'ACTIVE',
                                              child: Text('Actif')),
                                          DropdownMenuItem(
                                              value: 'DORMANT',
                                              child: Text('En sommeil')),
                                          DropdownMenuItem(
                                              value: 'BLOCKED',
                                              child: Text('Bloqué')),
                                        ],
                                        onChanged: (v) =>
                                            setD(() => status = v ?? 'ACTIVE'),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: nameFrCtrl,
                                        onChanged: (val) {
                                          if (!shortManuallyEdited) {
                                            final clean = val.trim();
                                            shortCtrl.text = clean.length > 24
                                                ? clean.substring(0, 24)
                                                : clean;
                                          }
                                        },
                                        decoration: const InputDecoration(
                                            labelText: 'Désignation FR *',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Tooltip(
                                      message:
                                          'Traduire FR → AR automatiquement (IA)',
                                      child: IconButton.filledTonal(
                                        onPressed: () async {
                                          final src = nameFrCtrl.text.trim();
                                          if (src.isEmpty) return;
                                          final tr = await widget.store
                                              .translateMenuText(
                                            src,
                                            sourceLang: 'fr',
                                            targetLang: 'ar',
                                          );
                                          if (tr != null && tr.isNotEmpty) {
                                            setD(() => nameArCtrl.text = tr);
                                          }
                                        },
                                        icon: const Icon(
                                            Icons.auto_awesome_rounded,
                                            size: 17),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: TextField(
                                        controller: nameArCtrl,
                                        textDirection: TextDirection.rtl,
                                        decoration: const InputDecoration(
                                            labelText: 'Désignation AR',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Tooltip(
                                      message:
                                          'Traduire AR → FR automatiquement (IA)',
                                      child: IconButton.filledTonal(
                                        onPressed: () async {
                                          final src = nameArCtrl.text.trim();
                                          if (src.isEmpty) return;
                                          final tr = await widget.store
                                              .translateMenuText(
                                            src,
                                            sourceLang: 'ar',
                                            targetLang: 'fr',
                                          );
                                          if (tr != null && tr.isNotEmpty) {
                                            setD(() {
                                              nameFrCtrl.text = tr;
                                              if (!shortManuallyEdited) {
                                                final clean = tr.trim();
                                                shortCtrl.text =
                                                    clean.length > 24
                                                        ? clean.substring(0, 24)
                                                        : clean;
                                              }
                                            });
                                          }
                                        },
                                        icon: const Icon(
                                            Icons.translate_rounded,
                                            size: 17),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: shortCtrl,
                                        maxLength: 24,
                                        onChanged: (v) {
                                          shortManuallyEdited =
                                              v.trim().isNotEmpty;
                                        },
                                        decoration: const InputDecoration(
                                            labelText:
                                                'Libellé court Ticket 80mm (auto)',
                                            counterText: '',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: DropdownButtonFormField<String?>(
                                              initialValue: brandId,
                                              isDense: true,
                                              decoration: const InputDecoration(
                                                  labelText: 'Marque (Optionnel)',
                                                  isDense: true),
                                              items: [
                                                const DropdownMenuItem<String?>(
                                                    value: null,
                                                    child: Text('— Sans marque —')),
                                                ..._mkt.brands.map((b) =>
                                                    DropdownMenuItem<String?>(
                                                        value: b.id,
                                                        child: Text(b.name))),
                                              ],
                                              onChanged: (v) =>
                                                  setD(() => brandId = v),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          IconButton(
                                            tooltip: 'Nouvelle Marque',
                                            visualDensity: VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 32, minHeight: 36),
                                            style: IconButton.styleFrom(
                                              backgroundColor: p.primary
                                                  .withValues(alpha: 0.12),
                                              foregroundColor: p.primary,
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                            ),
                                            icon: const Icon(Icons.add_rounded,
                                                size: 18),
                                            onPressed: () async {
                                              final nameCtrl =
                                                  TextEditingController();
                                              final created =
                                                  await showDialog<String>(
                                                context: ctx,
                                                builder: (dCtx) => AlertDialog(
                                                  backgroundColor: p.surface,
                                                  title: const Text(
                                                      'Nouvelle Marque',
                                                      style: TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w900)),
                                                  content: TextField(
                                                    controller: nameCtrl,
                                                    autofocus: true,
                                                    decoration:
                                                        const InputDecoration(
                                                            labelText:
                                                                'Nom de la marque *',
                                                            isDense: true),
                                                    onSubmitted: (_) =>
                                                        Navigator.of(dCtx).pop(
                                                            nameCtrl.text
                                                                .trim()),
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                        onPressed: () =>
                                                            Navigator.of(dCtx)
                                                                .pop(),
                                                        child: const Text(
                                                            'Annuler')),
                                                    FilledButton(
                                                        onPressed: () =>
                                                            Navigator.of(dCtx)
                                                                .pop(nameCtrl
                                                                    .text
                                                                    .trim()),
                                                        child: const Text(
                                                            'Ajouter')),
                                                  ],
                                                ),
                                              );
                                              nameCtrl.dispose();
                                              if (created != null &&
                                                  created.isNotEmpty) {
                                                final b = _mkt.upsertBrand(
                                                    name: created);
                                                setD(() => brandId = b.id);
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: DropdownButtonFormField<String?>(
                                              initialValue: familleId,
                                              isDense: true,
                                              decoration: const InputDecoration(
                                                  labelText: 'Famille',
                                                  isDense: true),
                                              items: [
                                                const DropdownMenuItem<String?>(
                                                    value: null,
                                                    child: Text('— Aucune —')),
                                                ...fams.map((f) =>
                                                    DropdownMenuItem<String?>(
                                                      value: f.id,
                                                      child: Text(f.nameFr,
                                                          overflow: TextOverflow
                                                              .ellipsis),
                                                    )),
                                              ],
                                              onChanged: (v) => setD(() {
                                                familleId = v;
                                                sousFamilleId = null;
                                                final node = _mkt.nodeById(v);
                                                if (node != null) {
                                                  if (node.parentId != null &&
                                                      node.parentId!
                                                          .isNotEmpty) {
                                                    rayonId = node.parentId;
                                                  }
                                                  vatCtrl.text = node
                                                      .defaultVatPercent
                                                      .toStringAsFixed(0);
                                                }
                                              }),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          IconButton(
                                            tooltip: 'Nouvelle Famille',
                                            visualDensity: VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 32, minHeight: 36),
                                            style: IconButton.styleFrom(
                                              backgroundColor: p.primary
                                                  .withValues(alpha: 0.14),
                                              foregroundColor: p.primary,
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                            ),
                                            icon: const Icon(Icons.add_rounded,
                                                size: 18),
                                            onPressed: () async {
                                              final frCtrl =
                                                  TextEditingController();
                                              final arCtrl =
                                                  TextEditingController();
                                              final ok = await showDialog<bool>(
                                                context: ctx,
                                                builder: (dCtx) => AlertDialog(
                                                  backgroundColor: p.surface,
                                                  title: const Text(
                                                      'Nouvelle Famille',
                                                      style: TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w900)),
                                                  content: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      TextField(
                                                        controller: frCtrl,
                                                        autofocus: true,
                                                        decoration:
                                                            const InputDecoration(
                                                                labelText:
                                                                    'Nom Famille (FR) *',
                                                                hintText:
                                                                    'Ex: Fruits & Légumes',
                                                                isDense: true),
                                                        onSubmitted: (_) =>
                                                            Navigator.of(dCtx)
                                                                .pop(true),
                                                      ),
                                                      const SizedBox(height: 8),
                                                      TextField(
                                                        controller: arCtrl,
                                                        textDirection:
                                                            TextDirection.rtl,
                                                        decoration:
                                                            const InputDecoration(
                                                                labelText:
                                                                    'Nom Arabe (Optionnel)',
                                                                isDense: true),
                                                      ),
                                                    ],
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                        onPressed: () =>
                                                            Navigator.of(dCtx)
                                                                .pop(false),
                                                        child: const Text(
                                                            'Annuler')),
                                                    FilledButton(
                                                        onPressed: () =>
                                                            Navigator.of(dCtx)
                                                                .pop(true),
                                                        child: const Text(
                                                            'Créer')),
                                                  ],
                                                ),
                                              );
                                              final nameFr = frCtrl.text.trim();
                                              final nameAr = arCtrl.text.trim();
                                              frCtrl.dispose();
                                              arCtrl.dispose();
                                              if (ok == true &&
                                                  nameFr.isNotEmpty) {
                                                final node =
                                                    _mkt.upsertTaxonomyNode(
                                                  nameFr: nameFr,
                                                  nameAr: nameAr,
                                                  level: 2,
                                                  parentId: rayonId,
                                                );
                                                setD(() {
                                                  familleId = node.id;
                                                  sousFamilleId = null;
                                                });
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: DropdownButtonFormField<String?>(
                                              initialValue: sousFamilleId,
                                              isDense: true,
                                              decoration: const InputDecoration(
                                                  labelText:
                                                      'Sous-Famille (Opt.)',
                                                  isDense: true),
                                              items: [
                                                const DropdownMenuItem<String?>(
                                                    value: null,
                                                    child: Text('— Aucune —')),
                                                ...sFams.map((sf) =>
                                                    DropdownMenuItem<String?>(
                                                      value: sf.id,
                                                      child: Text(sf.nameFr,
                                                          overflow: TextOverflow
                                                              .ellipsis),
                                                    )),
                                              ],
                                              onChanged: (v) => setD(
                                                  () => sousFamilleId = v),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          IconButton(
                                            tooltip: 'Nouvelle Sous-Famille',
                                            visualDensity: VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 32, minHeight: 36),
                                            style: IconButton.styleFrom(
                                              backgroundColor: p.primary
                                                  .withValues(alpha: 0.12),
                                              foregroundColor: p.primary,
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                            ),
                                            icon: const Icon(Icons.add_rounded,
                                                size: 18),
                                            onPressed: () async {
                                              final frCtrl =
                                                  TextEditingController();
                                              final created =
                                                  await showDialog<String>(
                                                context: ctx,
                                                builder: (dCtx) => AlertDialog(
                                                  backgroundColor: p.surface,
                                                  title: const Text(
                                                      'Nouvelle Sous-Famille',
                                                      style: TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w900)),
                                                  content: TextField(
                                                    controller: frCtrl,
                                                    autofocus: true,
                                                    decoration:
                                                        const InputDecoration(
                                                            labelText:
                                                                'Nom Sous-Famille *',
                                                            isDense: true),
                                                    onSubmitted: (_) =>
                                                        Navigator.of(dCtx).pop(
                                                            frCtrl.text.trim()),
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                        onPressed: () =>
                                                            Navigator.of(dCtx)
                                                                .pop(),
                                                        child: const Text(
                                                            'Annuler')),
                                                    FilledButton(
                                                        onPressed: () =>
                                                            Navigator.of(dCtx)
                                                                .pop(frCtrl.text
                                                                    .trim()),
                                                        child: const Text(
                                                            'Créer')),
                                                  ],
                                                ),
                                              );
                                              frCtrl.dispose();
                                              if (created != null &&
                                                  created.isNotEmpty) {
                                                final node =
                                                    _mkt.upsertTaxonomyNode(
                                                  nameFr: created,
                                                  level: 3,
                                                  parentId: familleId,
                                                );
                                                setD(() =>
                                                    sousFamilleId = node.id);
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: DropdownButtonFormField<String?>(
                                              initialValue: rayonId,
                                              isDense: true,
                                              decoration: const InputDecoration(
                                                  labelText: 'Rayon (Optionnel)',
                                                  isDense: true),
                                              items: [
                                                const DropdownMenuItem<String?>(
                                                    value: null,
                                                    child: Text('— Aucun —')),
                                                ..._mkt.rayons.map((r) =>
                                                    DropdownMenuItem<String?>(
                                                      value: r.id,
                                                      child: Text(r.nameFr,
                                                          overflow: TextOverflow
                                                              .ellipsis),
                                                    )),
                                              ],
                                              onChanged: (v) => setD(() {
                                                rayonId = v;
                                                final node = _mkt.nodeById(v);
                                                if (node != null) {
                                                  vatCtrl.text = node
                                                      .defaultVatPercent
                                                      .toStringAsFixed(0);
                                                }
                                              }),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          IconButton(
                                            tooltip: 'Nouveau Rayon',
                                            visualDensity: VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 32, minHeight: 36),
                                            style: IconButton.styleFrom(
                                              backgroundColor: p.primary
                                                  .withValues(alpha: 0.12),
                                              foregroundColor: p.primary,
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                            ),
                                            icon: const Icon(Icons.add_rounded,
                                                size: 18),
                                            onPressed: () async {
                                              final frCtrl =
                                                  TextEditingController();
                                              final created =
                                                  await showDialog<String>(
                                                context: ctx,
                                                builder: (dCtx) => AlertDialog(
                                                  backgroundColor: p.surface,
                                                  title: const Text(
                                                      'Nouveau Rayon',
                                                      style: TextStyle(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w900)),
                                                  content: TextField(
                                                    controller: frCtrl,
                                                    autofocus: true,
                                                    decoration:
                                                        const InputDecoration(
                                                            labelText:
                                                                'Nom du Rayon *',
                                                            isDense: true),
                                                    onSubmitted: (_) =>
                                                        Navigator.of(dCtx).pop(
                                                            frCtrl.text.trim()),
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                        onPressed: () =>
                                                            Navigator.of(dCtx)
                                                                .pop(),
                                                        child: const Text(
                                                            'Annuler')),
                                                    FilledButton(
                                                        onPressed: () =>
                                                            Navigator.of(dCtx)
                                                                .pop(frCtrl.text
                                                                    .trim()),
                                                        child: const Text(
                                                            'Créer')),
                                                  ],
                                                ),
                                              );
                                              frCtrl.dispose();
                                              if (created != null &&
                                                  created.isNotEmpty) {
                                                final node =
                                                    _mkt.upsertTaxonomyNode(
                                                  nameFr: created,
                                                  level: 1,
                                                );
                                                setD(() => rayonId = node.id);
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    SizedBox(
                                      width: 48,
                                      height: 44,
                                      child: DishImage(
                                        imageUrl: photoCtrl.text.trim(),
                                        fallbackIcon: '📦',
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: photoCtrl,
                                        onChanged: (_) => setD(() {}),
                                        decoration: InputDecoration(
                                          labelText:
                                              'Photo produit (URL ou PC)',
                                          isDense: true,
                                          suffixIcon: photoCtrl.text.isNotEmpty
                                              ? IconButton(
                                                  icon: const Icon(Icons.clear,
                                                      size: 16),
                                                  onPressed: () => setD(
                                                      () => photoCtrl.clear()),
                                                )
                                              : null,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    OutlinedButton.icon(
                                      icon: const Icon(
                                          Icons.folder_open_rounded,
                                          size: 16),
                                      label: const Text('Parcourir',
                                          style: TextStyle(fontSize: 11.5)),
                                      onPressed: () async {
                                        final picked =
                                            await pickLogoImageDataUrl();
                                        if (picked != null &&
                                            picked.isNotEmpty &&
                                            picked != '__TOO_LARGE__') {
                                          setD(() => photoCtrl.text = picked);
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // ── TAB 2 : BARCODES, PLU & MULTI-UOM ───────────
                          SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: TextField(
                                        controller: eanCtrl,
                                        decoration: const InputDecoration(
                                            labelText:
                                                'Code-barres principal (EAN-13)',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.auto_awesome,
                                          size: 16),
                                      label: const Text('Générer EAN-13'),
                                      onPressed: () {
                                        setD(() {
                                          eanCtrl.text = generateInternalEan13(
                                              DateTime.now()
                                                  .millisecondsSinceEpoch);
                                        });
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
                                      child: TextField(
                                        controller: aliasCtrl,
                                        decoration: const InputDecoration(
                                          labelText:
                                              'Codes-barres Alias (séparés par virgule)',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: pluCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                          labelText: 'PLU Balance (4-5 ch.)',
                                          hintText: 'Ex: 0105',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: DropdownButtonFormField<String>(
                                        initialValue: kMarketUnitsOfMeasure
                                                .contains(baseUnit)
                                            ? baseUnit
                                            : 'pcs',
                                        isDense: true,
                                        decoration: const InputDecoration(
                                            labelText: 'Unité Base',
                                            isDense: true),
                                        items: kMarketUnitsOfMeasure
                                            .map((u) => DropdownMenuItem(
                                                value: u, child: Text(u)))
                                            .toList(),
                                        onChanged: (v) =>
                                            setD(() => baseUnit = v ?? 'pcs'),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '📦 Multi-Conditionnements (Packs / Cartons)',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12.5,
                                            color: p.textPrimary),
                                      ),
                                    ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.add_rounded,
                                          size: 16),
                                      label: const Text('+ Ajouter Pack/Carton'),
                                      onPressed: () async {
                                        final pk =
                                            await _openAddPackagingDialog(p);
                                        if (pk != null) {
                                          setD(() => packagings.add(pk));
                                        }
                                      },
                                    ),
                                  ],
                                ),
                                if (packagings.isEmpty)
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: p.surfaceAlt,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'Aucun conditionnement supplémentaire. Ajoutez par ex. « Pack de 6 » ou « Carton de 24 » avec son propre code-barres.',
                                      style: TextStyle(
                                          fontSize: 11.5, color: p.textMuted),
                                    ),
                                  )
                                else
                                  ...packagings.map((pk) => Card(
                                        color: p.surfaceAlt,
                                        margin:
                                            const EdgeInsets.only(bottom: 6),
                                        child: ListTile(
                                          dense: true,
                                          title: Text(
                                            '${pk.label}${pk.labelAr.isNotEmpty ? ' · ${pk.labelAr}' : ''} (×${pk.conversionFactor.toStringAsFixed(0)} $baseUnit) — ${pk.sellingPriceMru.toStringAsFixed(0)} MRU',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12),
                                          ),
                                          subtitle: Text(
                                            'EAN: ${pk.barcode.isEmpty ? 'Aucun' : pk.barcode}',
                                            style: const TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 11),
                                          ),
                                          trailing: IconButton(
                                            icon: Icon(
                                                Icons.delete_outline_rounded,
                                                size: 17,
                                                color: p.danger),
                                            onPressed: () => setD(() =>
                                                packagings.removeWhere(
                                                    (x) => x.id == pk.id)),
                                          ),
                                        ),
                                      )),
                              ],
                            ),
                          ),

                          // ── TAB 3 : PRIX, MARGES, TVA & GROS ────────────
                          SingleChildScrollView(
                            child: Column(
                              children: [
                                // Assistants Pro : Prix d'Achat/Conteneur & Prix de Vente (comme dans Resto)
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              const Color(0xFF0EA5E9),
                                          side: BorderSide(
                                              color: const Color(0xFF0EA5E9)
                                                  .withValues(alpha: 0.55)),
                                        ),
                                        icon: const Icon(
                                            Icons.calculate_rounded,
                                            size: 17),
                                        label: const Text(
                                          'Aide Prix Achat / Conteneur',
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800),
                                        ),
                                        onPressed: () async {
                                          final computedCost =
                                              await showPurchasePriceAssistantDialog(
                                            context: ctx,
                                            palette: p,
                                            articleName: nameFrCtrl.text.trim(),
                                            unitLabel: baseUnit,
                                            initialUnitCostMru: curBuy,
                                            currentStock: double.tryParse(
                                                    stockCtrl.text.trim()) ??
                                                0,
                                            currentPmpMru: curPmp,
                                          );
                                          if (computedCost != null &&
                                              computedCost > 0) {
                                            setD(() {
                                              buyCtrl.text = computedCost
                                                  .toStringAsFixed(2);
                                              if (curPmp <= 0) {
                                                pmpCtrl.text = computedCost
                                                    .toStringAsFixed(2);
                                              }
                                            });
                                          }
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              const Color(0xFF10B981),
                                          side: BorderSide(
                                              color: const Color(0xFF10B981)
                                                  .withValues(alpha: 0.55)),
                                        ),
                                        icon: const Icon(
                                            Icons.sell_rounded,
                                            size: 17),
                                        label: const Text(
                                          'Aide Prix Vente (Détail/Gros)',
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800),
                                        ),
                                        onPressed: () async {
                                          final res =
                                              await showSellingPriceAssistantDialog(
                                            context: ctx,
                                            palette: p,
                                            articleName: nameFrCtrl.text.trim(),
                                            baseCostMru: effCost,
                                            lastPurchaseCostMru: curBuy > 0
                                                ? curBuy
                                                : null,
                                            defaultTvaPercent: curVat,
                                            isRestoDish: false,
                                            allowVipApply: false,
                                          );
                                          if (res != null) {
                                            setD(() {
                                              retailCtrl.text = res
                                                  .retailPriceTtc
                                                  .toStringAsFixed(0);
                                              if (res.semiWholesalePriceTtc !=
                                                      null &&
                                                  res.semiWholesalePriceTtc! >
                                                      0) {
                                                semiPriceCtrl.text = res
                                                    .semiWholesalePriceTtc!
                                                    .toStringAsFixed(0);
                                              }
                                              if (res.wholesalePriceTtc !=
                                                      null &&
                                                  res.wholesalePriceTtc! > 0) {
                                                wholePriceCtrl.text = res
                                                    .wholesalePriceTtc!
                                                    .toStringAsFixed(0);
                                              }
                                            });
                                          }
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
                                        controller: buyCtrl,
                                        keyboardType: TextInputType.number,
                                        onChanged: (_) => setD(() {}),
                                        decoration: const InputDecoration(
                                            labelText: 'Prix Achat HT (MRU)',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: pmpCtrl,
                                        keyboardType: TextInputType.number,
                                        onChanged: (_) => setD(() {}),
                                        decoration: const InputDecoration(
                                            labelText: 'PMP Coût Moyen (MRU)',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: vatCtrl,
                                        keyboardType: TextInputType.number,
                                        onChanged: (_) => setD(() {}),
                                        decoration: const InputDecoration(
                                            labelText: 'TVA (%)',
                                            suffixText: '%',
                                            isDense: true),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: retailCtrl,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setD(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'Prix Vente Détail TTC (MRU) *',
                                    suffixText: 'MRU',
                                    isDense: true,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                // Live Margin Indicator
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: (atLoss
                                            ? p.danger
                                            : (marginPct < targetM
                                                ? Colors.orange
                                                : p.success))
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: (atLoss
                                              ? p.danger
                                              : (marginPct < targetM
                                                  ? Colors.orange
                                                  : p.success))
                                          .withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        atLoss
                                            ? '🚨 VENTE À PERTE ! (${marginMru.toStringAsFixed(0)} MRU)'
                                            : 'Marge Brute : ${marginMru.toStringAsFixed(1)} MRU (${marginPct.toStringAsFixed(1)}%)',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12.5,
                                          color: atLoss
                                              ? p.danger
                                              : (marginPct < targetM
                                                  ? Colors.orange.shade800
                                                  : p.success),
                                        ),
                                      ),
                                      Text(
                                        'Cible Rayon : ${targetM.toStringAsFixed(0)}%',
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: semiPriceCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                            labelText: 'Prix Demi-Gros (MRU)',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: semiQtyCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                            labelText: 'Seuil Qté Demi-Gros',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: wholePriceCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                            labelText: 'Prix Gros (MRU)',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: wholeQtyCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                            labelText: 'Seuil Qté Gros',
                                            isDense: true),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: semiLabelCtrl,
                                        decoration: const InputDecoration(
                                          labelText:
                                              'Libellé Ticket Demi-Gros (ex: Pack Eau Tijirit)',
                                          hintText: 'Auto : Pack <Nom> si vide',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: wholeLabelCtrl,
                                        decoration: const InputDecoration(
                                          labelText:
                                              'Libellé Ticket Gros / Carton (ex: Carton Eau Tijirit)',
                                          hintText:
                                              'Auto : Carton <Nom> si vide',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: CheckboxListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text('Remise autorisée',
                                            style: TextStyle(fontSize: 12)),
                                        value: allowDiscount,
                                        onChanged: (v) => setD(
                                            () => allowDiscount = v ?? true),
                                      ),
                                    ),
                                    Expanded(
                                      child: CheckboxListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text(
                                            'Prix libre caisse (PIN)',
                                            style: TextStyle(fontSize: 12)),
                                        value: allowOpenPrice,
                                        onChanged: (v) => setD(
                                            () => allowOpenPrice = v ?? false),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // ── TAB 4 : STOCK, DLC & RAYON ──────────────────
                          SingleChildScrollView(
                            child: Column(
                              children: [
                                SwitchListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text(
                                      'Activer le suivi de stock (Unité de base)',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5)),
                                  value: trackStock,
                                  onChanged: (v) =>
                                      setD(() => trackStock = v),
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: stockCtrl,
                                        enabled: trackStock,
                                        keyboardType: TextInputType.number,
                                        decoration: InputDecoration(
                                            labelText:
                                                'Stock Actuel ($baseUnit)',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: minStockCtrl,
                                        enabled: trackStock,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                            labelText: 'Stock Min (Alerte)',
                                            isDense: true),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: maxStockCtrl,
                                        enabled: trackStock,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                            labelText: 'Stock Max (Réappro)',
                                            isDense: true),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
                                      child: TextField(
                                        controller: aisleCtrl,
                                        decoration: const InputDecoration(
                                          labelText:
                                              'Emplacement (Allée · Étagère)',
                                          hintText: 'Ex: Allée 2 · Étagère B',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: DropdownButtonFormField<String>(
                                        initialValue: storageZone,
                                        isDense: true,
                                        decoration: const InputDecoration(
                                            labelText: 'Zone Stockage',
                                            isDense: true),
                                        items: const [
                                          DropdownMenuItem(
                                              value: 'AMBIENT',
                                              child: Text('Ambiant')),
                                          DropdownMenuItem(
                                              value: 'CHILLED',
                                              child: Text('Frais (+4°C)')),
                                          DropdownMenuItem(
                                              value: 'FROZEN',
                                              child: Text('Surgelé (-18°C)')),
                                        ],
                                        onChanged: (v) => setD(
                                            () => storageZone = v ?? 'AMBIENT'),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                CheckboxListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text(
                                      'Article périssable (Suivi Date d’Expiration DLC & Lot FEFO)',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5)),
                                  value: isPerishable,
                                  onChanged: (v) => setD(
                                      () => isPerishable = v ?? false),
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
                                      child: OutlinedButton.icon(
                                        onPressed: () async {
                                          final picked = await showDatePicker(
                                            context: ctx,
                                            initialDate: selectedExpiryDate ??
                                                DateTime.now().add(
                                                    const Duration(days: 60)),
                                            firstDate: DateTime.now().subtract(
                                                const Duration(days: 30)),
                                            lastDate: DateTime.now().add(
                                                const Duration(days: 3650)),
                                          );
                                          if (picked != null) {
                                            setD(() {
                                              selectedExpiryDate = picked;
                                              isPerishable = true;
                                            });
                                          }
                                        },
                                        icon: const Icon(Icons.event_rounded,
                                            size: 17),
                                        label: Text(
                                          selectedExpiryDate == null
                                              ? 'Choisir Date d’Expiration (DLC)'
                                              : 'DLC : ${selectedExpiryDate!.day.toString().padLeft(2, '0')}/${selectedExpiryDate!.month.toString().padLeft(2, '0')}/${selectedExpiryDate!.year}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12),
                                        ),
                                      ),
                                    ),
                                    if (selectedExpiryDate != null)
                                      IconButton(
                                        tooltip: 'Effacer DLC',
                                        icon: Icon(Icons.close_rounded,
                                            size: 17, color: p.danger),
                                        onPressed: () => setD(
                                            () => selectedExpiryDate = null),
                                      ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 2,
                                      child: TextField(
                                        controller: initialLotCtrl,
                                        decoration: const InputDecoration(
                                          labelText: 'N° Lot (Optionnel)',
                                          hintText: 'Auto si vide',
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (isPerishable) ...[
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: expiryDaysCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText:
                                          'Alerte avant expiration (jours)',
                                      suffixText: 'jours',
                                      isDense: true,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),

                          // ── TAB 5 : FOURNISSEURS (401) ──────────────────
                          SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '🏭 Fournisseurs liés (Compte 401)',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12.5,
                                            color: p.textPrimary),
                                      ),
                                    ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.add_rounded,
                                          size: 16),
                                      label: const Text('+ Lier Fournisseur'),
                                      onPressed: () async {
                                        final sup =
                                            await _openAddSupplierLinkDialog(p);
                                        if (sup != null) {
                                          setD(() => suppliers.add(sup));
                                        }
                                      },
                                    ),
                                  ],
                                ),
                                if (suppliers.isEmpty)
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: p.surfaceAlt,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'Aucun fournisseur lié. Liez votre fournisseur principal (401) pour le réapprovisionnement automatique.',
                                      style: TextStyle(
                                          fontSize: 11.5, color: p.textMuted),
                                    ),
                                  )
                                else
                                  ...suppliers.map((s) => Card(
                                        color: p.surfaceAlt,
                                        margin:
                                            const EdgeInsets.only(bottom: 6),
                                        child: ListTile(
                                          dense: true,
                                          title: Text(
                                            '${s.isPrimary ? '⭐ ' : ''}${s.supplierName} (${s.purchaseUomLabel})',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12),
                                          ),
                                          subtitle: Text(
                                            'Réf: ${s.supplierSku.isEmpty ? '—' : s.supplierSku} · Dernier prix: ${s.lastPurchasePriceMru.toStringAsFixed(0)} MRU · Délai: ${s.leadTimeDays}j',
                                            style:
                                                const TextStyle(fontSize: 11),
                                          ),
                                          trailing: IconButton(
                                            icon: Icon(
                                                Icons.delete_outline_rounded,
                                                size: 17,
                                                color: p.danger),
                                            onPressed: () => setD(
                                                () => suppliers.remove(s)),
                                          ),
                                        ),
                                      )),
                              ],
                            ),
                          ),
                          // ── TAB 6 : LIENS ENTRE ARTICLES (KIT / CONSIGNE / DÉGROUPAGE / CROSS-SELL) ──
                          SingleChildScrollView(
                            padding: const EdgeInsets.only(top: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: p.surfaceAlt,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: p.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        '🔗 Ajouter un lien (Kit, Consigne, Dégroupage ou Vente Croisée)',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                            color: p.textPrimary),
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(
                                            flex: 2,
                                            child: DropdownButtonFormField<String>(
                                              value: newLinkType,
                                              isDense: true,
                                              decoration: const InputDecoration(
                                                labelText: 'Type de lien',
                                                isDense: true,
                                              ),
                                              items: const [
                                                DropdownMenuItem(
                                                    value: 'KIT',
                                                    child: Text(
                                                        '📦 Kit / Composant')),
                                                DropdownMenuItem(
                                                    value: 'CONSIGNE',
                                                    child: Text(
                                                        '♻️ Consigne Auto')),
                                                DropdownMenuItem(
                                                    value: 'DEGROUPAGE',
                                                    child: Text(
                                                        '🔀 Dégroupage')),
                                                DropdownMenuItem(
                                                    value: 'CROSS_SELL',
                                                    child: Text(
                                                        '💡 Vente Croisée')),
                                              ],
                                              onChanged: (v) {
                                                if (v != null) {
                                                  setD(() => newLinkType = v);
                                                }
                                              },
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            flex: 3,
                                            child: DropdownButtonFormField<String>(
                                              value: newLinkTargetId,
                                              isDense: true,
                                              isExpanded: true,
                                              decoration: const InputDecoration(
                                                labelText: 'Article lié',
                                                isDense: true,
                                              ),
                                              items: _mkt.articles
                                                  .where((a) =>
                                                      a.id != existing?.id)
                                                  .take(200)
                                                  .map((a) => DropdownMenuItem(
                                                        value: a.id,
                                                        child: Text(
                                                          '${a.nameFr} (${a.sku} · ${a.retailPriceMru.toStringAsFixed(0)} MRU)',
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: const TextStyle(
                                                              fontSize: 12),
                                                        ),
                                                      ))
                                                  .toList(),
                                              onChanged: (v) => setD(
                                                  () => newLinkTargetId = v),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          SizedBox(
                                            width: 72,
                                            child: TextField(
                                              controller: newLinkQtyCtrl,
                                              keyboardType:
                                                  const TextInputType
                                                      .numberWithOptions(
                                                      decimal: true),
                                              decoration: const InputDecoration(
                                                labelText: 'Qté',
                                                isDense: true,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: FilledButton.icon(
                                          icon: const Icon(
                                              Icons.add_link_rounded,
                                              size: 16),
                                          label: const Text('Ajouter ce lien'),
                                          onPressed: newLinkTargetId == null
                                              ? null
                                              : () {
                                                  final q = double.tryParse(
                                                          newLinkQtyCtrl.text
                                                              .trim()
                                                              .replaceAll(
                                                                  ',', '.')) ??
                                                      1.0;
                                                  if (q <= 0) return;
                                                  setD(() {
                                                    linkedArticles.add(
                                                      MarketArticleLink(
                                                        id: 'lnk-${DateTime.now().microsecondsSinceEpoch}',
                                                        targetArticleId:
                                                            newLinkTargetId!,
                                                        linkType: newLinkType,
                                                        qtyPerUnit: q,
                                                        autoAddInPos:
                                                            newLinkType ==
                                                                'CONSIGNE',
                                                      ),
                                                    );
                                                    newLinkTargetId = null;
                                                    newLinkQtyCtrl.text = '1';
                                                  });
                                                },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                if (linkedArticles.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Text(
                                      'Aucun lien configuré sur cet article.\n'
                                      '• Kit : vend ce produit et déduit automatiquement le stock de ses composants.\n'
                                      '• Consigne : ajoute automatiquement la bouteille/caisse consignée au scan en caisse.\n'
                                      '• Dégroupage : convertit en 1 clic ce carton/sac en stock d’unités enfant.\n'
                                      '• Vente Croisée : affiche une suggestion d’ajout rapide au caissier.',
                                      style: TextStyle(
                                          fontSize: 11.5, color: p.textMuted),
                                    ),
                                  )
                                else
                                  ...linkedArticles.map((lnk) {
                                    final target =
                                        _mkt.articleById(lnk.targetArticleId);
                                    return Card(
                                      color: p.surfaceAlt,
                                      margin: const EdgeInsets.only(bottom: 6),
                                      child: ListTile(
                                        dense: true,
                                        title: Text(
                                          '${lnk.typeLabel} → ${target?.nameFr ?? lnk.targetArticleId}',
                                          style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: p.textPrimary),
                                        ),
                                        subtitle: Text(
                                          'Quantité : ${lnk.qtyPerUnit.toStringAsFixed(lnk.qtyPerUnit == lnk.qtyPerUnit.roundToDouble() ? 0 : 2)} ${target?.baseUnit ?? 'pcs'}'
                                          '${target != null ? ' · Stock cible : ${target.currentStockBaseUnit.toStringAsFixed(0)} ${target.baseUnit}' : ''}',
                                          style: TextStyle(
                                              fontSize: 11, color: p.textMuted),
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (lnk.linkType == 'DEGROUPAGE' &&
                                                existing != null &&
                                                target != null)
                                              TextButton.icon(
                                                onPressed: () {
                                                  final res =
                                                      _mkt.unpackParentToChild(
                                                    parentArticleId:
                                                        existing.id,
                                                    childArticleId: target.id,
                                                    parentQtyToUnpack: 1.0,
                                                    childUnitsPerParent:
                                                        lnk.qtyPerUnit,
                                                    staffName: widget
                                                            .store
                                                            .currentStaff
                                                            ?.name ??
                                                        'Gérant',
                                                  );
                                                  _toast(res.message,
                                                      isError: !res.ok);
                                                  if (res.ok) {
                                                    final fresh =
                                                        _mkt.articleById(
                                                            existing.id);
                                                    if (fresh != null) {
                                                      stockCtrl.text = fresh
                                                          .currentStockBaseUnit
                                                          .toStringAsFixed(fresh
                                                                  .isWeighed
                                                              ? 2
                                                              : 0);
                                                    }
                                                    setD(() {});
                                                  }
                                                },
                                                icon: const Icon(
                                                    Icons.call_split_rounded,
                                                    size: 15),
                                                label: const Text(
                                                    'Dégrouper 1×',
                                                    style: TextStyle(
                                                        fontSize: 11.5)),
                                              ),
                                            IconButton(
                                              icon: Icon(
                                                  Icons.delete_outline_rounded,
                                                  size: 17,
                                                  color: p.danger),
                                              onPressed: () => setD(() =>
                                                  linkedArticles.remove(lnk)),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 6),
                      Text(err!,
                          style: TextStyle(
                              color: p.danger,
                              fontWeight: FontWeight.w800,
                              fontSize: 12)),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Annuler')),
                FilledButton.icon(
                  icon: const Icon(Icons.save_rounded, size: 17),
                  label: const Text('Enregistrer Fiche Pro'),
                  onPressed: () async {
                    if (nameFrCtrl.text.trim().isEmpty) {
                      setD(() => err = 'La désignation FR est requise.');
                      return;
                    }
                    final retail = double.tryParse(retailCtrl.text.trim()) ?? 0;
                    if (retail <= 0 && !allowOpenPrice) {
                      setD(() =>
                          err = 'Saisissez un Prix de Vente Détail TTC > 0.');
                      return;
                    }
                    final aliases = aliasCtrl.text
                        .split(',')
                        .map((e) => e.trim())
                        .where((e) => e.isNotEmpty)
                        .toList();

                    // Contrôle strict d'unicité Code-Barres (EAN-13 / Alias / Packs)
                    final candidateEan = eanCtrl.text.trim();
                    final allCandidateCodes = <String>{
                      if (candidateEan.isNotEmpty) candidateEan,
                      ...aliases,
                      for (final pk in packagings)
                        if (pk.barcode.trim().isNotEmpty) pk.barcode.trim(),
                    };
                    if (allCandidateCodes.isNotEmpty) {
                      MarketArticle? conflictArt;
                      String conflictCode = '';
                      for (final other in _mkt.articles) {
                        if (other.id == existing?.id) continue;
                        final otherCodes = <String>{
                          if (other.primaryBarcode.trim().isNotEmpty)
                            other.primaryBarcode.trim(),
                          ...other.aliasBarcodes
                              .map((s) => s.trim())
                              .where((s) => s.isNotEmpty),
                          for (final pk in other.packagings)
                            if (pk.barcode.trim().isNotEmpty) pk.barcode.trim(),
                        };
                        final hit = allCandidateCodes
                            .where(otherCodes.contains)
                            .firstOrNull;
                        if (hit != null) {
                          conflictArt = other;
                          conflictCode = hit;
                          break;
                        }
                      }
                      if (conflictArt != null) {
                        final targetOther = conflictArt;
                        final transfer = await showDialog<bool>(
                          context: ctx,
                          builder: (dCtx) => AlertDialog(
                            backgroundColor: p.surface,
                            title: Row(
                              children: [
                                Icon(Icons.warning_amber_rounded,
                                    color: p.danger),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: Text(
                                    'Code-barres déjà attribué !',
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w900),
                                  ),
                                ),
                              ],
                            ),
                            content: Text(
                              'Le code-barres « $conflictCode » existe déjà pour l\'article :\n\n'
                              '• ${targetOther.nameFr}\n'
                              '• Réf : ${targetOther.sku} · Prix : ${targetOther.retailPriceMru.toStringAsFixed(0)} MRU\n\n'
                              'Un code-barres ne peut pas être en doublon.\n'
                              'Voulez-vous annuler ou retirer ce code-barres de « ${targetOther.nameFr} » pour l\'affecter à cet article ?',
                              style: const TextStyle(fontSize: 13, height: 1.4),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(dCtx).pop(false),
                                child: const Text('Annuler (Garder ancien)'),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                    backgroundColor: p.danger),
                                onPressed: () =>
                                    Navigator.of(dCtx).pop(true),
                                child: const Text(
                                    'Transférer vers cet article'),
                              ),
                            ],
                          ),
                        );
                        if (transfer != true) {
                          setD(() => err =
                              'Code-barres « $conflictCode » déjà utilisé par « ${targetOther.nameFr} » (${targetOther.sku}).');
                          return;
                        }
                        // Transférer proprement en vidant le code-barres sur l'ancien article (zéro code auto généré)
                        _mkt.upsertArticle(
                          targetOther.copyWith(
                            primaryBarcode:
                                targetOther.primaryBarcode.trim() == conflictCode
                                    ? ''
                                    : targetOther.primaryBarcode,
                            aliasBarcodes: targetOther.aliasBarcodes
                                .where((s) => s.trim() != conflictCode)
                                .toList(),
                            packagings: targetOther.packagings
                                .map((pk) => pk.barcode.trim() == conflictCode
                                    ? MarketPackagingUnit(
                                        id: pk.id,
                                        label: pk.label,
                                        labelAr: pk.labelAr,
                                        barcode: '',
                                        conversionFactor: pk.conversionFactor,
                                        sellingPriceMru: pk.sellingPriceMru,
                                      )
                                    : pk)
                                .toList(),
                          ),
                        );
                      }
                    }

                    // Contrôle strict d'unicité Code PLU Balance
                    var cleanPluInput = pluCtrl.text.trim();
                    if (cleanPluInput.isNotEmpty) {
                      final normPlu =
                          cleanPluInput.replaceFirst(RegExp(r'^0+'), '');
                      if (normPlu.isNotEmpty) {
                        final conflictPluArt = _mkt.articles.where((other) {
                          if (other.id == existing?.id) return false;
                          final op = other.pluCode
                              .trim()
                              .replaceFirst(RegExp(r'^0+'), '');
                          return op.isNotEmpty && op == normPlu;
                        }).firstOrNull;
                        if (conflictPluArt != null) {
                          setD(() => err =
                              'Le code PLU Balance « $cleanPluInput » existe déjà pour « ${conflictPluArt.nameFr} » (${conflictPluArt.sku}).');
                          return;
                        }
                      }
                    } else if (articleType == 'WEIGHED') {
                      // Auto-assigner un PLU fixe permanent si l'article est pesé et sans PLU
                      final usedPlus = <int>{
                        for (final other in _mkt.articles)
                          if (other.id != existing?.id)
                            int.tryParse(other.pluCode
                                    .replaceAll(RegExp(r'\D'), '')) ??
                                0,
                      };
                      int nextP = 1;
                      while (usedPlus.contains(nextP)) {
                        nextP++;
                      }
                      cleanPluInput = nextP.toString().padLeft(5, '0');
                    }
                    final art = MarketArticle(
                      id: existing?.id ??
                          'mkt-${DateTime.now().millisecondsSinceEpoch}',
                      sku: existing != null
                          ? existing.sku
                          : (skuCtrl.text.trim().isEmpty
                              ? _mkt.nextSku
                              : skuCtrl.text.trim()),
                      nameFr: nameFrCtrl.text.trim(),
                      nameAr: nameArCtrl.text.trim(),
                      shortTicketLabel: shortCtrl.text.trim().isEmpty
                          ? nameFrCtrl.text
                              .trim()
                              .toUpperCase()
                              .substring(
                                  0,
                                  nameFrCtrl.text.trim().length > 24
                                      ? 24
                                      : nameFrCtrl.text.trim().length)
                          : shortCtrl.text.trim(),
                      rayonId: rayonId,
                      familleId: familleId,
                      sousFamilleId: sousFamilleId,
                      brandId: brandId,
                      articleType: articleType,
                      photoUrl: photoCtrl.text.trim(),
                      status: status,
                      primaryBarcode: eanCtrl.text.trim(),
                      aliasBarcodes: aliases,
                      pluCode: cleanPluInput,
                      baseUnit: baseUnit,
                      packagings: packagings,
                      purchasePriceHtMru:
                          double.tryParse(buyCtrl.text.trim()) ?? 0,
                      pmpCostMru: double.tryParse(pmpCtrl.text.trim()) ?? 0,
                      vatPercent: double.tryParse(vatCtrl.text.trim()) ?? 0,
                      retailPriceMru: retail,
                      semiWholesalePriceMru:
                          double.tryParse(semiPriceCtrl.text.trim()) ?? 0,
                      semiWholesaleMinQty:
                          double.tryParse(semiQtyCtrl.text.trim()) ?? 6,
                      semiWholesaleLabel: semiLabelCtrl.text.trim(),
                      wholesalePriceMru:
                          double.tryParse(wholePriceCtrl.text.trim()) ?? 0,
                      wholesaleMinQty:
                          double.tryParse(wholeQtyCtrl.text.trim()) ?? 24,
                      wholesaleLabel: wholeLabelCtrl.text.trim(),
                      allowOpenPrice: allowOpenPrice,
                      allowDiscount: allowDiscount,
                      trackStock: trackStock,
                      currentStockBaseUnit:
                          double.tryParse(stockCtrl.text.trim()) ?? 0,
                      minStockAlert:
                          double.tryParse(minStockCtrl.text.trim()) ?? 5,
                      maxStockTarget:
                          double.tryParse(maxStockCtrl.text.trim()) ?? 50,
                      aisleLocation: aisleCtrl.text.trim(),
                      storageZone: storageZone,
                      isPerishable: isPerishable || selectedExpiryDate != null,
                      expiryAlertDays:
                          int.tryParse(expiryDaysCtrl.text.trim()) ?? 15,
                      defaultExpiryDate: selectedExpiryDate,
                      suppliers: suppliers,
                      linkedArticles: linkedArticles,
                    );
                    _mkt.upsertArticle(
                      art,
                      initialLotNumber: initialLotCtrl.text.trim(),
                    );
                    Navigator.of(ctx).pop();
                    _toast('✅ Fiche Article ${art.sku} enregistrée.');
                  },
                ),
              ],
            ),
              ),
            ),
          );
        },
      ),
    );
    skuCtrl.dispose();
    newLinkQtyCtrl.dispose();
    nameFrCtrl.dispose();
    nameArCtrl.dispose();
    shortCtrl.dispose();
    photoCtrl.dispose();
    eanCtrl.dispose();
    aliasCtrl.dispose();
    pluCtrl.dispose();
    buyCtrl.dispose();
    pmpCtrl.dispose();
    vatCtrl.dispose();
    retailCtrl.dispose();
    semiPriceCtrl.dispose();
    semiQtyCtrl.dispose();
    semiLabelCtrl.dispose();
    wholePriceCtrl.dispose();
    wholeQtyCtrl.dispose();
    wholeLabelCtrl.dispose();
    stockCtrl.dispose();
    minStockCtrl.dispose();
    maxStockCtrl.dispose();
    aisleCtrl.dispose();
    expiryDaysCtrl.dispose();
    initialLotCtrl.dispose();
  }

  Future<MarketPackagingUnit?> _openAddPackagingDialog(PosPalette p) async {
    final lblCtrl = TextEditingController(text: 'Pack de 6');
    final lblArCtrl = TextEditingController();
    final facCtrl = TextEditingController(text: '6');
    final eanCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    MarketPackagingUnit? result;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: const Text('📦 Nouveau Conditionnement (Pack / Carton)'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: lblCtrl,
                decoration: const InputDecoration(
                    labelText: 'Libellé FR (ex: Pack de 6, Carton 12 Tijirit) *',
                    isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: lblArCtrl,
                textDirection: TextDirection.rtl,
                decoration: const InputDecoration(
                    labelText: 'الاسم بالعربية (مثال: كرتونة تيجيريت 12)',
                    isDense: true),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: facCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Facteur (nb unités) *', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: priceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Prix Vente (MRU) *', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: eanCtrl,
                decoration: const InputDecoration(
                    labelText: 'Code-barres EAN-13 dédié (optionnel)',
                    isDense: true),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              final fac = double.tryParse(facCtrl.text.trim()) ?? 0;
              final pr = double.tryParse(priceCtrl.text.trim()) ?? 0;
              if (lblCtrl.text.trim().isEmpty || fac <= 0 || pr <= 0) return;
              result = MarketPackagingUnit(
                id: 'pk-${DateTime.now().millisecondsSinceEpoch}',
                label: lblCtrl.text.trim(),
                labelAr: lblArCtrl.text.trim(),
                conversionFactor: fac,
                barcode: eanCtrl.text.trim(),
                sellingPriceMru: pr,
              );
              Navigator.of(ctx).pop();
            },
            child: const Text('Ajouter'),
          ),
        ],
      ),
    );
    lblCtrl.dispose();
    lblArCtrl.dispose();
    facCtrl.dispose();
    eanCtrl.dispose();
    priceCtrl.dispose();
    return result;
  }

  Future<MarketSupplierLink?> _openAddSupplierLinkDialog(PosPalette p) async {
    final supNameCtrl = TextEditingController(
      text: widget.store.restoSuppliers.isNotEmpty
          ? widget.store.restoSuppliers.first.name
          : '',
    );
    final skuCtrl = TextEditingController();
    final uomCtrl = TextEditingController(text: 'Carton 24');
    final priceCtrl = TextEditingController(text: '0');
    final leadCtrl = TextEditingController(text: '2');
    bool isPrimary = true;
    MarketSupplierLink? result;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: const Text('🏭 Lier un Fournisseur (401)'),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: supNameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Nom Fournisseur *', isDense: true),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: skuCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Réf. Fournisseur', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: uomCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Unité Achat', isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: priceCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Dernier Prix (MRU)', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: leadCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Délai (jours)', isDense: true),
                      ),
                    ),
                  ],
                ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Fournisseur Principal'),
                  value: isPrimary,
                  onChanged: (v) => setD(() => isPrimary = v ?? true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                if (supNameCtrl.text.trim().isEmpty) return;
                result = MarketSupplierLink(
                  supplierId: 'sup-${DateTime.now().millisecondsSinceEpoch}',
                  supplierName: supNameCtrl.text.trim(),
                  supplierSku: skuCtrl.text.trim(),
                  purchaseUomLabel: uomCtrl.text.trim(),
                  lastPurchasePriceMru:
                      double.tryParse(priceCtrl.text.trim()) ?? 0,
                  leadTimeDays: int.tryParse(leadCtrl.text.trim()) ?? 2,
                  isPrimary: isPrimary,
                );
                Navigator.of(ctx).pop();
              },
              child: const Text('Lier'),
            ),
          ],
        ),
      ),
    );
    supNameCtrl.dispose();
    skuCtrl.dispose();
    uomCtrl.dispose();
    priceCtrl.dispose();
    leadCtrl.dispose();
    return result;
  }

  Widget _kpiCard(
      PosPalette p, String label, String val, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(val,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: color)),
              Text(label,
                  style: TextStyle(fontSize: 10.5, color: p.textMuted)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniBadge(String txt, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        txt,
        style: TextStyle(
            fontSize: 9, fontWeight: FontWeight.w900, color: color),
      ),
    );
  }

  Future<void> _openArticleStockCardDialog(MarketArticle art) async {
    final p = FullTekThemes.paletteOf(context);
    final lots = _mkt.lotsForArticle(art.id);
    final mvs = _mkt.movementsForArticle(art.id);

    String fmtD(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    String fmtDt(DateTime d) =>
        '${fmtD(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Row(
          children: [
            const Icon(Icons.history_rounded, color: Color(0xFF0EA5E9)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Carte de Stock & Lots — ${art.nameFr}',
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                    color: p.textPrimary),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 720,
          height: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Summary Strip
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: p.surfaceAlt,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: p.border),
                ),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    Text('SKU : ${art.sku}',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: p.textPrimary)),
                    Text(
                        'Stock Actuel : ${art.currentStockBaseUnit.toStringAsFixed(1)} ${art.baseUnit}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                            color: Color(0xFF10B981))),
                    Text(
                        'PMP : ${art.effectiveCostMru.toStringAsFixed(2)} MRU HT',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: p.textPrimary)),
                    Text('Lots Actifs : ${lots.length}',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: p.textMuted)),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // Active FEFO Lots
              if (lots.isNotEmpty) ...[
                Text('Lots Actifs (Rotation FEFO)',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                        color: p.textPrimary)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: lots.map((l) {
                    final isExp = l.isExpired;
                    final isSoon = l.isExpiringSoon(art.expiryAlertDays);
                    final col = isExp
                        ? const Color(0xFFDC2626)
                        : (isSoon
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF10B981));
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: col.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: col.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        '${l.lotNumber} · Reste ${l.remainingQtyBase.toStringAsFixed(0)} ${art.baseUnit}'
                        '${l.expiryDate != null ? ' · DLC ${fmtD(l.expiryDate!)}' : ''}',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: col),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
              ],
              Text('Journal des Mouvements (${mvs.length})',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                      color: p.textPrimary)),
              const SizedBox(height: 6),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: p.border),
                  ),
                  child: mvs.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun mouvement enregistré pour cet article.\nRéceptionnez un BR ou encaissez une vente pour tracer le stock.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted, fontSize: 12),
                          ),
                        )
                      : ListView.separated(
                          itemCount: mvs.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: p.border),
                          itemBuilder: (_, i) {
                            final m = mvs[i];
                            final isIn = m.qtyDeltaBase >= 0;
                            final col = isIn
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444);
                            return ListTile(
                              dense: true,
                              leading: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: col.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  m.type == 'RECEPTION'
                                      ? 'ENTRÉE'
                                      : (m.type == 'SALE' ? 'VENTE' : m.type),
                                  style: TextStyle(
                                      color: col,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900),
                                ),
                              ),
                              title: Text(
                                '${m.refDoc}${m.lotNumber.isNotEmpty ? ' · ${m.lotNumber}' : ''} — ${m.note}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 12),
                              ),
                              subtitle: Text(
                                '${fmtDt(m.createdAt)} · Par ${m.staffName}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${isIn ? '+' : ''}${m.qtyDeltaBase.toStringAsFixed(m.qtyDeltaBase % 1 == 0 ? 0 : 2)}',
                                    style: TextStyle(
                                        color: col,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13),
                                  ),
                                  Text(
                                    'Solde : ${m.stockAfterBase.toStringAsFixed(1)}',
                                    style: TextStyle(
                                        fontSize: 10.5, color: p.textMuted),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }
}
