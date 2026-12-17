import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/client_statement_dialog.dart';
import '../widgets/tiers_csv_import_dialog.dart';
import 'karni_view.dart';

class _UnifiedCustomerProfile {
  final String key;
  String name;
  String phone;
  PrivilegeCardCustomer? vipCard;
  KarniCustomer? karni;
  final Set<String> deliveryAddresses = {};
  final Set<String> gpsLinks = {};
  final List<PosOrder> orders = [];
  double totalSpentMru = 0;
  DateTime? lastVisit;

  _UnifiedCustomerProfile({
    required this.key,
    required this.name,
    required this.phone,
  });

  bool get isVip => vipCard != null;
  bool get isKarni => karni != null;
  bool get isDelivery =>
      deliveryAddresses.isNotEmpty ||
      orders.any((o) => o.serviceMode == ServiceMode.delivery);
  int get visitCount => orders.length;
}

class UnifiedCrmView extends StatefulWidget {
  final PosStore store;

  const UnifiedCrmView({super.key, required this.store});

  @override
  State<UnifiedCrmView> createState() => _UnifiedCrmViewState();
}

class _UnifiedCrmViewState extends State<UnifiedCrmView> {
  int _subTab = 0; // 0 = Répertoire CRM Unifié, 1 = Carnet Karni
  String _segment = 'all'; // all | vip | delivery | karni
  String _query = '';

