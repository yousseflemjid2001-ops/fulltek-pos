import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

List<String> _splitCsvLine(String line) {
  final sep = line.contains('\t')
      ? '\t'
      : (line.contains(';') ? ';' : ',');
  return line
      .split(sep)
      .map((c) => c.trim().replaceAll(RegExp(r'^"+|"+$'), '').trim())
      .toList();
}

double _parseAmount(String raw) {
  final clean = raw
      .replaceAll('MRU', '')
      .replaceAll('mru', '')
      .replaceAll('\u00A0', '')
      .replaceAll(' ', '')
      .replaceAll(',', '.')
      .trim();
  return double.tryParse(clean) ?? 0.0;
}

bool _looksLikeHeader(List<String> cols) {
  if (cols.isEmpty) return false;
  final first = cols.first.toLowerCase();
  return first == 'nom' ||
      first == 'client' ||
      first == 'fournisseur' ||
      first == 'name' ||
      first.contains('raison sociale') ||
      first.contains('nom client') ||
      first.contains('nom fournisseur');
}

/// Modale d'importation en masse des Clients (Compte 411) depuis Excel / CSV
/// incluant leurs Soldes Initiaux Débit (Créance) et Crédit (Avance / Prépayé).
Future<int> showImportClientsCsvDialog(
  BuildContext context,
  PosStore store,
) async {
  final p = FullTekThemes.paletteOf(context);
  final ctrl = TextEditingController();
  bool importing = false;
  int importedCount = 0;

  List<({
    String name,
    String phone,
    String accountRef,
    double creditLimit,
    double debitDue,
    double creditAdvance,
    int termDays,
    bool isDuplicate,
  })> parseRows(String raw) {
    final existingNames = store.karniCustomers
        .map((c) => c.name.trim().toLowerCase())
        .toSet();
    final existingPhones = store.karniCustomers
        .map((c) => c.phone.replaceAll(RegExp(r'\s+'), ''))
        .where((ph) => ph.isNotEmpty)
        .toSet();
    final out = <({
      String name,
      String phone,
      String accountRef,
      double creditLimit,
      double debitDue,
      double creditAdvance,
      int termDays,
      bool isDuplicate,
    })>[];
    final seenNames = <String>{};

    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final cols = _splitCsvLine(line);
      if (cols.isEmpty || cols[0].isEmpty || _looksLikeHeader(cols)) continue;

      final name = cols[0];
      final phone = cols.length > 1 ? cols[1] : '';
      final accountRef = cols.length > 2 ? cols[2] : '';
      final creditLimit = cols.length > 3 && cols[3].isNotEmpty
          ? _parseAmount(cols[3]).clamp(0.0, 1e12)
          : 50000.0;
      double debitDue = cols.length > 4 ? _parseAmount(cols[4]) : 0.0;
      double creditAdvance = cols.length > 5 ? _parseAmount(cols[5]) : 0.0;
      // Si l'utilisateur met un solde négatif en colonne Débit (ex: -5000), on le bascule en Crédit/Avance !
      if (debitDue < 0) {
        creditAdvance += debitDue.abs();
        debitDue = 0.0;
      }
      final termDays = cols.length > 6 && cols[6].isNotEmpty
          ? (int.tryParse(cols[6].replaceAll(RegExp(r'[^0-9]'), '')) ?? 30)
          : 30;

      final normName = name.toLowerCase();
      final normPhone = phone.replaceAll(RegExp(r'\s+'), '');
      final dup = existingNames.contains(normName) ||
          seenNames.contains(normName) ||
          (normPhone.isNotEmpty && existingPhones.contains(normPhone));
      seenNames.add(normName);

      out.add((
        name: name,
        phone: phone,
        accountRef: accountRef,
        creditLimit: creditLimit <= 0 ? 50000.0 : creditLimit,
        debitDue: debitDue.clamp(0.0, 1e12),
        creditAdvance: creditAdvance.clamp(0.0, 1e12),
        termDays: termDays.clamp(0, 365),
        isDuplicate: dup,
      ));
    }
    return out;
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final rows = parseRows(ctrl.text);
        final validRows = rows.where((r) => !r.isDuplicate).toList();
        final dupCount = rows.length - validRows.length;
        final totDebit =
            validRows.fold<double>(0, (s, r) => s + r.debitDue);
        final totCredit =
            validRows.fold<double>(0, (s, r) => s + r.creditAdvance);

        return AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.upload_file_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '📥 Importer Clients (411) + Soldes Débit / Crédit',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Migrez instantanément les comptes Clients d’un autre logiciel (Innova, Excel, CSV) avec leurs soldes initiaux Débit (Créances) et Crédit (Avances).',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          const tpl =
                              'Nom;Telephone;Compte411;PlafondCredit;SoldeDebit_Creance_MRU;SoldeCredit_Avance_MRU;DelaiJours\n'
                              'RESTAURANT DOMINOS;+222 36 11 22 33;411001;100000;12500;0;30\n'
                              'HOTEL MONOTEL;+222 46 55 66 77;411002;200000;0;8000;45\n';
                          downloadTextFile(
                            'modele_import_clients_fulltek.csv',
                            tpl,
                          );
                        },
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('Télécharger Modèle Excel (.csv)'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final txt = await pickTextFile(accept: '.csv,.txt');
                          if (txt != null && txt.trim().isNotEmpty) {
                            ctrl.text = txt;
                            setDlg(() {});
                          }
                        },
                        icon: const Icon(Icons.folder_open_rounded, size: 16),
                        label: const Text('Charger un fichier .CSV'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: p.surfaceAlt,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.border),
                    ),
                    child: Text(
                      'Colonnes (séparateur ; , ou Tab Excel) :\nNom ; Téléphone ; Compte 411 ; Plafond Crédit ; Solde Débit (Créance MRU) ; Solde Crédit (Avance MRU) ; Délai (jours)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ctrl,
                    maxLines: 7,
                    onChanged: (_) => setDlg(() {}),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    decoration: const InputDecoration(
                      hintText:
                          'Collez ici vos lignes Excel / CSV...\nEx: SOCIETE AL BARAKA;36123456;411010;150000;25000;0;30',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: validRows.isNotEmpty
                          ? const Color(0xFF10B981).withValues(alpha: 0.12)
                          : p.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: validRows.isNotEmpty
                            ? const Color(0xFF10B981).withValues(alpha: 0.45)
                            : p.border,
                      ),
                    ),
                    child: Text(
                      rows.isEmpty
                          ? 'Aucune ligne détectée — chargez un fichier CSV ou collez depuis Excel.'
                          : '✅ ${validRows.length} client(s) prêt(s) à importer'
                              '${dupCount > 0 ? ' · ⚠️ $dupCount doublon(s) ignoré(s)' : ''}\n'
                              '• Total Débit (Créances 411) : ${totDebit.toStringAsFixed(0)} MRU\n'
                              '• Total Crédit (Avances) : ${totCredit.toStringAsFixed(0)} MRU',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: importing ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              onPressed: (importing || validRows.isEmpty)
                  ? null
                  : () {
                      setDlg(() => importing = true);
                      for (final r in validRows) {
                        store.addQuickKarniCustomer(
                          name: r.name,
                          phone: r.phone,
                          accountRef: r.accountRef,
                          accountType: r.creditAdvance > 0 && r.debitDue == 0
                              ? 'PREPAID'
                              : 'POSTPAID',
                          prepaidBalanceMru: r.creditAdvance,
                          balanceDueMru: r.debitDue,
                          creditLimitMru: r.creditLimit,
                          paymentTermDays: r.termDays,
                        );
                        importedCount++;
                      }
                      Navigator.of(ctx).pop();
                    },
              icon: const Icon(Icons.check_circle_rounded, size: 17),
              label: Text('Importer ${validRows.length} Client(s)'),
            ),
          ],
        );
      },
    ),
  );
  ctrl.dispose();
  return importedCount;
}

