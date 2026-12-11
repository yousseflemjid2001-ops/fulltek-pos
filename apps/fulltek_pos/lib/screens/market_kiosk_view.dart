import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/qr_code_widget.dart';

/// Full·Tek Market — Borne Libre-Service (Self-Checkout / Scan & Go)
/// Designed for peak rush hours (e.g. Ramadan): customers scan their basket,
/// print/get Ticket Borne `BRN-XXXX` with QR code, and pay in 2 seconds at Caisse Market!
class MarketKioskView extends StatefulWidget {
  final PosStore store;
  final VoidCallback onExitKiosk;

  const MarketKioskView({
    super.key,
    required this.store,
    required this.onExitKiosk,
  });

  @override
  State<MarketKioskView> createState() => _MarketKioskViewState();
}

class _MarketKioskViewState extends State<MarketKioskView> {
  final _scanCtrl = TextEditingController();
  final _scanFocus = FocusNode();
  final List<MarketKioskTicketLine> _lines = [];
  MarketKioskTicket? _issuedTicket;

  MarketStore get _mkt => widget.store.market;

  @override
  void dispose() {
    _scanCtrl.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  double get _totalMru =>
      _lines.fold<double>(0.0, (s, l) => s + l.lineTotalMru);

  void _addScanned(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;
    final res = _mkt.decodeAndResolveScan(code);
    if (res == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Code-barres non reconnu : $code'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      _scanCtrl.clear();
      _scanFocus.requestFocus();
      return;
    }
    _addLine(
      res.article,
      qty: res.qty,
      packagingBarcode: res.packaging?.barcode,
      unitPriceMru: res.overrideUnitPriceMru ??
          res.article.unitPriceForQty(res.qty),
    );
    _scanCtrl.clear();
    _scanFocus.requestFocus();
  }

  void _addLine(
    MarketArticle art, {
    double qty = 1.0,
    String? packagingBarcode,
    double? unitPriceMru,
  }) {
    setState(() {
      final idx = _lines.indexWhere((l) =>
          l.articleId == art.id && l.packagingBarcode == packagingBarcode);
      if (idx != -1) {
        final old = _lines[idx];
        final newQty = old.qty + qty;
        _lines[idx] = MarketKioskTicketLine(
          articleId: old.articleId,
          articleName: art.displayLabelForQty(newQty),
          packagingBarcode: old.packagingBarcode,
          qty: newQty,
          unitPriceMru:
              unitPriceMru ?? art.unitPriceForQty(newQty),
        );
      } else {
        _lines.insert(
          0,
          MarketKioskTicketLine(
            articleId: art.id,
            articleName: art.displayLabelForQty(qty),
            packagingBarcode: packagingBarcode,
            qty: qty,
            unitPriceMru: unitPriceMru ?? art.unitPriceForQty(qty),
          ),
        );
      }
    });
  }

  void _issueKioskTicket() {
    if (_lines.isEmpty) return;
    final tk = _mkt.createKioskTicket(_lines);
    setState(() {
      _issuedTicket = tk;
      _lines.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final isAr = widget.store.lang == 'ar';

    if (_issuedTicket != null) {
      final tk = _issuedTicket!;
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.primary, width: 2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle_rounded,
                  color: Color(0xFF10B981), size: 58),
              const SizedBox(height: 10),
              Text(
                isAr ? 'تذكرة الخدمة الذاتية جاهزة!' : 'Ticket Borne Prêt !',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tk.id,
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                  color: p.primary,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrCodeWidget(data: tk.id, size: 150),
              ),
              const SizedBox(height: 12),
              Text(
                '${tk.lines.length} article(s) · Total : ${tk.totalMru.toStringAsFixed(0)} MRU',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'قدم هذا الرمز في الصندوق للدفع الفوري بدون انتظار.'
                    : 'Présentez ce code en Caisse Market pour régler immédiatement sans attente.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: p.textMuted),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.onExitKiosk,
                      icon: const Icon(Icons.point_of_sale_rounded),
                      label: const Text('Aller à la Caisse'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () {
                        setState(() => _issuedTicket = null);
                        _scanFocus.requestFocus();
                      },
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      label: const Text('Client Suivant'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final quickItems = _mkt.articles.where((a) => a.status == 'ACTIVE').take(12).toList();

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // LEFT: Scanner + Quick Touch Products
          Expanded(
            flex: 6,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.qr_code_scanner_rounded,
                          color: p.primary, size: 28),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isAr
                                  ? 'الخدمة الذاتية — امسح منتجاتك'
                                  : 'Borne Libre-Service Market (Scan & Go)',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              'Scannez vos articles pour éviter la file d’attente, puis réglez en 2 secondes en caisse',
                              style:
                                  TextStyle(fontSize: 12, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: widget.onExitKiosk,
                        icon: const Icon(Icons.arrow_back_rounded, size: 17),
                        label: const Text('Retour Caisse'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _scanCtrl,
                    focusNode: _scanFocus,
                    autofocus: true,
                    onSubmitted: _addScanned,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800),
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.qr_code_scanner_rounded,
                          color: p.primary, size: 26),
                      hintText:
                          'Passez le code-barres devant le scanner (EAN-13 / Balance / Pack)...',
                      filled: true,
                      fillColor: p.surfaceAlt,
                      suffixIcon: FilledButton(
                        onPressed: () => _addScanned(_scanCtrl.text),
                        child: const Text('Ajouter'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Articles Rapides / Sans Code-Barres',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: p.textPrimary),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        mainAxisExtent: 76,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                      ),
                      itemCount: quickItems.length,
                      itemBuilder: (_, idx) {
                        final a = quickItems[idx];
                        return Material(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _addLine(a, qty: 1),
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    a.nameFr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '${a.retailPriceMru.toStringAsFixed(0)} MRU / ${a.baseUnit}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13.5,
                                      color: p.primary,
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
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
          // RIGHT: Customer Live Basket & Validate Ticket Borne
          Expanded(
            flex: 4,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.shopping_cart_rounded,
                          color: p.primary, size: 22),
                      const SizedBox(width: 8),
                      Text(
                        'Mon Panier (${_lines.length})',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          color: p.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      if (_lines.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(() => _lines.clear()),
                          child: Text('Tout vider',
                              style: TextStyle(color: p.danger)),
                        ),
                    ],
                  ),
                  const Divider(height: 16),
                  Expanded(
                    child: _lines.isEmpty
                        ? Center(
                            child: Text(
                              'Scannez votre premier article\npour commencer.',
                              textAlign: TextAlign.center,
                              style:
                                  TextStyle(color: p.textMuted, fontSize: 14),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _lines.length,
                            separatorBuilder: (_, __) =>
                                Divider(height: 1, color: p.border),
                            itemBuilder: (_, i) {
                              final l = _lines[i];
                              return ListTile(
                                dense: true,
                                title: Text(
                                  l.articleName,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: p.textPrimary),
                                ),
                                subtitle: Text(
                                  '${l.qty % 1 == 0 ? l.qty.toStringAsFixed(0) : l.qty.toStringAsFixed(3)} × ${l.unitPriceMru.toStringAsFixed(0)} MRU',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${l.lineTotalMru.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13.5,
                                          color: p.textPrimary),
                                    ),
                                    IconButton(
                                      icon: Icon(Icons.close_rounded,
                                          size: 17, color: p.danger),
                                      onPressed: () =>
                                          setState(() => _lines.removeAt(i)),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('TOTAL À RÉGLER',
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                              color: p.textPrimary)),
                      Text(
                        '${_totalMru.toStringAsFixed(0)} MRU',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 26,
                          color: p.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 54,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _lines.isEmpty ? null : _issueKioskTicket,
                      icon: const Icon(Icons.confirmation_number_rounded,
                          size: 22),
                      label: const Text(
                        'Valider & Obtenir Ticket Borne (BRN)',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
