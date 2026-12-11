import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../models/pos_models.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _MarketCartLine {
  final String lineId;
  final MarketArticle article;
  final MarketPackagingUnit? packaging;
  double qty; // units, packs, or kg
  final double? overrideUnitPriceMru;

  _MarketCartLine({
    required this.lineId,
    required this.article,
    this.packaging,
    required this.qty,
    this.overrideUnitPriceMru,
  });

  double get conversionFactor => packaging?.conversionFactor ?? 1.0;

  double get baseUnitsToDeduct => qty * conversionFactor;

  double get effectiveUnitPriceMru {
    if (overrideUnitPriceMru != null) return overrideUnitPriceMru!;
    if (packaging != null) return packaging!.sellingPriceMru;
    return article.unitPriceForQty(qty);
  }

  String get tierTag {
    if (packaging != null) return packaging!.label;
    if (article.wholesalePriceMru > 0 &&
        article.wholesaleMinQty > 0 &&
        qty >= article.wholesaleMinQty) {
      return 'GROS';
    }
    if (article.semiWholesalePriceMru > 0 &&
        article.semiWholesaleMinQty > 0 &&
        qty >= article.semiWholesaleMinQty) {
      return '1/2 GROS';
    }
    return '';
  }

  double get lineTotalTtc => effectiveUnitPriceMru * qty;

  double get lineTotalHt => article.vatPercent > 0
      ? lineTotalTtc / (1 + article.vatPercent / 100.0)
      : lineTotalTtc;

  double get lineVatMru => lineTotalTtc - lineTotalHt;
}

class _ParkedMarketTicket {
  final String id;
  final DateTime parkedAt;
  final List<_MarketCartLine> lines;
  final double discountPercent;

  _ParkedMarketTicket({
    required this.id,
    required this.parkedAt,
    required this.lines,
    required this.discountPercent,
  });

  double get total =>
      lines.fold<double>(0.0, (s, l) => s + l.lineTotalTtc) *
      (1 - discountPercent / 100.0);
}

/// Full·Tek Market — Real Supermarket POS Register (Scanner EAN-13, Balances 20-29,
/// Multi-Packs, Wholesale Tiers, Park/Recall Tickets, Rendu Monnaie & 80mm Receipt).
class MarketPosView extends StatefulWidget {
  final PosStore store;
  const MarketPosView({super.key, required this.store});

  @override
  State<MarketPosView> createState() => _MarketPosViewState();
}

class _MarketPosViewState extends State<MarketPosView> {
  final _scanCtrl = TextEditingController();
  final _scanFocus = FocusNode();

  final List<_MarketCartLine> _cart = [];
  final List<_ParkedMarketTicket> _parked = [];
  String _selectedRayonId = 'ALL'; // ALL | WEIGHED | <rayonId>
  double _discountPercent = 0.0;
  double _tenderedCashMru = 0.0;
  int _ticketSeq = 1001;

  MarketStore get _mkt => widget.store.market;

  @override
  void initState() {
    super.initState();
    _mkt.bindTenant(widget.store.tenantCode);
    _mkt.addListener(_onStoreChanged);
  }

