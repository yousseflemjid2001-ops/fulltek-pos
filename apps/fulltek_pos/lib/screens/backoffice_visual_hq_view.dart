import 'package:flutter/material.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import 'shift_handover_dialog.dart';

/// Interface 2 — Back-Office « QG Visuel Interactif 2026 »
/// 6 grands espaces métier cliquables avec KPIs en direct et accès rapide 1-clic.
class BackOfficeVisualHqView extends StatelessWidget {
  final PosStore store;
  final bool isMarketMode;
  final void Function(String sectionId) onOpenSection;

  const BackOfficeVisualHqView({
    super.key,
    required this.store,
    required this.isMarketMode,
    required this.onOpenSection,
  });

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final mkt = store.market;
    final now = DateTime.now();

    // Live KPIs
    final todayOrders = store.completedOrders.where((o) {
      if (o.isTraining) return false;
      final d = (o.paidAt ?? o.createdAt).toLocal();
      return d.year == now.year && d.month == now.month && d.day == now.day;
    }).toList();
    final todayCaMru = todayOrders.fold<double>(0.0, (s, o) => s + o.netTotal);
    final articlesCount =
        isMarketMode ? mkt.articles.length : store.menuItems.length;
    final onlineTerms = mkt.terminals.where((t) => t.isOnlineNow).length;
    final activeTerms = mkt.activeTerminals.length;
    final unpaidB2b = store.restoInvoices
        .where((i) => i.docType != 'DEVIS' && i.remainingMru > 0.01)
        .fold<double>(0.0, (s, i) => s + i.remainingMru);

