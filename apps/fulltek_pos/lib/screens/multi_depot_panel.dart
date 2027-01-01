import 'package:flutter/material.dart';
import '../services/depot_pos_link_service.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _UnifiedDepotItem {
  final String id;
  final String sku;
  final String barcode;
  final String nameFr;
  final String nameAr;
  final String unit;
  final double currentStock;
  final double pmpCostMru;
  final double minStock;

  const _UnifiedDepotItem({
    required this.id,
    required this.sku,
    this.barcode = '',
    required this.nameFr,
    required this.nameAr,
    required this.unit,
    required this.currentStock,
    required this.pmpCostMru,
    this.minStock = 5.0,
  });
}

/// Gestion Multi-Dépôts (Dépôt Central, Point de Vente, Cuisine, Bar, Chambre Froide, Succursales)
/// + Liaison Dépôt <-> Point de Vente (déduction automatique par Caisse + Réapprovisionnement 1-Clic)
/// + Stock valorisé au PMP par dépôt + Transferts inter-dépôts avec Bons de Transfert PDF A4 & CSV.
class MultiDepotPanel extends StatefulWidget {
  final PosStore store;
  const MultiDepotPanel({super.key, required this.store});

  @override
  State<MultiDepotPanel> createState() => _MultiDepotPanelState();
}

class _MultiDepotPanelState extends State<MultiDepotPanel> {
  final List<StockDepotInfo> _depots = [];
  final Map<String, Map<String, double>> _stockByDepot = {};
  final List<DepotTransferRecord> _transfers = [];
  final Map<String, String> _posDepotLinks = {};
  String _receiptDepotId = 'DEP-CENTRAL';

  String _selectedDepotFilter = 'ALL';
  int _viewMode = 0; // 0 = Stock par Dépôt, 1 = Liaison Dépôt <-> Point de Vente, 2 = Bons de Transfert
  String _search = '';

  bool get _isMarketMode =>
      widget.store.tenantModule == 'market' ||
      Uri.base.host.toLowerCase().contains('market.');

  List<_UnifiedDepotItem> get _catalogItems {
    if (_isMarketMode && widget.store.market.articles.isNotEmpty) {
      return widget.store.market.articles
          .map((a) => _UnifiedDepotItem(
                id: a.id,
                sku: a.sku,
                barcode: a.primaryBarcode,
                nameFr: a.nameFr,
                nameAr: a.nameAr,
                unit: a.baseUnit,
                currentStock: a.currentStockBaseUnit,
                pmpCostMru: a.effectiveCostMru,
                minStock: a.minStockAlert > 0 ? a.minStockAlert : 5.0,
              ))
          .toList();
    }
    return widget.store.ingredients
        .map((i) => _UnifiedDepotItem(
              id: i.id,
              sku: i.sku,
              nameFr: i.nameFr,
              nameAr: i.nameAr,
              unit: i.unit,
              currentStock: i.currentStock,
              pmpCostMru: i.pmpCostMru,
              minStock: i.minStock > 0 ? i.minStock : 5.0,
            ))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final items = _catalogItems;
    // Sur les catalogues massifs (> 4 500 articles), on évite d'écrire 15 000+ entrées
    // en JSON synchrone dans localStorage ; les stocks dépôts non encore ventilés
    // s'affichent directement depuis le stock catalogue.
    if (items.isNotEmpty && items.length <= 4500) {
      DepotPosLinkService.reconcileWithCatalog(
        widget.store.tenantCode,
        isMarket: _isMarketMode,
        catalogStockByItemId: {for (final it in items) it.id: it.currentStock},
      );
    }
    final st = DepotPosLinkService.load(
      widget.store.tenantCode,
      isMarket: _isMarketMode,
    );
    _depots
      ..clear()
      ..addAll(st.depots);
    _stockByDepot
      ..clear()
      ..addAll(st.stockByDepot);
    _transfers
      ..clear()
      ..addAll(st.transfers);
    _posDepotLinks
      ..clear()
      ..addAll(st.posDepotLinks);
    _receiptDepotId = st.receiptDepotId;
  }

