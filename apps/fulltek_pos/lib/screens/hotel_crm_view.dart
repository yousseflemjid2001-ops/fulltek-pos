import 'package:flutter/material.dart';
import '../models/hotel_models.dart';
import '../services/export_helper.dart';
import '../services/hotel_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/whatsapp_share_chooser.dart';

/// Full·Tek Hotel — Sprint 4 : CRM Hôtel 360°, Comptes Corporate (B2B / Ambassades / ONG)
/// & Parcours Client WhatsApp Automatisé (FR / AR / EN).
class HotelCrmView extends StatefulWidget {
  final PosStore store;
  final int initialTab; // 0 = Clients 360°, 1 = Corporate B2B, 2 = Parcours WhatsApp
  const HotelCrmView({super.key, required this.store, this.initialTab = 0});

  @override
  State<HotelCrmView> createState() => _HotelCrmViewState();
}

class _HotelCrmViewState extends State<HotelCrmView> {
  static const _gold = Color(0xFFD4AF37);
  static const _teal = Color(0xFF0D9488);

  late final HotelStore _hotel;
  late int _tab;
  String _guestSearch = '';
  String _tierFilter = 'ALL'; // ALL | VIP | FIDELE | AMBASSADE | BLACKLIST
  String _corpSearch = '';

  // WhatsApp Guest Journey state
  String? _selectedJourneyResId;
  String _journeyStage = 'CONFIRMATION';
  String _journeyLang = 'fr';
  final _wifiCtrl = TextEditingController(text: 'FullTek-Palace-VIP');
  final _journeyMsgCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    _hotel = HotelStore.forStore(widget.store);
    _hotel.addListener(_onChanged);
    if (_hotel.reservations.isNotEmpty) {
      _selectedJourneyResId = _hotel.reservations.first.id;
      _refreshJourneyPreview();
    }
  }

  @override
  void dispose() {
    _hotel.removeListener(_onChanged);
    _wifiCtrl.dispose();
    _journeyMsgCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _refreshJourneyPreview() {
    final res = _hotel.reservations
        .where((r) => r.id == _selectedJourneyResId)
        .firstOrNull;
    if (res == null) {
      _journeyMsgCtrl.text = '';
      return;
    }
    _journeyMsgCtrl.text = _hotel.buildWhatsAppJourneyMessage(
      stage: _journeyStage,
      res: res,
      hotelName: widget.store.tenantName,
      hotelAddress: widget.store.storeAddress,
      wifiCode: _wifiCtrl.text.trim().isEmpty
          ? 'FullTek-VIP'
          : _wifiCtrl.text.trim(),
      lang: _journeyLang,
    );
  }

  Color _tierColor(String tier) {
    switch (tier) {
      case 'VIP':
        return _gold;
      case 'AMBASSADE':
        return const Color(0xFF4F46E5);
      case 'FIDELE':
        return _teal;
      case 'BLACKLIST':
        return Colors.redAccent;
      default:
        return Colors.blueGrey;
    }
  }

  String _tierLabel(String tier) {
    switch (tier) {
      case 'VIP':
        return 'VIP';
      case 'AMBASSADE':
        return 'Ambassade';
      case 'FIDELE':
        return 'Fidèle';
      case 'BLACKLIST':
        return 'BLACKLIST';
      default:
        return 'Standard';
    }
  }

  // ==================== DIALOGS : GUEST 360°, MERGE, CORPORATE ====================

  Future<void> _openGuestEditor([HotelGuestProfile? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final natCtrl =
        TextEditingController(text: existing?.nationality ?? 'Mauritanie');
    final idCtrl = TextEditingController(text: existing?.idNumber ?? '');
    final compCtrl = TextEditingController(text: existing?.companyName ?? '');
    final prefCtrl = TextEditingController(text: existing?.preferences ?? '');
    final blCtrl = TextEditingController(text: existing?.blacklistReason ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    String tier = existing?.vipTier ?? 'STANDARD';

    const quickPrefs = [
      'Étage calme',
      'Lit King',
      'Lit bébé',
      'Vue piscine',
      'Sans fumée',
      'Oreiller ferme',
      'Allergie alimentaire',
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.person_pin_rounded, color: _gold),
              const SizedBox(width: 8),
              Text(
                existing == null
                    ? 'Nouvelle Fiche Client 360°'
                    : 'Fiche Client 360° · ${existing.fullName}',
                style:
                    const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
              ),
            ],
          ),
          content: SizedBox(
            width: 660,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nom complet *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Téléphone / WhatsApp',
                            border: OutlineInputBorder(),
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
                        child: TextField(
                          controller: natCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nationalité',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: idCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Passeport / CNI / NNI',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: compCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Société / ONG',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text('Statut Client / Alerte Réception :',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in const [
                        'STANDARD',
                        'FIDELE',
                        'VIP',
                        'AMBASSADE',
                        'BLACKLIST',
                      ])
                        ChoiceChip(
                          selected: tier == t,
                          selectedColor: _tierColor(t).withValues(alpha: 0.25),
                          label: Text(_tierLabel(t),
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: tier == t ? _tierColor(t) : null)),
                          onSelected: (_) => setD(() => tier = t),
                        ),
                    ],
                  ),
                  if (tier == 'BLACKLIST') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: blCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Motif Blacklist / Alerte Impayé (affiché en rouge)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  const Text('Préférences mémorisées :',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: quickPrefs.map((tag) {
                      return ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text('+ $tag', style: const TextStyle(fontSize: 11)),
                        onPressed: () {
                          final cur = prefCtrl.text.trim();
                          if (!cur.contains(tag)) {
                            setD(() => prefCtrl.text =
                                cur.isEmpty ? tag : '$cur, $tag');
                          }
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: prefCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Préférences (étage, oreiller, allergies...)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: emailCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: notesCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Notes internes',
                            border: OutlineInputBorder(),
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
                child: const Text('Annuler')),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 16),
              label: const Text('Enregistrer Fiche'),
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                final prof = (existing ??
                        HotelGuestProfile(
                          id: 'GST-${DateTime.now().microsecondsSinceEpoch}',
                          fullName: nameCtrl.text.trim(),
                          createdAt: _hotel.businessDate,
                        ))
                    .copyWith(
                  fullName: nameCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  email: emailCtrl.text.trim(),
                  nationality: natCtrl.text.trim(),
                  idNumber: idCtrl.text.trim(),
                  companyName: compCtrl.text.trim(),
                  vipTier: tier,
                  blacklistReason: blCtrl.text.trim(),
                  preferences: prefCtrl.text.trim(),
                  notes: notesCtrl.text.trim(),
                );
                _hotel.upsertGuestProfile(prof);
                Navigator.of(ctx).pop();
                _toast('Fiche client ${prof.fullName} enregistrée.');
              },
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
    natCtrl.dispose();
    idCtrl.dispose();
    compCtrl.dispose();
    prefCtrl.dispose();
    blCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _openMergeGuestDialog(HotelGuestProfile keep) async {
    final others = _hotel.guestProfiles.where((g) => g.id != keep.id).toList();
    if (others.isEmpty) {
      _toast('Aucun autre profil client à fusionner.');
      return;
    }
    String dupId = others.first.id;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Fusionner un Doublon (Match & Merge)',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Profil conservé : ${keep.fullName} (${keep.phone})',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 12.5)),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: dupId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Doublon à fusionner & supprimer',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: others
                      .map((g) => DropdownMenuItem(
                            value: g.id,
                            child: Text('${g.fullName} (${g.phone})'),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setD(() => dupId = v);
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
                _hotel.mergeGuestProfiles(keep.id, dupId);
                Navigator.of(ctx).pop();
                _toast('Profils fusionnés avec succès.');
              },
              child: const Text('Fusionner'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCorporateEditor([HotelCorporateAccount? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final contactCtrl = TextEditingController(text: existing?.contactName ?? '');
    final phoneCtrl = TextEditingController(text: existing?.contactPhone ?? '');
    final emailCtrl = TextEditingController(text: existing?.contactEmail ?? '');
    final nifCtrl = TextEditingController(text: existing?.nif ?? '');
    final rcCtrl = TextEditingController(text: existing?.rc ?? '');
    final discCtrl = TextEditingController(
        text: (existing?.negotiatedDiscountPct ?? 10).toStringAsFixed(0));
    final limCtrl = TextEditingController(
        text: (existing?.creditLimitMru ?? 500000).toStringAsFixed(0));
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    String cat = existing?.category ?? 'ENTREPRISE';
    int terms = existing?.paymentTermsDays ?? 30;
    bool vatExempt = existing?.vatExempt ?? false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.business_rounded, color: _gold),
              const SizedBox(width: 8),
              Text(
                existing == null
                    ? 'Nouveau Compte Corporate / Ambassade / ONG'
                    : 'Contrat B2B · ${existing.name}',
                style:
                    const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
              ),
            ],
          ),
          content: SizedBox(
            width: 660,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Raison Sociale / Organisme *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          value: cat,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Catégorie',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(
                                value: 'ENTREPRISE', child: Text('Entreprise')),
                            DropdownMenuItem(
                                value: 'AMBASSADE', child: Text('Ambassade')),
                            DropdownMenuItem(
                                value: 'ONG', child: Text('ONG / ONU')),
                            DropdownMenuItem(
                                value: 'AGENCE', child: Text('Agence Voyage')),
                            DropdownMenuItem(
                                value: 'MINISTERE', child: Text('Ministère')),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setD(() {
                                cat = v;
                                if (v == 'AMBASSADE' || v == 'ONG') {
                                  vatExempt = true;
                                }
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
                      Expanded(
                        child: TextField(
                          controller: contactCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Contact Facturation',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'WhatsApp / Tél.',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: emailCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            border: OutlineInputBorder(),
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
                        child: TextField(
                          controller: nifCtrl,
                          decoration: const InputDecoration(
                            labelText: 'NIF',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: rcCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Registre Commerce (RC)',
                            border: OutlineInputBorder(),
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
                        child: TextField(
                          controller: discCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Remise Négociée (%)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: limCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Plafond Crédit (MRU)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: terms,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Échéance',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 15, child: Text('15 jours')),
                            DropdownMenuItem(value: 30, child: Text('30 jours')),
                            DropdownMenuItem(value: 60, child: Text('60 jours')),
                          ],
                          onChanged: (v) {
                            if (v != null) setD(() => terms = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: vatExempt,
                    activeColor: _gold,
                    title: const Text(
                      'Exonéré de TVA (Ambassades / ONG / Diplomates)',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                    subtitle: const Text(
                      'Affiche automatiquement la mention légale d\'exonération TVA sur les relevés et factures PDF A4.',
                      style: TextStyle(fontSize: 11),
                    ),
                    onChanged: (v) => setD(() => vatExempt = v),
                  ),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Notes contractuelles / Attestation',
                      border: OutlineInputBorder(),
                      isDense: true,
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
              icon: const Icon(Icons.check_rounded, size: 16),
              label: const Text('Enregistrer Compte B2B'),
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                final acc = (existing ??
                        HotelCorporateAccount(
                          id: '',
                          code: '',
                          name: nameCtrl.text.trim(),
                        ))
                    .copyWith(
                  name: nameCtrl.text.trim(),
                  category: cat,
                  contactName: contactCtrl.text.trim(),
                  contactPhone: phoneCtrl.text.trim(),
                  contactEmail: emailCtrl.text.trim(),
                  nif: nifCtrl.text.trim(),
                  rc: rcCtrl.text.trim(),
                  negotiatedDiscountPct:
                      double.tryParse(discCtrl.text.trim()) ?? 0,
                  creditLimitMru:
                      double.tryParse(limCtrl.text.trim()) ?? 500000,
                  paymentTermsDays: terms,
                  vatExempt: vatExempt,
                  notes: notesCtrl.text.trim(),
                );
                _hotel.upsertCorporateAccount(acc);
                Navigator.of(ctx).pop();
                _toast('Compte Corporate ${acc.name} enregistré.');
              },
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    contactCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
    nifCtrl.dispose();
    rcCtrl.dispose();
    discCtrl.dispose();
    limCtrl.dispose();
    notesCtrl.dispose();
  }

  String _buildCorporateStatementHtml(HotelCorporateAccount c) {
    final ag = _hotel.corporateAging(c);
    final rows = ag.reservationsList
        .map((r) => '''
<tr>
  <td style="border:1px solid #cbd5e1;padding:6px;">${r.code}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${r.guestName} (Ch. ${_hotel.roomNumberFor(r.roomId)})</td>
  <td style="border:1px solid #cbd5e1;padding:6px;">${r.checkInDate} → ${r.checkOutDate}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;text-align:right;">${r.totalChargesMru.toStringAsFixed(0)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;text-align:right;">${r.totalCreditsMru.toStringAsFixed(0)}</td>
  <td style="border:1px solid #cbd5e1;padding:6px;text-align:right;font-weight:800;">${r.balanceDueMru.toStringAsFixed(0)} MRU</td>
</tr>''')
        .join('\n');

    final vatBanner = c.vatExempt
        ? '<div style="margin:10px 0;padding:8px 12px;background:#fef3c7;border-left:4px solid #d97706;font-size:11.5px;font-weight:700;color:#92400e;">MENTION LÉGALE : Établissement / Organisme EXONÉRÉ DE TVA (Statut ${c.category} — Facturation HT conformément au régime diplomatique / ONG).</div>'
        : '';

    return '''
<div style="font-family:'Segoe UI',Arial,sans-serif;color:#0f172a;max-width:780px;margin:0 auto;">
  <div style="background:#0a1426;color:#fff;padding:16px 20px;border-radius:10px;display:flex;justify-content:space-between;align-items:center;">
    <div>
      <div style="color:#d4af37;font-size:16px;font-weight:900;">RELEVÉ DE COMPTE CITY LEDGER (4112)</div>
      <div style="font-size:11px;color:#cbd5e1;">${widget.store.tenantName} · ${widget.store.storeAddress}</div>
    </div>
    <div style="text-align:right;font-size:12px;">
      <b>${c.name}</b> (${c.code})<br/>
      NIF: ${c.nif.isEmpty ? '—' : c.nif} · Échéance: ${c.paymentTermsDays}j
    </div>
  </div>
  $vatBanner
  <div style="display:flex;gap:10px;margin:12px 0;font-size:12px;">
    <div style="flex:1;border:1px solid #cbd5e1;border-radius:8px;padding:8px;"><b>0–30 jours :</b> ${ag.bucket0_30.toStringAsFixed(0)} MRU</div>
    <div style="flex:1;border:1px solid #cbd5e1;border-radius:8px;padding:8px;"><b>31–60 jours :</b> ${ag.bucket31_60.toStringAsFixed(0)} MRU</div>
    <div style="flex:1;border:1px solid #ef4444;border-radius:8px;padding:8px;color:#b91c1c;"><b>+60 jours (Échu) :</b> ${ag.bucket60Plus.toStringAsFixed(0)} MRU</div>
    <div style="flex:1;background:#0a1426;color:#d4af37;border-radius:8px;padding:8px;"><b>TOTAL DÛ :</b> ${ag.balanceDueMru.toStringAsFixed(0)} MRU</div>
  </div>
  <table style="width:100%;border-collapse:collapse;font-size:11.5px;">
    <thead>
      <tr style="background:#0a1426;color:#fff;">
        <th style="padding:6px;border:1px solid #0a1426;">Réf.</th>
        <th style="padding:6px;border:1px solid #0a1426;">Occupant / Chambre</th>
        <th style="padding:6px;border:1px solid #0a1426;">Séjour</th>
        <th style="padding:6px;border:1px solid #0a1426;">Facturé</th>
        <th style="padding:6px;border:1px solid #0a1426;">Réglé</th>
        <th style="padding:6px;border:1px solid #0a1426;">Solde Dû</th>
      </tr>
    </thead>
    <tbody>${rows.isEmpty ? '<tr><td colspan="6" style="padding:10px;text-align:center;">Aucun séjour enregistré pour ce compte.</td></tr>' : rows}</tbody>
  </table>
</div>
''';
  }

  String _buildCorporateStatementCsv(HotelCorporateAccount c) {
    final ag = _hotel.corporateAging(c);
    final buf = StringBuffer('\uFEFF');
    buf.writeln('Compte;Code;Ref Resa;Occupant;Chambre;Arrivee;Depart;Facture MRU;Regle MRU;Solde Du MRU;Exonere TVA');
    for (final r in ag.reservationsList) {
      buf.writeln(
          '"${c.name}";"${c.code}";"${r.code}";"${r.guestName}";"${_hotel.roomNumberFor(r.roomId)}";"${r.checkInDate}";"${r.checkOutDate}";${r.totalChargesMru.toStringAsFixed(0)};${r.totalCreditsMru.toStringAsFixed(0)};${r.balanceDueMru.toStringAsFixed(0)};${c.vatExempt ? "OUI" : "NON"}');
    }
    return buf.toString();
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Segmented Bar
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    selected: _tab == 0,
                    avatar: const Icon(Icons.people_alt_rounded, size: 16),
                    label: Text('Clients 360° (${_hotel.guestProfiles.length})'),
                    onSelected: (_) => setState(() => _tab = 0),
                  ),
                  ChoiceChip(
                    selected: _tab == 1,
                    avatar: const Icon(Icons.business_rounded, size: 16),
                    label: Text(
                        'Corporate & Ambassades (${_hotel.corporateAccounts.length})'),
                    onSelected: (_) => setState(() => _tab = 1),
                  ),
                  ChoiceChip(
                    selected: _tab == 2,
                    avatar: const Icon(Icons.chat_rounded, size: 16),
                    label: const Text('Parcours Client WhatsApp'),
                    onSelected: (_) {
                      setState(() {
                        _tab = 2;
                        _refreshJourneyPreview();
                      });
                    },
                  ),
                ],
              ),
              if (_tab == 0)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: _gold,
                      foregroundColor: const Color(0xFF0A1426)),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                  label: const Text('+ Nouveau Client 360°',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                  onPressed: () => _openGuestEditor(),
                )
              else if (_tab == 1)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: _gold,
                      foregroundColor: const Color(0xFF0A1426)),
                  icon: const Icon(Icons.add_business_rounded, size: 16),
                  label: const Text('+ Compte Corporate / ONG',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                  onPressed: () => _openCorporateEditor(),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (_tab) {
              0 => _buildGuestsTab(p),
              1 => _buildCorporateTab(p),
              _ => _buildWhatsAppJourneyTab(p),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildGuestsTab(PosPalette p) {
    final q = _guestSearch.trim().toLowerCase();
    final filtered = _hotel.guestProfiles.where((g) {
      if (_tierFilter != 'ALL' && g.vipTier != _tierFilter) return false;
      if (q.isNotEmpty) {
        final hay =
            '${g.fullName} ${g.phone} ${g.companyName} ${g.nationality} ${g.preferences}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                height: 36,
                child: TextField(
                  onChanged: (v) => setState(() => _guestSearch = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 17),
                    hintText: 'Nom, téléphone, société, préférence...',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              for (final f in const [
                ('ALL', 'Tous'),
                ('VIP', 'VIP'),
                ('FIDELE', 'Fidèles'),
                ('AMBASSADE', 'Ambassades'),
                ('BLACKLIST', 'Blacklist'),
              ])
                ChoiceChip(
                  selected: _tierFilter == f.$1,
                  label: Text(f.$2, style: const TextStyle(fontSize: 11.5)),
                  onSelected: (_) => setState(() => _tierFilter = f.$1),
                ),
            ],
          ),
          const Divider(height: 16),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text('Aucun profil client dans ce filtre.',
                        style: TextStyle(color: p.textMuted)))
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final g = filtered[idx];
                      final st = _hotel.guestStats(g);
                      final tc = _tierColor(g.vipTier);
                      final digits = g.phone.replaceAll(RegExp(r'\D'), '');
                      final fullPhone = digits.length == 8 ? '222$digits' : digits;
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: g.isBlacklist
                              ? Colors.redAccent.withValues(alpha: 0.08)
                              : p.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: g.isBlacklist
                                ? Colors.redAccent.withValues(alpha: 0.6)
                                : p.border,
                          ),
                        ),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: tc.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(_tierLabel(g.vipTier),
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w900,
                                              color: tc)),
                                    ),
                                    Text(g.fullName,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 14)),
                                    if (g.companyName.isNotEmpty)
                                      Text('· ${g.companyName}',
                                          style: TextStyle(
                                              fontSize: 12, color: p.textMuted)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${g.phone.isEmpty ? "—" : g.phone} · ${g.nationality} · ${st.staysCount} séjour(s) (${st.totalNights} nuitées) · CA Cumulé : ${st.totalRevenueMru.toStringAsFixed(0)} MRU (Ch: ${st.roomRevenueMru.toStringAsFixed(0)} · Resto: ${st.fbRevenueMru.toStringAsFixed(0)})',
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textMuted),
                                ),
                                if (g.preferences.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      'Préférences : ${g.preferences}',
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: _teal),
                                    ),
                                  ),
                                if (g.isBlacklist &&
                                    g.blacklistReason.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      'ALERTE BLACKLIST : ${g.blacklistReason}',
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.redAccent),
                                    ),
                                  ),
                              ],
                            ),
                            Wrap(
                              spacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.edit_rounded, size: 15),
                                  label: const Text('Fiche 360°'),
                                  onPressed: () => _openGuestEditor(g),
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.merge_rounded, size: 15),
                                  label: const Text('Fusionner'),
                                  onPressed: () => _openMergeGuestDialog(g),
                                ),
                                if (fullPhone.isNotEmpty)
                                  FilledButton.tonalIcon(
                                    icon: const Icon(Icons.chat_rounded, size: 15),
                                    label: const Text('WhatsApp'),
                                    onPressed: () => openExternalUrl(
                                        'https://wa.me/$fullPhone'),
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

  Widget _buildCorporateTab(PosPalette p) {
    final q = _corpSearch.trim().toLowerCase();
    final list = _hotel.corporateAccounts.where((c) {
      if (q.isEmpty) return true;
      return '${c.name} ${c.code} ${c.category} ${c.contactName}'
          .toLowerCase()
          .contains(q);
    }).toList();

    double sum0_30 = 0, sum31_60 = 0, sum60 = 0;
    for (final c in _hotel.corporateAccounts) {
      final ag = _hotel.corporateAging(c);
      sum0_30 += ag.bucket0_30;
      sum31_60 += ag.bucket31_60;
      sum60 += ag.bucket60Plus;
    }

    Widget kpiChip(String lbl, double val, Color c) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c.withValues(alpha: 0.35)),
          ),
          child: Text('$lbl : ${val.toStringAsFixed(0)} MRU',
              style: TextStyle(
                  fontSize: 11.5, fontWeight: FontWeight.w900, color: c)),
        );

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                height: 36,
                child: TextField(
                  onChanged: (v) => setState(() => _corpSearch = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 17),
                    hintText: 'Entreprise, Ambassade, ONG...',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  kpiChip('Balance 0-30j', sum0_30, _teal),
                  kpiChip('31-60j', sum31_60, const Color(0xFFD97706)),
                  kpiChip('+60j Échu', sum60, Colors.redAccent),
                ],
              ),
            ],
          ),
          const Divider(height: 16),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Text('Aucun compte Corporate / ONG.',
                        style: TextStyle(color: p.textMuted)))
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final c = list[idx];
                      final ag = _hotel.corporateAging(c);
                      final ratio = c.creditLimitMru > 0
                          ? (ag.balanceDueMru / c.creditLimitMru)
                              .clamp(0.0, 1.0)
                          : 0.0;
                      final digits =
                          c.contactPhone.replaceAll(RegExp(r'\D'), '');
                      final fullPhone =
                          digits.length == 8 ? '222$digits' : digits;
                      final relanceMsg =
                          'Bonjour ${c.contactName.isNotEmpty ? c.contactName : c.name},\nVoici le relevé City Ledger (${c.code}) de *${widget.store.tenantName}*.\nSolde restant dû : *${ag.balanceDueMru.toStringAsFixed(0)} MRU* (0-30j: ${ag.bucket0_30.toStringAsFixed(0)} · 31-60j: ${ag.bucket31_60.toStringAsFixed(0)} · +60j: ${ag.bucket60Plus.toStringAsFixed(0)}).\nMerci de votre règlement sous ${c.paymentTermsDays} jours.';

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF4F46E5)
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text('${c.code} · ${c.category}',
                                          style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF4F46E5))),
                                    ),
                                    Text(c.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 14)),
                                    if (c.vatExempt)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: _gold.withValues(alpha: 0.20),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                        child: const Text('EXONÉRÉ TVA',
                                            style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w900,
                                                color: _gold)),
                                      ),
                                  ],
                                ),
                                Text(
                                  'Remise -${c.negotiatedDiscountPct.toStringAsFixed(0)}% · Échéance ${c.paymentTermsDays}j · Solde dû : ${ag.balanceDueMru.toStringAsFixed(0)} MRU',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: LinearProgressIndicator(
                                    value: ratio,
                                    minHeight: 6,
                                    borderRadius: BorderRadius.circular(4),
                                    color: ratio > 0.85
                                        ? Colors.redAccent
                                        : _teal,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Plafond : ${ag.balanceDueMru.toStringAsFixed(0)} / ${c.creditLimitMru.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                      fontSize: 11, color: p.textMuted),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.picture_as_pdf_rounded,
                                      size: 15),
                                  label: const Text('Relevé PDF A4'),
                                  onPressed: () => printReportA4Html(
                                    'Relevé City Ledger ${c.code}',
                                    _buildCorporateStatementHtml(c),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.table_view_rounded,
                                      size: 15),
                                  label: const Text('Excel (.csv)'),
                                  onPressed: () {
                                    downloadTextFile(
                                      'CityLedger_${c.code}.csv',
                                      _buildCorporateStatementCsv(c),
                                    );
                                    _toast('Relevé Excel téléchargé.');
                                  },
                                ),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF16A34A),
                                      foregroundColor: Colors.white),
                                  icon: const Icon(Icons.notifications_active_rounded,
                                      size: 15),
                                  label: const Text('Relance WhatsApp + PDF'),
                                  onPressed: () => showWhatsAppShareChooser(
                                    context: context,
                                    title: 'Relance B2B · ${c.name}',
                                    messageText: relanceMsg,
                                    phone: fullPhone,
                                    tenantCode: widget.store.tenantCode,
                                    buildPdfHtml: () =>
                                        _buildCorporateStatementHtml(c),
                                    buildCsvData: () => (
                                      filename: 'CityLedger_${c.code}.csv',
                                      content: _buildCorporateStatementCsv(c),
                                    ),
                                    onExportPdf: () => printReportA4Html(
                                      'Relevé ${c.code}',
                                      _buildCorporateStatementHtml(c),
                                    ),
                                    onOpenWhatsApp: () => openExternalUrl(
                                      fullPhone.isNotEmpty
                                          ? 'https://wa.me/$fullPhone?text=${Uri.encodeComponent(relanceMsg)}'
                                          : 'https://wa.me/?text=${Uri.encodeComponent(relanceMsg)}',
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  icon: const Icon(Icons.edit_rounded, size: 15),
                                  label: const Text('Contrat'),
                                  onPressed: () => _openCorporateEditor(c),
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

  Widget _buildWhatsAppJourneyTab(PosPalette p) {
    final res = _hotel.reservations
        .where((r) => r.id == _selectedJourneyResId)
        .firstOrNull ??
        _hotel.reservations.firstOrNull;
    final digits = (res?.guestPhone ?? '').replaceAll(RegExp(r'\D'), '');
    final fullPhone = digits.length == 8 ? '222$digits' : digits;

    const stages = [
      ('CONFIRMATION', '1. Confirmation Résa', Icons.check_circle_outline_rounded),
      ('PRE_ARRIVAL_UPSELL', '2. Pré-Arrivée J-1 & Upsell', Icons.card_giftcard_rounded),
      ('WELCOME_INHOUSE', '3. Bienvenue & Code Wi-Fi', Icons.wifi_rounded),
      ('POST_STAY_REVIEW', '4. Post-Séjour & Avis', Icons.star_rate_rounded),
    ];

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 320,
                child: DropdownButtonFormField<String>(
                  value: res?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Réservation / Client destinataire',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: _hotel.reservations
                      .map((r) => DropdownMenuItem(
                            value: r.id,
                            child: Text(
                                'Ch. ${_hotel.roomNumberFor(r.roomId)} · ${r.guestName} (${r.code})'),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() {
                    _selectedJourneyResId = v;
                    _refreshJourneyPreview();
                  }),
                ),
              ),
              SizedBox(
                width: 180,
                child: TextField(
                  controller: _wifiCtrl,
                  onChanged: (_) => _refreshJourneyPreview(),
                  decoration: const InputDecoration(
                    labelText: 'Code Wi-Fi Hôtel',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'fr', label: Text('FR')),
                  ButtonSegment(value: 'ar', label: Text('العربية')),
                  ButtonSegment(value: 'en', label: Text('EN')),
                ],
                selected: {_journeyLang},
                onSelectionChanged: (s) => setState(() {
                  _journeyLang = s.first;
                  _refreshJourneyPreview();
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: stages.map((st) {
              final active = _journeyStage == st.$1;
              return ChoiceChip(
                selected: active,
                avatar: Icon(st.$3, size: 16),
                label: Text(st.$2, style: const TextStyle(fontSize: 12)),
                onSelected: (_) => setState(() {
                  _journeyStage = st.$1;
                  _refreshJourneyPreview();
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TextField(
              controller: _journeyMsgCtrl,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: const InputDecoration(
                labelText: 'Aperçu du message WhatsApp (modifiable avant envoi)',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                ),
                icon: const Icon(Icons.send_rounded, size: 18),
                label: Text(
                  fullPhone.isNotEmpty
                      ? 'Envoyer sur WhatsApp (+$fullPhone)'
                      : 'Envoyer sur WhatsApp',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                onPressed: res == null
                    ? null
                    : () {
                        final msg = _journeyMsgCtrl.text.trim();
                        if (msg.isEmpty) return;
                        openExternalUrl(fullPhone.isNotEmpty
                            ? 'https://wa.me/$fullPhone?text=${Uri.encodeComponent(msg)}'
                            : 'https://wa.me/?text=${Uri.encodeComponent(msg)}');
                      },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