  @override
  void dispose() {
    _mkt.removeListener(_onStoreChanged);
    _scanCtrl.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  double get _grossTtc =>
      _cart.fold<double>(0.0, (s, l) => s + l.lineTotalTtc);

  /// M4: Automatic Supermarket Promotions savings across all cart lines.
  double get _autoPromoMru => _cart.fold<double>(0.0, (s, l) {
        if (l.packaging != null) return s;
        final hit = _mkt.bestPromoForLine(
          article: l.article,
          qty: l.qty,
          unitPriceMru: l.effectiveUnitPriceMru,
        );
        return s + (hit?.discountMru ?? 0.0);
      });

  double get _afterPromoTtc => (_grossTtc - _autoPromoMru).clamp(0.0, 1e12);

  double get _discountMru => _afterPromoTtc * (_discountPercent / 100.0);

  double get _netTotal => (_afterPromoTtc - _discountMru).clamp(0.0, 1e12);

  double get _totalVat16 {
    final ratio = _grossTtc > 0 ? (_netTotal / _grossTtc) : 1.0;
    final rawVat = _cart
        .where((l) => l.article.vatPercent > 0)
        .fold<double>(0.0, (s, l) => s + l.lineVatMru);
    return rawVat * ratio;
  }

  double get _totalHt => _netTotal - _totalVat16;

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _addLine({
    required MarketArticle article,
    MarketPackagingUnit? packaging,
    double qty = 1.0,
    double? overrideUnitPriceMru,
  }) {
    setState(() {
      final idx = _cart.indexWhere((l) =>
          l.article.id == article.id &&
          l.packaging?.id == packaging?.id &&
          !article.isWeighed);
      if (idx != -1) {
        _cart[idx].qty += qty;
      } else {
        _cart.insert(
          0,
          _MarketCartLine(
            lineId: 'ml-${DateTime.now().microsecondsSinceEpoch}',
            article: article,
            packaging: packaging,
            qty: qty,
            overrideUnitPriceMru: overrideUnitPriceMru,
          ),
        );
      }
      _tenderedCashMru = 0;
    });
  }

  void _handleScanSubmit(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;
    final res = _mkt.decodeAndResolveScan(code);
    if (res != null) {
      _addLine(
        article: res.article,
        packaging: res.packaging,
        qty: res.qty,
        overrideUnitPriceMru: res.overrideUnitPriceMru,
      );
      _scanCtrl.clear();
      _scanFocus.requestFocus();
      if (res.fromScaleBarcode) {
        _toast(
            '⚖️ Balance décodée : ${res.article.nameFr} (${res.qty.toStringAsFixed(3)} kg)');
      } else if (res.packaging != null) {
        _toast(
            '📦 ${res.article.nameFr} · ${res.packaging!.label} (${res.packaging!.sellingPriceMru.toStringAsFixed(0)} MRU)');
      }
      return;
    }
    // If not a barcode, keep text as live filter and notify if it looked like a barcode
    if (RegExp(r'^\d{6,}$').hasMatch(code)) {
      _toast('⚠️ Code-barres inconnu : $code', isError: true);
      _scanCtrl.clear();
    }
    _scanFocus.requestFocus();
  }

  Future<void> _onTapArticle(MarketArticle art) async {
    if (art.status == 'BLOCKED') {
      _toast('🚫 Article bloqué à la vente.', isError: true);
      return;
    }
    if (art.isWeighed) {
      await _openWeightDialog(art);
      return;
    }
    if (art.packagings.isNotEmpty) {
      await _openPackChooserDialog(art);
      return;
    }
    _addLine(article: art, qty: 1);
  }

  Future<void> _openWeightDialog(MarketArticle art) async {
    final p = FullTekThemes.paletteOf(context);
    final ctrl = TextEditingController(text: '1.000');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text('⚖️ Pesée — ${art.nameFr} (${art.retailPriceMru.toStringAsFixed(0)} MRU/kg)'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Poids (kg)',
                  suffixText: 'kg',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: ['0.250', '0.500', '0.750', '1.000', '1.500', '2.000']
                    .map((w) => ActionChip(
                          label: Text('$w kg'),
                          onPressed: () {
                            final val = double.parse(w);
                            _addLine(article: art, qty: val);
                            Navigator.of(ctx).pop();
                          },
                        ))
                    .toList(),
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
              final w = double.tryParse(ctrl.text.trim().replaceAll(',', '.')) ?? 0;
              if (w <= 0) return;
              _addLine(article: art, qty: w);
              Navigator.of(ctx).pop();
            },
            child: const Text('Ajouter au ticket'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    _scanFocus.requestFocus();
  }

  Future<void> _openPackChooserDialog(MarketArticle art) async {
    final p = FullTekThemes.paletteOf(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text('📦 Choisir Conditionnement — ${art.nameFr}'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: p.border),
                ),
                leading: const Icon(Icons.looks_one_rounded),
                title: Text('Unité (1 ${art.baseUnit})',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                trailing: Text(
                  '${art.retailPriceMru.toStringAsFixed(0)} MRU',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: p.primary,
                      fontSize: 14),
                ),
                onTap: () {
                  _addLine(article: art, qty: 1);
                  Navigator.of(ctx).pop();
                },
              ),
              ...art.packagings.map((pk) => Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: p.primary.withValues(alpha: 0.4)),
                      ),
                      leading: Icon(Icons.inventory_2_rounded, color: p.primary),
                      title: Text(
                        '${pk.label} (×${pk.conversionFactor.toStringAsFixed(0)} ${art.baseUnit})',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: pk.barcode.isNotEmpty
                          ? Text('EAN: ${pk.barcode}',
                              style: const TextStyle(
                                  fontFamily: 'monospace', fontSize: 11))
                          : null,
                      trailing: Text(
                        '${pk.sellingPriceMru.toStringAsFixed(0)} MRU',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: p.primary,
                            fontSize: 14),
                      ),
                      onTap: () {
                        _addLine(article: art, packaging: pk, qty: 1);
                        Navigator.of(ctx).pop();
                      },
                    ),
                  )),
            ],
          ),
        ),
      ),
    );
    _scanFocus.requestFocus();
  }

  void _parkCurrentTicket() {
    if (_cart.isEmpty) return;
    setState(() {
      _parked.insert(
        0,
        _ParkedMarketTicket(
          id: 'ATT-${_parked.length + 1}',
          parkedAt: DateTime.now(),
          lines: List<_MarketCartLine>.from(_cart),
          discountPercent: _discountPercent,
        ),
      );
      _cart.clear();
      _discountPercent = 0;
      _tenderedCashMru = 0;
    });
    _toast('⏸️ Ticket mis en attente (F6).');
  }

  Future<void> _openParkedTicketsDialog() async {
    final p = FullTekThemes.paletteOf(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text('⏸️ Tickets en attente (${_parked.length})'),
        content: SizedBox(
          width: 420,
          child: _parked.isEmpty
              ? const Text('Aucun ticket en attente.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: _parked.map((tk) {
                    return Card(
                      color: p.surfaceAlt,
                      child: ListTile(
                        title: Text(
                          '${tk.id} · ${tk.lines.length} ligne(s) — ${tk.total.toStringAsFixed(0)} MRU',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          tk.lines.map((l) => l.article.nameFr).take(3).join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: FilledButton(
                          onPressed: () {
                            setState(() {
                              _cart
                                ..clear()
                                ..addAll(tk.lines);
                              _discountPercent = tk.discountPercent;
                              _parked.remove(tk);
                            });
                            Navigator.of(ctx).pop();
                          },
                          child: const Text('Reprendre'),
                        ),
                      ),
                    );
                  }).toList(),
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer')),
        ],
      ),
    );
  }

  Future<void> _openDiscountDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final ctrl = TextEditingController(
        text: _discountPercent > 0 ? _discountPercent.toStringAsFixed(0) : '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: const Text('🏷️ Remise Ticket (%)'),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Remise (%)', suffixText: '%', isDense: true),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [0, 5, 10, 15, 20]
                    .map((pct) => ChoiceChip(
                          label: Text('$pct%'),
                          selected: _discountPercent == pct.toDouble(),
                          onSelected: (_) {
                            setState(() => _discountPercent = pct.toDouble());
                            Navigator.of(ctx).pop();
                          },
                        ))
                    .toList(),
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
              final v = double.tryParse(ctrl.text.trim()) ?? 0;
              setState(() => _discountPercent = v.clamp(0.0, 100.0));
              Navigator.of(ctx).pop();
            },
            child: const Text('Appliquer'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _completeMarketCheckout(String paymentMethodLabel) async {
    if (_cart.isEmpty) {
      _toast('Panier vide — scannez un article.', isError: true);
      return;
    }
    final ticketNo = 'MKT-${_ticketSeq++}';
    final total = _netTotal;
    final vat16 = _totalVat16;
    final ht = _totalHt;
    final discountAmt = _discountMru;
    final tendered =
        paymentMethodLabel == 'Espèces' && _tenderedCashMru >= total
            ? _tenderedCashMru
            : total;
    final changeDue = (tendered - total).clamp(0.0, 1e12);

    // 1. M1 + M2 + M4: Deduct base-unit stock in FEFO order, log Stock Card movement & record line-level sales/margin analytics (net of auto-promos & ticket discount)
    final discountFactor =
        _discountPercent > 0 ? (1.0 - _discountPercent / 100.0) : 1.0;
    _mkt.deductStockForSaleLines(
      ticketNumber: ticketNo,
      paymentMethod: paymentMethodLabel,
      staffName: widget.store.currentStaff?.name ?? 'Caisse',
      lines: _cart.map((l) {
        final promoHit = l.packaging == null
            ? _mkt.bestPromoForLine(
                article: l.article,
                qty: l.qty,
                unitPriceMru: l.effectiveUnitPriceMru,
              )
            : null;
        final lineNetAfterPromo =
            (l.lineTotalTtc - (promoHit?.discountMru ?? 0.0)).clamp(0.0, 1e12);
        final finalLineTotal = lineNetAfterPromo * discountFactor;
        final finalUnit = l.qty > 0 ? finalLineTotal / l.qty : 0.0;
        return (
          articleId: l.article.id,
          qtySold: l.qty,
          baseUnitsQty: l.baseUnitsToDeduct,
          unitPriceTtcMru: finalUnit,
          lineTotalTtcMru: finalLineTotal,
        );
      }).toList(),
    );

    // 2. Record sale in PosStore so X/Z, Sales Journal, Accounting & Cloud Sync stay 100% unified
    final summaryLabel = _cart
        .map((l) =>
            '${l.article.isWeighed ? '${l.qty.toStringAsFixed(2)}kg' : '${l.qty.toStringAsFixed(0)}×'} ${l.article.shortTicketLabel.isNotEmpty ? l.article.shortTicketLabel : l.article.nameFr}')
        .take(3)
        .join(' + ');
    widget.store.recordDirectServiceSale(
      serviceTag: 'MARKET',
      ticketId: ticketNo,
      itemLabel: summaryLabel,
      amountMru: total,
      paymentMethodLabel: paymentMethodLabel,
      quantity: _cart.length,
    );

    // 3. Build 80mm Supermarket Thermal Receipt
    final linesTxt = _cart.map((l) {
      final qtyStr = l.article.isWeighed
          ? '${l.qty.toStringAsFixed(3)}kg'
          : '${l.qty.toStringAsFixed(0)}x';
      final lbl = l.packaging != null
          ? '${l.article.shortTicketLabel} (${l.packaging!.label})'
          : (l.article.shortTicketLabel.isNotEmpty
              ? l.article.shortTicketLabel
              : l.article.nameFr);
      return '$qtyStr $lbl  ${l.lineTotalTtc.toStringAsFixed(0)} MRU';
    }).join('\n');

    final receiptText = [
      '====================================',
      '       ${widget.store.tenantName.toUpperCase()}',
      '        TICKET DE CAISSE MARKET',
      '------------------------------------',
      'Ticket : $ticketNo',
      'Mode   : $paymentMethodLabel',
      '------------------------------------',
      linesTxt,
      '------------------------------------',
      if (discountAmt > 0.01)
        'Remise (${_discountPercent.toStringAsFixed(0)}%) : -${discountAmt.toStringAsFixed(0)} MRU',
      'Total HT       : ${ht.toStringAsFixed(0)} MRU',
      'TVA (16%)      : ${vat16.toStringAsFixed(0)} MRU',
      'NET A PAYER    : ${total.toStringAsFixed(0)} MRU',
      if (paymentMethodLabel == 'Espèces') ...[
        'Recu Especes   : ${tendered.toStringAsFixed(0)} MRU',
        'Rendu Monnaie  : ${changeDue.toStringAsFixed(0)} MRU',
      ],
      '====================================',
      '     Merci de votre visite !',
    ].join('\n');

    setState(() {
      _cart.clear();
      _discountPercent = 0;
      _tenderedCashMru = 0;
    });

    await widget.store.sendDirectPrintJob(
      stationKey: 'CAISSE',
      text: receiptText,
    );

    if (!mounted) return;
    final p = FullTekThemes.paletteOf(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Row(
          children: [
            Icon(Icons.check_circle_rounded, color: p.success),
            const SizedBox(width: 8),
            Text('Ticket $ticketNo encaissé (${total.toStringAsFixed(0)} MRU)'),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: SelectableText(
                receiptText,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Client suivant'),
          ),
        ],
      ),
    );
    _scanFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final q = _scanCtrl.text.trim().toLowerCase();
    final filtered = _mkt.articles.where((a) {
      if (a.status != 'ACTIVE') return false;
      if (_selectedRayonId == 'WEIGHED' && !a.isWeighed && a.primaryBarcode.isNotEmpty) {
        return false;
      } else if (_selectedRayonId != 'ALL' &&
          _selectedRayonId != 'WEIGHED' &&
          a.rayonId != _selectedRayonId) {
        return false;
      }
      if (q.isEmpty || RegExp(r'^\d+\*').hasMatch(q)) return true;
      return a.nameFr.toLowerCase().contains(q) ||
          a.nameAr.toLowerCase().contains(q) ||
          a.sku.toLowerCase().contains(q) ||
          a.primaryBarcode.toLowerCase().contains(q) ||
          a.pluCode.toLowerCase().contains(q);
    }).toList();

    final changeDue =
        (_tenderedCashMru > _netTotal) ? (_tenderedCashMru - _netTotal) : 0.0;

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ═════════════════════════════════════════════════════════════════
          // LEFT PANE: SCANNER + RAYONS + SUPERMARKET PRODUCT GRID
          // ═════════════════════════════════════════════════════════════════
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Scanner Bar + Quick Demo Scans
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('market_scanner_input'),
                        controller: _scanCtrl,
                        focusNode: _scanFocus,
                        autofocus: true,
                        onSubmitted: _handleScanSubmit,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.qr_code_scanner_rounded,
                              color: Color(0xFF10B981)),
                          hintText:
                              'Scanner EAN-13, Balance (20...), PLU ou 5*code · Entrée pour ajouter',
                          filled: true,
                          fillColor: p.surface,
                          isDense: true,
                          suffixIcon: IconButton(
                            tooltip: 'Valider scan',
                            icon: const Icon(Icons.keyboard_return_rounded),
                            onPressed: () => _handleScanSubmit(_scanCtrl.text),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.scale_rounded, size: 16),
                      label: const Text('Test Balance 1.25kg',
                          style: TextStyle(fontSize: 11.5)),
                      onPressed: () => _handleScanSubmit('2000105012508'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.inventory_2_rounded, size: 16),
                      label: const Text('Test Pack 6',
                          style: TextStyle(fontSize: 11.5)),
                      onPressed: () => _handleScanSubmit('6130001000067'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Horizontal Rayon Quick Filters
                SizedBox(
                  height: 38,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          showCheckmark: false,
                          label: Text('Tout (${_mkt.articles.length})'),
                          selected: _selectedRayonId == 'ALL',
                          onSelected: (_) =>
                              setState(() => _selectedRayonId = 'ALL'),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          showCheckmark: false,
                          label: const Text('⚖️ Pesés / Sans EAN'),
                          selected: _selectedRayonId == 'WEIGHED',
                          onSelected: (_) =>
                              setState(() => _selectedRayonId = 'WEIGHED'),
                        ),
                      ),
                      ..._mkt.rayons.map((r) => Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              showCheckmark: false,
                              label: Text(r.nameFr),
                              selected: _selectedRayonId == r.id,
                              onSelected: (_) =>
                                  setState(() => _selectedRayonId = r.id),
                            ),
                          )),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                // Supermarket Articles Grid
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun article correspondant.',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : GridView.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 230,
                            childAspectRatio: 1.32,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                          itemCount: filtered.length,
                          itemBuilder: (_, idx) {
                            final a = filtered[idx];
                            return Material(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _onTapArticle(a),
                                child: Container(
                                  padding: const EdgeInsets.all(11),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: a.isLowStock
                                          ? p.danger.withValues(alpha: 0.55)
                                          : p.border,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            a.isWeighed
                                                ? '⚖️ PLU ${a.pluCode}'
                                                : a.sku,
                                            style: TextStyle(
                                              fontFamily: 'monospace',
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: a.isWeighed
                                                  ? Colors.teal
                                                  : p.textMuted,
                                            ),
                                          ),
                                          const Spacer(),
                                          if (a.trackStock)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: (a.isLowStock
                                                        ? p.danger
                                                        : const Color(
                                                            0xFF10B981))
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                '${a.currentStockBaseUnit.toStringAsFixed(0)} ${a.baseUnit}',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w900,
                                                  color: a.isLowStock
                                                      ? p.danger
                                                      : const Color(0xFF10B981),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        a.nameFr,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      if (a.nameAr.isNotEmpty)
                                        Text(
                                          a.nameAr,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              color: p.textMuted),
                                        ),
                                      const Spacer(),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            '${a.retailPriceMru.toStringAsFixed(0)} MRU/${a.baseUnit}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13.5,
                                              color: Color(0xFF10B981),
                                            ),
                                          ),
                                          if (a.packagings.isNotEmpty)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: p.primary
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: Text(
                                                '+${a.packagings.length} Pack',
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: p.primary,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // ═════════════════════════════════════════════════════════════════
          // RIGHT PANE: SUPERMARKET RECEIPT CART & EXPRESS CHECKOUT
          // ═════════════════════════════════════════════════════════════════
          SizedBox(
            width: 410,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Ticket Header & Park/Recall (F6)
                  Row(
                    children: [
                      const Icon(Icons.receipt_long_rounded,
                          color: Color(0xFF10B981), size: 20),
                      const SizedBox(width: 6),
                      Text(
                        'Ticket #MKT-$_ticketSeq',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          color: p.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.pause_circle_outline_rounded,
                            size: 15),
                        label: Text(
                          _cart.isNotEmpty
                              ? 'Attente (${_parked.length})'
                              : 'Rappeler (${_parked.length})',
                          style: const TextStyle(fontSize: 11),
                        ),
                        onPressed: _cart.isNotEmpty
                            ? _parkCurrentTicket
                            : _openParkedTicketsDialog,
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Remise Ticket',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.percent_rounded, size: 18),
                        onPressed: _cart.isEmpty ? null : _openDiscountDialog,
                      ),
                      IconButton(
                        tooltip: 'Vider le panier',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.delete_sweep_rounded,
                            size: 19, color: p.danger),
                        onPressed: _cart.isEmpty
                            ? null
                            : () => setState(() {
                                  _cart.clear();
                                  _discountPercent = 0;
                                  _tenderedCashMru = 0;
                                }),
                      ),
                    ],
                  ),
                  const Divider(height: 12),
                  // Cart Lines
                  Expanded(
                    child: _cart.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.qr_code_scanner_rounded,
                                    size: 42,
                                    color: p.textMuted.withValues(alpha: 0.45)),
                                const SizedBox(height: 8),
                                Text(
                                  'Scannez un article ou touchez un produit',
                                  style: TextStyle(
                                      color: p.textMuted, fontSize: 12.5),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            itemCount: _cart.length,
                            separatorBuilder: (_, __) =>
                                Divider(height: 1, color: p.border),
                            itemBuilder: (_, idx) {
                              final l = _cart[idx];
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 6),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  l.article.nameFr,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 12.5,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                              ),
                                              if (l.tierTag.isNotEmpty) ...[
                                                const SizedBox(width: 5),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 5,
                                                      vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: Colors.amber
                                                        .withValues(
                                                            alpha: 0.20),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                  ),
                                                  child: Text(
                                                    l.tierTag,
                                                    style: TextStyle(
                                                      fontSize: 9.5,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      color:
                                                          Colors.amber.shade800,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          Text(
                                            '${l.article.isWeighed ? '${l.qty.toStringAsFixed(3)} kg' : l.qty.toStringAsFixed(0)} × ${l.effectiveUnitPriceMru.toStringAsFixed(0)} MRU',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: p.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!l.article.isWeighed) ...[
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.all(4),
                                        icon: const Icon(
                                            Icons.remove_circle_outline,
                                            size: 18),
                                        onPressed: () {
                                          setState(() {
                                            if (l.qty > 1) {
                                              l.qty -= 1;
                                            } else {
                                              _cart.removeAt(idx);
                                            }
                                          });
                                        },
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.all(4),
                                        icon: const Icon(
                                            Icons.add_circle_outline,
                                            size: 18),
                                        onPressed: () =>
                                            setState(() => l.qty += 1),
                                      ),
                                    ],
                                    const SizedBox(width: 6),
                                    Text(
                                      '${l.lineTotalTtc.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12.5,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      constraints: const BoxConstraints(),
                                      padding: const EdgeInsets.only(left: 4),
                                      icon: Icon(Icons.close_rounded,
                                          size: 16, color: p.danger),
                                      onPressed: () =>
                                          setState(() => _cart.removeAt(idx)),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 8),
                  // Totals & VAT Breakdown
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Total HT · TVA (16%)',
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted)),
                            Text(
                                '${_totalHt.toStringAsFixed(0)} · ${_totalVat16.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary)),
                          ],
                        ),
                        if (_autoPromoMru > 0.01) ...[
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('🎁 Promos Auto (2+1 / Offres)',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF10B981))),
                              Text('-${_autoPromoMru.toStringAsFixed(0)} MRU',
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF10B981))),
                            ],
                          ),
                        ],
                        if (_discountMru > 0.01) ...[
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                  'Remise (-${_discountPercent.toStringAsFixed(0)}%)',
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.warning)),
                              Text('-${_discountMru.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.warning)),
                            ],
                          ),
                        ],
                        const Divider(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('NET À PAYER',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900, fontSize: 14)),
                            Text(
                              '${_netTotal.toStringAsFixed(0)} MRU',
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 21,
                                color: Color(0xFF10B981),
                              ),
                            ),
                          ],
                        ),
                        if (_tenderedCashMru > 0) ...[
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                  'Reçu Cash : ${_tenderedCashMru.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textMuted)),
                              Text(
                                'Rendu : ${changeDue.toStringAsFixed(0)} MRU',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.amber,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Quick Cash Tender Chips
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Exact',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w800)),
                        onPressed: _cart.isEmpty
                            ? null
                            : () =>
                                setState(() => _tenderedCashMru = _netTotal),
                      ),
                      ...[200, 500, 1000, 2000, 5000].map((v) => ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: Text('$v',
                                style: const TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w800)),
                            onPressed: _cart.isEmpty
                                ? null
                                : () => setState(
                                    () => _tenderedCashMru = v.toDouble()),
                          )),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Uniform 3x2 Equal-Size Payment Grid
                  Row(
                    children: [
                      Expanded(
                        child: _payBtn(
                          label: 'Cash [F4]',
                          color: const Color(0xFF10B981),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _completeMarketCheckout('Espèces'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _payBtn(
                          label: 'Bankily',
                          color: const Color(0xFFF59E0B),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _completeMarketCheckout('Bankily'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _payBtn(
                          label: 'Sedad',
                          color: const Color(0xFF0EA5E9),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _completeMarketCheckout('Sedad'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _payBtn(
                          label: 'Masrivi',
                          color: const Color(0xFF2563EB),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _completeMarketCheckout('Masrivi'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _payBtn(
                          label: 'Bimbank',
                          color: const Color(0xFFEF4444),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _completeMarketCheckout('BIM-Bank'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _payBtn(
                          label: 'Click / Autre',
                          color: const Color(0xFF8B5CF6),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _completeMarketCheckout('Click'),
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
    );
  }

  Widget _payBtn({
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return SizedBox(
      height: 44,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: onTap,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
        ),
      ),
    );
  }
}