  void _syncLiveFromCatalogIfDrifted(List<_UnifiedDepotItem> items) {
    if (_depots.isEmpty || items.isEmpty) return;
    final st = DepotPosLinkService.load(
      widget.store.tenantCode,
      isMarket: _isMarketMode,
    );
    _depots
      ..clear()
      ..addAll(st.depots);
    _stockByDepot
      ..clear()
      ..addAll(st.stockByDepot);
    _transfers
      ..clear()
      ..addAll(st.transfers);
    _posDepotLinks
      ..clear()
      ..addAll(st.posDepotLinks);
    _receiptDepotId = st.receiptDepotId;

    final centralId = _depots.any((d) => d.id == _receiptDepotId)
        ? _receiptDepotId
        : _depots.first.id;
    bool changed = false;
    for (final it in items) {
      final totalInDepots = _depots.fold<double>(
          0.0, (s, d) => s + (_stockByDepot[d.id]?[it.id] ?? 0.0));
      final drift = it.currentStock - totalInDepots;
      if (drift.abs() > 0.0001) {
        _stockByDepot.putIfAbsent(centralId, () => <String, double>{});
        _stockByDepot[centralId]![it.id] =
            (_stockByDepot[centralId]![it.id] ?? 0.0) + drift;
        changed = true;
      }
    }
    if (changed) _save();
  }

  void _save() {
    DepotPosLinkService.save(
      widget.store.tenantCode,
      DepotLedgerState(
        depots: _depots,
        stockByDepot: _stockByDepot,
        transfers: _transfers,
        posDepotLinks: _posDepotLinks,
        receiptDepotId: _receiptDepotId,
      ),
    );
  }

  double _qtyInDepot(String depotId, String itemId) =>
      _stockByDepot[depotId]?[itemId] ?? 0.0;

  void _setQtyInDepot(String depotId, String itemId, double qty) {
    _stockByDepot.putIfAbsent(depotId, () => <String, double>{});
    _stockByDepot[depotId]![itemId] = qty;
  }

  double _depotValuation(String depotId) {
    double sum = 0;
    for (final it in _catalogItems) {
      final q = _qtyInDepot(depotId, it.id);
      sum += q * it.pmpCostMru;
    }
    return sum;
  }

  double _allDepotsValuation(List<_UnifiedDepotItem> items) {
    double sum = 0;
    for (final it in items) {
      sum += it.currentStock * it.pmpCostMru;
    }
    return sum;
  }

