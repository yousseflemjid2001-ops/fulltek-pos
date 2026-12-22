import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/paybridge_service.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// Bannière temps réel de confirmation automatique PayBridge (Push + SMS)
/// à afficher dans l'écran d'encaissement Wallet (Resto & Market).
class PayBridgeLiveBanner extends StatefulWidget {
  final PosStore store;
  final String walletCode;
  final double expectedAmountMru;
  final void Function(PayBridgeEvent event) onConfirmMatch;

  const PayBridgeLiveBanner({
    super.key,
    required this.store,
    required this.walletCode,
    required this.expectedAmountMru,
    required this.onConfirmMatch,
  });

  @override
  State<PayBridgeLiveBanner> createState() => _PayBridgeLiveBannerState();
}

class _PayBridgeLiveBannerState extends State<PayBridgeLiveBanner> {
  Timer? _pollTimer;
  PayBridgeEvent? _matched;
  List<PayBridgeEvent> _recentUnclaimed = const [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _poll();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 1000), (_) => _poll());
  }

  @override
  void didUpdateWidget(covariant PayBridgeLiveBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.walletCode != widget.walletCode ||
        (oldWidget.expectedAmountMru - widget.expectedAmountMru).abs() > 0.01) {
      _matched = null;
      _poll();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (!mounted || !PayBridgeService.canCall(widget.store)) return;
    if (_loading) return;
    _loading = true;
    final res = await PayBridgeService.fetchLive(
      widget.store,
      wallet: widget.walletCode,
      amountMru: widget.expectedAmountMru,
      sinceSec: 300,
    );
    _loading = false;
    if (!mounted) return;
    setState(() {
      _matched = res.exactMatch;
      _recentUnclaimed =
          res.events.where((e) => e.status == 'UNCLAIMED').take(3).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!PayBridgeService.canCall(widget.store)) return const SizedBox.shrink();
    final p = FullTekThemes.paletteOf(context);
    final m = _matched;

    if (m != null) {
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF059669), Color(0xFF047857)],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF6EE7B7), width: 1.8),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF10B981).withValues(alpha: 0.35),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            const Icon(Icons.verified_rounded, color: Colors.white, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '✅ PAIEMENT ${m.wallet} REÇU (${m.source}) — ${m.amountMru.toStringAsFixed(0)} MRU',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 12.5,
                    ),
                  ),
                  Text(
                    [
                      if (m.senderName.isNotEmpty) m.senderName,
                      if (m.senderPhone.isNotEmpty) m.senderPhone,
                      if (m.txRef.isNotEmpty) 'Réf: ${m.txRef}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFD1FAE5),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF047857),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onPressed: () => widget.onConfirmMatch(m),
              icon: const Icon(Icons.check_circle_rounded, size: 17),
              label: const Text(
                'Valider',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: p.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.primary.withValues(alpha: 0.32)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: p.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '📡 PayBridge en écoute (${widget.walletCode} · ${widget.expectedAmountMru.toStringAsFixed(0)} MRU — Push & SMS)...',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: _poll,
                child: const Text('Actualiser', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
          if (_recentUnclaimed.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: _recentUnclaimed.map((ev) {
                return ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    '📲 ${ev.wallet} ${ev.amountMru.toStringAsFixed(0)} MRU (${ev.senderPhone.isNotEmpty ? ev.senderPhone : ev.senderName})',
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                  ),
                  onPressed: () => widget.onConfirmMatch(ev),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

/// Panneau complet de paramétrage Full·Tek PayBridge (Push + SMS par Portefeuille)
/// dans Paramétrage → Imprimantes, Écran Client & Wallets.
class PayBridgeSettingsCard extends StatefulWidget {
  final PosStore store;
  const PayBridgeSettingsCard({super.key, required this.store});

  @override
  State<PayBridgeSettingsCard> createState() => _PayBridgeSettingsCardState();
}

class _PayBridgeSettingsCardState extends State<PayBridgeSettingsCard> {
  PayBridgeConfig? _cfg;
  List<PayBridgeEvent> _events = const [];
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final cfg = await PayBridgeService.fetchConfig(widget.store);
    final live = await PayBridgeService.fetchLive(widget.store, sinceSec: 3600);
    if (!mounted) return;
    setState(() {
      _cfg = cfg;
      _events = live.events;
      _loading = false;
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _updateConfig({
    bool? enabled,
    bool? autoValidate,
    bool regenerateKey = false,
    Map<String, PayBridgeWalletRule>? wallets,
  }) async {
    setState(() => _saving = true);
    final next = await PayBridgeService.saveConfig(
      widget.store,
      enabled: enabled,
      autoValidate: autoValidate,
      regenerateKey: regenerateKey,
      wallets: wallets,
    );
    if (!mounted) return;
    setState(() {
      if (next != null) _cfg = next;
      _saving = false;
    });
    if (next != null) _toast('✅ Configuration PayBridge enregistrée !');
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    if (!PayBridgeService.canCall(widget.store)) {
      return const SizedBox.shrink();
    }

    final cfg = _cfg;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.primary.withValues(alpha: 0.45), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.phonelink_ring_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '📲 Full·Tek PayBridge — Confirmation Automatique (Push + SMS)',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      'Hybride : Notifications Push (Numéro direct Bankily/Bimbank) + SMS instantanés (Code Commerçant).',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Actualiser',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh_rounded, size: 19),
              ),
            ],
          ),
          const Divider(height: 18),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (cfg == null)
            Text(
              'Connectez-vous au Cloud Full·Tek pour activer PayBridge.',
              style: TextStyle(color: p.textMuted, fontSize: 12.5),
            )
          else ...[
            // Clé d'appairage & URL Webhook
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Clé secrète App Android (PayBridge)',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: p.textMuted),
                      ),
                      SelectableText(
                        cfg.bridgeKey,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: p.primary,
                        ),
                      ),
                    ],
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: cfg.bridgeKey));
                      _toast('📋 Clé PayBridge copiée !');
                    },
                    icon: const Icon(Icons.copy_rounded, size: 15),
                    label: const Text('Copier Clé'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final url = '${widget.store.apiBaseUrl}/api/paybridge/ingest';
                      Clipboard.setData(ClipboardData(text: url));
                      _toast('📋 URL Webhook copiée !');
                    },
                    icon: const Icon(Icons.link_rounded, size: 15),
                    label: const Text('Copier URL API'),
                  ),
                  Switch(
                    value: cfg.enabled,
                    onChanged: _saving ? null : (v) => _updateConfig(enabled: v),
                  ),
                  Text(
                    cfg.enabled ? 'Actif' : 'Désactivé',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                      color: cfg.enabled ? p.success : p.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Paramétrage par Portefeuille (Numéro direct = Push · Code Commerçant = SMS)',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 12.5,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            ...cfg.wallets.entries.map((entry) {
              final code = entry.key;
              final rule = entry.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: p.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(
                        code,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'PHONE',
                          label: Text('📱 Numéro', style: TextStyle(fontSize: 11)),
                        ),
                        ButtonSegment(
                          value: 'MERCHANT_CODE',
                          label: Text('🏪 Code Marchand', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                      selected: {rule.accountType},
                      onSelectionChanged: (sel) {
                        final nextType = sel.first;
                        final nextChannel =
                            nextType == 'MERCHANT_CODE' ? 'SMS' : 'PUSH';
                        final updated = Map<String, PayBridgeWalletRule>.from(
                            cfg.wallets);
                        updated[code] = rule.copyWith(
                          accountType: nextType,
                          channel: nextChannel,
                        );
                        _updateConfig(wallets: updated);
                      },
                    ),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                            value: 'PUSH',
                            label: Text('🔔 Push', style: TextStyle(fontSize: 11))),
                        ButtonSegment(
                            value: 'SMS',
                            label: Text('💬 SMS', style: TextStyle(fontSize: 11))),
                        ButtonSegment(
                            value: 'BOTH',
                            label: Text('Push+SMS', style: TextStyle(fontSize: 11))),
                      ],
                      selected: {rule.channel},
                      onSelectionChanged: (sel) {
                        final updated = Map<String, PayBridgeWalletRule>.from(
                            cfg.wallets);
                        updated[code] = rule.copyWith(channel: sel.first);
                        _updateConfig(wallets: updated);
                      },
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final ev = await PayBridgeService.simulate(
                      widget.store,
                      wallet: 'BANKILY',
                      amountMru: 10,
                      lang: 'fr',
                      source: 'PUSH',
                    );
                    if (ev != null) {
                      _toast('✅ Test Bankily FR (10 MRU) reçu !');
                      _load();
                    }
                  },
                  icon: const Icon(Icons.bolt_rounded, size: 16),
                  label: const Text('🧪 Simuler Bankily FR (10 MRU)'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final ev = await PayBridgeService.simulate(
                      widget.store,
                      wallet: 'BIMBANK',
                      amountMru: 10,
                      lang: 'ar',
                      source: 'PUSH',
                    );
                    if (ev != null) {
                      _toast('✅ Test Bimbank AR (10 MRU) reçu !');
                      _load();
                    }
                  },
                  icon: const Icon(Icons.bolt_rounded, size: 16),
                  label: const Text('🧪 Simuler Bimbank AR (10 MRU)'),
                ),
              ],
            ),
            if (_events.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Derniers paiements reçus via PayBridge (${_events.length})',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              ..._events.take(5).map((ev) => Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: ev.status == 'CLAIMED'
                          ? p.surfaceAlt
                          : const Color(0xFF10B981).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: ev.status == 'CLAIMED'
                            ? p.border
                            : const Color(0xFF10B981).withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          ev.status == 'CLAIMED' ? '🔒' : '✅',
                          style: const TextStyle(fontSize: 13),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${ev.wallet} (${ev.source}) · ${ev.amountMru.toStringAsFixed(0)} MRU · ${ev.senderName.isNotEmpty ? ev.senderName : ev.senderPhone}${ev.txRef.isNotEmpty ? ' · #${ev.txRef}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          ev.status == 'CLAIMED'
                              ? 'Validé (${ev.claimedTicket})'
                              : 'Disponible',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: ev.status == 'CLAIMED'
                                ? p.textMuted
                                : const Color(0xFF059669),
                          ),
                        ),
                      ],
                    ),
                  )),
            ],
          ],
        ],
      ),
    );
  }
}

