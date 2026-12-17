import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/app_updater.dart';
import '../services/fullscreen_helper.dart';
import '../services/http_bridge.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/fulltek_logo.dart';
import 'back_office_view.dart';
import 'kiosk_client_screen.dart';
import 'team_profiles_view.dart';

class PinLoginScreen extends StatefulWidget {
  final PosStore store;
  const PinLoginScreen({super.key, required this.store});

  @override
  State<PinLoginScreen> createState() => _PinLoginScreenState();
}

class _PinLoginScreenState extends State<PinLoginScreen> {
  String _pin = '';
  String? _error;
  bool _checkingUpdate = false;
  bool _submitting = false;
  String? _conflictPin;
  String? _conflictBadge;
  final _badgeCtrl = TextEditingController();

  @override
  void dispose() {
    _badgeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitBadge({bool force = false, String? overrideBadge}) async {
    if (_submitting) return;
    final badge = (overrideBadge ?? _badgeCtrl.text).trim();
    if (badge.isEmpty) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final err = await widget.store.loginWithBadgeAsync(badge, force: force);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (err != null) {
        _error = err;
        if (widget.store.lastLoginWasSessionConflict) {
          _conflictBadge = badge;
          _conflictPin = null;
        }
      } else {
        _conflictBadge = null;
        _conflictPin = null;
      }
    });
    _badgeCtrl.clear();
  }

  Future<void> _openMasterSettings() async {
    final store = widget.store;
    final pinCtrl = TextEditingController();
    String? err;

    final authorized = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Accès Paramétrage (Master / Admin)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                Uri.base.host.toLowerCase().contains('hotel.')
                    ? 'Saisissez le code PIN Administrateur / Master pour configurer les profils, utilisateurs et infos de l\'hôtel.'
                    : 'Saisissez le code PIN Administrateur / Master pour configurer les profils, utilisateurs, badges et infos du restaurant.',
                style: const TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('master_settings_pin_input'),
                controller: pinCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Code PIN Master *',
                  errorText: err,
                  prefixIcon: const Icon(Icons.admin_panel_settings_outlined),
                ),
                onSubmitted: (_) {
                  final pin = pinCtrl.text.trim();
                  final ok = store.staff.any(
                    (s) =>
                        s.isActive &&
                        s.pinCode == pin &&
                        store.staffCan(s, PosPermission.manageProfilesUsers),
                  );
                  if (!ok) {
                    setD(() => err = 'Code PIN Master incorrect.');
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('confirm_master_settings_btn'),
              onPressed: () {
                final pin = pinCtrl.text.trim();
                final ok = store.staff.any(
                  (s) =>
                      s.isActive &&
                      s.pinCode == pin &&
                      store.staffCan(s, PosPermission.manageProfilesUsers),
                );
                if (!ok) {
                  setD(() => err = 'Code PIN Master incorrect.');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Ouvrir'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();

    if (authorized == true && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(
              title: Text('Paramétrage · ${store.tenantName}'),
            ),
            body: TeamProfilesView(store: store),
          ),
        ),
      );
      if (mounted) setState(() {});
    }
  }

  Future<void> _openBackOffice() async {
    final store = widget.store;
    final pinCtrl = TextEditingController();
    String? err;
    StaffMember? authorizedStaff;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Accès Back-Office (Propriétaire / Autorisé)'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Entrez votre code PIN autorisé (Propriétaire, Gérant ou Commercial) pour ouvrir le Back-Office.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('back_office_pin_input'),
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: InputDecoration(
                    labelText: 'Code PIN Back-Office',
                    prefixIcon: const Icon(Icons.dashboard_customize_rounded),
                    errorText: err,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('back_office_pin_confirm'),
              onPressed: () {
                final verified = store.verifyBackOfficePin(pinCtrl.text.trim());
                if (verified == null) {
                  setD(() => err =
                      'Code PIN invalide ou accès Back-Office non autorisé.');
                  return;
                }
                authorizedStaff = verified;
                Navigator.of(ctx).pop();
              },
              child: const Text('Ouvrir Back-Office'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();

    if (authorizedStaff != null && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BackOfficeScreen(
            store: store,
            operatorStaff: authorizedStaff,
          ),
        ),
      );
      if (mounted) setState(() {});
    }
  }

  Future<void> _openKioskDirect() async {
    final store = widget.store;
    final pinCtrl = TextEditingController();
    String? err;
    StaffMember? authorizedStaff;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Démarrer la Borne Client (Kiosk)'),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Entrez votre code PIN pour ouvrir directement le mode Borne Client (sans passer par la caisse).',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('kiosk_direct_pin_input'),
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: InputDecoration(
                    labelText: 'Code PIN',
                    prefixIcon: const Icon(Icons.tablet_mac_rounded),
                    errorText: err,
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
            ElevatedButton(
              onPressed: () {
                final pin = pinCtrl.text.trim();
                final matched = store.staff
                    .where((s) => s.isActive && s.pinCode == pin)
                    .firstOrNull;
                if (matched == null) {
                  setD(() => err = 'Code PIN invalide.');
                  return;
                }
                authorizedStaff = matched;
                Navigator.of(ctx).pop();
              },
              child: const Text('Ouvrir Borne Kiosk'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();

    if (authorizedStaff != null && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (kioskCtx) => KioskClientScreen(
            store: store,
            onExitKiosk: () => Navigator.of(kioskCtx).pop(),
          ),
        ),
      );
      if (mounted) setState(() {});
    }
  }

  void _appendDigit(String d) {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length == 4) {
      _submit();
    }
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  void _clear() {
    setState(() {
      _pin = '';
      _error = null;
    });
  }

  Future<void> _submit({bool force = false, String? overridePin}) async {
    if (_submitting) return;
    final pinToTry = (overridePin ?? _pin).trim();
    if (pinToTry.isEmpty) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final err = await widget.store.loginWithPinAsync(pinToTry, force: force);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (err != null) {
        _error = err;
        if (widget.store.lastLoginWasSessionConflict) {
          _conflictPin = pinToTry;
          _conflictBadge = null;
        } else {
          _conflictPin = null;
        }
        _pin = '';
      } else {
        _conflictPin = null;
        _conflictBadge = null;
      }
    });
  }

  Future<void> _forceTakeoverWithManagerPin() async {
    final store = widget.store;
    // If the attempted PIN is already a Manager/Owner PIN, ask for direct confirmation
    final attemptedPin = _conflictPin;
    final alreadyManager = attemptedPin != null &&
        store.staff.any((s) =>
            s.isActive &&
            s.pinCode == attemptedPin &&
            store.staffCan(s, PosPermission.voidOrComp));

    if (alreadyManager) {
      await _submit(force: true, overridePin: attemptedPin);
      return;
    }

    final pinCtrl = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.devices_other_rounded, color: Colors.deepOrange),
              SizedBox(width: 8),
              Expanded(child: Text('Forcer la déconnexion de l\'autre poste')),
            ],
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'L\'autre poste sera immédiatement verrouillé pour éviter tout conflit X/Z. Saisissez le code PIN Propriétaire / Gérant pour confirmer :',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Code PIN Propriétaire / Gérant *',
                    errorText: err,
                    prefixIcon: const Icon(Icons.admin_panel_settings_outlined),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annuler'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                final mgr = store.verifyManagerPin(pinCtrl.text.trim());
                if (mgr == null) {
                  setD(() => err = 'Code PIN Propriétaire / Gérant incorrect.');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              icon: const Icon(Icons.logout_rounded, size: 16),
              label: const Text('Forcer la reprise'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();
    if (ok != true || !mounted) return;
    if (_conflictPin != null) {
      await _submit(force: true, overridePin: _conflictPin);
    } else if (_conflictBadge != null) {
      await _submitBadge(force: true, overrideBadge: _conflictBadge);
    } else {
      // Market/Hotel auto-owner conflict: force-claim owner directly
      final owner = store.staff.firstWhere(
        (s) => s.role == PosRole.owner,
        orElse: () => store.staff.first,
      );
      await _submit(force: true, overridePin: owner.pinCode);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final mkt = store.market;
    final themeKey = mkt.brandedLoginTheme;
    final bgColors = switch (themeKey) {
      'minimarket' => const [Color(0xFF082F49), Color(0xFF0F172A), Color(0xFF1E3A5F)],
      'restaurant' => const [Color(0xFF09090B), Color(0xFF18181B), Color(0xFF2E210C)],
      'fastfood' => const [Color(0xFF1C100B), Color(0xFF18181B), Color(0xFF431407)],
      'cafe' => const [Color(0xFF231812), Color(0xFF1C1917), Color(0xFF3E2723)],
      'wholesale' => const [Color(0xFF0F172A), Color(0xFF1E1B4B), Color(0xFF1E293B)],
      _ => const [Color(0xFF062826), Color(0xFF0F172A), Color(0xFF132A3E)],
    };
    final bgUrl = mkt.brandedLoginBgUrl.trim();

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Fond Brandé « 100 % Mon Enseigne » (Ambiance HD métier ou Photo Magasin)
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: bgColors,
              ),
            ),
          ),
          if (bgUrl.isNotEmpty)
            Opacity(
              opacity: 0.28,
              child: Image.network(
                bgUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      const FullTekLogo(size: 42, variant: 'Resto'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: ['fr', 'ar', 'en'].map((code) {
                                final selected = store.lang == code;
                                return InkWell(
                                  key: Key('lang_btn_$code'),
                                  onTap: () => store.setLanguage(code),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? p.primary
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      code.toUpperCase(),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        color: selected
                                            ? Theme.of(context)
                                                .colorScheme
                                                .onPrimary
                                            : p.textMuted,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.border),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<FullTekThemeId>(
                                key: const Key('theme_dropdown_login'),
                                value: store.themeId,
                                dropdownColor: p.surface,
                                icon: Icon(Icons.palette_outlined,
                                    size: 18, color: p.primary),
                                items: store.availableThemes.map((spec) {
                                  return DropdownMenuItem(
                                    value: spec.id,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 12,
                                          height: 12,
                                          decoration: BoxDecoration(
                                            color: spec.palette.primary,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          spec.label(store.lang),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val != null) store.setTheme(val);
                                },
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('pin_fullscreen_btn'),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: p.surface,
                              side: BorderSide(color: p.border),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () {
                              final wasFs = isFullscreenActive();
                              final fut = toggleFullscreen();
                              fut.then((nowFs) {
                                if (!mounted) return;
                                setState(() {});
                                if (!wasFs && !nowFs) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        isFullscreenSupported()
                                            ? 'Touchez l’écran ou appuyez sur F11 pour activer le plein écran.'
                                            : 'Sur iPhone Safari, utilisez Partager → « Sur l’écran d’accueil » pour le plein écran.',
                                      ),
                                    ),
                                  );
                                }
                              });
                            },
                            icon: Icon(
                              isFullscreenActive()
                                  ? Icons.fullscreen_exit_rounded
                                  : Icons.fullscreen_rounded,
                              size: 20,
                              color: p.primary,
                            ),
                            label: Text(
                              isFullscreenActive()
                                  ? 'Quitter plein écran'
                                  : 'Plein écran',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('pin_check_update_btn'),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: p.surface,
                              side: BorderSide(
                                  color: p.primary.withValues(alpha: 0.55)),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _checkingUpdate
                                ? null
                                : () async {
                                    setState(() => _checkingUpdate = true);
                                    final status =
                                        await checkAndApplyAppUpdate();
                                    if (!mounted) return;
                                    setState(() => _checkingUpdate = false);
                                    if (status == 'updating') {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                              '🚀 Connexion OK ! Téléchargement de la dernière mise à jour et redémarrage...'),
                                        ),
                                      );
                                    } else if (status == 'offline') {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                              '⚠️ Pas de connexion Internet — vous restez sur la version hors-ligne (données intactes).'),
                                        ),
                                      );
                                    } else {
                                      await store.fetchCloudCatalog();
                                      if (!mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                              '✅ Catalogue & données synchronisés.'),
                                        ),
                                      );
                                    }
                                  },
                            icon: _checkingUpdate
                                ? SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: p.primary,
                                    ),
                                  )
                                : Icon(
                                    Icons.system_update_alt_rounded,
                                    size: 18,
                                    color: p.primary,
                                  ),
                            label: Text(
                              _checkingUpdate
                                  ? 'Vérification...'
                                  : (store.lang == 'ar'
                                      ? 'تحديث'
                                      : 'Mise à jour'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('pin_minimize_window_btn'),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: p.surface,
                              side: BorderSide(color: p.border),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () async {
                              if (isFullscreenActive()) {
                                await toggleFullscreen();
                                if (mounted) setState(() {});
                              }
                              final base = store.printBridgeUrl
                                  .trim()
                                  .replaceAll(RegExp(r'/+$'), '');
                              try {
                                await httpBridgeRequest(
                                  'POST',
                                  '${base.isNotEmpty ? base : 'http://127.0.0.1:19100'}/system/minimize',
                                );
                              } catch (_) {}
                            },
                            icon: Icon(
                              Icons.minimize_rounded,
                              size: 18,
                              color: p.textPrimary,
                            ),
                            label: Text(
                              store.lang == 'ar' ? 'تصغير' : 'Réduire',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('pin_shutdown_pc_btn'),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: p.danger.withValues(alpha: 0.14),
                              side: BorderSide(
                                  color: p.danger.withValues(alpha: 0.65)),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  backgroundColor: p.surface,
                                  title: const Text('⏻ Arrêter l\'ordinateur ?'),
                                  content: const Text(
                                    'Voulez-vous vraiment éteindre ce PC (système d\'exploitation) maintenant ?',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.of(ctx).pop(false),
                                      child: const Text('Annuler'),
                                    ),
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                          backgroundColor: p.danger),
                                      onPressed: () =>
                                          Navigator.of(ctx).pop(true),
                                      icon: const Icon(
                                          Icons.power_settings_new_rounded,
                                          size: 17),
                                      label: const Text('Arrêter le PC'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed != true || !mounted) return;
                              final base = store.printBridgeUrl
                                  .trim()
                                  .replaceAll(RegExp(r'/+$'), '');
                              try {
                                final r = await httpBridgeRequest(
                                  'POST',
                                  '${base.isNotEmpty ? base : 'http://127.0.0.1:19100'}/system/shutdown',
                                );
                                if (!mounted) return;
                                if (r.statusCode >= 200 && r.statusCode < 300) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                          '⏻ Arrêt du PC lancé (extinction dans 3 secondes)...'),
                                    ),
                                  );
                                  return;
                                }
                              } catch (_) {}
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                        '⚠️ Lancez le Print Bridge local (Lancer-FullTek-Print-Bridge.bat) pour activer l\'arrêt direct du PC.'),
                                  ),
                                );
                              }
                            },
                            icon: Icon(
                              Icons.power_settings_new_rounded,
                              size: 18,
                              color: p.danger,
                            ),
                            label: Text(
                              store.lang == 'ar' ? 'إيقاف الجهاز' : 'Arrêter PC',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: p.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 700;
                      final leftPanel = _buildInfoPanel(context, store, p);
                      final rightPanel = _buildPinPad(context, store, p);
                      if (wide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: leftPanel),
                            const SizedBox(width: 20),
                            Expanded(flex: 6, child: rightPanel),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          rightPanel,
                          const SizedBox(height: 16),
                          leftPanel,
                        ],
                      );
                    },
                  ),
                ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoPanel(BuildContext context, PosStore store, PosPalette p) {
    final i18n = store.i18n;
    final mkt = store.market;
    final isMarketHost = store.tenantModule == 'market' ||
        Uri.base.host.toLowerCase().contains('market.');
    final isHotelHost = Uri.base.host.toLowerCase().contains('hotel.');
    final activeTerm = mkt.activeTerminal;
    final tagline = mkt.brandedLoginTagline.trim().isNotEmpty
        ? mkt.brandedLoginTagline.trim()
        : (store.storeAddress.trim().isNotEmpty
            ? store.storeAddress.trim()
            : (isHotelHost
                ? 'Espace Hôtelier · Full·Tek Hotel PMS'
                : (isMarketHost
                    ? 'Supermarché & Alimentation · Mode Offline & Cloud'
                    : i18n.t('subtitle_demo'))));
    final tradeEmoji = switch (mkt.brandedLoginTheme) {
      'restaurant' => '🍽️',
      'fastfood' => '🍔',
      'cafe' => '☕',
      'wholesale' => '📦',
      'minimarket' => '🏪',
      _ => isMarketHost ? '🛒' : '🍽️',
    };
    final tiles = isMarketHost
        ? const [
            ('🥛', 'Produits Frais'),
            ('🍎', 'Fruits & PLU'),
            ('🧴', 'Rayons & Gros'),
          ]
        : const [
            ('🍽️', 'Cuisine Maison'),
            ('🔥', 'Grillades'),
            ('⚡', 'Service Rapide'),
          ];

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: p.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.primary.withValues(alpha: 0.35), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête Brandé « Mon Enseigne »
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [p.primary, const Color(0xFF059669)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: p.primary.withValues(alpha: 0.38),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(tradeEmoji, style: const TextStyle(fontSize: 25)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      store.tenantName.toUpperCase(),
                      key: const Key('tenant_name_label'),
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tagline,
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (store.storePhone.trim().isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    '📱 WhatsApp : ${store.storePhone}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF10B981),
                    ),
                  ),
                ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF0EA5E9).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                      color: const Color(0xFF0EA5E9).withValues(alpha: 0.45)),
                ),
                child: Text(
                  '${activeTerm.roleEmoji} ${activeTerm.code} · ${activeTerm.roleShortLabel}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0EA5E9),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: tiles
                .map((t) => Expanded(
                      child: Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(
                            vertical: 7, horizontal: 6),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          children: [
                            Text(t.$1, style: const TextStyle(fontSize: 16)),
                            const SizedBox(height: 2),
                            Text(
                              t.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                key: const Key('change_account_btn'),
                onPressed: store.logoutAccount,
                icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                label: Text(i18n.t('change_account')),
              ),
              OutlinedButton.icon(
                key: const Key('login_settings_btn'),
                onPressed: _openMasterSettings,
                icon: const Icon(Icons.settings_outlined, size: 16),
                label: const Text('Paramétrage'),
              ),
              FilledButton.tonalIcon(
                key: const Key('login_back_office_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor:
                      const Color(0xFF7C3AED).withValues(alpha: 0.16),
                  foregroundColor: const Color(0xFF7C3AED),
                  minimumSize: const Size(160, 52),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _openBackOffice,
                icon: const Icon(Icons.dashboard_customize_rounded, size: 22),
                label: const Text(
                  'Back-Office',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
              ),
              if (!Uri.base.host.toLowerCase().contains('hotel.'))
                FilledButton.tonalIcon(
                  key: const Key('login_kiosk_direct_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        const Color(0xFF0EA5E9).withValues(alpha: 0.16),
                    foregroundColor: const Color(0xFF0EA5E9),
                    minimumSize: const Size(160, 52),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _openKioskDirect,
                  icon: const Icon(Icons.tablet_mac_rounded, size: 22),
                  label: const Text(
                    'Borne Kiosk',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _statusChip(
                store.cloudConnected && !store.accountOffline
                    ? Icons.cloud_done_rounded
                    : Icons.cloud_off_rounded,
                store.cloudConnected && !store.accountOffline
                    ? 'Cloud Connecté'
                    : i18n.t('offline_ready'),
                store.cloudConnected && !store.accountOffline
                    ? p.success
                    : p.warning,
              ),
              _statusChip(
                Icons.verified_user_rounded,
                '${i18n.t('license_ok')} · ${store.license.daysRemaining} ${i18n.t('days_left')}',
                p.success,
              ),
              if (!store.cloudConnected || store.staff.isEmpty)
                ActionChip(
                  avatar: Icon(Icons.sync_rounded, size: 16, color: p.primary),
                  label: Text(
                    store.isLoadingCatalog ? 'Connexion...' : 'Synchroniser Cloud',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: p.primary,
                    ),
                  ),
                  onPressed: store.isLoadingCatalog
                      ? null
                      : () => store.fetchCloudCatalog(),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            (store.tenantCode == 'DEMO' || store.tenantCode == 'FT-1041')
                ? i18n.t('quick_profiles')
                : (Uri.base.host.toLowerCase().contains('hotel.')
                    ? 'Équipe de l\'hôtel'
                    : 'Équipe du restaurant'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: p.textMuted,
            ),
          ),
          const SizedBox(height: 10),
          ...store.staff.where((m) => m.isActive).map((member) {
            final isDemo =
                store.tenantCode == 'DEMO' || store.tenantCode == 'FT-1041';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                key: Key('quick_pin_${member.pinCode}'),
                onTap: isDemo ? () => store.loginWithPin(member.pinCode) : null,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: p.primary.withValues(alpha: 0.18),
                        child: Text(
                          member.name.substring(0, 1),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: p.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              member.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              store.profileForStaff(member)?.name ??
                                  member.role.label(store.lang),
                              style: TextStyle(fontSize: 12, color: p.textMuted),
                            ),
                          ],
                        ),
                      ),
                      if (isDemo)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: p.bg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            'PIN ${member.pinCode}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: p.primary,
                            ),
                          ),
                        )
                      else
                        Icon(Icons.lock_outline_rounded,
                            size: 16, color: p.textMuted),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildPinPad(BuildContext context, PosStore store, PosPalette p) {
    final i18n = store.i18n;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: p.surface.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.primary.withValues(alpha: 0.45), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('badge_login_input'),
                  controller: _badgeCtrl,
                  onSubmitted: (_) => _submitBadge(),
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.badge_outlined, size: 18),
                    labelText: 'Badge magnétique / RFID',
                    hintText: 'Passez le badge...',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const Key('badge_login_btn'),
                onPressed: _submitBadge,
                child: const Text('Badge'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            Uri.base.host.toLowerCase().contains('hotel.')
                ? 'Déverrouillage Réception / Hôtel (PIN)'
                : i18n.t('pin_title'),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: p.textPrimary,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            i18n.t('pin_hint'),
            style: TextStyle(fontSize: 13, color: p.textMuted),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(4, (i) {
              final filled = i < _pin.length;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                margin: const EdgeInsets.symmetric(horizontal: 8),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: filled ? p.primary : p.surfaceAlt,
                  border: Border.all(
                    color: filled ? p.primary : p.border,
                    width: 2,
                  ),
                ),
              );
            }),
          ),
          if ((_error ?? store.sessionLockNotice) != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.danger.withValues(alpha: 0.55)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        (store.lastLoginWasSessionConflict ||
                                store.sessionLockNotice != null)
                            ? Icons.devices_other_rounded
                            : Icons.error_outline_rounded,
                        color: p.danger,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error ?? store.sessionLockNotice!,
                          style: TextStyle(
                            color: p.danger,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (store.lastLoginWasSessionConflict ||
                      store.sessionLockNotice != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed:
                          _submitting ? null : _forceTakeoverWithManagerPin,
                      icon: const Icon(Icons.logout_rounded, size: 15),
                      label: const Text(
                        'Forcer la déconnexion de l\'autre poste',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.danger,
                        side: BorderSide(color: p.danger),
                        padding: const EdgeInsets.symmetric(
                            vertical: 8, horizontal: 10),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.35,
              children: [
                ...['1', '2', '3', '4', '5', '6', '7', '8', '9'].map(
                  (d) => _keyBtn(d, p, () => _appendDigit(d)),
                ),
                _keyBtn('C', p, _clear, isMuted: true),
                _keyBtn('0', p, () => _appendDigit('0')),
                _keyBtn('⌫', p, _backspace, isMuted: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _keyBtn(String label, PosPalette p, VoidCallback onTap,
      {bool isMuted = false}) {
    return Material(
      color: isMuted ? p.bg : p.surfaceAlt,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: Key('pin_key_$label'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: isMuted ? p.textMuted : p.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusChip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