  String _nowStamp() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')} '
        '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
  }

  String _linkedDepotIdForTerminal(String termCode) {
    final k = termCode.trim().toUpperCase();
    final saved = _posDepotLinks[k];
    if (saved != null && _depots.any((d) => d.id == saved)) return saved;
    if (_isMarketMode) {
      for (final d in _depots) {
        if (d.type == 'VENTE') return d.id;
      }
    } else {
      for (final d in _depots) {
        if (d.type == 'CUISINE') return d.id;
      }
    }
    return _depots.first.id;
  }

  Future<void> _replenishPosDepotFromCentral(String targetDepotId) async {
    final central = _depots.firstWhere(
      (d) => d.type == 'CENTRAL',
      orElse: () => _depots.first,
    );
    final dest = _depots.firstWhere(
      (d) => d.id == targetDepotId,
      orElse: () => _depots.last,
    );
    if (central.id == dest.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Le Point de Vente utilise déjà directement le Dépôt Central (aucun transfert nécessaire).'),
        ),
      );
      return;
    }

    int countMoved = 0;
    final staff = widget.store.currentStaff?.name ?? 'Gérant';
    setState(() {
      for (final it in _catalogItems) {
        final qCentral = _qtyInDepot(central.id, it.id);
        final qDest = _qtyInDepot(dest.id, it.id);
        final targetMin = it.minStock > 0 ? it.minStock * 2 : 10.0;
        if (qCentral > 0.001 && qDest < targetMin) {
          final need = (targetMin - qDest).clamp(0.0, qCentral);
          if (need > 0.001) {
            _setQtyInDepot(central.id, it.id, qCentral - need);
            _setQtyInDepot(dest.id, it.id, qDest + need);
            _transfers.insert(
              0,
              DepotTransferRecord(
                id: 'TRF-${1001 + _transfers.length}',
                date: _nowStamp(),
                fromDepotId: central.id,
                fromDepotName: central.name,
                toDepotId: dest.id,
                toDepotName: dest.name,
                ingredientId: it.id,
                ingredientName: it.nameFr,
                unit: it.unit,
                qty: need,
                unitCostMru: it.pmpCostMru,
                staffName: staff,
                note: 'Réapprovisionnement auto Dépôt → Point de Vente',
              ),
            );
            countMoved++;
          }
        }
      }
    });
    _save();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(countMoved > 0
            ? '✅ $countMoved article(s) réapprovisionné(s) de "${central.name}" vers "${dest.name}" !'
            : 'ℹ️ Tous les articles du Point de Vente "${dest.name}" sont déjà au niveau optimal (ou stock Central à 0).'),
      ),
    );
  }

  Future<void> _openCreateDepotDialog() async {
    final nameCtrl = TextEditingController();
    String type = _isMarketMode ? 'VENTE' : 'CENTRAL';
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('🏬 Nouveau Dépôt / Point de Vente'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!,
                        style: const TextStyle(color: Colors.redAccent)),
                  ),
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText:
                        'Nom du dépôt (ex: Réserve Nord, Magasin 2, Chambre Froide) *',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Type de dépôt'),
                  items: const [
                    DropdownMenuItem(
                        value: 'CENTRAL',
                        child: Text('🏬 Dépôt Central / Réserve')),
                    DropdownMenuItem(
                        value: 'VENTE',
                        child: Text('🏪 Point de Vente / Surface Magasin')),
                    DropdownMenuItem(
                        value: 'CUISINE', child: Text('🍳 Dépôt Cuisine')),
                    DropdownMenuItem(
                        value: 'BAR', child: Text('🥤 Dépôt Bar / Comptoir')),
                    DropdownMenuItem(
                        value: 'FROID',
                        child: Text('❄️ Chambre Froide / Congélateur')),
                  ],
                  onChanged: (v) {
                    if (v != null) setD(() => type = v);
                  },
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
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  setD(() => err = 'Nom du dépôt requis.');
                  return;
                }
                setState(() {
                  _depots.add(StockDepotInfo(
                    id: 'DEP-${DateTime.now().millisecondsSinceEpoch}',
                    name: name,
                    type: type,
                  ));
                });
                _save();
                Navigator.of(ctx).pop();
              },
              child: const Text('Créer Dépôt'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
  }

  Future<void> _openTransferDialog({_UnifiedDepotItem? preselected}) async {
    final items = _catalogItems;
    if (_depots.length < 2 || items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Il faut au moins 2 dépôts et 1 article en stock pour effectuer un transfert.')),
      );
      return;
    }

    String fromId = _depots.first.id;
    String toId = _depots[1].id;
    String itemId = (preselected ?? items.first).id;
    final qtyCtrl = TextEditingController(text: '1');
    final noteCtrl = TextEditingController();
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final it = items.firstWhere((x) => x.id == itemId,
              orElse: () => items.first);
          final availSource = _qtyInDepot(fromId, it.id);
          final availDest = _qtyInDepot(toId, it.id);

          return AlertDialog(
            title: const Text('🔁 Transfert Dépôt → Point de Vente'),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (err != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(err!,
                            style: const TextStyle(
                                color: Colors.redAccent,
                                fontWeight: FontWeight.w700)),
                      ),
                    DropdownButtonFormField<String>(
                      initialValue: fromId,
                      decoration: const InputDecoration(
                          labelText: 'Dépôt Source (Expéditeur)'),
                      items: _depots
                          .map((d) => DropdownMenuItem(
                              value: d.id,
                              child: Text('${d.iconEmoji} ${d.name}')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => fromId = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: toId,
                      decoration: const InputDecoration(
                          labelText: 'Dépôt / Point de Vente Destination'),
                      items: _depots
                          .map((d) => DropdownMenuItem(
                              value: d.id,
                              child: Text('${d.iconEmoji} ${d.name}')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => toId = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: itemId,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Article à transférer'),
                      items: items
                          .take(200)
                          .map((x) => DropdownMenuItem(
                                value: x.id,
                                child: Text(
                                  '${x.nameFr} (${_qtyInDepot(fromId, x.id).toStringAsFixed(1)} ${x.unit} dispo)',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => itemId = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Dispo source : ${availSource.toStringAsFixed(2)} ${it.unit}  ·  Actuel destination : ${availDest.toStringAsFixed(2)} ${it.unit}',
                      style:
                          const TextStyle(fontSize: 12, color: Colors.blueGrey),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                          labelText: 'Quantité à transférer (${it.unit}) *'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText:
                            'Motif / Note (ex: Réapprovisionnement Caisse 1)',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler')),
              FilledButton.icon(
                icon: const Icon(Icons.check_rounded, size: 17),
                label: const Text('Valider le Transfert'),
                onPressed: () {
                  if (fromId == toId) {
                    setD(() => err =
                        'Le dépôt source et destination doivent être différents.');
                    return;
                  }
                  final q = double.tryParse(
                          qtyCtrl.text.trim().replaceAll(',', '.')) ??
                      0;
                  if (q <= 0) {
                    setD(() => err = 'Quantité invalide.');
                    return;
                  }
                  if (q > availSource + 0.0001) {
                    setD(() => err =
                        'Stock insuffisant dans le dépôt source (${availSource.toStringAsFixed(2)} ${it.unit}).');
                    return;
                  }
                  final srcDep = _depots.firstWhere((d) => d.id == fromId);
                  final dstDep = _depots.firstWhere((d) => d.id == toId);
                  final trf = DepotTransferRecord(
                    id: 'TRF-${1001 + _transfers.length}',
                    date: _nowStamp(),
                    fromDepotId: srcDep.id,
                    fromDepotName: srcDep.name,
                    toDepotId: dstDep.id,
                    toDepotName: dstDep.name,
                    ingredientId: it.id,
                    ingredientName: it.nameFr,
                    unit: it.unit,
                    qty: q,
                    unitCostMru: it.pmpCostMru,
                    staffName: widget.store.currentStaff?.name ?? 'Gérant',
                    note: noteCtrl.text.trim(),
                  );
                  setState(() {
                    _setQtyInDepot(fromId, it.id, availSource - q);
                    _setQtyInDepot(toId, it.id, availDest + q);
                    _transfers.insert(0, trf);
                  });
                  _save();
                  Navigator.of(ctx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text(
                            '✅ Transfert ${trf.id} validé (${srcDep.name} → ${dstDep.name}).')),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
    qtyCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _openAdjustDepotStockDialog(
      StockDepotInfo depot, _UnifiedDepotItem it) async {
    final cur = _qtyInDepot(depot.id, it.id);
    final ctrl = TextEditingController(
        text: cur.toStringAsFixed(cur % 1 == 0 ? 0 : 2));
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${depot.iconEmoji} ${depot.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${it.nameFr} (${it.unit})',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Quantité réelle dans ce dépôt (${it.unit})',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler')),
          FilledButton(
            onPressed: () {
              final v =
                  double.tryParse(ctrl.text.trim().replaceAll(',', '.')) ?? 0;
              setState(() => _setQtyInDepot(depot.id, it.id, v));
              _save();
              Navigator.of(ctx).pop();
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  void _printTransferSlipPdf(DepotTransferRecord t) {
    final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:14px;">
  <h2 style="margin:0 0 4px;color:#1e3a8a;">BON DE TRANSFERT DÉPÔT ↔ POINT DE VENTE #${t.id}</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:14px;">
    Établissement : <b>${widget.store.tenantName}</b> · Date : ${t.date} · Agent : ${t.staffName}
  </div>
  <table border="1" cellspacing="0" cellpadding="8" style="width:100%;border-collapse:collapse;font-size:12.5px;margin-bottom:16px;">
    <tr><td style="width:35%;background:#f8fafc;font-weight:800;">Dépôt Source (Expéditeur)</td><td><b>${t.fromDepotName}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Destination (Point de Vente / Dépôt)</td><td><b>${t.toDepotName}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Article</td><td><b>${t.ingredientName}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Quantité Transférée</td><td><b>${t.qty.toStringAsFixed(2)} ${t.unit}</b></td></tr>
    <tr><td style="background:#f8fafc;font-weight:800;">Valorisation PMP</td><td>${t.unitCostMru.toStringAsFixed(0)} MRU / ${t.unit} → <b>${t.totalValueMru.toStringAsFixed(0)} MRU</b></td></tr>
    ${t.note.isNotEmpty ? '<tr><td style="background:#f8fafc;font-weight:800;">Motif / Observations</td><td>${t.note}</td></tr>' : ''}
  </table>
  <table style="width:100%;margin-top:28px;font-size:12px;">
    <tr>
      <td style="width:50%;text-align:center;"><b>Signature Expéditeur (${t.fromDepotName})</b><br/><br/><br/>___________________</td>
      <td style="width:50%;text-align:center;"><b>Signature Réceptionnaire (${t.toDepotName})</b><br/><br/><br/>___________________</td>
    </tr>
  </table>
</div>''';
    printReportA4Html('Bon de Transfert ${t.id}', html);
  }

  void _exportMultiDepotCsv() {
    final items = _catalogItems;
    final headers = <String>[
      'SKU',
      'Article',
      'Unite',
      'PMP_MRU',
      ..._depots.map((d) => d.name),
      'Total_Depots',
      'Valeur_Totale_MRU',
    ];
    final rows = <List<String>>[headers];
    for (final it in items) {
      double tot = 0;
      final depotCols = _depots.map((d) {
        final q = _qtyInDepot(d.id, it.id);
        tot += q;
        return q.toStringAsFixed(2);
      }).toList();
      rows.add([
        it.sku,
        it.nameFr,
        it.unit,
        it.pmpCostMru.toStringAsFixed(0),
        ...depotCols,
        tot.toStringAsFixed(2),
        (tot * it.pmpCostMru).toStringAsFixed(0),
      ]);
    }
    downloadTextFile(
      'multi_depots_stocks.csv',
      '\uFEFF${rows.map((r) => r.map((c) => '"${c.replaceAll('"', '""')}"').join(';')).join('\n')}',
    );
  }

  Widget _buildPosLinkTab(PosPalette p) {
    final activeDepots = _depots.where((d) => d.active).toList();
    final selectableDepots = activeDepots.isNotEmpty ? activeDepots : _depots;
    final centralId = selectableDepots.any((d) => d.id == _receiptDepotId)
        ? _receiptDepotId
        : selectableDepots.first.id;

    // Inclut TOUS les postes (C1, C2, C3 Comptabilité, C4 Back-Office, TAB1, BRN1)
    // afin qu'aucun poste ne reste lié par défaut à un dépôt non voulu !
    final terminals = _isMarketMode && widget.store.market.terminals.isNotEmpty
        ? widget.store.market.terminals
            .where((t) => t.role != 'CUSTOMER_DISPLAY')
            .map((t) => (
                  code: t.code,
                  name: '${t.roleEmoji} ${t.code} — ${t.name}',
                  subtitle: '${t.roleLabel} · ${t.location}',
                ))
            .toList()
        : [
            (
              code: 'RESTO-POS',
              name: '🖥️ Caisse Principale & Salle (Point de Vente)',
              subtitle: 'Déduction automatique des fiches techniques à la vente',
            ),
          ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: ListView(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.primary.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.link_rounded, color: p.primary, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '🔗 Liaison Directe Dépôts ↔ Points de Vente (Caisses & Réceptions)',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13.5,
                            color: p.textPrimary),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Chaque vente encaissée déduit automatiquement le stock du Dépôt lié à cette Caisse, et chaque Bon de Réception (BR) alimente le Dépôt de Réception choisi.',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // 1. Dépôt de Réception Fournisseurs (BR)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                const Text('📥', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Dépôt d’Entrée des Achats / Bons de Réception (BR)',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            color: p.textPrimary),
                      ),
                      Text(
                        'Où arrivent les marchandises livrées par les fournisseurs avant transfert vers la surface de vente.',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: centralId,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Dépôt Réception BR',
                      border: OutlineInputBorder(),
                    ),
                    items: selectableDepots
                        .map((d) => DropdownMenuItem(
                              value: d.id,
                              child: Text('${d.iconEmoji} ${d.name}',
                                  overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _receiptDepotId = v);
                      _save();
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '🏪 Tous les Postes / Terminaux Connectés (${terminals.length})',
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                    color: p.textPrimary),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.done_all_rounded, size: 16),
                label: const Text('Lier TOUS les postes au Dépôt Central',
                    style:
                        TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                onPressed: () {
                  setState(() {
                    for (final term in terminals) {
                      _posDepotLinks[term.code.trim().toUpperCase()] =
                          centralId;
                    }
                  });
                  _save();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                          '✅ Tous les postes (C1, C2, C3, C4, TAB1, BRN1) sont désormais liés au Dépôt Central.'),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...terminals.map((term) {
            final rawLinked = _linkedDepotIdForTerminal(term.code);
            final linkedId = selectableDepots.any((d) => d.id == rawLinked)
                ? rawLinked
                : centralId;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceAlt.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 260,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          term.name,
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                              color: p.textPrimary),
                        ),
                        Text(
                          term.subtitle,
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 250,
                    child: DropdownButtonFormField<String>(
                      initialValue: linkedId,
                      isDense: true,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Dépôt lié à ce Poste',
                        border: OutlineInputBorder(),
                      ),
                      items: selectableDepots
                          .map((d) => DropdownMenuItem(
                                value: d.id,
                                child: Text('${d.iconEmoji} ${d.name}',
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          _posDepotLinks[term.code.trim().toUpperCase()] = v;
                        });
                        _save();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                '🔗 ${term.code} est maintenant lié au dépôt "${_depots.firstWhere((d) => d.id == v).name}".'),
                          ),
                        );
                      },
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _replenishPosDepotFromCentral(linkedId),
                    icon: const Icon(Icons.bolt_rounded, size: 17),
                    label: const Text('Réappro. depuis Central'),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final isAr = store.lang == 'ar';
    return AnimatedBuilder(
      animation: Listenable.merge([store, store.market]),
      builder: (context, _) {
        final q = _search.trim().toLowerCase();
        final allItems = _catalogItems;
        _syncLiveFromCatalogIfDrifted(allItems);
        final filteredItems = allItems.where((i) {
          if (q.isEmpty) return true;
          return i.nameFr.toLowerCase().contains(q) ||
              i.nameAr.toLowerCase().contains(q) ||
              i.sku.toLowerCase().contains(q) ||
              i.barcode.toLowerCase().contains(q);
        }).toList();

        return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  selected: _viewMode == 0,
                  onSelected: (_) => setState(() => _viewMode = 0),
                  label: Text('🏬 Stock par Dépôt (${_depots.length})'),
                ),
                ChoiceChip(
                  selected: _viewMode == 1,
                  onSelected: (_) => setState(() => _viewMode = 1),
                  label: const Text('🔗 Liaison Dépôt ↔ Point de Vente'),
                ),
                ChoiceChip(
                  selected: _viewMode == 2,
                  onSelected: (_) => setState(() => _viewMode = 2),
                  label: Text('🔁 Bons de Transfert (${_transfers.length})'),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.add_business_rounded, size: 16),
                  label: const Text('+ Nouveau Dépôt'),
                  onPressed: _openCreateDepotDialog,
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.table_view_rounded, size: 16),
                  label: const Text('Excel / CSV'),
                  onPressed: _exportMultiDepotCsv,
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                  label: const Text('Transfert Dépôt → POS'),
                  onPressed: () => _openTransferDialog(),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 68,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _depotCard(
                p: p,
                selected: _selectedDepotFilter == 'ALL',
                emoji: '🌐',
                title: isAr ? 'كل المخازن' : 'Tous les Dépôts',
                subtitle:
                    'Total PMP : ${_allDepotsValuation(allItems).toStringAsFixed(0)} MRU · ${_depots.length} dépôts',
                onTap: () => setState(() => _selectedDepotFilter = 'ALL'),
              ),
              ..._depots.map((d) => _depotCard(
                    p: p,
                    selected: _selectedDepotFilter == d.id,
                    emoji: d.iconEmoji,
                    title: d.active ? d.name : '${d.name} (Suspendu)',
                    subtitle: d.active
                        ? 'Val. PMP : ${_depotValuation(d.id).toStringAsFixed(0)} MRU'
                        : '⏸️ Dépôt suspendu (Mode Dépôt Unique)',
                    isSuspended: !d.active,
                    onTap: () => setState(() => _selectedDepotFilter = d.id),
                    onToggleActive: d.isDefault
                        ? null
                        : () {
                            final nextActive = !d.active;
                            final centralId = _depots
                                    .where((x) => x.active && x.id != d.id)
                                    .map((x) => x.id)
                                    .firstOrNull ??
                                _depots.first.id;
                            setState(() {
                              final idx =
                                  _depots.indexWhere((x) => x.id == d.id);
                              if (idx != -1) {
                                _depots[idx] =
                                    _depots[idx].copyWith(active: nextActive);
                              }
                              if (!nextActive) {
                                // Regrouper tout stock de ce dépôt sur le Dépôt Central + réaffecter ses postes
                                for (final it in allItems) {
                                  final q = _qtyInDepot(d.id, it.id);
                                  if (q.abs() > 0.0001) {
                                    final cQ = _qtyInDepot(centralId, it.id);
                                    _setQtyInDepot(centralId, it.id, cQ + q);
                                    _setQtyInDepot(d.id, it.id, 0);
                                  }
                                }
                                for (final k in _posDepotLinks.keys.toList()) {
                                  if (_posDepotLinks[k] == d.id) {
                                    _posDepotLinks[k] = centralId;
                                  }
                                }
                                if (_receiptDepotId == d.id) {
                                  _receiptDepotId = centralId;
                                }
                              }
                            });
                            _save();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(nextActive
                                    ? '▶️ Dépôt « ${d.name} » réactivé.'
                                    : '⏸️ Dépôt « ${d.name} » suspendu : son stock et ses postes ont été basculés sur le Dépôt Central.'),
                              ),
                            );
                          },
                    onDelete: d.isDefault
                        ? null
                        : () {
                            setState(() {
                              _depots.removeWhere((x) => x.id == d.id);
                              if (_selectedDepotFilter == d.id) {
                                _selectedDepotFilter = 'ALL';
                              }
                            });
                            _save();
                          },
                  )),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_viewMode == 1)
          Expanded(child: _buildPosLinkTab(p))
        else if (_viewMode == 0) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search_rounded, size: 18),
                    hintText: 'Rechercher un article, code-barres ou SKU...',
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.sync_rounded, size: 16),
                label: const Text('Tout regrouper sur Central'),
                onPressed: () {
                  final centralId = _depots.any((d) => d.id == _receiptDepotId)
                      ? _receiptDepotId
                      : _depots.first.id;
                  setState(() {
                    for (final it in allItems) {
                      for (final d in _depots) {
                        _setQtyInDepot(
                            d.id, it.id, d.id == centralId ? it.currentStock : 0.0);
                      }
                    }
                  });
                  _save();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                          '✅ Stock réel (Articles Pro) regroupé à 100 % sur le Dépôt Central (autres dépôts à 0).'),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: filteredItems.isEmpty
                  ? Center(
                      child: Text('Aucun article en stock.',
                          style: TextStyle(color: p.textMuted)))
                  : Builder(
                      builder: (_) {
                        final visibleDepots = _selectedDepotFilter == 'ALL'
                            ? _depots
                            : _depots
                                .where((d) => d.id == _selectedDepotFilter)
                                .toList();
                        return Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: p.surfaceAlt,
                                borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(11)),
                                border: Border(
                                    bottom: BorderSide(color: p.border)),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      'Article / Code-barres / SKU',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                          color: p.textPrimary),
                                    ),
                                  ),
                                  ...visibleDepots.map((d) => Expanded(
                                        flex: 2,
                                        child: Text(
                                          '${d.iconEmoji} ${d.name}',
                                          textAlign: TextAlign.center,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 11.5,
                                              color: p.textPrimary),
                                        ),
                                      )),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      'Total · Val. PMP',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                          color: p.primary),
                                    ),
                                  ),
                                  const SizedBox(width: 44),
                                ],
                              ),
                            ),
                            Expanded(
                              child: ListView.separated(
                                itemCount: filteredItems.length,
                                separatorBuilder: (_, __) =>
                                    Divider(height: 1, color: p.border),
                                itemBuilder: (_, idx) {
                                  final it = filteredItems[idx];
                                  final sumDepots = _depots.fold<double>(0,
                                      (s, d) => s + _qtyInDepot(d.id, it.id));
                                  final valMru = sumDepots * it.pmpCostMru;
                                  return Container(
                                    color: idx.isOdd
                                        ? p.surfaceAlt.withValues(alpha: 0.35)
                                        : Colors.transparent,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 8),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 3,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                it.nameFr,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 12.5,
                                                    color: p.textPrimary),
                                              ),
                                              Text(
                                                '${it.sku.isNotEmpty ? '${it.sku} · ' : ''}${it.barcode.isNotEmpty ? 'CB: ${it.barcode} · ' : ''}${it.unit} · PMP : ${it.pmpCostMru.toStringAsFixed(0)} MRU',
                                                style: TextStyle(
                                                    fontSize: 10.5,
                                                    color: p.textMuted),
                                              ),
                                            ],
                                          ),
                                        ),
                                        ...visibleDepots.map((d) {
                                          final qd = _qtyInDepot(d.id, it.id);
                                          final isNeg = qd < -0.0001;
                                          final hasQty = qd > 0.0001;
                                          return Expanded(
                                            flex: 2,
                                            child: Center(
                                              child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                onTap: () =>
                                                    _openAdjustDepotStockDialog(
                                                        d, it),
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 10,
                                                      vertical: 5),
                                                  decoration: BoxDecoration(
                                                    color: isNeg
                                                        ? p.danger.withValues(
                                                            alpha: 0.14)
                                                        : (hasQty
                                                            ? p.primary
                                                                .withValues(
                                                                    alpha: 0.10)
                                                            : p.surfaceAlt),
                                                    borderRadius:
                                                        BorderRadius.circular(8),
                                                    border: Border.all(
                                                      color: isNeg
                                                          ? p.danger
                                                          : (hasQty
                                                              ? p.primary
                                                                  .withValues(
                                                                      alpha:
                                                                          0.35)
                                                              : p.border),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    '${qd.toStringAsFixed(qd % 1 == 0 ? 0 : 2)} ${it.unit}',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: isNeg
                                                          ? p.danger
                                                          : (hasQty
                                                              ? p.primary
                                                              : p.textMuted),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        }),
                                        Expanded(
                                          flex: 2,
                                          child: Builder(builder: (_) {
                                            final resQty = _isMarketMode
                                                ? widget.store.market
                                                    .reservedQtyForArticle(it.id)
                                                : 0.0;
                                            final dispQty = sumDepots - resQty;
                                            String fmtQ(double v) =>
                                                v.toStringAsFixed(
                                                    v % 1 == 0 ? 0 : 2);
                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                Text(
                                                  resQty > 0.0001
                                                      ? 'Dispo ${fmtQ(dispQty)} ${it.unit}'
                                                      : '${fmtQ(sumDepots)} ${it.unit}',
                                                  style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      color: resQty > 0.0001
                                                          ? Colors.deepOrange
                                                          : p.textPrimary),
                                                ),
                                                if (resQty > 0.0001)
                                                  Text(
                                                    '🔒 Rés. ${fmtQ(resQty)} · Brut ${fmtQ(sumDepots)}',
                                                    style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: Colors
                                                            .orange.shade800),
                                                  ),
                                                Text(
                                                  '${valMru.toStringAsFixed(0)} MRU',
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: p.primary),
                                                ),
                                              ],
                                            );
                                          }),
                                        ),
                                        SizedBox(
                                          width: 44,
                                          child: IconButton(
                                            tooltip: 'Transférer vers Point de Vente',
                                            icon: Icon(
                                                Icons.swap_horiz_rounded,
                                                color: p.primary,
                                                size: 20),
                                            onPressed: () =>
                                                _openTransferDialog(
                                                    preselected: it),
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
                      },
                    ),
            ),
          ),
        ] else ...[
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: _transfers.isEmpty
                  ? Center(
                      child: Text(
                        'Aucun bon de transfert enregistré. Cliquez sur "Transfert Dépôt → POS".',
                        style: TextStyle(color: p.textMuted),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _transfers.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, color: p.border),
                      itemBuilder: (_, idx) {
                        final t = _transfers[idx];
                        return ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            radius: 17,
                            backgroundColor: p.primary.withValues(alpha: 0.14),
                            child: Icon(Icons.swap_horiz_rounded,
                                size: 18, color: p.primary),
                          ),
                          title: Text(
                            '${t.id} · ${t.ingredientName} — ${t.qty.toStringAsFixed(2)} ${t.unit}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                          subtitle: Text(
                            '${t.date} · ${t.fromDepotName} → ${t.toDepotName} · Val: ${t.totalValueMru.toStringAsFixed(0)} MRU${t.note.isNotEmpty ? ' · ${t.note}' : ''}',
                            style:
                                TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                          trailing: OutlinedButton.icon(
                            icon: const Icon(Icons.picture_as_pdf_rounded,
                                size: 15),
                            label: const Text('Bon PDF',
                                style: TextStyle(fontSize: 11.5)),
                            onPressed: () => _printTransferSlipPdf(t),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ],
    );
      },
    );
  }

  Widget _depotCard({
    required PosPalette p,
    required bool selected,
    required String emoji,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool isSuspended = false,
    VoidCallback? onToggleActive,
    VoidCallback? onDelete,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isSuspended
                ? p.surfaceAlt.withValues(alpha: 0.6)
                : (selected ? p.primary.withValues(alpha: 0.14) : p.surface),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSuspended
                  ? Colors.orange.withValues(alpha: 0.65)
                  : (selected ? p.primary : p.border),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(isSuspended ? '⏸️' : emoji,
                  style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                          color: isSuspended
                              ? Colors.orange.shade700
                              : (selected ? p.primary : p.textPrimary))),
                  Text(subtitle,
                      style: TextStyle(fontSize: 11, color: p.textMuted)),
                ],
              ),
              if (onToggleActive != null) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: isSuspended
                      ? 'Réactiver ce dépôt'
                      : 'Suspendre ce dépôt (Mode Dépôt Unique)',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: onToggleActive,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: (isSuspended ? Colors.green : Colors.orange)
                            .withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isSuspended ? '▶️ Activer' : '⏸️ Suspendre',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: isSuspended
                              ? Colors.green.shade700
                              : Colors.orange.shade800,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              if (onDelete != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(Icons.close_rounded, size: 15, color: p.danger),
                  onPressed: onDelete,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
