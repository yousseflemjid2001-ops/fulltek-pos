import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/patron_auto_backup_service.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import 'shift_handover_dialog.dart';

/// Hub unifié « Paramétrage Général & Gouvernance » regroupant en UN SEUL emplacement
/// toutes les options de gouvernance facturation, sécurité stock/marges/trésorerie,
/// impressions solde client et gestion du parc postes & réseau.
class GeneralSettingsHubView extends StatefulWidget {
  final PosStore store;
  const GeneralSettingsHubView({super.key, required this.store});

  @override
  State<GeneralSettingsHubView> createState() => _GeneralSettingsHubViewState();
}

class _GeneralSettingsHubViewState extends State<GeneralSettingsHubView> {
  late final TextEditingController _initQuoteCtrl;
  late final TextEditingController _initBlCtrl;
  late final TextEditingController _initInvCtrl;
  late final TextEditingController _lowMarginCtrl;
  late final TextEditingController _taglineCtrl;
  late final TextEditingController _bgUrlCtrl;
  late PatronAutoBackupConfig _backupCfg;

  Future<bool> _verifyOwnerPinForBackup(PosPalette p) async {
    if (widget.store.currentStaff?.role == PosRole.owner) {
      return true;
    }
    final pinCtrl = TextEditingController();
    String? err;
    bool ok = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void submit() {
            final mgr = widget.store.verifyManagerPin(pinCtrl.text.trim());
            if (mgr == null || mgr.role != PosRole.owner) {
              setDlg(() => err =
                  'Code PIN Propriétaire requis (réservé au Patron).');
              return;
            }
            ok = true;
            Navigator.of(ctx).pop();
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: const Row(
              children: [
                Icon(Icons.lock_person_rounded,
                    color: Color(0xFF0EA5E9), size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Code PIN Propriétaire requis',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'La sauvegarde automatique locale est strictement réservée au poste désigné par le Propriétaire.',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: pinCtrl,
                    obscureText: true,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    onSubmitted: (_) => submit(),
                    decoration: const InputDecoration(
                      labelText: 'Code PIN Propriétaire',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      err!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: submit,
                child: const Text('Autoriser'),
              ),
            ],
          );
        },
      ),
    );
    pinCtrl.dispose();
    return ok;
  }

  void _updateBackupCfg(PatronAutoBackupConfig next) {
    PatronAutoBackupService.instance.saveConfig(widget.store, next);
    PatronAutoBackupService.instance.ensureSchedulerRunning(widget.store);
    setState(() => _backupCfg = next);
  }

  @override
  void initState() {
    super.initState();
    final mkt = widget.store.market;
    _initQuoteCtrl = TextEditingController(text: '${mkt.initialQuoteNumber}');
    _initBlCtrl = TextEditingController(text: '${mkt.initialBlNumber}');
    _initInvCtrl = TextEditingController(text: '${mkt.initialInvoiceNumber}');
    _lowMarginCtrl =
        TextEditingController(text: mkt.lowMarginThresholdPercent.toStringAsFixed(0));
    _taglineCtrl = TextEditingController(text: mkt.brandedLoginTagline);
    _bgUrlCtrl = TextEditingController(text: mkt.brandedLoginBgUrl);
    _backupCfg = PatronAutoBackupService.instance.loadConfig(widget.store);
    PatronAutoBackupService.instance.ensureSchedulerRunning(widget.store);
  }

  @override
  void dispose() {
    _initQuoteCtrl.dispose();
    _initBlCtrl.dispose();
    _initInvCtrl.dispose();
    _lowMarginCtrl.dispose();
    _taglineCtrl.dispose();
    _bgUrlCtrl.dispose();
    super.dispose();
  }

  void _saveNumericSettings() {
    final mkt = widget.store.market;
    mkt.setCommercialSettings(
      initQuoteNum:
          int.tryParse(_initQuoteCtrl.text.trim()) ?? mkt.initialQuoteNumber,
      initBlNum: int.tryParse(_initBlCtrl.text.trim()) ?? mkt.initialBlNumber,
      initInvoiceNum:
          int.tryParse(_initInvCtrl.text.trim()) ?? mkt.initialInvoiceNumber,
      lowMarginPct: double.tryParse(
              _lowMarginCtrl.text.trim().replaceAll(',', '.')) ??
          mkt.lowMarginThresholdPercent,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('✅ Paramètres numériques enregistrés et synchronisés.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final mkt = widget.store.market;
    final activeTerm = mkt.activeTerminal;

    Widget sectionCard({
      required IconData icon,
      required Color accent,
      required String title,
      required String subtitle,
      required List<Widget> children,
    }) {
      return Container(
        margin: const EdgeInsets.only(bottom: 14),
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
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: accent, size: 21),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      );
    }

    return AnimatedBuilder(
      animation: Listenable.merge([widget.store, mkt]),
      builder: (context, _) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. GOUVERNANCE FACTURATION, CODE-BARRES & DIMENSIONS
              sectionCard(
                icon: Icons.verified_user_rounded,
                accent: const Color(0xFF0EA5E9),
                title: '1. Gouvernance Facturation, Numérotation & Outils Pro',
                subtitle:
                    'Numéros initiaux, verrous anti-fraude sur dates/numéros, calculette dimensions m²/m³/Carton et Code-Barres documents',
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _initQuoteCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'N° initial Devis',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _initBlCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'N° initial BL',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _initInvCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'N° initial Facture',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: _saveNumericSettings,
                        icon: const Icon(Icons.save_rounded, size: 17),
                        label: const Text('Enregistrer'),
                      ),
                    ],
                  ),
                  const Divider(height: 22),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.enableBarcodeDocAccess,
                    onChanged: (v) =>
                        mkt.setCommercialSettings(barcodeDocAccess: v),
                    title: const Text(
                      'Activer Identification Factures A4 / BL / Devis (N° + Code-Barres / QR)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Décochez pour supprimer tout bloc Code-Barres & QR en bas des Factures A4, BL, Devis, BR et Reçus.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.printBarcodeQrOnThermalTicket,
                    onChanged: (v) =>
                        mkt.setCommercialSettings(printBarcodeQrThermal: v),
                    title: const Text(
                      'Imprimer Code-Barres / QR sur Tickets Thermiques 80mm (Caisse Resto & Market)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Décochez pour imprimer des tickets de caisse 80mm épurés SANS code-barres ni QR Code.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, top: 2),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilterChip(
                          selected: mkt.printBarcodeOnDocs,
                          onSelected: (v) =>
                              mkt.setCommercialSettings(printBarcodeDocs: v),
                          avatar: const Icon(Icons.barcode_reader, size: 16),
                          label: const Text(
                            'Code-Barres (Code-128)',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                        FilterChip(
                          selected: mkt.printQrOnDocs,
                          onSelected: (v) =>
                              mkt.setCommercialSettings(printQrDocs: v),
                          avatar: const Icon(Icons.qr_code_2_rounded, size: 16),
                          label: const Text(
                            'QR Code',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => mkt.setCommercialSettings(
                            barcodeDocAccess: false,
                            printBarcodeQrThermal: false,
                            printBarcodeDocs: false,
                            printQrDocs: false,
                          ),
                          icon: const Icon(Icons.block_rounded, size: 15),
                          label: const Text(
                            'Factures & Tickets SANS Code-Barres ni QR',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 11.5),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => mkt.setCommercialSettings(
                            barcodeDocAccess: true,
                            printBarcodeQrThermal: true,
                            printBarcodeDocs: true,
                            printQrDocs: true,
                          ),
                          icon: const Icon(Icons.check_circle_outline_rounded,
                              size: 15),
                          label: const Text(
                            'Tout réactiver',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.enableDimensionCalculator,
                    onChanged: (v) => mkt.setCommercialSettings(dimCalc: v),
                    title: const Text(
                      'Activer la Calculette Dimensions (Surface m² · Volume m³ · Carrelage / Carton)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Affiche le bouton 📐 à côté de la quantité en saisie BL / Facture.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.enableDuplicateArticleCheck,
                    onChanged: (v) =>
                        mkt.setCommercialSettings(dupArticleCheck: v),
                    title: const Text(
                      'Contrôle des articles en double (fusion automatique des quantités)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.reserveStockOnDraftInvoices,
                    onChanged: (v) => mkt.setReserveStockOnDraftInvoices(v),
                    title: const Text(
                      'Réserver le stock dès la création d’un BL / Facture brouillon',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                  SwitchListTile(
                    key: const Key('switch_waiter_cashier_approval'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: widget.store.waiterOrdersRequireCashierApproval,
                    onChanged: (v) =>
                        widget.store.setWaiterOrdersRequireCashierApproval(v),
                    title: const Text(
                      '🛡️ Commandes Serveur passent par la Caisse avant Cuisine (Resto)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Si activé : les commandes saisies sur tablette Serveur arrivent d’abord à la Caisse. Le Caissier valide (ou refuse) avant l’envoi vers la Cuisine et les imprimantes de préparation.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  const Divider(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        selected: mkt.allowChangeInvoiceNumber,
                        label: const Text('Autoriser changement N° Facture'),
                        onSelected: (v) =>
                            mkt.setCommercialSettings(allowChangeInvNum: v),
                      ),
                      FilterChip(
                        selected: mkt.allowChangeInvoiceDate,
                        label: const Text('Autoriser changement Date Facture'),
                        onSelected: (v) =>
                            mkt.setCommercialSettings(allowChangeInvDate: v),
                      ),
                      FilterChip(
                        selected: mkt.allowChangeBlDate,
                        label: const Text('Autoriser changement Date BL'),
                        onSelected: (v) =>
                            mkt.setCommercialSettings(allowChangeBlDt: v),
                      ),
                      FilterChip(
                        selected: mkt.allowChangePaymentDate,
                        label: const Text('Autoriser changement Date Règlement'),
                        onSelected: (v) =>
                            mkt.setCommercialSettings(allowChangePayDate: v),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  const Text(
                    'Affichage du Solde Client (411) sur les impressions A4 :',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        selected: mkt.printClientBalanceOnBl,
                        label: const Text('Imprimer Solde Client dans BL'),
                        onSelected: (v) =>
                            mkt.setCommercialSettings(printBalBl: v),
                      ),
                      FilterChip(
                        selected: mkt.printClientBalanceOnInvoice,
                        label: const Text('Imprimer Solde Client dans Facture'),
                        onSelected: (v) =>
                            mkt.setCommercialSettings(printBalInvoice: v),
                      ),
                      FilterChip(
                        selected: mkt.printClientBalanceOnReceipt,
                        label: const Text(
                            'Imprimer Solde Client dans Reçu Paiement'),
                        onSelected: (v) =>
                            mkt.setCommercialSettings(printBalReceipt: v),
                      ),
                    ],
                  ),
                ],
              ),

              // 2. SÉCURITÉ STOCK, MARGES & TRÉSORERIE
              sectionCard(
                icon: Icons.shield_rounded,
                accent: const Color(0xFFDC2626),
                title: '2. Sécurité Stock, Alertes Perte/Marge & Trésorerie',
                subtitle:
                    'Verrous anti-stock négatif, contrôle des décaissements et protection de marge à la vente',
                children: [
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.blockZeroNegativeStockSale,
                    onChanged: (v) => mkt.setBlockZeroNegativeStockSale(v),
                    title: const Text(
                      'Interdire la vente si Stock ≤ 0 (Stock négatif bloqué en caisse)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.blockNegativeTreasuryPayout,
                    onChanged: (v) => mkt.setBlockNegativeTreasuryPayout(v),
                    title: const Text(
                      'Interdire tout décaissement si le compte Trésorerie est insuffisant (≤ 0)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                  const Divider(height: 18),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.alertLossOnSale,
                    onChanged: (v) => mkt.setCommercialSettings(alertLoss: v),
                    title: const Text(
                      'Activer alerte vente à perte (Prix de vente < Coût PMP)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: mkt.alertLowMarginOnSale,
                          onChanged: (v) =>
                              mkt.setCommercialSettings(alertLowMargin: v),
                          title: const Text(
                            'Activer alerte marge faible à la vente',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: _lowMarginCtrl,
                          keyboardType: TextInputType.number,
                          onSubmitted: (_) => _saveNumericSettings(),
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Seuil (%)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.blockSaleAtLossOrLowMargin,
                    onChanged: (v) =>
                        mkt.setCommercialSettings(blockAtLossOrLowMargin: v),
                    title: const Text(
                      'Interdire strictement la vente si à perte ou marge faible',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ],
              ),

              // 3. PARC POSTES, BORNES, TABLETTES & RÉSEAU
              sectionCard(
                icon: Icons.hub_rounded,
                accent: const Color(0xFF7C3AED),
                title:
                    '3. Postes, Bornes Self-Checkout, Tablettes Mobiles, Afficheurs & Réseau',
                subtitle:
                    'Statut en ligne, Caisses C1/C2, Compta C3, Back-Office C4, Tablettes Encaissement et Démarrage Auto',
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Text(activeTerm.roleEmoji,
                            style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Poste actif : ${activeTerm.code} · ${activeTerm.name}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13.5,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                '${activeTerm.roleLabel} · ${activeTerm.liveStatusLabel} · ${activeTerm.networkModeLabel} (${activeTerm.ipOrHost})',
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted),
                              ),
                            ],
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: () async {
                            await showPosTerminalSelectorDialog(
                                context, widget.store);
                            if (mounted) setState(() {});
                          },
                          icon: const Icon(Icons.hub_rounded, size: 17),
                          label: const Text('Gérer les Postes & Réseau'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.isAutoStartLockedOnThisDevice,
                    onChanged: (v) => mkt.setAutoStartLockForThisDevice(v),
                    title: const Text(
                      '🔒 Verrouiller le Démarrage Auto sur cet appareil',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Ouvre automatiquement l’écran dédié de ce poste (Caisse, Borne, Afficheur Prix, Compta ou Réception) à chaque lancement.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),

              // 4. BRANDING « 100 % MON ENSEIGNE » & EXPÉRIENCE VISUELLE
              sectionCard(
                icon: Icons.storefront_rounded,
                accent: const Color(0xFF10B981),
                title:
                    '4. Branding « 100 % Mon Enseigne » (Login, QG Visuel & Écran Client)',
                subtitle:
                    'Personnalisez l’écran de connexion aux couleurs du magasin, le QG Visuel Back-Office et le mode Vitrine Écran Client',
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: mkt.brandedLoginTheme,
                          isDense: true,
                          decoration: const InputDecoration(
                            labelText: 'Ambiance Écran de Connexion',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                                value: 'supermarket',
                                child: Text('🛒 Supermarché Moderne (Émeraude & Or)')),
                            DropdownMenuItem(
                                value: 'minimarket',
                                child: Text('🏪 Supérette / Épicerie (Bleu Océan)')),
                            DropdownMenuItem(
                                value: 'restaurant',
                                child: Text('🍽️ Restaurant Chic (Noir & Or)')),
                            DropdownMenuItem(
                                value: 'fastfood',
                                child: Text('🍔 Fast-Food & Grill (Feu & Charbon)')),
                            DropdownMenuItem(
                                value: 'cafe',
                                child: Text('☕ Café & Pâtisserie (Espresso & Crème)')),
                            DropdownMenuItem(
                                value: 'wholesale',
                                child: Text('📦 Grossiste / Dépôt Pro (Indigo)')),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              mkt.setBrandingVisualSettings(loginTheme: v);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _taglineCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Slogan / Adresse d’accueil (Login)',
                            hintText: 'Ex: Supermarché · Tevragh Zeina, Nouakchott',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _bgUrlCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'URL Photo du Magasin (optionnel · fond Login)',
                            hintText: 'https://... (laisser vide pour fond HD intégré)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: () {
                          mkt.setBrandingVisualSettings(
                            loginTagline: _taglineCtrl.text,
                            loginBgUrl: _bgUrlCtrl.text,
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                  '✅ Branding « Mon Enseigne » enregistré et synchronisé !'),
                            ),
                          );
                        },
                        icon: const Icon(Icons.save_rounded, size: 17),
                        label: const Text('Appliquer'),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.enableVisualHqBackoffice,
                    onChanged: (v) => mkt.setBrandingVisualSettings(
                        visualHqBackoffice: v),
                    title: const Text(
                      '🏢 Ouvrir le Back-Office en « Vue QG Visuel Interactif » par défaut',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Affiche les 6 grands espaces métier visuels (Caisse, Dépôt, Finance, Direction, Postes, Paramètres) avec bascule 1-clic vers les onglets.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: mkt.enableVitrineCustomerDisplay,
                    onChanged: (v) => mkt.setBrandingVisualSettings(
                        vitrineCustomerDisplay: v),
                    title: const Text(
                      '📺 Activer le Mode Vitrine Promos & QR sur l’Écran Client en veille',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Affiche automatiquement votre enseigne, vos offres du jour et votre QR Code quand aucun panier n’est en cours.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),

              // 5. SAUVEGARDE AUTOMATIQUE (POSTE PATRON / POSTE DÉSIGNÉ UNIQUEMENT)
              sectionCard(
                icon: Icons.backup_rounded,
                accent: const Color(0xFF0EA5E9),
                title:
                    '5. Sauvegarde Automatique (Base Complète & Pack Rapports ERP)',
                subtitle:
                    'Strictement limitée à CE poste désigné par le Propriétaire (1 à 2 fois/jour) — les caisses employés n’y ont jamais accès',
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _backupCfg.enabled
                          ? const Color(0xFF10B981).withValues(alpha: 0.12)
                          : p.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _backupCfg.enabled
                            ? const Color(0xFF10B981).withValues(alpha: 0.45)
                            : p.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _backupCfg.enabled
                              ? Icons.verified_user_rounded
                              : Icons.shield_outlined,
                          color: _backupCfg.enabled
                              ? const Color(0xFF059669)
                              : p.textMuted,
                          size: 24,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _backupCfg.enabled
                                    ? '🟢 Sauvegarde Automatique ACTIVE sur CE poste (${activeTerm.code} · ${activeTerm.name})'
                                    : '⚪ Désactivée sur ce poste (${activeTerm.code} · ${activeTerm.name})',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                _backupCfg.enabled
                                    ? (_backupCfg.frequencyPerDay == 2
                                        ? 'Programmée 2× / jour : à ${_backupCfg.time1} et ${_backupCfg.time2} (Base JSON + Pack Rapports ERP).'
                                        : 'Programmée 1× / jour : à ${_backupCfg.time2} (Base JSON + Pack Rapports ERP).')
                                    : 'Activez cette option uniquement sur le PC du Propriétaire ou le poste Back-Office choisi.',
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted),
                              ),
                            ],
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: () async {
                            final ok = await _verifyOwnerPinForBackup(p);
                            if (!ok || !mounted) return;
                            final entry = PatronAutoBackupService.instance
                                .runBackupNow(widget.store, trigger: 'MANUEL');
                            setState(() {
                              _backupCfg = PatronAutoBackupService.instance
                                  .loadConfig(widget.store);
                            });
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '✅ Sauvegarde exécutée (${entry.files.length} fichier(s) enregistré(s)) !',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.download_done_rounded,
                              size: 17),
                          label: const Text('Sauvegarder Maintenant'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: _backupCfg.enabled,
                    onChanged: (v) async {
                      final ok = await _verifyOwnerPinForBackup(p);
                      if (!ok || !mounted) return;
                      _updateBackupCfg(_backupCfg.copyWith(
                        enabled: v,
                        postLabel: '${activeTerm.code} · ${activeTerm.name}',
                      ));
                    },
                    title: const Text(
                      '🔒 Autoriser la Sauvegarde Automatique sur CE poste uniquement',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Enregistré localement sur ce PC : les autres caisses (C1/C2/employés) ne reçoivent jamais ces fichiers.',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('Fréquence :',
                          style: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 12)),
                      ChoiceChip(
                        label: const Text('1× / jour (Soir)'),
                        selected: _backupCfg.frequencyPerDay == 1,
                        onSelected: (_) => _updateBackupCfg(
                            _backupCfg.copyWith(frequencyPerDay: 1)),
                      ),
                      ChoiceChip(
                        label: const Text('2× / jour (Midi & Soir)'),
                        selected: _backupCfg.frequencyPerDay == 2,
                        onSelected: (_) => _updateBackupCfg(
                            _backupCfg.copyWith(frequencyPerDay: 2)),
                      ),
                      if (_backupCfg.frequencyPerDay == 2) ...[
                        const Text('Horaire 1 :',
                            style: TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 12)),
                        DropdownButton<String>(
                          value: _backupCfg.time1,
                          isDense: true,
                          items: const [
                            '12:00',
                            '13:00',
                            '14:00',
                            '15:00',
                            '16:00',
                          ]
                              .map((t) =>
                                  DropdownMenuItem(value: t, child: Text(t)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              _updateBackupCfg(_backupCfg.copyWith(time1: v));
                            }
                          },
                        ),
                      ],
                      const Text('Horaire soir :',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 12)),
                      DropdownButton<String>(
                        value: _backupCfg.time2,
                        isDense: true,
                        items: const [
                          '20:00',
                          '21:00',
                          '22:00',
                          '23:00',
                          '23:30',
                        ]
                            .map((t) =>
                                DropdownMenuItem(value: t, child: Text(t)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            _updateBackupCfg(_backupCfg.copyWith(time2: v));
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      FilterChip(
                        label: const Text(
                            '💾 Base de Données Complète (.fulltek.json)'),
                        selected: _backupCfg.includeDatabaseJson,
                        onSelected: (v) => _updateBackupCfg(
                            _backupCfg.copyWith(includeDatabaseJson: v)),
                      ),
                      FilterChip(
                        label: const Text(
                            '📊 Pack Rapports ERP du jour (.html hors-ligne)'),
                        selected: _backupCfg.includeReportsPack,
                        onSelected: (v) => _updateBackupCfg(
                            _backupCfg.copyWith(includeReportsPack: v)),
                      ),
                    ],
                  ),
                  if (_backupCfg.history.isNotEmpty) ...[
                    const Divider(height: 18),
                    Text(
                      'Dernières sauvegardes sur ce poste :',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: p.textMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ..._backupCfg.history.take(5).map((h) {
                      final ts = h.timestampIso.length >= 16
                          ? h.timestampIso
                              .substring(0, 16)
                              .replaceAll('T', ' ')
                          : h.timestampIso;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle_rounded,
                                size: 14, color: Color(0xFF10B981)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '$ts · [${h.trigger}] · ${h.files.join(' + ')}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11, color: p.textPrimary),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