/// Notification flottante en direct directement sur l'écran principal de la Caisse :
/// Dès qu'un client envoie un virement Bankily / Bimbank / Sedad / Masrivi (même avant
/// d'arriver devant le comptoir), le bandeau vert apparaît tout seul en haut de l'écran.
/// Cliquer sur le bouton rapide (ou sur « Encaisser ») verrouille le virement et imprime le ticket !
class PayBridgeFloatingDock extends StatefulWidget {
  final PosStore store;
  final double currentCartTotalMru;
  final void Function(PayBridgeEvent event) onQuickPayEvent;

  const PayBridgeFloatingDock({
    super.key,
    required this.store,
    required this.currentCartTotalMru,
    required this.onQuickPayEvent,
  });

  @override
  State<PayBridgeFloatingDock> createState() => _PayBridgeFloatingDockState();
}

class _PayBridgeFloatingDockState extends State<PayBridgeFloatingDock> {
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    PayBridgeLiveBus.addListener(_onBusChanged);
    _poll();
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    PayBridgeLiveBus.removeListener(_onBusChanged);
    super.dispose();
  }

  void _onBusChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _poll() async {
    if (!mounted || _busy || !PayBridgeService.canCall(widget.store)) return;
    _busy = true;
    final res = await PayBridgeService.fetchLive(
      widget.store,
      sinceSec: 180,
    );
    _busy = false;
    if (!mounted) return;
    PayBridgeLiveBus.updateEvents(res.events);
  }

  @override
  Widget build(BuildContext context) {
    final list = PayBridgeLiveBus.unclaimed.take(2).toList();
    if (list.isEmpty) return const SizedBox.shrink();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 430),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: list.map((ev) {
          final isExact = widget.currentCartTotalMru > 0 &&
              (ev.amountMru - widget.currentCartTotalMru).abs() <= 0.51;
          return Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: isExact
                    ? const [Color(0xFF10B981), Color(0xFF047857)]
                    : const [Color(0xFF0F766E), Color(0xFF115E59)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.4),
                  width: 1.2,
                ),
                left: const BorderSide(color: Color(0xFF6EE7B7), width: 1.4),
                right: const BorderSide(color: Color(0xFF6EE7B7), width: 1.4),
                bottom: const BorderSide(color: Color(0xFF022C22), width: 4.5),
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF10B981).withValues(alpha: 0.42),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.notifications_active_rounded,
                    color: Colors.white, size: 22),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '✅ ${ev.wallet} · ${ev.amountMru.toStringAsFixed(0)} MRU${isExact ? ' (EXACT !)' : ''}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        [
                          if (ev.senderName.isNotEmpty) ev.senderName,
                          if (ev.senderPhone.isNotEmpty) ev.senderPhone,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFD1FAE5),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.currentCartTotalMru > 0) ...[
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF047857),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: const Size(0, 30),
                    ),
                    onPressed: () => widget.onQuickPayEvent(ev),
                    child: Text(
                      '⚡ Encaisser ${ev.wallet}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: () => PayBridgeLiveBus.dismissLocal(ev.id),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded,
                        color: Color(0xFFD1FAE5), size: 17),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}
