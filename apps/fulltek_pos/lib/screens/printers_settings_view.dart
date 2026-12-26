import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/export_helper.dart';
import '../services/web_file_picker.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/paybridge_panel.dart';

class PrintersSettingsView extends StatefulWidget {
  final PosStore store;

  const PrintersSettingsView({super.key, required this.store});

  @override
  State<PrintersSettingsView> createState() => _PrintersSettingsViewState();
}

class _PrintersSettingsViewState extends State<PrintersSettingsView> {
  bool _checking = false;
  bool _checkingLan = false;
  int _sectionTab = 0; // 0 = Imprimantes & Matériel, 1 = Poste Caisse & Écran
  String? _testingStation;
  final Map<String, TextEditingController> _targetCtrls = {};
  final Map<String, TextEditingController> _portCtrls = {};
  late final TextEditingController _lanUrlCtrl;
  final ScrollController _tab0Scroll = ScrollController();
  final ScrollController _tab1Scroll = ScrollController();

  TextEditingController _targetCtrlFor(String k) {
    return _targetCtrls.putIfAbsent(k, () {
      final cfg = widget.store.stationPrinters[k] ?? const <String, dynamic>{};
      return TextEditingController(text: '${cfg['target'] ?? ''}');
    });
  }

  TextEditingController _portCtrlFor(String k) {
    return _portCtrls.putIfAbsent(k, () {
      final cfg = widget.store.stationPrinters[k] ?? const <String, dynamic>{};
      return TextEditingController(
        text: '${cfg['port'] ?? (cfg['type'] == 'network' ? 9100 : 9600)}',
      );
    });
  }

  Future<void> _openAddPrepPrinterDialog() async {
    final nameCtrl = TextEditingController();
    final ipCtrl = TextEditingController();
    const suggestions = [
      'Pizza',
      'Fast-Food',
      'Pâtisserie',
      'Jus & Café',
      'Chawarma',
      'Brochettes',
      'Sushi',
      'Chaud',
      'Froid',
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajouter une Imprimante de Préparation'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Créez autant d’imprimantes que nécessaire (Pizza, Fast-Food, Bar, Pâtisserie…). Vous pourrez ensuite choisir cette imprimante sur chaque article.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: suggestions
                    .map((s) => ActionChip(
                          label: Text(s, style: const TextStyle(fontSize: 11.5)),
                          onPressed: () => nameCtrl.text = s,
                        ))
                    .toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nom du poste / imprimante (ex: Pizza)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ipCtrl,
                decoration: const InputDecoration(
                  labelText: 'Adresse IP réseau (optionnel, ex: 192.168.1.205)',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annuler'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) {
                _toast('Saisissez un nom pour cette imprimante.', isError: true);
                return;
              }
              final newKey = widget.store.addCustomPrepPrinter(
                name: nameCtrl.text.trim(),
                type: 'network',
                target: ipCtrl.text.trim(),
                port: 9100,
              );
              _targetCtrlFor(newKey).text = ipCtrl.text.trim();
              _portCtrlFor(newKey).text = '9100';
              Navigator.of(ctx).pop();
              _toast(
                  'Imprimante « ${nameCtrl.text.trim()} » ajoutée ! Elle est maintenant disponible dans la fiche de chaque article.');
            },
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Ajouter'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    ipCtrl.dispose();
  }

  @override
  void initState() {
    super.initState();
    _lanUrlCtrl = TextEditingController(text: widget.store.lanRelayUrl);
    for (final k in widget.store.stationPrinters.keys) {
      _targetCtrlFor(k);
      _portCtrlFor(k);
    }
    Future.microtask(_refreshBridge);
  }

