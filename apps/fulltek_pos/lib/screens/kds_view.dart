import 'dart:async';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// Écran Cuisine KDS (Maquette écran 3) : postes Tout / Grill / Cuisine / Bar,
/// tickets en cartes avec chrono d'urgence, « Plat prêt », et bascule
/// Rupture (ÉPUISÉ / 86) synchronisée avec la caisse.
class KdsView extends StatefulWidget {
  final PosStore store;
  const KdsView({super.key, required this.store});

  @override
  State<KdsView> createState() => _KdsViewState();
}

class _KdsViewState extends State<KdsView> {
  KdsStationFilter _filter = KdsStationFilter.all;
  bool _showCustomerCallScreen = false;
  bool _mode3D = true;
  final TextEditingController _ruptureSearchCtrl = TextEditingController();
  String _ruptureQuery = '';
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ruptureSearchCtrl.dispose();
    super.dispose();
  }

  String _stationLabel(KdsStationFilter f) {
    final i18n = widget.store.i18n;
    return switch (f) {
      KdsStationFilter.all => i18n.t('kds_station_all'),
      KdsStationFilter.grill => '🔥 ${i18n.t('kds_station_grill')}',
      KdsStationFilter.kitchen => '🍳 ${i18n.t('kds_station_kitchen')}',
      KdsStationFilter.bar => '🍹 ${i18n.t('kds_station_bar')}',
      KdsStationFilter.poulet => '🍗 Poulet',
      KdsStationFilter.pizza => '🍕 Pizza',
      KdsStationFilter.snack => '🥪 Snack',
      KdsStationFilter.traditional => '🍲 Traditionnel',
    };
  }

  List<KdsStationFilter> _visibleFilters(PosStore store) {
    const core = {
      KdsStationFilter.all,
      KdsStationFilter.grill,
      KdsStationFilter.kitchen,
      KdsStationFilter.bar,
    };
    final activeStations = <String>{
      for (final m in store.menuItems) m.kitchenStation.trim().toUpperCase(),
      for (final t in store.activeKdsTickets())
        for (final it in t.items) it.kitchenStation.trim().toUpperCase(),
    };
    return KdsStationFilter.values.where((f) {
      if (core.contains(f)) return true;
      return activeStations.contains(f.name.toUpperCase());
    }).toList();
  }

  Color _urgencyColor(KdsUrgency u, PosPalette p) => switch (u) {
        KdsUrgency.green => const Color(0xFF16A34A),
        KdsUrgency.orange => const Color(0xFFD97706),
        KdsUrgency.red => const Color(0xFFDC2626),
      };

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final i18n = store.i18n;
    final p = FullTekThemes.paletteOf(context);
    final tickets = store.activeKdsTickets(_filter);
    final out = store.outOfStockItems;

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (store.kdsScreensEnabled)
                        ..._visibleFilters(store).map((f) {
                          final sel = !_showCustomerCallScreen && _filter == f;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              key: Key('kds_filter_${f.name}'),
                              label: Text(_stationLabel(f)),
                              selected: sel,
                              onSelected: (_) => setState(() {
                                _showCustomerCallScreen = false;
                                _filter = f;
                              }),
                            ),
                          );
                        }),
                      if (store.customerCallScreenEnabled)
                        ChoiceChip(
                          key: const Key('kds_customer_call_screen_btn'),
                          selected:
                              _showCustomerCallScreen || !store.kdsScreensEnabled,
                          selectedColor: p.success,
                          label: Text(
                            store.lang == 'ar'
                                ? '📺 شاشة نداء الزبون (الانتظار)'
                                : '📺 Écran Appel Client (Comptoir)',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              color: (_showCustomerCallScreen ||
                                      !store.kdsScreensEnabled)
                                  ? Colors.white
                                  : p.textPrimary,
                            ),
                          ),
                          onSelected: (_) => setState(() =>
                              _showCustomerCallScreen =
                                  !_showCustomerCallScreen),
                        ),
                    ],
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _mode3D = !_mode3D),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    gradient: _mode3D
                        ? LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color.lerp(p.primary, Colors.white, 0.16)!,
                              p.primary,
                            ],
                          )
                        : null,
                    color: _mode3D ? null : p.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                    border: _mode3D
                        ? Border(
                            top: BorderSide(
                                color: Colors.white.withValues(alpha: 0.35),
                                width: 1),
                            left: BorderSide(color: p.primary, width: 1),
                            right: BorderSide(color: p.primary, width: 1),
                            bottom: BorderSide(
                                color: Color.lerp(p.primary, Colors.black, 0.42)!,
                                width: 3.2),
                          )
                        : Border.all(color: p.border),
                  ),
                  child: Text(
                    _mode3D ? '🧊 3D' : '2D',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: _mode3D ? p.onPrimary : p.textMuted,
                    ),
                  ),
                ),
              ),
              Text(
                '${i18n.t('kds_avg_time')}: ${store.kdsAveragePrepMinutes.toStringAsFixed(1)} min',
                style: TextStyle(color: p.textMuted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if ((_showCustomerCallScreen && store.customerCallScreenEnabled) ||
              (!store.kdsScreensEnabled && store.customerCallScreenEnabled))
            Expanded(child: _buildCustomerCallScreen(store, p))
          else ...[
          if (out.isNotEmpty)
            Container(
              key: const Key('kds_rupture_banner'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: p.danger.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(p.radius),
                border: Border.all(color: p.danger.withValues(alpha: 0.5)),
              ),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text('⚠ ${i18n.t('kds_rupture_banner')}',
                      style: TextStyle(
                          color: p.danger,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5)),
                  ...out.map(
                    (m) => ActionChip(
                      key: Key('kds_restock_${m.id}'),
                      label: Text('${m.label(store.lang)} ✓ ${i18n.t('kds_available')}'),
                      onPressed: () =>
                          store.toggleItemAvailability(m.id, available: true),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final cols = c.maxWidth >= 1100
                  ? 4
                  : (c.maxWidth >= 800 ? 3 : (c.maxWidth >= 520 ? 2 : 1));
              final ticketsGrid = tickets.isEmpty
                  ? Center(
                      child: Text(i18n.t('kds_empty'),
                          style: TextStyle(color: p.textMuted)),
                    )
                  : GridView.builder(
                      itemCount: tickets.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.82,
                      ),
                      itemBuilder: (context, idx) =>
                          _ticketCard(tickets[idx], p),
                    );
              if (c.maxWidth < 900) return ticketsGrid;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: ticketsGrid),
                  const SizedBox(width: 12),
                  SizedBox(width: 250, child: _stockPanel(store, p)),
                ],
              );
            }),
          ),
          ],
        ],
      ),
    );
  }

  Widget _buildCustomerCallScreen(PosStore store, PosPalette p) {
    final now = DateTime.now();
    final dismissed = store.dismissedCallScreenCodes;
    final activeKds = store.activeKdsTickets();
    final preparingCodes = <String, String>{};
    // Only show recent orders (< 3 hours) and not manually dismissed
    for (final t in activeKds) {
      if (dismissed.contains(t.orderCode)) continue;
      final ageMin = now.difference(t.sentAt).inMinutes.abs();
      if (ageMin <= 180) {
        preparingCodes[t.orderCode] = t.tableOrTargetLabel;
      }
    }
    for (final o in store.waitingOrders.where((o) => o.status != 'ready')) {
      if (dismissed.contains(o.ticketNumber)) continue;
      final ageMin = now.difference(o.createdAt).inMinutes.abs();
      if (ageMin > 180) continue;
      preparingCodes.putIfAbsent(
        o.ticketNumber,
        () => (o.customerName ?? '').trim().isNotEmpty
            ? o.customerName!.trim()
            : (o.tableCode != null
                ? 'Table ${o.tableCode}'
                : o.serviceMode.label(store.lang)),
      );
    }

    final readyCodes = <String, String>{};
    // 1. Include ALL KDS tickets marked READY (including paid Borne B-xxx & Comptoir orders!)
    for (final t in store.kdsTickets.where((t) => t.status == 'ready')) {
      if (dismissed.contains(t.orderCode)) continue;
      final readyAgeMin =
          now.difference(t.readyAt ?? t.sentAt).inMinutes.abs();
      if (readyAgeMin <= 60) {
        preparingCodes.remove(t.orderCode);
        readyCodes[t.orderCode] = t.tableOrTargetLabel;
      }
    }
    // 2. Include unpaid/waiting orders marked READY
    for (final o in store.waitingOrders.where((o) => o.status == 'ready')) {
      if (dismissed.contains(o.ticketNumber)) continue;
      preparingCodes.remove(o.ticketNumber);
      readyCodes[o.ticketNumber] = (o.customerName ?? '').trim().isNotEmpty
          ? o.customerName!.trim()
          : (o.tableCode != null
              ? 'Table ${o.tableCode}'
              : o.serviceMode.label(store.lang));
    }

    Widget buildColumn({
      required String title,
      required String subtitle,
      required Color accent,
      required Map<String, String> entries,
      required IconData icon,
      void Function(String code)? onTapCard,
      String? tapHint,
    }) {
      final darkAccent = Color.lerp(accent, Colors.black, 0.45)!;
      final lightSurface = Color.lerp(p.surface, Colors.white, 0.05)!;
      return Container(
        decoration: BoxDecoration(
          gradient: _mode3D
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [lightSurface, p.surface],
                )
              : null,
          color: _mode3D ? null : p.surface,
          borderRadius: BorderRadius.circular(18),
          border: _mode3D
              ? Border(
                  top: BorderSide(
                      color: Color.lerp(accent, Colors.white, 0.3)!, width: 2),
                  left: BorderSide(color: accent, width: 1.8),
                  right: BorderSide(color: accent, width: 1.8),
                  bottom: BorderSide(color: darkAccent, width: 6),
                )
              : Border.all(color: accent, width: 2),
          boxShadow: _mode3D
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.22),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(16)),
              ),
              child: Row(
                children: [
                  Icon(icon, color: accent, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: accent,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${entries.length}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Text(
                        'Aucune commande',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted,
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(14),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 2.0,
                      ),
                      itemCount: entries.length,
                      itemBuilder: (_, idx) {
                        final entry = entries.entries.elementAt(idx);
                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: onTapCard != null
                                ? () {
                                    onTapCard(entry.key);
                                    if (mounted) setState(() {});
                                  }
                                : null,
                            child: Container(
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                gradient: _mode3D
                                    ? LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          accent.withValues(alpha: 0.28),
                                          accent.withValues(alpha: 0.12),
                                        ],
                                      )
                                    : null,
                                color: _mode3D ? null : accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(14),
                                border: _mode3D
                                    ? Border(
                                        top: BorderSide(
                                          color: Colors.white.withValues(alpha: 0.35),
                                          width: 1.4,
                                        ),
                                        left: BorderSide(color: accent, width: 1.6),
                                        right: BorderSide(color: accent, width: 1.6),
                                        bottom: BorderSide(
                                          color: darkAccent,
                                          width: 5,
                                        ),
                                      )
                                    : Border.all(color: accent, width: 2.2),
                                boxShadow: _mode3D
                                    ? [
                                        BoxShadow(
                                          color: accent.withValues(alpha: 0.28),
                                          blurRadius: 14,
                                          offset: const Offset(0, 6),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    entry.key,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.w900,
                                      color: p.textPrimary,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    tapHint != null
                                        ? '${entry.value} · $tapHint'
                                        : entry.value,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: accent,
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
      );
    }

    return Column(
      children: [
        if (preparingCodes.isNotEmpty || readyCodes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: store.clearCustomerCallScreen,
                  icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                  label: Text(
                    store.lang == 'ar'
                        ? 'مسح الشاشة (إزالة الطلبات القديمة)'
                        : 'Vider l’écran d’attente',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: buildColumn(
                  title: store.lang == 'ar' ? '🍳 قيد التحضير' : '🍳 EN PRÉPARATION',
                  subtitle: store.lang == 'ar'
                      ? 'اضغط على أي رقم لتحويله إلى جاهز للاستلام'
                      : 'Cliquer sur un numéro pour le passer en PRÊTE À RETIRER ✅',
                  accent: p.warning,
                  entries: preparingCodes,
                  icon: Icons.soup_kitchen_rounded,
                  onTapCard: store.markKdsOrderReadyByCode,
                  tapHint: store.lang == 'ar' ? 'اضغط ← جاهز ✅' : 'Cliquer → Prête ✅',
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: buildColumn(
                  title: store.lang == 'ar' ? '✅ جاهزة للاستلام !' : '✅ PRÊTES À RETIRER !',
                  subtitle: store.lang == 'ar'
                      ? 'يرجى استلام طلبك من الكاونتر'
                      : 'Veuillez récupérer votre commande au comptoir',
                  accent: p.success,
                  entries: readyCodes,
                  icon: Icons.notifications_active_rounded,
                  onTapCard: store.markKdsOrderPickedUp,
                  tapHint: store.lang == 'ar' ? 'اضغط عند التسليم ✓' : 'Cliquer si retirée ✓',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _ticketCard(KdsTicket t, PosPalette p) {
    final store = widget.store;
    final i18n = store.i18n;
    final urgency = t.urgency();
    final color = _urgencyColor(urgency, p);
    final items = t.itemsForFilter(_filter);

    final darkLip = Color.lerp(color, Colors.black, 0.42)!;
    final lightHeader = Color.lerp(color, Colors.white, 0.18)!;

    return Container(
      key: Key('kds_ticket_${t.id}'),
      decoration: BoxDecoration(
        gradient: _mode3D
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(p.surface, Colors.white, 0.05)!,
                  p.surface,
                ],
              )
            : null,
        color: _mode3D ? null : p.surface,
        borderRadius: BorderRadius.circular(p.radius),
        border: _mode3D
            ? Border(
                top: BorderSide(color: color.withValues(alpha: 0.7), width: 1.4),
                left: BorderSide(color: p.border, width: 1.2),
                right: BorderSide(color: p.border, width: 1.2),
                bottom: BorderSide(color: darkLip, width: 5),
              )
            : Border.all(color: p.border),
        boxShadow: _mode3D
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.2),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 10,
                  offset: const Offset(0, 5),
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: _mode3D
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [lightHeader, color],
                    )
                  : null,
              color: _mode3D ? null : color,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    '${t.serviceMode.emoji} ${t.tableOrTargetLabel}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13),
                  ),
                ),
                Text(
                  t.formattedElapsed(),
                  key: Key('kds_timer_${t.id}'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 13),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${t.orderCode} · ${t.staffName}',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: p.textMuted)),
                if (t.isTraining)
                  Text('🎓',
                      style: TextStyle(fontSize: 11, color: p.warning)),
              ],
            ),
          ),
          Divider(height: 1, color: p.border),
          if (t.orderComment != null && t.orderComment!.trim().isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              color: p.warning.withValues(alpha: 0.18),
              child: Text(
                '💬 ${t.orderComment!.trim()}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w900,
                  color: p.warning,
                ),
              ),
            ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: items.map((i) {
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.border)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i.quantity}× ${i.label(store.lang)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: i.ready ? p.textMuted : p.textPrimary,
                          decoration:
                              i.ready ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      for (final m in i.selectedModifiers)
                        Text('+ ${m.label(store.lang)}',
                            style: TextStyle(fontSize: 11, color: p.accent)),
                      if (i.kitchenNote != null && i.kitchenNote!.isNotEmpty)
                        Text('📝 ${i.kitchenNote}',
                            style: TextStyle(fontSize: 11, color: p.warning)),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: _mode3D
                ? InkWell(
                    key: Key('kds_ready_${t.id}'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => store.markKdsTicketReady(
                      t.id,
                      station: _filter == KdsStationFilter.all
                          ? null
                          : _filter.name.toUpperCase(),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color.lerp(p.primary, Colors.white, 0.18)!,
                            p.primary,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(10),
                        border: Border(
                          top: BorderSide(
                            color: Colors.white.withValues(alpha: 0.35),
                            width: 1,
                          ),
                          bottom: BorderSide(
                            color: Color.lerp(p.primary, Colors.black, 0.42)!,
                            width: 3.8,
                          ),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: p.primary.withValues(alpha: 0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Text(
                        i18n.t('kds_dish_ready'),
                        style: TextStyle(
                          color: p.onPrimary,
                          fontWeight: FontWeight.w900,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  )
                : ElevatedButton(
                    key: Key('kds_ready_${t.id}'),
                    onPressed: () => store.markKdsTicketReady(
                      t.id,
                      station: _filter == KdsStationFilter.all
                          ? null
                          : _filter.name.toUpperCase(),
                    ),
                    child: Text(i18n.t('kds_dish_ready')),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _stockPanel(PosStore store, PosPalette p) {
    final i18n = store.i18n;
    final q = _ruptureQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? store.menuItems
        : store.menuItems.where((m) {
            return m.nameFr.toLowerCase().contains(q) ||
                m.nameAr.toLowerCase().contains(q) ||
                m.nameEn.toLowerCase().contains(q) ||
                m.label(store.lang).toLowerCase().contains(q);
          }).toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(p.radius),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  i18n.t('kds_rupture_86'),
                  style: TextStyle(
                      fontWeight: FontWeight.w900, color: p.textPrimary),
                ),
              ),
              Text(
                '${filtered.length}/${store.menuItems.length}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _ruptureSearchCtrl,
            onChanged: (v) => setState(() => _ruptureQuery = v),
            style: TextStyle(fontSize: 12.5, color: p.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              hintText: store.lang == 'ar'
                  ? 'بحث عن طبق...'
                  : 'Rechercher un plat...',
              prefixIcon:
                  Icon(Icons.search_rounded, size: 17, color: p.textMuted),
              prefixIconConstraints:
                  const BoxConstraints(minWidth: 32, minHeight: 32),
              suffixIcon: _ruptureQuery.isNotEmpty
                  ? InkWell(
                      onTap: () {
                        _ruptureSearchCtrl.clear();
                        setState(() => _ruptureQuery = '');
                      },
                      child: Icon(Icons.close_rounded,
                          size: 16, color: p.textMuted),
                    )
                  : null,
              filled: true,
              fillColor: p.surfaceAlt,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: p.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: p.border),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      store.lang == 'ar' ? 'لا توجد نتائج' : 'Aucun plat trouvé',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  )
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, idx) {
                      final m = filtered[idx];
                      return SwitchListTile(
                        key: Key('kds_86_${m.id}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(m.label(store.lang),
                            style: const TextStyle(fontSize: 12.5),
                            overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          m.available ? i18n.t('kds_available') : 'ÉPUISÉ',
                          style: TextStyle(
                              fontSize: 10.5,
                              color: m.available ? p.success : p.danger,
                              fontWeight: FontWeight.w800),
                        ),
                        value: m.available,
                        onChanged: (v) =>
                            store.toggleItemAvailability(m.id, available: v),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