/// Modale d'importation en masse des Fournisseurs (Compte 401) depuis Excel / CSV
/// incluant leur Solde Initial (Dette Fournisseur / Crédit 401 en MRU).
Future<int> showImportSuppliersCsvDialog(
  BuildContext context,
  PosStore store,
) async {
  final p = FullTekThemes.paletteOf(context);
  final ctrl = TextEditingController();
  bool importing = false;
  int importedCount = 0;

  List<({
    String name,
    String phone,
    String category,
    String nif,
    String address,
    double balanceDue,
    String notes,
    bool isDuplicate,
  })> parseRows(String raw) {
    final existingNames = store.restoSuppliers
        .map((s) => s.name.trim().toLowerCase())
        .toSet();
    final existingPhones = store.restoSuppliers
        .map((s) => s.phone.replaceAll(RegExp(r'\s+'), ''))
        .where((ph) => ph.isNotEmpty)
        .toSet();
    final out = <({
      String name,
      String phone,
      String category,
      String nif,
      String address,
      double balanceDue,
      String notes,
      bool isDuplicate,
    })>[];
    final seenNames = <String>{};

    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final cols = _splitCsvLine(line);
      if (cols.isEmpty || cols[0].isEmpty || _looksLikeHeader(cols)) continue;

      final name = cols[0];
      final phone = cols.length > 1 ? cols[1] : '';
      final category =
          cols.length > 2 && cols[2].isNotEmpty ? cols[2] : 'Alimentaire';
      final nif = cols.length > 3 ? cols[3] : '';
      final address = cols.length > 4 ? cols[4] : '';
      final balanceDue = cols.length > 5 ? _parseAmount(cols[5]) : 0.0;
      final notes = cols.length > 6 ? cols[6] : '';

      final normName = name.toLowerCase();
      final normPhone = phone.replaceAll(RegExp(r'\s+'), '');
      final dup = existingNames.contains(normName) ||
          seenNames.contains(normName) ||
          (normPhone.isNotEmpty && existingPhones.contains(normPhone));
      seenNames.add(normName);

      out.add((
        name: name,
        phone: phone,
        category: category,
        nif: nif,
        address: address,
        balanceDue: balanceDue,
        notes: notes,
        isDuplicate: dup,
      ));
    }
    return out;
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final rows = parseRows(ctrl.text);
        final validRows = rows.where((r) => !r.isDuplicate).toList();
        final dupCount = rows.length - validRows.length;
        final totDebt =
            validRows.fold<double>(0, (s, r) => s + r.balanceDue);

        return AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.upload_file_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '📥 Importer Fournisseurs (401) + Soldes Initiaux',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Importez tous les Fournisseurs depuis un autre logiciel (Innova, Excel, CSV) avec leurs dettes / soldes initiaux en MRU.',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          const tpl =
                              'Nom;Telephone;Categorie;NIF;Adresse;SoldeInitial_Dette_MRU;Notes\n'
                              'BON CHOIX DISTRIBUTION;+222 36 22 33 44;Alimentaire;NIF-00123;Tevragh Zeina;45000;Livraison mardi\n'
                              'TIJIRIT BOISSONS;+222 46 88 99 00;Boissons;NIF-00456;Ksar;18500;Paiement 30j\n';
                          downloadTextFile(
                            'modele_import_fournisseurs_fulltek.csv',
                            tpl,
                          );
                        },
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('Télécharger Modèle Excel (.csv)'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final txt = await pickTextFile(accept: '.csv,.txt');
                          if (txt != null && txt.trim().isNotEmpty) {
                            ctrl.text = txt;
                            setDlg(() {});
                          }
                        },
                        icon: const Icon(Icons.folder_open_rounded, size: 16),
                        label: const Text('Charger un fichier .CSV'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: p.surfaceAlt,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.border),
                    ),
                    child: Text(
                      'Colonnes (séparateur ; , ou Tab Excel) :\nNom ; Téléphone ; Catégorie ; NIF ; Adresse ; Solde Initial Dette (MRU) ; Notes',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ctrl,
                    maxLines: 7,
                    onChanged: (_) => setDlg(() {}),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    decoration: const InputDecoration(
                      hintText:
                          'Collez ici vos lignes Excel / CSV...\nEx: GROSSISTE ALIMENTAIRE;36554433;Alimentaire;;Nouakchott;32000;Solde reprise',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: validRows.isNotEmpty
                          ? const Color(0xFF10B981).withValues(alpha: 0.12)
                          : p.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: validRows.isNotEmpty
                            ? const Color(0xFF10B981).withValues(alpha: 0.45)
                            : p.border,
                      ),
                    ),
                    child: Text(
                      rows.isEmpty
                          ? 'Aucune ligne détectée — chargez un fichier CSV ou collez depuis Excel.'
                          : '✅ ${validRows.length} fournisseur(s) prêt(s) à importer'
                              '${dupCount > 0 ? ' · ⚠️ $dupCount doublon(s) ignoré(s)' : ''}\n'
                              '• Total Soldes Initiaux (Dettes 401) : ${totDebt.toStringAsFixed(0)} MRU',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: importing ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton.icon(
              onPressed: (importing || validRows.isEmpty)
                  ? null
                  : () async {
                      setDlg(() => importing = true);
                      for (final r in validRows) {
                        final err = await store.saveRestoSupplier(
                          name: r.name,
                          phone: r.phone,
                          category: r.category,
                          nif: r.nif,
                          address: r.address,
                          balanceDueMru: r.balanceDue,
                          notes: r.notes,
                        );
                        if (err == null) importedCount++;
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
              icon: importing
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check_circle_rounded, size: 17),
              label: Text(importing
                  ? 'Importation en cours...'
                  : 'Importer ${validRows.length} Fournisseur(s)'),
            ),
          ],
        );
      },
    ),
  );
  ctrl.dispose();
  return importedCount;
}