  @override
  void dispose() {
    _lanUrlCtrl.dispose();
    _tab0Scroll.dispose();
    _tab1Scroll.dispose();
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

  void _downloadAutoStartBat() {
    final restoName = widget.store.tenantName.trim().isEmpty
        ? 'FullTek Resto'
        : widget.store.tenantName.trim();
    final safeTitle = restoName.replaceAll(RegExp(r'[^a-zA-Z0-9 _\-]'), '');
    final bat = [
      '@echo off',
      'chcp 65001 >nul',
      'title Full-Tek Resto - Installation Demarrage Automatique Caisse',
      'echo ============================================================',
      'echo   FULL-TEK RESTO - DEMARRAGE AUTO CAISSE PLEIN ECRAN',
      'echo   Restaurant : $safeTitle',
      'echo ============================================================',
      'echo.',
      'set "APP_URL=https://app.full-tek.com/"',
      'set "PROFILE_DIR=%LOCALAPPDATA%\\FullTek-POS-Kiosk"',
      'set "BROWSER="',
      'if exist "%ProgramFiles%\\Google\\Chrome\\Application\\chrome.exe" set "BROWSER=%ProgramFiles%\\Google\\Chrome\\Application\\chrome.exe"',
      'if "%BROWSER%"=="" if exist "%ProgramFiles(x86)%\\Google\\Chrome\\Application\\chrome.exe" set "BROWSER=%ProgramFiles(x86)%\\Google\\Chrome\\Application\\chrome.exe"',
      'if "%BROWSER%"=="" if exist "%ProgramFiles(x86)%\\Microsoft\\Edge\\Application\\msedge.exe" set "BROWSER=%ProgramFiles(x86)%\\Microsoft\\Edge\\Application\\msedge.exe"',
      'if "%BROWSER%"=="" if exist "%ProgramFiles%\\Microsoft\\Edge\\Application\\msedge.exe" set "BROWSER=%ProgramFiles%\\Microsoft\\Edge\\Application\\msedge.exe"',
      'if "%BROWSER%"=="" (',
      '  echo [ERREUR] Ni Google Chrome ni Microsoft Edge n a ete trouve.',
      '  pause',
      '  exit /b 1',
      ')',
      'if not exist "%PROFILE_DIR%" mkdir "%PROFILE_DIR%"',
      '',
      'echo [1/3] Creation du lanceur silencieux FullTek-Caisse...',
      'set "LAUNCHER=%PROFILE_DIR%\\Lancer-FullTek-Caisse.vbs"',
      '(',
      '  echo Set sh = CreateObject^("WScript.Shell"^)',
      '  echo bridgeVbs = sh.ExpandEnvironmentStrings^("%%LOCALAPPDATA%%\\FullTekPrintBridge\\start-bridge.vbs"^)',
      '  echo Set fso = CreateObject^("Scripting.FileSystemObject"^)',
      '  echo If fso.FileExists^(bridgeVbs^) Then sh.Run "wscript.exe """ ^& bridgeVbs ^& """", 0, False',
      '  echo WScript.Sleep 1200',
      '  echo sh.Run """%BROWSER%"" --user-data-dir=""%PROFILE_DIR%"" --app=%APP_URL% --start-fullscreen --no-first-run --disable-session-crashed-bubble", 1, False',
      ') > "%LAUNCHER%"',
      '',
      'echo [2/3] Ajout au Demarrage Automatique de Windows + Bureau...',
      r'''powershell -NoProfile -ExecutionPolicy Bypass -Command "$ws = New-Object -ComObject WScript.Shell; $startup = [Environment]::GetFolderPath([Environment+SpecialFolder]::Startup); $desktop = [Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop); $s1 = $ws.CreateShortcut((Join-Path $startup 'FullTek-Resto-Caisse.lnk')); $s1.TargetPath = 'wscript.exe'; $s1.Arguments = '\"' + $env:LOCALAPPDATA + '\FullTek-POS-Kiosk\Lancer-FullTek-Caisse.vbs\"'; $s1.IconLocation = 'shell32.dll,21'; $s1.Save(); $s2 = $ws.CreateShortcut((Join-Path $desktop 'FullTek Resto Caisse.lnk')); $s2.TargetPath = 'wscript.exe'; $s2.Arguments = '\"' + $env:LOCALAPPDATA + '\FullTek-POS-Kiosk\Lancer-FullTek-Caisse.vbs\"'; $s2.IconLocation = 'shell32.dll,21'; $s2.Save();"''',
      '',
      'echo [3/3] Creation du script de desinstallation...',
      '(',
      '  echo @echo off',
      '  echo del /f /q "%%APPDATA%%\\Microsoft\\Windows\\Start Menu\\Programs\\Startup\\FullTek-Resto-Caisse.lnk" 2^>nul',
      '  echo del /f /q "%%USERPROFILE%%\\Desktop\\FullTek Resto Caisse.lnk" 2^>nul',
      '  echo echo Demarrage automatique Full-Tek desactive.',
      '  echo pause',
      ') > "%PROFILE_DIR%\\Desinstaller-AutoStart.bat"',
      '',
      'echo.',
      'echo [OK] Installation terminee !',
      'echo   - Au prochain allumage du PC, Full-Tek s ouvrira en Plein Ecran automatiquement.',
      'echo   - Connectez-vous UNE SEULE FOIS au compte du restaurant : il restera memorise.',
      'echo.',
      'echo Lancement de la caisse Full-Tek maintenant...',
      'start "" wscript.exe "%LAUNCHER%"',
      'timeout /t 4 >nul',
      'exit /b 0',
    ].join('\r\n');

    final ok = downloadTextFile(
      'FullTek-AutoStart-Caisse.bat',
      bat,
      mimeType: 'application/octet-stream',
    );
    if (ok) {
      _toast(
          '🚀 FullTek-AutoStart-Caisse.bat téléchargé ! Double-cliquez dessus 1 fois sur le PC Caisse Windows.');
    } else {
      _toast(
          'Script disponible uniquement sur navigateur Web Windows.',
          isError: true);
    }
  }

  void _downloadDisableAutoStartBat() {
    final bat = [
      '@echo off',
      'chcp 65001 >nul',
      'title Full-Tek Resto - Desactivation Demarrage Automatique',
      'echo ============================================================',
      'echo   DESACTIVATION DU DEMARRAGE AUTOMATIQUE FULL-TEK',
      'echo ============================================================',
      'del /f /q "%APPDATA%\\Microsoft\\Windows\\Start Menu\\Programs\\Startup\\FullTek-Resto-Caisse.lnk" 2>nul',
      'del /f /q "%USERPROFILE%\\Desktop\\FullTek Resto Caisse.lnk" 2>nul',
      'echo.',
      'echo [OK] Demarrage automatique Windows desactive sur ce PC !',
      'echo      Vous pouvez toujours ouvrir Full-Tek normalement via votre navigateur.',
      'echo.',
      'pause',
    ].join('\r\n');
    final ok = downloadTextFile(
      'Desinstaller-AutoStart-FullTek.bat',
      bat,
      mimeType: 'application/octet-stream',
    );
    if (ok) {
      _toast(
          '🛑 Desinstaller-AutoStart-FullTek.bat téléchargé ! Double-cliquez dessus pour désactiver le démarrage automatique sur ce PC.');
    } else {
      _toast(
          'Script disponible uniquement sur navigateur Web Windows.',
          isError: true);
    }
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
        final isMarketMod = store.tenantModule == 'market' ||
            Uri.base.host.toLowerCase().contains('market.');
        final isHotelMod = store.tenantModule == 'hotel' ||
            Uri.base.host.toLowerCase().contains('hotel.');
        final bridgeMod =
            isMarketMod ? 'market' : (isHotelMod ? 'hotel' : 'resto');
        final installerUrl =
            '${store.apiBaseUrl}/public/print-bridge/install.bat?module=$bridgeMod';

        ScrollController activeScroll() =>
            _sectionTab == 0 ? _tab0Scroll : _tab1Scroll;

        void scrollBy(double delta) {
          final sc = activeScroll();
          if (!sc.hasClients) return;
          final target =
              (sc.offset + delta).clamp(0.0, sc.position.maxScrollExtent);
          sc.animateTo(
            target,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
          );
        }

        return Focus(
          onKeyEvent: (_, ev) {
            if (ev is! KeyDownEvent && ev is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            final primary = FocusManager.instance.primaryFocus;
            final fCtx = primary?.context;
            final editing = fCtx != null &&
                (fCtx.widget is EditableText ||
                    fCtx.findAncestorWidgetOfExactType<EditableText>() != null);
            if (editing) return KeyEventResult.ignored;
            final lk = ev.logicalKey;
            final pk = ev.physicalKey;
            if (lk == LogicalKeyboardKey.arrowDown ||
                pk == PhysicalKeyboardKey.arrowDown) {
              scrollBy(140);
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.arrowUp ||
                pk == PhysicalKeyboardKey.arrowUp) {
              scrollBy(-140);
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.pageDown ||
                pk == PhysicalKeyboardKey.pageDown) {
              scrollBy(420);
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.pageUp ||
                pk == PhysicalKeyboardKey.pageUp) {
              scrollBy(-420);
              return KeyEventResult.handled;
            }
            if (ev is KeyDownEvent &&
                (lk == LogicalKeyboardKey.arrowRight ||
                    pk == PhysicalKeyboardKey.arrowRight ||
                    lk == LogicalKeyboardKey.arrowLeft ||
                    pk == PhysicalKeyboardKey.arrowLeft)) {
              setState(() => _sectionTab = _sectionTab == 0 ? 1 : 0);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Clean logical separation: Imprimantes & Matériel vs Poste Caisse & Écran
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    selected: _sectionTab == 0,
                    onSelected: (_) => setState(() => _sectionTab = 0),
                    avatar: const Icon(Icons.print_rounded, size: 17),
                    label: const Text('Imprimantes & Matériel'),
                  ),
                  ChoiceChip(
                    selected: _sectionTab == 1,
                    onSelected: (_) => setState(() => _sectionTab = 1),
                    avatar: const Icon(Icons.desktop_windows_rounded, size: 17),
                    label: const Text('Poste Caisse, Écran & Windows'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_sectionTab == 1)
                Expanded(
                  child: Scrollbar(
                    controller: _tab1Scroll,
                    thumbVisibility: true,
                    interactive: true,
                    child: SingleChildScrollView(
                      controller: _tab1Scroll,
                      padding: const EdgeInsets.only(right: 10, bottom: 20),
                      child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '🖥️ Affichage & Contrôle Plein Écran',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SwitchListTile(
                                key: const Key('toggle_reduce_fulltek_btn_switch'),
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  'Afficher le bouton « Réduire Full·Tek »',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: p.textPrimary),
                                ),
                                subtitle: Text(
                                  'Permet de descendre la caisse dans la barre des tâches Windows en cas de besoin. Désactivez pour bloquer la caisse en plein écran strict.',
                                  style: TextStyle(
                                      fontSize: 12, color: p.textMuted),
                                ),
                                value: store.showReduceFullscreenButton,
                                onChanged: store.setShowReduceFullscreenButton,
                              ),
                              const Divider(height: 12),
                              SwitchListTile(
                                key: const Key('toggle_kds_screens_switch'),
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  store.lang == 'ar'
                                      ? 'تفعيل شاشة المطبخ (KDS)'
                                      : 'Activer l’Écran Cuisine (KDS)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: p.textPrimary),
                                ),
                                subtitle: Text(
                                  store.lang == 'ar'
                                      ? 'قم بالتعطيل إذا كان المطبخ يعمل بطابعة التذاكر فقط بدون شاشة.'
                                      : 'Désactivez si la cuisine utilise uniquement une imprimante de préparation sans écran KDS.',
                                  style: TextStyle(
                                      fontSize: 12, color: p.textMuted),
                                ),
                                value: store.kdsScreensEnabled,
                                onChanged: store.setKdsScreensEnabled,
                              ),
                              const Divider(height: 12),
                              SwitchListTile(
                                key: const Key('toggle_customer_call_screen_switch'),
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  store.lang == 'ar'
                                      ? 'تفعيل شاشة نداء الزبون (الانتظار)'
                                      : 'Activer l’Écran Appel Client (Comptoir)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: p.textPrimary),
                                ),
                                subtitle: Text(
                                  store.lang == 'ar'
                                      ? 'شاشة مستقلة لعرض أرقام الطلبات الجاهزة للزبائن.'
                                      : 'Paramétrage indépendant : active ou masque uniquement l’écran TV d’appel des numéros clients.',
                                  style: TextStyle(
                                      fontSize: 12, color: p.textMuted),
                                ),
                                value: store.customerCallScreenEnabled,
                                onChanged: store.setCustomerCallScreenEnabled,
                              ),
                              const Divider(height: 16),
                              Text(
                                '🧾 Code-Barres & QR Code sur Factures A4 et Tickets 80mm',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Choisissez librement d’afficher ou de masquer le Code-Barres (Code-128) et le QR Code sur vos tickets de caisse et factures A4.',
                                style: TextStyle(
                                    fontSize: 12, color: p.textMuted),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilterChip(
                                    selected: store.market.printBarcodeQrOnThermalTicket,
                                    onSelected: (v) => store.market
                                        .setCommercialSettings(
                                            printBarcodeQrThermal: v),
                                    label: const Text(
                                      'Ticket Caisse 80mm',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12),
                                    ),
                                  ),
                                  FilterChip(
                                    selected: store.market.enableBarcodeDocAccess,
                                    onSelected: (v) => store.market
                                        .setCommercialSettings(
                                            barcodeDocAccess: v),
                                    label: const Text(
                                      'Factures & BL A4',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12),
                                    ),
                                  ),
                                  FilterChip(
                                    selected: store.market.printBarcodeOnDocs,
                                    onSelected: (v) => store.market
                                        .setCommercialSettings(
                                            printBarcodeDocs: v),
                                    avatar: const Icon(Icons.barcode_reader,
                                        size: 16),
                                    label: const Text(
                                      'Code-Barres',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12),
                                    ),
                                  ),
                                  FilterChip(
                                    selected: store.market.printQrOnDocs,
                                    onSelected: (v) => store.market
                                        .setCommercialSettings(printQrDocs: v),
                                    avatar: const Icon(Icons.qr_code_2_rounded,
                                        size: 16),
                                    label: const Text(
                                      'QR Code',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12),
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => store.market
                                        .setCommercialSettings(
                                      barcodeDocAccess: false,
                                      printBarcodeQrThermal: false,
                                      printBarcodeDocs: false,
                                      printQrDocs: false,
                                    ),
                                    icon: const Icon(Icons.block_rounded,
                                        size: 15),
                                    label: const Text(
                                      'Sans Code-Barres ni QR',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '🚀 Démarrage Automatique Windows (Poste Caisse)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Activez uniquement sur un PC dédié à la caisse (pas sur un ordinateur de bureau personnel). Vous pouvez le désactiver en 1 clic à tout moment.',
                                style: TextStyle(
                                    fontSize: 12, color: p.textMuted),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  FilledButton.icon(
                                    key: const Key(
                                        'download_autostart_caisse_btn'),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: p.primary,
                                      foregroundColor: p.onPrimary,
                                    ),
                                    onPressed: _downloadAutoStartBat,
                                    icon: const Icon(
                                        Icons.rocket_launch_rounded,
                                        size: 17),
                                    label: const Text(
                                        'Activer Démarrage Auto Windows'),
                                  ),
                                  OutlinedButton.icon(
                                    key: const Key(
                                        'disable_autostart_caisse_btn'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: p.danger,
                                      side: BorderSide(color: p.danger),
                                    ),
                                    onPressed: _downloadDisableAutoStartBat,
                                    icon: const Icon(Icons.stop_circle_outlined,
                                        size: 17),
                                    label: const Text(
                                        'Désactiver Démarrage Auto Windows'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '💻 Application Windows 100 % Hors-Ligne (.exe)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Pour les restaurants qui souhaitent travailler sans aucune connexion Internet (base de données locale sur le PC).',
                                style: TextStyle(
                                    fontSize: 12, color: p.textMuted),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                key: const Key(
                                    'download_windows_offline_exe_btn'),
                                onPressed: () {
                                  openExternalUrl(
                                    'https://github.com/yousseflemjid2001-ops/fulltek-pos/releases/download/windows-offline-latest/FullTek-Resto-Windows-Offline-x64.zip',
                                  );
                                  _toast(
                                      '💻 Téléchargement de FullTek-Resto-Windows-Offline-x64.zip (.exe 100% Hors-Ligne) lancé !');
                                },
                                icon: const Icon(Icons.download_rounded,
                                    size: 17),
                                label: const Text(
                                    'Télécharger Version Hors-Ligne (.exe)'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: p.primary.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '🖥️ Écran Client (2e Écran) & QR Codes Wallets',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 15,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Dès que le caissier sélectionne Bankily, Masrivi, Sedad… le QR officiel + numéro de compte s’affichent instantanément côté client.',
                                        style: TextStyle(
                                            fontSize: 12, color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                  FilledButton.icon(
                                    key: const Key('open_customer_display_btn'),
                                    onPressed: () {
                                      store.openCustomerDisplay();
                                      _toast(
                                          '🖥️ Écran Client ouvert ! Glissez la fenêtre sur votre 2e écran puis cliquez sur Plein Écran.');
                                    },
                                    icon: const Icon(
                                        Icons.desktop_windows_rounded,
                                        size: 17),
                                    label: const Text(
                                        'Ouvrir Écran Client (2e Écran)'),
                                  ),
                                ],
                              ),
                              const Divider(height: 20),
                              ...store.activeWallets.map((walletName) {
                                final wk = walletName.trim().toUpperCase();
                                final cfg = store.walletMerchantQr[wk] ??
                                    const <String, String>{};
                                final accNum = cfg['accountNumber'] ?? '';
                                final qrImg = cfg['qrImageDataUrl'] ?? '';
                                final hasQr = qrImg.startsWith('data:image');
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: p.surfaceAlt,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: hasQr || accNum.isNotEmpty
                                          ? p.success.withValues(alpha: 0.45)
                                          : p.border,
                                    ),
                                  ),
                                  child: Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 145,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              walletName,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w900,
                                                fontSize: 13.5,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              hasQr
                                                  ? '✅ Image QR importée'
                                                  : (accNum.isNotEmpty
                                                      ? '🔢 QR auto sur numéro'
                                                      : 'Non configuré'),
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: hasQr
                                                    ? p.success
                                                    : p.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      SizedBox(
                                        width: 220,
                                        child: TextFormField(
                                          key: ValueKey('wallet_acc_$wk'),
                                          initialValue: accNum,
                                          decoration: const InputDecoration(
                                            labelText:
                                                'N° compte / Code marchand',
                                            hintText: 'Ex: 36 32 22 25',
                                            isDense: true,
                                          ),
                                          onChanged: (v) =>
                                              store.updateWalletMerchantQr(
                                            wk,
                                            accountNumber: v,
                                          ),
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          final picked =
                                              await pickLogoImageDataUrl(
                                            maxBytes: 1200000,
                                          );
                                          if (picked == null) return;
                                          if (picked == '__TOO_LARGE__') {
                                            _toast(
                                              'Image trop lourde (max 1,2 Mo).',
                                              isError: true,
                                            );
                                            return;
                                          }
                                          store.updateWalletMerchantQr(
                                            wk,
                                            qrImageDataUrl: picked,
                                          );
                                          _toast(
                                              '✅ QR officiel $walletName enregistré !');
                                        },
                                        icon: const Icon(Icons.qr_code_2_rounded,
                                            size: 16),
                                        label: Text(hasQr
                                            ? 'Changer QR'
                                            : 'Importer Image QR'),
                                      ),
                                      if (hasQr)
                                        IconButton(
                                          tooltip: 'Supprimer image QR',
                                          onPressed: () =>
                                              store.updateWalletMerchantQr(
                                            wk,
                                            clearQrImage: true,
                                          ),
                                          icon: Icon(Icons.delete_outline,
                                              size: 18, color: p.danger),
                                        ),
                                      TextButton.icon(
                                        onPressed: () {
                                          store.broadcastCustomerDisplayWalletQr(
                                            walletCode: wk,
                                            walletLabel: walletName,
                                            amountMru: 500,
                                          );
                                          _toast(
                                              '👁️ Aperçu $walletName (500 MRU) envoyé sur l’Écran Client !');
                                        },
                                        icon: const Icon(
                                            Icons.visibility_rounded,
                                            size: 16),
                                        label: const Text('Tester'),
                                      ),
                                      ],
                                    ),
                                  );
                                }),
                                PayBridgeSettingsCard(store: store),
                              ],
                            ),
                          ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: p.accent.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '🎛️ Multi-Postes : Familles & Articles visibles sur ce Poste',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 15,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Masquez les familles ou plats inutiles sur CE poste (ex. Poste Bar, Poste Glaces, Poste Terrasse) sans rien supprimer du menu global.',
                                        style: TextStyle(
                                            fontSize: 12, color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () =>
                                            _openTerminalItemsFilterDialog(
                                                store, p),
                                        icon: const Icon(Icons.tune_rounded,
                                            size: 16),
                                        label: Text(
                                            'Affiner par Article (${store.hiddenMenuItemIdsOnTerminal.length} masqué(s))'),
                                      ),
                                      const SizedBox(width: 8),
                                      TextButton(
                                        onPressed: () {
                                          store.resetTerminalCatalogFilter();
                                          _toast(
                                              '✅ Toutes les familles et tous les articles sont affichés sur ce poste.');
                                        },
                                        child: const Text('Tout afficher'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: 340,
                                child: TextFormField(
                                  key: const Key('pos_terminal_name_input'),
                                  initialValue: store.posTerminalName,
                                  decoration: const InputDecoration(
                                    labelText:
                                        'Nom de ce Poste Caisse (local au PC)',
                                    hintText: 'Ex: Poste 2 · Bar / Café',
                                    prefixIcon: Icon(
                                        Icons.point_of_sale_rounded,
                                        size: 18),
                                    isDense: true,
                                  ),
                                  onChanged: store.setPosTerminalName,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Familles affichées sur ce poste (décochez pour masquer uniquement sur ce PC) :',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.textMuted),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: store.categories.map((cat) {
                                  final visible = !store
                                      .hiddenCategoryIdsOnTerminal
                                      .contains(cat.id);
                                  return FilterChip(
                                    key: Key('term_cat_${cat.id}'),
                                    label: Text(
                                      '${cat.icon} ${cat.label(store.lang)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        decoration: visible
                                            ? null
                                            : TextDecoration.lineThrough,
                                      ),
                                    ),
                                    selected: visible,
                                    onSelected: (v) =>
                                        store.toggleCategoryVisibleOnTerminal(
                                      cat.id,
                                      v,
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  ),
                )
              else
                Expanded(
                  child: Scrollbar(
                    controller: _tab0Scroll,
                    thumbVisibility: true,
                    interactive: true,
                    child: SingleChildScrollView(
                      controller: _tab0Scroll,
                      padding: const EdgeInsets.only(right: 10, bottom: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
              // Top status & 1-click installer banner (Imprimantes uniquement)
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
                            OutlinedButton.icon(
                              onPressed: _openAddPrepPrinterDialog,
                              icon: const Icon(Icons.add_rounded, size: 17),
                              label: const Text('+ Ajouter Imprimante Préparation'),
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
                    SwitchListTile(
                      key: const Key('receipt_ticket_off_switch'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Row(
                        children: [
                          Icon(
                            store.receiptTicketOff
                                ? Icons.print_disabled_rounded
                                : Icons.receipt_rounded,
                            size: 17,
                            color: store.receiptTicketOff
                                ? Colors.redAccent
                                : p.success,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Mode Ticket Caisse OFF (Éco-Papier · Réservé Admin / Gérant)',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                color: store.receiptTicketOff
                                    ? Colors.redAccent
                                    : p.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        store.canToggleReceiptTicketOff
                            ? 'Si activé : le reçu client n’est pas imprimé et n’est pas envoyé dans la file Windows (aucun retard à la réactivation). Les bons de préparation Cuisine/Bar impriment toujours.'
                            : '🔒 Paramètre sensible réservé à l’Administrateur ou au Gérant.',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                      value: store.receiptTicketOff,
                      onChanged: store.canToggleReceiptTicketOff
                          ? (v) {
                              final err = store.setReceiptTicketOff(v);
                              if (err != null) {
                                _toast(err, isError: true);
                              } else {
                                _toast(v
                                    ? '🚫 Ticket Caisse OFF activé (Éco-papier — bons Cuisine toujours actifs).'
                                    : '✅ Ticket Caisse ON réactivé.');
                              }
                            }
                          : null,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Langue des tickets (Caisse & Cuisine) :',
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: p.textPrimary),
                        ),
                        ChoiceChip(
                          selected: store.ticketLanguageMode == 'FR',
                          label: const Text('Français uniquement'),
                          onSelected: (_) => store.setTicketLanguageMode('FR'),
                        ),
                        ChoiceChip(
                          selected: store.ticketLanguageMode == 'AR',
                          label: const Text('العربية uniquement'),
                          onSelected: (_) => store.setTicketLanguageMode('AR'),
                        ),
                        ChoiceChip(
                          selected: store.ticketLanguageMode == 'BILINGUAL',
                          label: const Text('Bilingue (FR + AR)'),
                          onSelected: (_) =>
                              store.setTicketLanguageMode('BILINGUAL'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // 📡 Relais LAN Multi-Caisses / Tablettes / KDS (Wi-Fi local SANS Internet)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: store.lanRelayEnabled
                        ? (store.lanRelayConnected
                            ? p.success.withValues(alpha: 0.7)
                            : p.warning.withValues(alpha: 0.7))
                        : p.border,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.wifi_tethering_rounded,
                          color: store.lanRelayConnected
                              ? p.success
                              : (store.lanRelayEnabled
                                  ? p.warning
                                  : p.primary),
                          size: 24,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '📡 Relais LAN Multi-Caisses / Tablettes / KDS (Sans Internet)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                'Synchronise automatiquement en 3s sur le réseau local (Wi-Fi / Câble RJ45) SANS Internet : Ventes Multi-Caisses (C1/C2/C3), Stock, Catalogue, Trésorerie & Wallets, Clients 411, Tables & KDS.',
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: (store.lanRelayConnected
                                    ? p.success
                                    : (store.lanRelayEnabled
                                        ? p.warning
                                        : p.textMuted))
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            store.lanRelayConnected
                                ? '🟢 Relais LAN Actif'
                                : (store.lanRelayEnabled
                                    ? '🟠 En attente du Relais'
                                    : '⚪ Désactivé'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: store.lanRelayConnected
                                  ? p.success
                                  : (store.lanRelayEnabled
                                      ? p.warning
                                      : p.textMuted),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Activer la synchronisation Réseau Local (Wi-Fi / LAN)',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                      subtitle: Text(
                        'Tous les postes doivent pointer vers UN SEUL PC Maître (une seule adresse commune) :\n• Sur le PC Maître (ex: 192.168.1.120) : laissez http://127.0.0.1:19100\n• Sur le Poste 2 (ex: 192.168.1.121) & Poste 3 : remplacez 127.0.0.1 par l’IP du PC Maître → http://192.168.1.120:19100 puis cliquez sur « Tester & Connecter ».',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                      value: store.lanRelayEnabled,
                      onChanged: (v) async {
                        setState(() => _checkingLan = true);
                        final ok = await store.configureLanRelay(
                          enabled: v,
                          url: _lanUrlCtrl.text.trim(),
                        );
                        if (mounted) {
                          setState(() => _checkingLan = false);
                          if (v) {
                            _toast(
                              ok
                                  ? '✅ Relais LAN connecté ! Ventes C1/C2/C3, Stock, Trésorerie, Tables & KDS synchronisés en réseau local sans Internet.'
                                  : '⚠️ Relais LAN activé mais non joint (${store.lanRelayLastError ?? 'vérifiez l\'IP du PC Maître et Print Bridge v2.7.0+'}).',
                              isError: !ok,
                            );
                          }
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _lanUrlCtrl,
                            decoration: const InputDecoration(
                              labelText:
                                  'Adresse du Relais LAN (Saisie manuelle · verrouillée sur ce PC)',
                              hintText: 'Ex: 192.168.1.120 (ou 127.0.0.1 sur PC Maître)',
                              isDense: true,
                              prefixIcon: Icon(Icons.lan_rounded, size: 18),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: _checkingLan
                              ? null
                              : () async {
                                  setState(() => _checkingLan = true);
                                  final ok = await store.configureLanRelay(
                                    enabled: true,
                                    url: _lanUrlCtrl.text.trim(),
                                  );
                                  _lanUrlCtrl.text = store.lanRelayUrl;
                                  if (mounted) {
                                    setState(() => _checkingLan = false);
                                    _toast(
                                      ok
                                          ? '✅ Relais LAN verrouillé sur ce PC (${store.lanRelayUrl})'
                                          : '❌ ${store.lanRelayLastError ?? 'Impossible de joindre le Relais LAN'}',
                                      isError: !ok,
                                    );
                                  }
                                },
                          icon: _checkingLan
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2),
                                )
                              : const Icon(Icons.link_rounded, size: 17),
                          label: const Text('Tester & Connecter'),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          onPressed: (!store.lanRelayEnabled || _checkingLan)
                              ? null
                              : () async {
                                  final ok = await store.syncLanRelayNow();
                                  if (mounted) {
                                    _toast(
                                      ok
                                          ? '🔄 Synchronisation LAN effectuée !'
                                          : '⚠️ Relais LAN injoignable.',
                                      isError: !ok,
                                    );
                                  }
                                },
                          icon: const Icon(Icons.sync_rounded, size: 17),
                          label: const Text('Synchro'),
                        ),
                      ],
                    ),
                    Builder(builder: (_) {
                      final activeCode = store.market.activeTerminal?.code
                              .trim()
                              .toUpperCase() ??
                          '';
                      final isSecondaryTerminal =
                          isMarketMod && activeCode.isNotEmpty && activeCode != 'C1';
                      final isLoopback = store.lanRelayUrl.contains('127.0.0.1') ||
                          store.lanRelayUrl.toLowerCase().contains('localhost');
                      if (!isSecondaryTerminal || !isLoopback) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.orange.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.orange.shade700.withValues(alpha: 0.65),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.warning_amber_rounded,
                                  color: Colors.orange.shade800, size: 19),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '⚠️ Poste secondaire ($activeCode) sur 127.0.0.1 (isolé sur lui-même) : saisissez manuellement l\'adresse IP du PC Maître C1 (ex: 192.168.1.120) dans le champ ci-dessus puis cliquez sur « Tester & Connecter ».',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    if (store.printBridgeConnected &&
                        !(store.printBridgeVersion ?? '').startsWith('2.7')) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: Colors.amber.shade700.withValues(alpha: 0.6)),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.warning_amber_rounded,
                                color: Colors.amber.shade800, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Mise à jour requise pour le multi-postes sans Internet : votre Print Bridge est en v${store.printBridgeVersion} (écoute 127.0.0.1 uniquement). Cliquez sur « Installer Print Bridge (Windows) » ci-dessus sur chaque PC pour activer la v2.7.0 LAN !',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (store.lanRelayHostIps.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: p.primary.withValues(alpha: 0.35)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '📱 Adresse Wi-Fi locale de ce PC Caisse (à saisir sur vos Tablettes & KDS) :',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            ...store.lanRelayHostIps.map(
                              (ip) => SelectableText(
                                store.lanRelayPosWebAvailable
                                    ? '• Relais LAN : http://$ip:19100   |   POS Offline Tablette : http://$ip:19100/pos/'
                                    : '• Relais LAN : http://$ip:19100',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.primary,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Dynamic Station Printer Cards (Caisse, Borne + Unlimited Prep Printers)
              Builder(builder: (_) {
                  final orderedKeys = <String>[
                    'CAISSE',
                    'KIOSK',
                    ...store.stationPrinters.keys
                        .where((k) => k != 'CAISSE' && k != 'KIOSK'),
                  ];
                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: orderedKeys.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final key = orderedKeys[idx];
                      final cfg = store.stationPrinters[key] ??
                          const <String, dynamic>{};
                      final isCustom = !PosStore.builtInPrinterKeys.contains(key);
                      final enabled = cfg['enabled'] == true;
                      final type = '${cfg['type'] ?? 'usb'}';
                      final autoCut = cfg['autoCut'] != false;
                      final openDrawer = cfg['openDrawer'] == true;
                      final buzzer = cfg['buzzer'] == true;
                      final copies = (cfg['copies'] as num?)?.toInt() ?? 1;
                      final targetCtrl = _targetCtrlFor(key);
                      final portCtrl = _portCtrlFor(key);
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
                              if (isCustom)
                                IconButton(
                                  tooltip: 'Supprimer cette imprimante',
                                  icon: Icon(Icons.delete_outline,
                                      size: 20, color: p.danger),
                                  onPressed: () {
                                    store.deleteCustomPrepPrinter(key);
                                    _toast('Imprimante supprimée.');
                                  },
                                ),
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
                            DropdownButtonFormField<String>(
                              initialValue: store.stationPrinters.containsKey(
                                      '${cfg['backupStation'] ?? ''}')
                                  ? '${cfg['backupStation']}'
                                  : '',
                              isDense: true,
                              decoration: const InputDecoration(
                                labelText:
                                    'Imprimante de Secours (en cas de panne / réseau coupé)',
                                prefixIcon:
                                    Icon(Icons.shield_outlined, size: 18),
                              ),
                              items: [
                                const DropdownMenuItem<String>(
                                  value: '',
                                  child: Text('Aucune (pas de bascule auto)'),
                                ),
                                ...store.stationPrinters.entries
                                    .where((e) => e.key != key)
                                    .map(
                                      (e) => DropdownMenuItem<String>(
                                        value: e.key,
                                        child: Text(
                                          '${e.value['label'] ?? e.key}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                              ],
                              onChanged: (v) {
                                store.updateStationPrinter(
                                    key, {'backupStation': v ?? ''});
                              },
                            ),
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
                                if (key != 'CAISSE' && key != 'KIOSK')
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
                );
              }),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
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

  Future<void> _openTerminalItemsFilterDialog(
      PosStore store, PosPalette p) async {
    String q = '';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final items = store.menuItems.where((m) {
            if (q.trim().isEmpty) return true;
            return m.nameFr.toLowerCase().contains(q.toLowerCase()) ||
                m.nameAr.toLowerCase().contains(q.toLowerCase());
          }).toList();
          return AlertDialog(
            backgroundColor: p.surface,
            title: Text('Articles visibles sur : ${store.posTerminalName}'),
            content: SizedBox(
              width: 480,
              height: 440,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Rechercher un article / plat…',
                      prefixIcon: Icon(Icons.search_rounded),
                      isDense: true,
                    ),
                    onChanged: (v) => setD(() => q = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final m = items[i];
                        final visible =
                            !store.hiddenMenuItemIdsOnTerminal.contains(m.id);
                        return CheckboxListTile(
                          dense: true,
                          value: visible,
                          title: Text(
                            m.nameFr,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              decoration: visible
                                  ? null
                                  : TextDecoration.lineThrough,
                            ),
                          ),
                          subtitle: Text(
                              '${m.priceMru.toStringAsFixed(0)} MRU · ${m.kitchenStation}'),
                          onChanged: (v) {
                            store.toggleMenuItemVisibleOnTerminal(
                                m.id, v ?? true);
                            setD(() {});
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  store.resetTerminalCatalogFilter();
                  setD(() {});
                },
                child: const Text('Tout réafficher'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
            ],
          );
        },
      ),
    );
  }
}