  String _normPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length >= 8) {
      return digits.substring(digits.length - 8);
    }
    return digits;
  }

  String _customerKey(String name, String phone) {
    final p = _normPhone(phone);
    if (p.isNotEmpty) return 'tel:$p';
    final n = name.trim().toLowerCase();
    return n.isNotEmpty ? 'name:$n' : '';
  }

  String? _extractGpsUrl(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    final m = RegExp(r'https?://[^\s]+').firstMatch(text);
    if (m != null) return m.group(0);
    final coord = RegExp(r'(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{1,3}\.\d{3,})')
        .firstMatch(text);
    if (coord != null) {
      return 'https://maps.google.com/?q=${coord.group(1)},${coord.group(2)}';
    }
    return null;
  }

  List<_UnifiedCustomerProfile> _buildDirectory(PosStore store) {
    final map = <String, _UnifiedCustomerProfile>{};

    _UnifiedCustomerProfile getOrCreate(String name, String phone) {
      final k = _customerKey(name, phone);
      final existing = map[k];
      if (existing != null) {
        if (existing.name.isEmpty && name.trim().isNotEmpty) {
          existing.name = name.trim();
        }
        if (existing.phone.isEmpty && phone.trim().isNotEmpty) {
          existing.phone = phone.trim();
        }
        return existing;
      }
      final created = _UnifiedCustomerProfile(
        key: k,
        name: name.trim().isNotEmpty ? name.trim() : phone.trim(),
        phone: phone.trim(),
      );
      map[k] = created;
      return created;
    }

    // 1. Clients Privilège (VIP)
    for (final vip in store.privilegeCards) {
      final k = _customerKey(vip.name, vip.phone);
      if (k.isEmpty) continue;
      final prof = getOrCreate(vip.name, vip.phone);
      prof.vipCard = vip;
      if (vip.totalSpentMru > prof.totalSpentMru) {
        prof.totalSpentMru = vip.totalSpentMru;
      }
    }

    // 2. Clients Karni (Crédit)
    for (final kc in store.karniCustomers) {
      final k = _customerKey(kc.name, kc.phone);
      if (k.isEmpty) continue;
      final prof = getOrCreate(kc.name, kc.phone);
      prof.karni = kc;
      if (prof.lastVisit == null || kc.lastActivity.isAfter(prof.lastVisit!)) {
        prof.lastVisit = kc.lastActivity;
      }
    }

    // 3. Historique Commandes (Livraison, Emporter, Sur place)
    final allOrders = <PosOrder>[
      ...store.completedOrders,
    ];
    for (final ord in allOrders) {
      String name = (ord.customerName ?? '').trim();
      String phone = (ord.customerPhone ?? '').trim();
      if (name.isEmpty &&
          phone.isEmpty &&
          (ord.privilegeCardCode ?? '').trim().isNotEmpty) {
        final vip = store.privilegeCards
            .where((c) =>
                c.cardCode.toLowerCase() ==
                ord.privilegeCardCode!.trim().toLowerCase())
            .firstOrNull;
        if (vip != null) {
          name = vip.name;
          phone = vip.phone;
        }
      }
      final k = _customerKey(name, phone);
      if (k.isEmpty) continue;
      final prof = getOrCreate(name, phone);
      prof.orders.add(ord);
      prof.totalSpentMru += ord.grossTotal;
      if (prof.lastVisit == null || ord.createdAt.isAfter(prof.lastVisit!)) {
        prof.lastVisit = ord.createdAt;
      }
      final addr = (ord.deliveryAddress ?? '').trim();
      if (addr.isNotEmpty) {
        prof.deliveryAddresses.add(addr);
        final gps = ord.gpsMapsUrl ?? _extractGpsUrl(addr);
        if (gps != null) prof.gpsLinks.add(gps);
      }
      final commentGps = _extractGpsUrl(ord.orderComment);
      if (commentGps != null) prof.gpsLinks.add(commentGps);
    }

    final list = map.values.toList();
    for (final c in list) {
      c.orders.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    list.sort((a, b) => b.totalSpentMru.compareTo(a.totalSpentMru));
    return list;
  }

  void _openWhatsApp(BuildContext context, String phone, String clientName) {
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return;
    final fullNum = digits.length == 8 ? '222$digits' : digits;
    final msg = Uri.encodeComponent(
      'Bonjour $clientName, merci pour votre fidélité chez ${widget.store.tenantName} !',
    );
    final url = 'https://wa.me/$fullNum?text=$msg';
    final ok = openExternalUrl(url);
    if (!ok) {
      Clipboard.setData(ClipboardData(text: url));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lien WhatsApp copié dans le presse-papiers.')),
      );
    }
  }

  String _fmtDate(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final mn = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/${dt.year} $h:$mn';
  }

  Future<void> _showClientDetail(
      BuildContext context, _UnifiedCustomerProfile c, PosPalette p) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            CircleAvatar(
              backgroundColor: p.primary.withValues(alpha: 0.16),
              child: Icon(Icons.person_rounded, color: p.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                  if (c.phone.isNotEmpty)
                    Text(c.phone, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                showClientStatementDialog(
                  context,
                  widget.store,
                  clientName: c.name,
                  clientPhone: c.phone,
                  karni: c.karni,
                );
              },
              icon: const Icon(Icons.receipt_long_rounded, size: 16),
              label: const Text('Relevé'),
            ),
            if (c.phone.isNotEmpty) ...[
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _openWhatsApp(context, c.phone, c.name),
                icon: const Icon(Icons.chat_rounded, size: 16),
                label: const Text('WhatsApp'),
              ),
            ],
          ],
        ),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _statPill('CA Cumulé', '${c.totalSpentMru.toStringAsFixed(0)} MRU', p.primary, p),
                    _statPill('Commandes / Visites', '${c.visitCount}', p.accent, p),
                    if (c.vipCard != null)
                      _statPill(
                        '⭐ VIP ${c.vipCard!.cardCode}',
                        '-${c.vipCard!.discountPercent.toStringAsFixed(0)}% · ${c.vipCard!.points} pts',
                        const Color(0xFFD97706),
                        p,
                      ),
                    if (c.karni != null)
                      _statPill(
                        '📒 Solde Karni',
                        '${c.karni!.balanceDueMru.toStringAsFixed(0)} / ${c.karni!.creditLimitMru.toStringAsFixed(0)} MRU',
                        c.karni!.balanceDueMru > 0 ? p.danger : p.success,
                        p,
                      ),
                  ],
                ),
                if (c.deliveryAddresses.isNotEmpty || c.gpsLinks.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('Adresses de livraison & GPS',
                      style: TextStyle(fontWeight: FontWeight.w800, color: p.textPrimary)),
                  const SizedBox(height: 6),
                  ...c.deliveryAddresses.map((addr) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Icon(Icons.location_on_rounded, size: 16, color: p.primary),
                            const SizedBox(width: 6),
                            Expanded(child: Text(addr, style: const TextStyle(fontSize: 12.5))),
                          ],
                        ),
                      )),
                  if (c.gpsLinks.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      children: c.gpsLinks
                          .map((gps) => OutlinedButton.icon(
                                onPressed: () => openExternalUrl(gps),
                                icon: const Icon(Icons.map_rounded, size: 16),
                                label: const Text('Ouvrir GPS Google Maps'),
                              ))
                          .toList(),
                    ),
                ],
                const SizedBox(height: 14),
                Text('Historique des commandes (${c.orders.length})',
                    style: TextStyle(fontWeight: FontWeight.w800, color: p.textPrimary)),
                const SizedBox(height: 6),
                if (c.orders.isEmpty)
                  Text('Aucune commande enregistrée dans cet historique.',
                      style: TextStyle(color: p.textMuted, fontSize: 12.5))
                else
                  ...c.orders.take(25).map((o) {
                    final itemsSummary = o.items
                        .map((i) => '${i.quantity}× ${i.item.nameFr}')
                        .join(', ');
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '#${o.ticketNumber} · ${o.serviceMode.label('fr')} · ${_fmtDate(o.createdAt)}',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                      color: p.textPrimary),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  itemsSummary,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${o.grossTotal.toStringAsFixed(0)} MRU',
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                color: p.primary,
                                fontSize: 13),
                          ),
                        ],
                      ),
                    );
                  }),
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
      ),
    );
  }

  Widget _statPill(String label, String value, Color accent, PosPalette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: p.textMuted)),
          Text(value,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w900, color: accent)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final allClients = _buildDirectory(store);

    final filtered = allClients.where((c) {
      if (_segment == 'vip' && !c.isVip) return false;
      if (_segment == 'delivery' && !c.isDelivery) return false;
      if (_segment == 'karni' && !c.isKarni) return false;
      if (_query.trim().isNotEmpty) {
        final q = _query.trim().toLowerCase();
        final matchName = c.name.toLowerCase().contains(q);
        final matchPhone = c.phone.toLowerCase().contains(q);
        final matchVip = (c.vipCard?.cardCode.toLowerCase() ?? '').contains(q);
        final matchRef = (c.karni?.accountRef.toLowerCase() ?? '').contains(q);
        final matchCard = (c.karni?.cardCode.toLowerCase() ?? '').contains(q);
        final matchAddr = c.deliveryAddresses.any((a) => a.toLowerCase().contains(q));
        if (!matchName && !matchPhone && !matchVip && !matchRef && !matchCard && !matchAddr) return false;
      }
      return true;
    }).toList();

    final vipCount = allClients.where((c) => c.isVip).length;
    final deliveryCount = allClients.where((c) => c.isDelivery).length;
    final karniCount = allClients.where((c) => c.isKarni).length;
    final totalCa = allClients.fold<double>(0, (s, c) => s + c.totalSpentMru);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    selected: _subTab == 0,
                    onSelected: (_) => setState(() => _subTab = 0),
                    label: Text('Répertoire Clients Unifié (${allClients.length})'),
                  ),
                  ChoiceChip(
                    selected: _subTab == 1,
                    onSelected: (_) => setState(() => _subTab = 1),
                    label: Text('Carnet Karni / كَرْنَ (${store.karniCustomers.length})'),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    key: const Key('crm_export_csv_btn'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    icon: const Icon(Icons.table_chart_rounded, size: 16),
                    label: const Text('Excel / CSV',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                    onPressed: () {
                      final sb = StringBuffer()
                        ..writeln(
                            '\uFEFFNom;Telephone;Type/VIP;Solde Karni (MRU);CA Cumule (MRU);Commandes;Quartiers');
                      for (final c in allClients) {
                        final tags = <String>[
                          if (c.vipCard != null)
                            'VIP ${c.vipCard!.tier} -${c.vipCard!.discountPercent.toStringAsFixed(0)}%',
                          if (c.karni != null)
                            c.karni!.isPrepaid ? 'Prepaye' : 'Karni',
                          if (c.isDelivery) 'Livraison',
                        ].join(' | ');
                        final karniBal = c.karni?.balanceDueMru ?? 0;
                        sb.writeln(
                            '"${c.name.replaceAll('"', '""')}";"${c.phone}";"$tags";${karniBal.toStringAsFixed(0)};${c.totalSpentMru.toStringAsFixed(0)};${c.orders.length};"${c.deliveryAddresses.join(', ')}"');
                      }
                      downloadTextFile(
                        'clients_crm_${store.tenantCode}.csv',
                        sb.toString(),
                      );
                    },
                  ),
                  OutlinedButton.icon(
                    key: const Key('crm_export_pdf_btn'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                    label: const Text('PDF',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                    onPressed: () {
                      final rows = allClients.map((c) {
                        final tags = <String>[
                          if (c.vipCard != null)
                            'VIP ${c.vipCard!.tier} (-${c.vipCard!.discountPercent.toStringAsFixed(0)}%)',
                          if (c.karni != null)
                            c.karni!.isPrepaid
                                ? 'Prépayé'
                                : 'Karni (${c.karni!.balanceDueMru.toStringAsFixed(0)} MRU)',
                          if (c.isDelivery) 'Livraison',
                        ].join(' · ');
                        return '<tr><td style="padding:6px;border-bottom:1px solid #e2e8f0;font-weight:700;">${c.name}</td>'
                            '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">${c.phone}</td>'
                            '<td style="padding:6px;border-bottom:1px solid #e2e8f0;">$tags</td>'
                            '<td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;font-weight:700;">${c.totalSpentMru.toStringAsFixed(0)} MRU</td></tr>';
                      }).join('');
                      final html = '''
<div style="font-family:Segoe UI,Arial,sans-serif;color:#0f172a;padding:8px;">
  <h2 style="margin:0 0 6px;color:#1e3a8a;">Répertoire Clients CRM & Karni — ${store.tenantName}</h2>
  <div style="font-size:12px;color:#475569;margin-bottom:12px;">Clients uniques : <b>${allClients.length}</b> · Privilège VIP : <b>$vipCount</b> · Karni : <b>$karniCount</b> · CA Cumulé : <b>${totalCa.toStringAsFixed(0)} MRU</b></div>
  <table style="width:100%;border-collapse:collapse;font-size:12px;">
    <thead><tr style="background:#e2e8f0;"><th style="text-align:left;padding:6px;">Client</th><th style="text-align:left;padding:6px;">Téléphone</th><th style="text-align:left;padding:6px;">Statut / Privilège</th><th style="text-align:right;padding:6px;">CA Cumulé</th></tr></thead>
    <tbody>$rows</tbody>
  </table>
</div>''';
                      printReportA4Html(
                          'Clients CRM — ${store.tenantName}', html);
                    },
                  ),
                  FilledButton.icon(
                    key: const Key('crm_export_whatsapp_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text('WhatsApp',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                    onPressed: () {
                      final sb = StringBuffer()
                        ..writeln('👥 *Répertoire Clients CRM — ${store.tenantName}*')
                        ..writeln(
                            '• Clients uniques : ${allClients.length} (VIP: $vipCount · Livraison: $deliveryCount · Karni: $karniCount)')
                        ..writeln('• CA Cumulé CRM : ${totalCa.toStringAsFixed(0)} MRU')
                        ..writeln('')
                        ..writeln('🏆 *Top Clients :*');
                      for (final c in allClients.take(10)) {
                        sb.writeln(
                            '  - ${c.name}${c.phone.isNotEmpty ? ' (${c.phone})' : ''} : ${c.totalSpentMru.toStringAsFixed(0)} MRU');
                      }
                      openExternalUrl(
                          'https://wa.me/?text=${Uri.encodeComponent(sb.toString())}');
                    },
                  ),
                  OutlinedButton.icon(
                    key: const Key('crm_import_csv_btn'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                    ),
                    onPressed: () async {
                      final n = await showImportClientsCsvDialog(context, store);
                      if (n > 0 && mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                '✅ $n client(s) et leurs soldes initiaux importés avec succès !'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.upload_file_rounded, size: 17),
                    label: const Text('Importer CSV/Excel'),
                  ),
                  FilledButton.icon(
                    key: const Key('crm_new_client_btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.primary,
                      foregroundColor: p.onPrimary,
                    ),
                    onPressed: () => _openNewClientDialog(store, p),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                    label: const Text('+ Nouveau Client'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_subTab == 1)
          Expanded(child: KarniView(store: store))
        else
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _statPill('Clients uniques', '${allClients.length}', p.primary, p),
                      _statPill('⭐ Privilège VIP', '$vipCount', const Color(0xFFD97706), p),
                      _statPill('🛵 Livraison', '$deliveryCount', p.accent, p),
                      _statPill('📒 Karni', '$karniCount', p.warning, p),
                      _statPill('CA Cumulé CRM', '${totalCa.toStringAsFixed(0)} MRU', p.success, p),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search_rounded),
                            hintText: 'Rechercher par nom, téléphone, code VIP ou quartier...',
                            isDense: true,
                          ),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Wrap(
                        spacing: 6,
                        children: [
                          FilterChip(
                            selected: _segment == 'all',
                            label: const Text('Tous'),
                            onSelected: (_) => setState(() => _segment = 'all'),
                          ),
                          FilterChip(
                            selected: _segment == 'vip',
                            label: const Text('⭐ VIP'),
                            onSelected: (_) => setState(() => _segment = 'vip'),
                          ),
                          FilterChip(
                            selected: _segment == 'delivery',
                            label: const Text('🛵 Livraison'),
                            onSelected: (_) => setState(() => _segment = 'delivery'),
                          ),
                          FilterChip(
                            selected: _segment == 'karni',
                            label: const Text('📒 Karni'),
                            onSelected: (_) => setState(() => _segment = 'karni'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              'Aucun client trouvé pour ce filtre.',
                              style: TextStyle(color: p.textMuted),
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final c = filtered[idx];
                              return InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _showClientDetail(context, c, p),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: p.surface,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: p.border),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: p.primary.withValues(alpha: 0.14),
                                        child: Text(
                                          c.name.isNotEmpty ? c.name[0].toUpperCase() : '?',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              color: p.primary),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment: WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  c.name,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 13.5,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                                if (c.isVip)
                                                  _miniBadge(
                                                    '⭐ VIP -${c.vipCard!.discountPercent.toStringAsFixed(0)}%',
                                                    const Color(0xFFD97706),
                                                  ),
                                                if (c.isDelivery)
                                                  _miniBadge('🛵 Livraison', p.accent),
                                                if (c.isKarni)
                                                  _miniBadge(
                                                    '📒 Karni ${c.karni!.balanceDueMru.toStringAsFixed(0)} MRU',
                                                    c.karni!.balanceDueMru > 0
                                                        ? p.danger
                                                        : p.success,
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              [
                                                if (c.phone.isNotEmpty) '📞 ${c.phone}',
                                                if (c.deliveryAddresses.isNotEmpty)
                                                  '📍 ${c.deliveryAddresses.first}',
                                                if (c.lastVisit != null)
                                                  'Dernière visite: ${_fmtDate(c.lastVisit!)}',
                                              ].join(' · '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 11.5, color: p.textMuted),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            '${c.totalSpentMru.toStringAsFixed(0)} MRU',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13.5,
                                              color: p.primary,
                                            ),
                                          ),
                                          Text(
                                            '${c.visitCount} commande(s)',
                                            style: TextStyle(
                                                fontSize: 11, color: p.textMuted),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        tooltip: 'Relevé Client',
                                        icon: Icon(Icons.receipt_long_rounded,
                                            color: p.primary, size: 20),
                                        onPressed: () =>
                                            showClientStatementDialog(
                                          context,
                                          store,
                                          clientName: c.name,
                                          clientPhone: c.phone,
                                          karni: c.karni,
                                        ),
                                      ),
                                      if (c.phone.isNotEmpty)
                                        IconButton(
                                          tooltip: 'Contacter sur WhatsApp',
                                          icon: const Icon(Icons.chat_rounded,
                                              color: Color(0xFF16A34A), size: 20),
                                          onPressed: () =>
                                              _openWhatsApp(context, c.phone, c.name),
                                        ),
                                      Icon(Icons.chevron_right_rounded,
                                          color: p.textMuted),
                                    ],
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

  Future<void> _openNewClientDialog(PosStore store, PosPalette p) async {
    final refCtrl = TextEditingController(text: store.nextCustomerAccountRef);
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final cardCtrl = TextEditingController();
    final limitCtrl = TextEditingController(text: '50000');
    final depositCtrl = TextEditingController(text: '5000');
    final discountCtrl = TextEditingController(text: '0');
    String accType = 'POSTPAID'; // PREPAID | POSTPAID | PRIVILEGE
    String privTier = 'NONE'; // NONE | Standard | Light | Pro
    int termDays = 30;
    String? err;
    PrivilegeCardCustomer? createdPrivilegeOnly;

    final created = await showDialog<KarniCustomer>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: const Text('Nouveau Client (Compte 411xxx / Privilège)'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (err != null) ...[
                    Text(err!,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 12)),
                    const SizedBox(height: 8),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('💳 Prépayé (Dépôt)'),
                        selected: accType == 'PREPAID',
                        onSelected: (_) => setD(() => accType = 'PREPAID'),
                      ),
                      ChoiceChip(
                        label: const Text('📑 Post-Payé (Crédit / كَرْنَ)'),
                        selected: accType == 'POSTPAID',
                        onSelected: (_) => setD(() => accType = 'POSTPAID'),
                      ),
                      ChoiceChip(
                        label: const Text('🌟 Privilège (Remise VIP)'),
                        selected: accType == 'PRIVILEGE',
                        onSelected: (_) => setD(() {
                          accType = 'PRIVILEGE';
                          if (privTier == 'NONE') {
                            privTier = 'Standard';
                            discountCtrl.text = '5';
                          }
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (accType != 'PRIVILEGE') ...[
                        SizedBox(
                          width: 130,
                          child: TextField(
                            controller: refCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Réf. Compte (411)',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: TextField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nom complet / Société *',
                            isDense: true,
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
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Téléphone',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: cardCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Code Carte / Badge',
                            prefixIcon:
                                Icon(Icons.qr_code_scanner_rounded, size: 17),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Adresse / Quartier (optionnel)',
                      prefixIcon: Icon(Icons.location_on_outlined, size: 17),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (accType == 'PREPAID')
                    TextField(
                      controller: depositCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Dépôt initial sur le compte (MRU)',
                        suffixText: 'MRU',
                        isDense: true,
                      ),
                    )
                  else if (accType == 'POSTPAID') ...[
                    TextField(
                      controller: limitCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Plafond Crédit autorisé (MRU)',
                        suffixText: 'MRU',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Délai d\'échéance :',
                            style: TextStyle(fontSize: 12)),
                        ...[15, 30, 60, 90].map((d) => ChoiceChip(
                              label: Text('$d jours',
                                  style: const TextStyle(fontSize: 11.5)),
                              selected: termDays == d,
                              onSelected: (_) => setD(() => termDays = d),
                            )),
                      ],
                    ),
                  ],
                  const Divider(height: 20),
                  Text(
                    '🌟 Carte Privilège & Remise Client (Standard · Light · Pro)',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: p.vipGold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (accType != 'PRIVILEGE')
                        ChoiceChip(
                          label: const Text('Aucune (0%)',
                              style: TextStyle(fontSize: 11.5)),
                          selected: privTier == 'NONE',
                          onSelected: (_) => setD(() {
                            privTier = 'NONE';
                            discountCtrl.text = '0';
                          }),
                        ),
                      ChoiceChip(
                        label: const Text('Standard (5%)',
                            style: TextStyle(fontSize: 11.5)),
                        selected: privTier == 'Standard',
                        onSelected: (_) => setD(() {
                          privTier = 'Standard';
                          discountCtrl.text = '5';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('Light (10%)',
                            style: TextStyle(fontSize: 11.5)),
                        selected: privTier == 'Light',
                        onSelected: (_) => setD(() {
                          privTier = 'Light';
                          discountCtrl.text = '10';
                        }),
                      ),
                      ChoiceChip(
                        label: const Text('Pro (15%)',
                            style: TextStyle(fontSize: 11.5)),
                        selected: privTier == 'Pro',
                        onSelected: (_) => setD(() {
                          privTier = 'Pro';
                          discountCtrl.text = '15';
                        }),
                      ),
                    ],
                  ),
                  if (privTier != 'NONE') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: discountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Remise Privilège $privTier (%) — Paramétrable',
                        suffixText: '%',
                        isDense: true,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check_rounded, size: 18),
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) {
                  setD(() => err = 'Veuillez saisir le nom du client.');
                  return;
                }
                final discPct = privTier == 'NONE'
                    ? 0.0
                    : (double.tryParse(discountCtrl.text.trim()) ?? 0.0)
                        .clamp(0.0, 50.0);
                if (accType == 'PRIVILEGE') {
                  if (discPct <= 0) {
                    setD(() => err =
                        'Veuillez saisir un pourcentage de remise valide (> 0%).');
                    return;
                  }
                  createdPrivilegeOnly = store.savePrivilegeCard(
                    name: nameCtrl.text.trim(),
                    phone: phoneCtrl.text.trim(),
                    cardCode: cardCtrl.text.trim(),
                    tier: privTier == 'NONE' ? 'Standard' : privTier,
                    discountPercent: discPct,
                  );
                  Navigator.of(ctx).pop(null);
                  return;
                }
                final c = store.addQuickKarniCustomer(
                  name: nameCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  cardCode: cardCtrl.text.trim(),
                  accountRef: refCtrl.text.trim(),
                  accountType: accType,
                  prepaidBalanceMru: accType == 'PREPAID'
                      ? (double.tryParse(depositCtrl.text.trim()) ?? 0)
                      : 0,
                  paymentTermDays: termDays,
                  creditLimitMru:
                      double.tryParse(limitCtrl.text.trim()) ?? 50000,
                );
                if (discPct > 0) {
                  store.savePrivilegeCard(
                    name: c.name,
                    phone: c.phone,
                    cardCode: cardCtrl.text.trim().isNotEmpty
                        ? cardCtrl.text.trim()
                        : c.accountRef,
                    tier: privTier == 'NONE' ? 'Standard' : privTier,
                    discountPercent: discPct,
                  );
                }
                Navigator.of(ctx).pop(c);
              },
              label: Text(accType == 'PRIVILEGE'
                  ? 'Créer Carte Privilège'
                  : 'Créer le Client'),
            ),
          ],
        ),
      ),
    );
    refCtrl.dispose();
    nameCtrl.dispose();
    phoneCtrl.dispose();
    addressCtrl.dispose();
    cardCtrl.dispose();
    limitCtrl.dispose();
    depositCtrl.dispose();
    discountCtrl.dispose();
    if (createdPrivilegeOnly != null && mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '🌟 Client Privilège ${createdPrivilegeOnly!.name} · Carte ${createdPrivilegeOnly!.cardCode} (${createdPrivilegeOnly!.tier} -${createdPrivilegeOnly!.discountPercent.toStringAsFixed(0)}%) créé !',
          ),
        ),
      );
      return;
    }
    if (created != null && mounted) {
      setState(() {});
      final cloudErr = await store.syncKarniCustomerNow(created);
      if (!mounted) return;
      final discNote = (privTier != 'NONE')
          ? ' · Carte $privTier'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cloudErr == null
                ? '✅ Client ${created.accountRef} · ${created.name} enregistré (Local + Cloud SQLite) · ${created.isPrepaid ? 'Prépayé ${created.prepaidBalanceMru.toStringAsFixed(0)} MRU' : 'Post-Payé ${created.paymentTermDays}j'}$discNote.'
                : '⚠️ Client ${created.accountRef} · ${created.name} enregistré en local (Sync Cloud: $cloudErr).',
          ),
        ),
      );
    }
  }

  Widget _miniBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        text,
        style: TextStyle(
            fontSize: 10.5, fontWeight: FontWeight.w800, color: color),
      ),
    );
  }
}
