import 'package:flutter/material.dart';
import '../models/backoffice_models.dart';
import '../models/market_models.dart';
import '../services/export_helper.dart';
import '../services/market_label_scale_service.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _ReceptionLabelRow {
  final MarketArticle article;
  final double receivedQty;
  bool selected;
  int copies;
  _ReceptionLabelRow({
    required this.article,
    required this.receivedQty,
    required this.selected,
    required this.copies,
  });

  bool get isInternalOrMissingEan {
    final ean = article.primaryBarcode.trim();
    return ean.isEmpty || ean.startsWith('29');
  }
}

/// Modale d'impression directe des Étiquettes Code-Barres Autocollantes
/// pré-remplies avec les quantités exactes d'un Bon de Réception Fournisseur (BR / Achat).
Future<void> showReceptionBarcodeLabelsDialog(
  BuildContext context,
  PosStore store, {
  required String docRef,
  required List<RestoPurchaseLine> lines,
}) async {
  final mkt = store.market;
  final p = FullTekThemes.paletteOf(context);

  MarketArticle? resolveArticle(RestoPurchaseLine l) {
    final byId = mkt.articles.where((a) => a.id == l.ingredientId).firstOrNull;
    if (byId != null) return byId;
    final norm = l.name.trim().toLowerCase();
    return mkt.articles
        .where((a) => a.nameFr.trim().toLowerCase() == norm)
        .firstOrNull;
  }

  // Fusionner par article si le même article apparaît plusieurs fois dans le BR
  final byArtId = <String, _ReceptionLabelRow>{};
  for (final l in lines) {
    final art = resolveArticle(l);
    if (art == null) continue;
    final q = l.qty > 0 ? l.qty : 1.0;
    final prev = byArtId[art.id];
    if (prev != null) {
      final mergedQty = prev.receivedQty + q;
      byArtId[art.id] = _ReceptionLabelRow(
        article: art,
        receivedQty: mergedQty,
        selected: true,
        copies: mergedQty.round().clamp(1, 500),
      );
    } else {
      byArtId[art.id] = _ReceptionLabelRow(
        article: art,
        receivedQty: q,
        selected: true,
        copies: q.round().clamp(1, 500),
      );
    }
  }

  final rows = byArtId.values.toList();
  if (rows.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Aucun article du catalogue Market trouvé sur ce bon de réception.'),
        ),
      );
    }
    return;
  }

  String format = 'THERMAL_40X30';
  bool onlyInternalEan = false;
  bool showPrice = true;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final visibleRows = onlyInternalEan
            ? rows.where((r) => r.isInternalOrMissingEan).toList()
            : rows;
        final missingEanCount =
            rows.where((r) => r.article.primaryBarcode.trim().isEmpty).length;
        final selectedRows =
            visibleRows.where((r) => r.selected && r.copies > 0).toList();
        final totalLabels =
            selectedRows.fold<int>(0, (s, r) => s + r.copies);

        return AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.qr_code_2_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '🏷️ Étiquettes Code-Barres · $docRef',
                  style: const TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 680,
            height: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Les quantités d’étiquettes sont automatiquement pré-remplies avec les quantités reçues sur le bon d’entrée. Ajustez si besoin puis imprimez en 1 clic.',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      label: const Text('Therm. 40×30',
                          style: TextStyle(fontSize: 11.5)),
                      selected: format == 'THERMAL_40X30',
                      onSelected: (_) =>
                          setDlg(() => format = 'THERMAL_40X30'),
                    ),
                    ChoiceChip(
                      label: const Text('Therm. 50×30',
                          style: TextStyle(fontSize: 11.5)),
                      selected: format == 'THERMAL_50X30',
                      onSelected: (_) =>
                          setDlg(() => format = 'THERMAL_50X30'),
                    ),
                    ChoiceChip(
                      label: const Text('Autocollants A4 (×40)',
                          style: TextStyle(fontSize: 11.5)),
                      selected: format == 'A4_STICKERS_40',
                      onSelected: (_) =>
                          setDlg(() => format = 'A4_STICKERS_40'),
                    ),
                    ChoiceChip(
                      label: const Text('Gondole A4',
                          style: TextStyle(fontSize: 11.5)),
                      selected: format == 'A4_GONDOLA',
                      onSelected: (_) => setDlg(() => format = 'A4_GONDOLA'),
                    ),
                    FilterChip(
                      label: const Text('Codes internes (29…) / sans EAN',
                          style: TextStyle(fontSize: 11.5)),
                      selected: onlyInternalEan,
                      onSelected: (v) => setDlg(() => onlyInternalEan = v),
                    ),
                    FilterChip(
                      label: const Text('Afficher Prix',
                          style: TextStyle(fontSize: 11.5)),
                      selected: showPrice,
                      onSelected: (v) => setDlg(() => showPrice = v),
                    ),
                  ],
                ),
                if (missingEanCount > 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color:
                              const Color(0xFFF59E0B).withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.bolt_rounded,
                            size: 16, color: Color(0xFFB45309)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '$missingEanCount article(s) sans code-barres EAN-13 : générez leurs codes internes (29…) en 1 clic.',
                            style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF92400E)),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            mkt.generateMissingInternalBarcodes();
                            for (int i = 0; i < rows.length; i++) {
                              final updated = mkt.articles
                                  .where((a) => a.id == rows[i].article.id)
                                  .firstOrNull;
                              if (updated != null) {
                                rows[i] = _ReceptionLabelRow(
                                  article: updated,
                                  receivedQty: rows[i].receivedQty,
                                  selected: rows[i].selected,
                                  copies: rows[i].copies,
                                );
                              }
                            }
                            setDlg(() {});
                          },
                          child: const Text('Générer EAN-13'),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      '${selectedRows.length}/${visibleRows.length} article(s) · $totalLabels étiquette(s) au total',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setDlg(() {
                        for (final r in visibleRows) {
                          r.selected = true;
                        }
                      }),
                      child: const Text('Tout cocher'),
                    ),
                    TextButton(
                      onPressed: () => setDlg(() {
                        for (final r in visibleRows) {
                          r.copies = r.receivedQty.round().clamp(1, 500);
                        }
                      }),
                      child: const Text('Remettre Qté reçue'),
                    ),
                  ],
                ),
                const Divider(height: 1),
                Expanded(
                  child: visibleRows.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun article avec code interne / sans EAN sur ce bon.',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: visibleRows.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final r = visibleRows[i];
                            final ean = r.article.primaryBarcode.trim();
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 2),
                              leading: Checkbox(
                                value: r.selected,
                                onChanged: (v) =>
                                    setDlg(() => r.selected = v ?? false),
                              ),
                              title: Text(
                                r.article.nameFr,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 13),
                              ),
                              subtitle: Text(
                                '${ean.isEmpty ? '⚠️ Sans EAN (auto-généré à l’impression)' : (ean.startsWith('29') ? '🏷️ Code interne : $ean' : 'EAN : $ean')} · ${r.article.retailPriceMru.toStringAsFixed(0)} MRU · Reçu : ${r.receivedQty.toStringAsFixed(r.receivedQty % 1 == 0 ? 0 : 2)}',
                                style:
                                    TextStyle(fontSize: 11, color: p.textMuted),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(
                                        Icons.remove_circle_outline,
                                        size: 20),
                                    onPressed: () => setDlg(() {
                                      if (r.copies > 1) r.copies--;
                                    }),
                                  ),
                                  SizedBox(
                                    width: 44,
                                    child: Text(
                                      '${r.copies}',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                        color: p.primary,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline,
                                        size: 20),
                                    onPressed: () => setDlg(() {
                                      if (r.copies < 500) r.copies++;
                                    }),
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
            FilledButton.icon(
              onPressed: selectedRows.isEmpty
                  ? null
                  : () {
                      // S'assurer que chaque article sélectionné a bien un EAN-13
                      if (selectedRows.any(
                          (r) => r.article.primaryBarcode.trim().isEmpty)) {
                        mkt.generateMissingInternalBarcodes();
                      }
                      final entries = selectedRows.map((r) {
                        final fresh = mkt.articles
                                .where((a) => a.id == r.article.id)
                                .firstOrNull ??
                            r.article;
                        return (
                          article: fresh,
                          copies: r.copies,
                          promoPriceMru: null as double?,
                        );
                      }).toList();
                      final storeName = store.tenantName.trim().isNotEmpty
                          ? store.tenantName.trim()
                          : 'Full·Tek Market';
                      final html = MarketLabelScaleService.buildShelfLabelsHtml(
                        items: entries,
                        format: format,
                        storeName: storeName,
                        rayonResolver: (a) =>
                            mkt.nodeById(a.familleId)?.nameFr ??
                            mkt.nodeById(a.rayonId)?.nameFr ??
                            '',
                        expiryResolver: (a) => mkt.nextExpiryForArticle(a.id),
                        showPrice: showPrice,
                        showDlc: true,
                        includePackagings: false,
                      );
                      printReportA4Html(
                        'Étiquettes Réception $docRef ($totalLabels)',
                        html,
                      );
                      Navigator.of(ctx).pop();
                    },
              icon: const Icon(Icons.print_rounded, size: 17),
              label: Text('Imprimer $totalLabels Étiquette(s)'),
            ),
          ],
        );
      },
    ),
  );
}