    final rooms = <({
      String emoji,
      String title,
      String subtitle,
      String kpi,
      Color accent,
      String defaultSectionId,
      List<({String label, String sectionId})> chips,
      VoidCallback? customTap,
    })>[
      (
        emoji: '🛒',
        title: 'Espace Caisse & Ventes',
        subtitle:
            'Ventes du jour, Facturation B2B (Devis · BL · Facture), Clients 411 & Livreurs.',
        kpi: '${todayCaMru.toStringAsFixed(0)} MRU (Jour)',
        accent: const Color(0xFF10B981),
        defaultSectionId: 'sales',
        chips: [
          (label: 'Journal Ventes', sectionId: 'sales'),
          (label: 'Devis · BL · FAC', sectionId: 'b2b_invoices'),
          (label: 'Clients 411', sectionId: 'karni'),
          (label: 'Livreurs', sectionId: 'delivery_drivers'),
        ],
        customTap: null,
      ),
      (
        emoji: '📦',
        title: 'Dépôt & Entrepôt Stock',
        subtitle:
            'Catalogue Articles, Réceptions Achats (BR), Inventaire, Pertes BPP & Anti-Vol.',
        kpi: '$articlesCount articles',
        accent: const Color(0xFFF59E0B),
        defaultSectionId: isMarketMode ? 'market_mdm' : 'menu_stock',
        chips: [
          (
            label: isMarketMode ? 'Articles Pro' : 'Menu & Plats',
            sectionId: isMarketMode ? 'market_mdm' : 'menu_stock'
          ),
          (label: 'Stock & Achats', sectionId: 'suppliers_purchases'),
          (
            label: isMarketMode
                ? '📋 Inventaire Collecteur / PDA'
                : 'Inventaire & Pertes',
            sectionId: 'inventory_waste'
          ),
          (label: 'Consommables Anti-Vol', sectionId: 'consumables_control'),
        ],
        customTap: null,
      ),
      (
        emoji: '🏦',
        title: 'Bureau Finance & Compta',
        subtitle:
            'Comptes Tiers (411 / 401), Compensation 411↔401, Paie, Grand Livre & Clôtures Z.',
        kpi: unpaidB2b > 0
            ? 'Créances ${unpaidB2b.toStringAsFixed(0)} MRU'
            : 'Coffre & Paie',
        accent: const Color(0xFF7C3AED),
        defaultSectionId: 'finance',
        chips: [
          (label: 'Tiers 411/401 & ⚖️', sectionId: 'finance'),
          (label: 'Comptabilité', sectionId: 'accounting'),
          (label: 'Trésorerie & Z', sectionId: 'treasury_z'),
        ],
        customTap: null,
      ),
      (
        emoji: '📊',
        title: 'Salle de Direction & Audit',
        subtitle:
            'Tableau de bord Patron, 24 Rapports ERP Complets, Graphiques CA & Journal d’Audit.',
        kpi: '24 Rapports ERP',
        accent: const Color(0xFF0EA5E9),
        defaultSectionId: 'reports_audit',
        chips: [
          (label: 'Tableau de Bord', sectionId: 'dashboard'),
          (label: '24 Rapports & Graphiques', sectionId: 'reports_audit'),
          if (isMarketMode)
            (label: '🚀 Studio IA (3 Lots)', sectionId: 'market_ai_studio')
          else
            (label: '🚀 Studio IA Resto (3 Lots)', sectionId: 'resto_ai_studio'),
        ],
        customTap: null,
      ),
      (
        emoji: '🖥️',
        title: 'Postes, Bornes & Réseau',
        subtitle:
            'Caisses C1/C2, Compta C3, Back-Office C4, Tablettes Encaissement, Bornes & Afficheurs.',
        kpi: '🟢 $onlineTerms / $activeTerms en ligne',
        accent: const Color(0xFF0D9488),
        defaultSectionId: 'general_settings',
        chips: const [
          (label: 'Statut Live', sectionId: '__terminals__'),
          (label: 'Démarrage Auto', sectionId: '__terminals__'),
          (label: 'LAN / Cloud', sectionId: '__terminals__'),
        ],
        customTap: () => showPosTerminalSelectorDialog(context, store),
      ),
      (
        emoji: '⚙️',
        title: 'Atelier Paramètres & Droits',
        subtitle:
            'Paramétrage Général unifié, Branding Enseigne, Imprimantes 80mm & Profils PIN.',
        kpi: '${store.staff.where((s) => s.isActive).length} comptes',
        accent: const Color(0xFFDC2626),
        defaultSectionId: 'general_settings',
        chips: const [
          (label: 'Paramétrage Général', sectionId: 'general_settings'),
          (label: 'Imprimantes 80mm', sectionId: 'printers'),
          (label: 'Profils & PIN', sectionId: 'team_fiscal'),
        ],
        customTap: null,
      ),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Bannière d'accueil QG Visuel
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF0F172A),
                  p.primary.withValues(alpha: 0.85),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Text(isMarketMode ? '🛒' : '🍽️',
                      style: const TextStyle(fontSize: 23)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${store.tenantName.toUpperCase()} — QG Visuel Back-Office ERP',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Cliquez directement sur un espace métier ci-dessous pour ouvrir le module correspondant.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.82),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '🟢 $onlineTerms poste(s) en ligne',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Grille responsive des 6 espaces visuels
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 1050
                  ? 3
                  : (constraints.maxWidth >= 660 ? 2 : 1);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  mainAxisExtent: 196,
                ),
                itemCount: rooms.length,
                itemBuilder: (ctx, i) {
                  final r = rooms[i];
                  return InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      if (r.customTap != null) {
                        r.customTap!();
                      } else {
                        onOpenSection(r.defaultSectionId);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: r.accent.withValues(alpha: 0.45),
                            width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: r.accent.withValues(alpha: 0.08),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: r.accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                alignment: Alignment.center,
                                child: Text(r.emoji,
                                    style: const TextStyle(fontSize: 21)),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: r.accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  r.kpi,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: r.accent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            r.title,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w900,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            r.subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: p.textMuted),
                          ),
                          const Spacer(),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: r.chips
                                .map((ch) => InkWell(
                                      borderRadius: BorderRadius.circular(7),
                                      onTap: () {
                                        if (ch.sectionId == '__terminals__') {
                                          showPosTerminalSelectorDialog(
                                              context, store);
                                        } else {
                                          onOpenSection(ch.sectionId);
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: p.surfaceAlt,
                                          borderRadius:
                                              BorderRadius.circular(7),
                                          border: Border.all(color: p.border),
                                        ),
                                        child: Text(
                                          ch.label,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ))
                                .toList(),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
