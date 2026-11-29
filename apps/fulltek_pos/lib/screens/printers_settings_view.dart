import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class PrintersSettingsView extends StatefulWidget {
  final PosStore store;

  const PrintersSettingsView({super.key, required this.store});

  @override
  State<PrintersSettingsView> createState() => _PrintersSettingsViewState();
}

class _PrintersSettingsViewState extends State<PrintersSettingsView> {
  bool _checking = false;
  String? _testingStation;
  final Map<String, TextEditingController> _targetCtrls = {};
  final Map<String, TextEditingController> _portCtrls = {};

  static const _stationOrder = ['CAISSE', 'KITCHEN', 'GRILL', 'BAR', 'KIOSK'];

  @override
  void initState() {
    super.initState();
    for (final k in _stationOrder) {
      final cfg = widget.store.stationPrinters[k] ?? const <String, dynamic>{};
      _targetCtrls[k] = TextEditingController(text: '${cfg['target'] ?? ''}');
      _portCtrls[k] = TextEditingController(
          text: '${cfg['port'] ?? (cfg['type'] == 'network' ? 9100 : 9600)}');
    }
    Future.microtask(_refreshBridge);
  }

  @override
  void dispose() {
    for (final c in _targetCtrls.values) {
      c.dispose();
    }
    for (final c in _portCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _refreshBridge() async {
    if (!mounted) return;
    setState(() => _checking = true);
    await widget.store.checkPrintBridgeStatus();
    if (mounted) setState(() => _checking = false);
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  IconData _stationIcon(String key) {
    switch (key) {
      case 'CAISSE':
        return Icons.point_of_sale_rounded;
      case 'KITCHEN':
        return Icons.soup_kitchen_rounded;
      case 'GRILL':
        return Icons.local_fire_department_rounded;
      case 'BAR':
        return Icons.local_cafe_rounded;
      case 'KIOSK':
        return Icons.tablet_mac_rounded;
      default:
        return Icons.print_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final p = FullTekThemes.paletteOf(context);
        final installerUrl = '${store.apiBaseUrl}/public/print-bridge/install.bat';

        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top status & 1-click installer banner
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: store.printBridgeConnected
                        ? p.success.withValues(alpha: 0.6)
                        : p.warning.withValues(alpha: 0.6),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              store.printBridgeConnected
                                  ? Icons.check_circle_rounded
                                  : Icons.print_disabled_rounded,
                              color: store.printBridgeConnected
                                  ? p.success
                                  : p.warning,
                              size: 24,
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  store.printBridgeConnected
                                      ? 'Full·Tek Print Bridge Connecté (v${store.printBridgeVersion ?? '1.0'})'
                                      : 'Full·Tek Print Bridge non détecté sur ce PC',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14,
                                    color: p.textPrimary,
                                  ),
                                ),
                                Text(
                                  store.printBridgeConnected
                                      ? 'Impression directe sans aperçu prête · ${store.discoveredUsbPrinters.length} USB, ${store.discoveredSerialPorts.length} Série, ${store.discoveredBluetoothPrinters.length} Bluetooth détectée(s)'
                                      : 'Téléchargez et lancez l’installeur 1-clic sur le PC Caisse Windows pour imprimer sans aperçu.',
                                  style: TextStyle(
                                      fontSize: 12, color: p.textMuted),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _checking ? null : _refreshBridge,
                              icon: _checking
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.refresh_rounded, size: 17),
                              label: const Text('Détecter'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final err = await store.openCashDrawerNow();
                                if (err != null) {
                                  _toast(err, isError: true);
                                } else {
                                  _toast('💵 Impulsion envoyée au tiroir-caisse !');
                                }
                              },
                              icon: const Icon(Icons.point_of_sale_outlined,
                                  size: 17),
                              label: const Text('Tester Tiroir'),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: p.primary,
                                foregroundColor: p.onPrimary,
                              ),
                              onPressed: () {
                                openExternalUrl(installerUrl);
                                _toast(
                                    'Téléchargement de FullTek-Print-Bridge-Install.bat lancé. Double-cliquez dessus puis cliquez sur Détecter.');
                              },
                              icon: const Icon(Icons.download_rounded, size: 17),
                              label: const Text('Installer Print Bridge (Windows)'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Impression Directe Sans Aperçu (Règlement & Envoi Cuisine)',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: p.textPrimary),
                      ),
                      subtitle: Text(
                        'Le ticket sort instantanément sur chaque imprimante configurée sans ouvrir de fenêtre d’aperçu.',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                      value: store.silentDirectPrintEnabled,
                      onChanged: (v) =>
                          store.setPrintBridgeSettings(silentDirect: v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 5 Station Printer Cards
              Expanded(
                child: ListView.separated(
                  itemCount: _stationOrder.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final key = _stationOrder[idx];
                    final cfg = store.stationPrinters[key] ??
                        const <String, dynamic>{};
                    final enabled = cfg['enabled'] == true;
                    final type = '${cfg['type'] ?? 'usb'}';
                    final autoCut = cfg['autoCut'] != false;
                    final openDrawer = cfg['openDrawer'] == true;
                    final buzzer = cfg['buzzer'] == true;
                    final copies = (cfg['copies'] as num?)?.toInt() ?? 1;
                    final targetCtrl = _targetCtrls[key]!;
                    final portCtrl = _portCtrls[key]!;
                    final isTesting = _testingStation == key;

                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: enabled
                              ? p.primary.withValues(alpha: 0.55)
                              : p.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: enabled
                                    ? p.primary.withValues(alpha: 0.16)
                                    : p.surfaceAlt,
                                child: Icon(_stationIcon(key),
                                    color: enabled ? p.primary : p.textMuted,
                                    size: 20),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${cfg['label'] ?? key}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      enabled
                                          ? 'Active · Mode: ${_typeFriendlyLabel(type)}'
                                          : 'Désactivée (utilisera l’aperçu classique)',
                                      style: TextStyle(
                                          fontSize: 11.5, color: p.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: (!enabled || isTesting)
                                    ? null
                                    : () async {
                                        setState(() => _testingStation = key);
                                        final err =
                                            await store.testStationPrinter(key);
                                        if (mounted) {
                                          setState(() => _testingStation = null);
                                        }
                                        if (err != null) {
                                          _toast(err, isError: true);
                                        } else {
                                          _toast(
                                              '🖨️ Ticket test imprimé sur ${cfg['label']} !');
                                        }
                                      },
                                icon: isTesting
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const Icon(Icons.print_rounded, size: 16),
                                label: const Text('Tester'),
                              ),
                              const SizedBox(width: 8),
                              Switch(
                                value: enabled,
                                onChanged: (v) => store.updateStationPrinter(
                                    key, {'enabled': v}),
                              ),
                            ],
                          ),
                          if (enabled) ...[
                            const SizedBox(height: 12),
                            // 4 Simple Client-Friendly Connection Mode Chips
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _modeChip(key, 'usb', '🔌 USB (Caisse)', type),
                                _modeChip(key, 'network',
                                    '🌐 Réseau RJ45 / Wi-Fi', type),
                                _modeChip(
                                    key, 'serial', '🔗 Câble Série (DB9)', type),
                                _modeChip(
                                    key, 'bluetooth', '📶 Bluetooth', type),
                              ],
                            ),
                            const SizedBox(height: 12),
                            // Connection target selector based on mode
                            if (type == 'usb')
                              _buildUsbTargetRow(
                                  store, key, targetCtrl, p)
                            else if (type == 'network')
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: TextField(
                                      controller: targetCtrl,
                                      decoration: const InputDecoration(
                                        labelText:
                                            'Adresse IP de l’imprimante (ex: 192.168.1.201)',
                                        isDense: true,
                                      ),
                                      onChanged: (v) =>
                                          store.updateStationPrinter(
                                              key, {'target': v.trim()}),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: portCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Port (9100)',
                                        isDense: true,
                                      ),
                                      onChanged: (v) =>
                                          store.updateStationPrinter(key, {
                                        'port': int.tryParse(v.trim()) ?? 9100
                                      }),
                                    ),
                                  ),
                                ],
                              )
                            else if (type == 'serial')
                              _buildSerialTargetRow(
                                  store, key, targetCtrl, portCtrl)
                            else
                              _buildBluetoothTargetRow(
                                  store, key, targetCtrl, p),
                            const SizedBox(height: 10),
                            // Options row
                            Wrap(
                              spacing: 12,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                FilterChip(
                                  selected: autoCut,
                                  label: const Text('✂️ Coupe papier auto'),
                                  onSelected: (v) => store.updateStationPrinter(
                                      key, {'autoCut': v}),
                                ),
                                if (key == 'CAISSE')
                                  FilterChip(
                                    selected: openDrawer,
                                    label: const Text(
                                        '💵 Ouvrir tiroir-caisse (RJ11)'),
                                    onSelected: (v) =>
                                        store.updateStationPrinter(
                                            key, {'openDrawer': v}),
                                  ),
                                if (key == 'KITCHEN' ||
                                    key == 'GRILL' ||
                                    key == 'BAR')
                                  FilterChip(
                                    selected: buzzer,
                                    label: const Text('🔔 Bip sonore cuisine'),
                                    onSelected: (v) =>
                                        store.updateStationPrinter(
                                            key, {'buzzer': v}),
                                  ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('Copies : ',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: p.textMuted)),
                                    ChoiceChip(
                                      selected: copies == 1,
                                      label: const Text('1'),
                                      onSelected: (_) =>
                                          store.updateStationPrinter(
                                              key, {'copies': 1}),
                                    ),
                                    const SizedBox(width: 4),
                                    ChoiceChip(
                                      selected: copies == 2,
                                      label: const Text('2'),
                                      onSelected: (_) =>
                                          store.updateStationPrinter(
                                              key, {'copies': 2}),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _typeFriendlyLabel(String type) {
    switch (type) {
      case 'network':
        return 'Réseau RJ45 / Wi-Fi';
      case 'serial':
        return 'Câble Série (DB9)';
      case 'bluetooth':
        return 'Bluetooth';
      default:
        return 'USB';
    }
  }

  Widget _modeChip(
      String stationKey, String modeValue, String label, String currentType) {
    return ChoiceChip(
      selected: currentType == modeValue,
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      onSelected: (_) {
        final defaultPort = modeValue == 'network' ? 9100 : 9600;
        _portCtrls[stationKey]?.text = '$defaultPort';
        widget.store.updateStationPrinter(stationKey, {
          'type': modeValue,
          'port': defaultPort,
        });
      },
    );
  }

  Widget _buildUsbTargetRow(PosStore store, String key,
      TextEditingController targetCtrl, PosPalette p) {
    final usbList = store.discoveredUsbPrinters;
    final currentVal = targetCtrl.text.trim();
    final hasMatch = usbList.any((u) => '${u['name']}' == currentVal);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (usbList.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            initialValue: hasMatch ? currentVal : null,
            decoration: const InputDecoration(
              labelText: 'Choisir l’imprimante USB détectée sur Windows',
              isDense: true,
            ),
            items: usbList
                .map((u) => DropdownMenuItem<String>(
                      value: '${u['name']}',
                      child: Text('${u['name']} (${u['port'] ?? 'USB'})'),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                targetCtrl.text = v;
                store.updateStationPrinter(key, {'target': v});
              }
            },
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          controller: targetCtrl,
          decoration: const InputDecoration(
            labelText: 'Nom exact de l’imprimante Windows (ex: XP-80C)',
            isDense: true,
          ),
          onChanged: (v) =>
              store.updateStationPrinter(key, {'target': v.trim()}),
        ),
      ],
    );
  }

  Widget _buildSerialTargetRow(PosStore store, String key,
      TextEditingController targetCtrl, TextEditingController portCtrl) {
    final ports = <String>{
      'COM1', 'COM2', 'COM3', 'COM4', 'COM5', 'COM6', 'COM7', 'COM8',
      ...store.discoveredSerialPorts.map((s) => '${s['port'] ?? ''}').where((s) => s.isNotEmpty),
    }.toList();
    final cur = targetCtrl.text.trim().toUpperCase();
    final selectedPort = ports.contains(cur) ? cur : ports.first;
    final curBaud = int.tryParse(portCtrl.text.trim()) ?? 9600;
    const bauds = [9600, 19200, 38400, 115200];
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: DropdownButtonFormField<String>(
            initialValue: selectedPort,
            decoration: const InputDecoration(
              labelText: 'Port Série DB9',
              isDense: true,
            ),
            items: ports
                .map((c) => DropdownMenuItem<String>(value: c, child: Text(c)))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                targetCtrl.text = v;
                store.updateStationPrinter(key, {'target': v});
              }
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: DropdownButtonFormField<int>(
            initialValue: bauds.contains(curBaud) ? curBaud : 9600,
            decoration: const InputDecoration(
              labelText: 'Vitesse',
              isDense: true,
            ),
            items: bauds
                .map((b) => DropdownMenuItem<int>(value: b, child: Text('$b')))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                portCtrl.text = '$v';
                store.updateStationPrinter(key, {'port': v});
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBluetoothTargetRow(PosStore store, String key,
      TextEditingController targetCtrl, PosPalette p) {
    final btList = store.discoveredBluetoothPrinters;
    final cur = targetCtrl.text.trim();
    final hasMatch = btList.any((b) => '${b['port']}' == cur);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (btList.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            initialValue: hasMatch ? cur : null,
            decoration: const InputDecoration(
              labelText: 'Choisir votre imprimante Bluetooth appairée',
              isDense: true,
            ),
            items: btList
                .map((b) => DropdownMenuItem<String>(
                      value: '${b['port']}',
                      child: Text('${b['name']}'),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                targetCtrl.text = v;
                store.updateStationPrinter(key, {'target': v, 'port': 9600});
              }
            },
          ),
        ] else
          Text(
            'Appairez d’abord l’imprimante dans les paramètres Bluetooth de Windows puis cliquez sur « Détecter ».',
            style: TextStyle(fontSize: 12, color: p.textMuted),
          ),
      ],
    );
  }
}
