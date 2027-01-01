import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../state/pos_store.dart';

/// Vérifie si l'opérateur actif possède [permission].
/// - Si OUI : retourne `true` immédiatement (0 friction).
/// - Si NON (ex. poste ouvert en session Caissier) : demande le PIN d'un
///   responsable (Propriétaire / Master / Manager / profil autorisé).
Future<bool> ensurePermissionOrPin(
  BuildContext context,
  PosStore store, {
  required PosPermission permission,
  required String actionTitle,
}) async {
  if (store.canCurrent(permission)) return true;

  final pinCtrl = TextEditingController();
  bool authorized = false;

  bool verifyPin(String rawPin) {
    final pin = rawPin.trim();
    if (pin.isEmpty) return false;
    return store.staff.any(
      (s) =>
          s.isActive &&
          s.pinCode == pin &&
          (s.role == PosRole.owner || store.staffCan(s, permission)),
    );
  }

  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.lock_outline_rounded, color: Color(0xFF0EA5E9)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'PIN requis — $actionTitle',
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Le profil connecté (${store.currentStaff?.name ?? 'Caisse'}) ne dispose pas du droit « ${permission.labelFr} ». Saisissez un PIN Propriétaire / Manager autorisé :',
              style: const TextStyle(fontSize: 12.5, color: Colors.blueGrey),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Code PIN Propriétaire / Manager',
                prefixIcon: Icon(Icons.pin_outlined),
              ),
              onSubmitted: (_) {
                Navigator.of(ctx).pop(verifyPin(pinCtrl.text));
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(null),
          child: Text(store.i18n.t('cancel')),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(ctx).pop(verifyPin(pinCtrl.text)),
          child: const Text('Autoriser'),
        ),
      ],
    ),
  );
  pinCtrl.dispose();
  authorized = res == true;
  if (res == false && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Colors.redAccent,
        content: Text('⛔ PIN invalide ou non autorisé pour : $actionTitle'),
      ),
    );
  }
  return authorized;
}
