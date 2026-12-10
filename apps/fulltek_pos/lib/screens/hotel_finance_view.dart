import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../services/hotel_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/whatsapp_share_chooser.dart';
import 'back_office_view.dart';
import 'stock_state_panel.dart';

/// 💼 Finance Hôtel, City Ledger (4112), Arrhes (4191) & Comptabilité USALI.
/// Remplace l'ouverture brute du Back-Office Restaurant (évite la double barre latérale
/// et présente une vraie comptabilité analytique hôtelière).
class HotelFinanceView extends StatefulWidget {
  final PosStore store;
  final int initialTab; // 0 = USALI P&L, 1 = City Ledger 4112 & Arrhes 4191, 2 = Stock Hôtel
  const HotelFinanceView({
    super.key,
    required this.store,
    this.initialTab = 0,
  });

  @override
  State<HotelFinanceView> createState() => _HotelFinanceViewState();
}

class _HotelFinanceViewState extends State<HotelFinanceView> {
  late final HotelStore _hotel;
  late int _tab;

  static const _emerald = Color(0xFF0D9488);
  static const _gold = Color(0xFFD4AF37);

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant HotelFinanceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      setState(() => _tab = widget.initialTab);
    }
  }

  @override
  void dispose() {
    _hotel.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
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
                  for (final t in const [
                    (0, '📊 Résultat Analytique (USALI)'),
                    (1, '🏢 City Ledger (4112) & Arrhes (4191)'),
                    (2, '📦 Stock & Fournitures Hôtel'),
                  ])
                    ChoiceChip(
                      selected: _tab == t.$1,
                      label: Text(t.$2,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 12)),
                      onSelected: (_) => setState(() => _tab = t.$1),
                    ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => BackOfficeScreen(store: widget.store),
                    ),
                  );
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text('ERP Avancé (Achats, Paie RH, Bilan)'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (_tab) {
              1 => _buildCityLedgerAndDeposits(p),
              2 => StockStatePanel(store: widget.store),
              _ => _buildUsaliPnl(p),
            },
          ),
        ],
      ),
    );
  }

  // ==================== TAB 0 : COMPTE DE RÉSULTAT ANALYTIQUE USALI ====================

  Widget _buildUsaliPnl(PosPalette p) {
    final store = widget.store;
    double revRooms = 0;
    double revFbMinibar = 0;
    double revSpaLaundryParking = 0;
    double totalCollected = 0;
    double totalDeposits4191 = 0;

    for (final r in _hotel.reservations) {
      for (final l in r.folioLines) {
        if (l.kind == 'DEPOSIT') {
          totalDeposits4191 += l.amountMru;
          totalCollected += l.amountMru;
        } else if (l.kind == 'PAYMENT') {
          totalCollected += l.amountMru;
        } else if (l.kind == 'NIGHT' || l.kind == 'CITY_TAX') {
          revRooms += l.amountMru;
        } else if (l.kind == 'POS_RESTO' || l.kind == 'MINIBAR') {
          revFbMinibar += l.amountMru;
        } else {
          revSpaLaundryParking += l.amountMru;
        }
      }
    }

    final totalHotelRev = revRooms + revFbMinibar + revSpaLaundryParking;
    final totalExpenses =
        store.restoExpenses.fold<double>(0, (s, e) => s + e.amountMru);
    final totalPurchases = store.restoPurchases
        .where((pur) => pur.totalTtcMru > 0)
        .fold<double>(0, (s, pur) => s + pur.totalTtcMru);
    final gop = totalHotelRev - totalExpenses - totalPurchases;
    final tvaEstim = (totalHotelRev * 16.0) / 116.0;

    String buildUsaliHtml() {
      const esc = HtmlEscape();
      return '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:14px;">
  <h2 style="margin:0 0 4px;">COMPTE DE RÉSULTAT ANALYTIQUE HÔTEL (USALI)</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:12px;">${esc.convert(store.tenantName)} · Date Hôtel : ${_hotel.businessDate}</div>
  <table border="1" cellspacing="0" cellpadding="8" style="width:100%;border-collapse:collapse;font-size:12px;">
    <thead style="background:#0f172a;color:#fff;">
      <tr><th>Département / Poste Comptable</th><th style="text-align:right;">Montant (MRU)</th></tr>
    </thead>
    <tbody>
      <tr><td><b>706 · Hébergement &amp; Nuitées (incl. Taxe séjour)</b></td><td style="text-align:right;font-weight:800;">${revRooms.toStringAsFixed(0)} MRU</td></tr>
      <tr><td><b>701 · Restauration, Room Service &amp; Minibar</b></td><td style="text-align:right;font-weight:800;">${revFbMinibar.toStringAsFixed(0)} MRU</td></tr>
      <tr><td><b>708 · Services Hôtel (Spa, Blanchisserie, Parking, Salles)</b></td><td style="text-align:right;font-weight:800;">${revSpaLaundryParking.toStringAsFixed(0)} MRU</td></tr>
      <tr style="background:#ecfdf5;font-weight:900;"><td>CHIFFRE D'AFFAIRES TOTAL HÔTEL</td><td style="text-align:right;color:#059669;">${totalHotelRev.toStringAsFixed(0)} MRU</td></tr>
      <tr><td>(-) Achats Fournisseurs &amp; Approvisionnements (60)</td><td style="text-align:right;color:#dc2626;">-${totalPurchases.toStringAsFixed(0)} MRU</td></tr>
      <tr><td>(-) Charges d'Exploitation Hôtel (61/62/64)</td><td style="text-align:right;color:#dc2626;">-${totalExpenses.toStringAsFixed(0)} MRU</td></tr>
      <tr style="background:#eff6ff;font-weight:900;"><td>RÉSULTAT OPÉRATIONNEL BRUT (GOP)</td><td style="text-align:right;color:#1e3a8a;">${gop.toStringAsFixed(0)} MRU</td></tr>
      <tr><td>TVA 16 % estimée (DGI)</td><td style="text-align:right;">${tvaEstim.toStringAsFixed(0)} MRU</td></tr>
      <tr><td>Encaissements cumulés Folios + Arrhes (4191 : ${totalDeposits4191.toStringAsFixed(0)} MRU)</td><td style="text-align:right;color:#059669;">${totalCollected.toStringAsFixed(0)} MRU</td></tr>
    </tbody>
  </table>
</div>''';
    }

    final waTxt = '''*Rapport Financier USALI — ${store.tenantName}* (${_hotel.businessDate})
• Hébergement (706) : *${revRooms.toStringAsFixed(0)} MRU*
• Resto & Minibar (701) : *${revFbMinibar.toStringAsFixed(0)} MRU*
• Autres Services (708) : *${revSpaLaundryParking.toStringAsFixed(0)} MRU*
• *CA Total Hôtel : ${totalHotelRev.toStringAsFixed(0)} MRU*
• Charges & Achats : -${(totalExpenses + totalPurchases).toStringAsFixed(0)} MRU
• *Résultat Brut (GOP) : ${gop.toStringAsFixed(0)} MRU*''';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: ListView(
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('📊 Compte de Résultat Analytique par Département (USALI)',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => printReportA4Html(
                        'Rapport USALI ${_hotel.businessDate}', buildUsaliHtml()),
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                    label: const Text('PDF A4'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white),
                    onPressed: () => showWhatsAppShareChooser(
                      context: context,
                      title: 'Rapport USALI Hôtel',
                      onOpenWhatsApp: () => openExternalUrl(
                          'https://wa.me/?text=${Uri.encodeComponent(waTxt)}'),
                      onExportPdf: () => printReportA4Html(
                          'Rapport USALI ${_hotel.businessDate}',
                          buildUsaliHtml()),
                      messageText: waTxt,
                      tenantCode: store.tenantCode,
                      buildPdfHtml: buildUsaliHtml,
                    ),
                    icon: const Icon(Icons.share_rounded, size: 15),
                    label: const Text('WhatsApp PDF'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _finCard(p, '706 · Hébergement',
                  '${revRooms.toStringAsFixed(0)} MRU', _emerald),
              _finCard(p, '701 · Resto & Minibar',
                  '${revFbMinibar.toStringAsFixed(0)} MRU', Colors.blue),
              _finCard(p, '708 · Spa / Pressing / Valet',
                  '${revSpaLaundryParking.toStringAsFixed(0)} MRU', _gold),
              _finCard(
                  p,
                  'Résultat Brut (GOP)',
                  '${gop.toStringAsFixed(0)} MRU',
                  gop >= 0 ? const Color(0xFF16A34A) : Colors.redAccent),
            ],
          ),
          const SizedBox(height: 16),
          const Text('💳 Soldes Trésorerie Hôtel (Caisse & Wallets Actifs)',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5)),
          const SizedBox(height: 8),
          Builder(builder: (_) {
            final balances = store.computeTreasuryBalances();
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: store.dynamicTreasuryAccounts.map((acc) {
                final bal = balances[acc] ?? 0;
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(acc,
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: p.textMuted)),
                      Text('${bal.toStringAsFixed(0)} MRU',
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: _emerald)),
                    ],
                  ),
                );
              }).toList(),
            );
          }),
        ],
      ),
    );
  }

  // ==================== TAB 1 : CITY LEDGER (4112) & ARRHES (4191) ====================

  Widget _buildCityLedgerAndDeposits(PosPalette p) {
    final corpRes = _hotel.reservations
        .where((r) => r.companyName.isNotEmpty || r.balanceDueMru > 0.01)
        .toList();
    final deposits = _hotel.reservations
        .where((r) => r.depositMru > 0)
        .toList();

    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '🏢 City Ledger (4112) & Soldes Clients (${corpRes.length})',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 14),
                ),
                const Divider(height: 16),
                Expanded(
                  child: corpRes.isEmpty
                      ? Center(
                          child: Text('Aucune créance City Ledger en cours.',
                              style: TextStyle(color: p.textMuted)),
                        )
                      : ListView.separated(
                          itemCount: corpRes.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final r = corpRes[i];
                            return ListTile(
                              dense: true,
                              title: Text(
                                '${r.companyName.isNotEmpty ? r.companyName : r.guestName} · ${r.code}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 13),
                              ),
                              subtitle: Text(
                                'Client: ${r.guestName} · Ch. ${_hotel.roomNumberFor(r.roomId)} · ${r.checkInDate} → ${r.checkOutDate}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Text(
                                '${r.balanceDueMru.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: r.balanceDueMru > 0.01
                                      ? Colors.redAccent
                                      : const Color(0xFF16A34A),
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
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '💰 Arrhes & Acomptes Réservations (4191) (${deposits.length})',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 14),
                ),
                const Divider(height: 16),
                Expanded(
                  child: deposits.isEmpty
                      ? Center(
                          child: Text('Aucun acompte / arrhes enregistré.',
                              style: TextStyle(color: p.textMuted)),
                        )
                      : ListView.separated(
                          itemCount: deposits.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final r = deposits[i];
                            return ListTile(
                              dense: true,
                              title: Text(
                                '${r.guestName} · Ch. ${_hotel.roomNumberFor(r.roomId)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 13),
                              ),
                              subtitle: Text(
                                '${r.code} · Arrivée ${r.checkInDate} · Statut: ${r.status}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Text(
                                '+${r.depositMru.toStringAsFixed(0)} MRU',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: _emerald,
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
      ],
    );
  }

  Widget _finCard(PosPalette p, String label, String val, Color c) {
    return Container(
      width: 225,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: p.textMuted)),
          const SizedBox(height: 6),
          Text(val,
              style: TextStyle(
                  fontSize: 19, fontWeight: FontWeight.w900, color: c)),
        ],
      ),
    );
  }
}
