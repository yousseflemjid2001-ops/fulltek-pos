import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/receipt_formatter.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// Module Bureautique ERP : Paie Employés (Compte 421), Avances Multiples & Prêts Cumulés.
class PayrollHrView extends StatefulWidget {
  final PosStore store;

  const PayrollHrView({super.key, required this.store});

  @override
  State<PayrollHrView> createState() => _PayrollHrViewState();
}

class _PayrollHrViewState extends State<PayrollHrView> {
  String _search = '';
  String? _filterEmpId;
  int _subTab = 0; // 0 = Tableau Paie Mois, 1 = Journal Avances/Prêts/Salaires
  bool _syncingCloud = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => widget.store.refreshErpFinancialState());
  }

  Future<void> _manualCloudSync() async {
    if (_syncingCloud) return;
    setState(() => _syncingCloud = true);
    final ok = await widget.store.refreshErpFinancialState();
    if (!mounted) return;
    setState(() => _syncingCloud = false);
    _toast(ok
        ? '✅ Paie, avances & prêts synchronisés avec le Cloud (${widget.store.payrollEmployees.length} employé(s)).'
        : '⚠️ Mode hors-ligne — données sécurisées localement.');
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _fmtDate(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    final hh = d.hour.toString().padLeft(2, '0');
    final mn = d.minute.toString().padLeft(2, '0');
    return '$dd/$mm/${d.year} $hh:$mn';
  }

  String _fmtMoney(double v) => '${v.toStringAsFixed(0)} MRU';
  String _csvEsc(String v) => '"${v.replaceAll('"', '""')}"';

  // ── Exports & Impressions A4/A5 ─────────────────────────────────────────────

  void _exportPayrollCsv(PosStore store) {
    final buf = StringBuffer('\uFEFF');
    buf.writeln(
        'Compte 421;Employe;Poste;Telephone;Salaire Base;Primes;Nb Avances;Avances Mois;Echeance Pret Mois;Net a Payer;Reste Pret Apres Paie;Encours Total Prets;Dernier Mois Paye');
    for (final e in store.payrollEmployees) {
      final advCnt = store.employeeAdvanceCountThisMonth(e.id);
      buf.writeln([
        _csvEsc(e.accountRef),
        _csvEsc(e.name),
        _csvEsc(e.roleLabel),
        _csvEsc(e.phone),
        e.baseSalaryMru.toStringAsFixed(0),
        e.monthlyBonusMru.toStringAsFixed(0),
        advCnt,
        e.currentMonthAdvancesMru.toStringAsFixed(0),
        e.effectiveMonthlyLoanInstallmentMru.toStringAsFixed(0),
        e.remainingMonthlyAvailableMru.toStringAsFixed(0),
        e.remainingLoanAfterMonthlyPayMru.toStringAsFixed(0),
        e.totalOutstandingLoansMru.toStringAsFixed(0),
        _csvEsc(e.lastPaidMonth),
      ].join(';'));
    }
    final ok = downloadTextFile(
        'FullTek_Paie_${store.currentMonthKey}.csv', buf.toString());
    _toast(ok
        ? '📊 Export Excel (CSV) de la paie téléchargé.'
        : 'Export disponible sur la version Web/Desktop.');
  }

  void _exportPayrollPdf(PosStore store) {
    double sumBase = 0;
    double sumBonus = 0;
    double sumDed = 0;
    double sumAdv = 0;
    double sumLoanInst = 0;
    double sumNet = 0;
    double sumRemLoan = 0;

    final rows = store.payrollEmployees.map((e) {
      final advCnt = store.employeeAdvanceCountThisMonth(e.id);
      final advTxt = e.currentMonthAdvancesMru > 0
          ? '-${e.currentMonthAdvancesMru.toStringAsFixed(0)}${advCnt > 0 ? ' (${advCnt}x)' : ''}'
          : '0';
      final netVal =
          e.remainingMonthlyAvailableMru > 0 ? e.remainingMonthlyAvailableMru : 0.0;
      final isPaid = e.lastPaidMonth == store.currentMonthKey;

      sumBase += e.baseSalaryMru;
      sumBonus += e.monthlyBonusMru;
      sumDed += e.monthlyDeductionMru;
      sumAdv += e.currentMonthAdvancesMru;
      sumLoanInst += e.effectiveMonthlyLoanInstallmentMru;
      sumNet += netVal;
      sumRemLoan += e.remainingLoanAfterMonthlyPayMru;

      return '''
      <tr>
        <td><b>${e.accountRef}</b></td>
        <td><b>${e.name}</b><br/><small style="color:#64748b">${e.roleLabel}</small></td>
        <td style="text-align:right">${e.baseSalaryMru.toStringAsFixed(0)}</td>
        <td style="text-align:right;color:#059669">${e.monthlyBonusMru > 0 ? '+${e.monthlyBonusMru.toStringAsFixed(0)}' : '0'}</td>
        <td style="text-align:right;color:#dc2626">${e.monthlyDeductionMru > 0 ? '-${e.monthlyDeductionMru.toStringAsFixed(0)}' : '0'}</td>
        <td style="text-align:right;color:#dc2626">$advTxt</td>
        <td style="text-align:right;color:#d97706">${e.effectiveMonthlyLoanInstallmentMru > 0 ? '-${e.effectiveMonthlyLoanInstallmentMru.toStringAsFixed(0)}' : '0'}</td>
        <td style="text-align:right;font-weight:900;color:#059669">${netVal.toStringAsFixed(0)} MRU</td>
        <td style="text-align:right">${e.remainingLoanAfterMonthlyPayMru.toStringAsFixed(0)} MRU</td>
        <td style="text-align:center;font-weight:700;color:${isPaid ? '#059669' : '#d97706'}">${isPaid ? 'PAYÉ' : 'EN ATTENTE'}</td>
      </tr>''';
    }).join();

    final html = '''
      <style>@page { size: A4 landscape; margin: 12mm; }</style>
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:10px;">
        <div style="display:flex;justify-content:space-between;align-items:flex-end;border-bottom:2px solid #0f172a;padding-bottom:8px;margin-bottom:12px;">
          <div>
            <h2 style="margin:0;">${store.tenantName} — État Mensuel des Salaires (${store.currentMonthKey})</h2>
            <div style="font-size:11px;color:#475569;margin-top:3px;">${store.storeAddress} ${store.storePhone}</div>
          </div>
          <div style="text-align:right;font-size:11px;color:#475569;">
            <div><b>Effectif :</b> ${store.payrollEmployees.length} employé(s)</div>
            <div>Édité le ${_fmtDate(DateTime.now())}</div>
          </div>
        </div>
        <table border="1" cellspacing="0" cellpadding="6" style="width:100%;border-collapse:collapse;font-size:11px;">
          <thead style="background:#e2e8f0;color:#0f172a;font-weight:800;">
            <tr>
              <th>Compte</th>
              <th>Employé</th>
              <th style="text-align:right">Salaire Base</th>
              <th style="text-align:right">Primes</th>
              <th style="text-align:right">Retenues</th>
              <th style="text-align:right">Avances Mois</th>
              <th style="text-align:right">Échéance Prêt</th>
              <th style="text-align:right">Net à Payer</th>
              <th style="text-align:right">Reste Prêt Après Paie</th>
              <th style="text-align:center">Statut</th>
            </tr>
          </thead>
          <tbody>$rows</tbody>
          <tfoot style="background:#f1f5f9;font-weight:900;">
            <tr>
              <td colspan="2">TOTAUX GÉNÉRAUX (${store.payrollEmployees.length} salariés)</td>
              <td style="text-align:right">${sumBase.toStringAsFixed(0)}</td>
              <td style="text-align:right;color:#059669">+${sumBonus.toStringAsFixed(0)}</td>
              <td style="text-align:right;color:#dc2626">-${sumDed.toStringAsFixed(0)}</td>
              <td style="text-align:right;color:#dc2626">-${sumAdv.toStringAsFixed(0)}</td>
              <td style="text-align:right;color:#d97706">-${sumLoanInst.toStringAsFixed(0)}</td>
              <td style="text-align:right;color:#059669">${sumNet.toStringAsFixed(0)} MRU</td>
              <td style="text-align:right">${sumRemLoan.toStringAsFixed(0)} MRU</td>
              <td style="text-align:center">—</td>
            </tr>
          </tfoot>
        </table>
        <div style="display:flex;justify-content:space-between;gap:24px;margin-top:24px;font-size:11px;">
          <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:62px;border-radius:6px;"><b>Visa Direction / Gérant :</b></div>
          <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:62px;border-radius:6px;"><b>Visa Comptabilité / Caisse :</b></div>
        </div>
      </div>
    ''';
    printReportA4Html('Etat Salaires ${store.currentMonthKey}', html);
  }

  void _printPayrollVoucherA4OrA5(
    PosStore store,
    PayrollTransaction tx,
    PayrollEmployee emp, {
    bool isA5 = false,
  }) {
    final pageCss = isA5
        ? '<style>@page { size: A5 portrait; margin: 10mm; }</style>'
        : '<style>@page { size: A4 portrait; margin: 14mm; }</style>';
    final title = switch (tx.type) {
      'ADVANCE' => 'BON D\'AVANCE SUR SALAIRE (421)',
      'LOAN_CONSOLIDATED' => 'AVENANT PRÊT EMPLOYÉ CONSOLIDÉ (421)',
      'LOAN_NEW' => 'BON DE PRÊT EMPLOYÉ (421)',
      _ => 'BULLETIN & REÇU DE PAIE MENSUEL (421)',
    };
    final html = '''
      $pageCss
      <div style="font-family:Arial,sans-serif;color:#0f172a;padding:10px;max-width:${isA5 ? '520px' : '740px'};">
        <div style="border-bottom:2px solid #0f766e;padding-bottom:8px;margin-bottom:12px;display:flex;justify-content:space-between;">
          <div>
            <h2 style="margin:0;">${store.tenantName}</h2>
            <div style="font-size:11px;color:#475569;">${store.storeAddress} ${store.storePhone}</div>
          </div>
          <div style="font-size:11px;color:#64748b;">Le ${_fmtDate(tx.createdAt.toLocal())}</div>
        </div>
        <div style="background:#f0fdfa;border:1px solid #99f6e4;padding:10px 14px;border-radius:8px;margin-bottom:12px;display:flex;justify-content:space-between;align-items:center;">
          <div>
            <div style="font-size:15px;font-weight:900;color:#065f46;">$title</div>
            <div style="font-size:11px;color:#047857;">Pièce : <b>${tx.id}</b> · Format ${isA5 ? 'A5' : 'A4'}</div>
          </div>
          <div style="font-size:20px;font-weight:900;color:#059669;">${tx.amountMru.toStringAsFixed(0)} MRU</div>
        </div>
        <table border="1" cellspacing="0" cellpadding="7" style="width:100%;border-collapse:collapse;font-size:12px;">
          <tr><td style="width:40%;background:#f8fafc;"><b>Salarié (421)</b></td><td><b>${emp.accountRef}</b> — ${emp.name} (${emp.roleLabel})</td></tr>
          <tr><td style="background:#f8fafc;"><b>Compte Trésorerie Source</b></td><td><b>${tx.treasuryAccount}</b></td></tr>
          <tr><td style="background:#f8fafc;"><b>Salaire Base / Mois</b></td><td>${emp.baseSalaryMru.toStringAsFixed(0)} MRU</td></tr>
          <tr><td style="background:#f8fafc;"><b>Cumul Avances Mois</b></td><td>${emp.currentMonthAdvancesMru.toStringAsFixed(0)} MRU</td></tr>
          <tr><td style="background:#f8fafc;"><b>Encours Total Prêts Restant</b></td><td><b>${emp.totalOutstandingLoansMru.toStringAsFixed(0)} MRU</b> (Mensualité : ${emp.effectiveMonthlyLoanInstallmentMru.toStringAsFixed(0)} MRU)</td></tr>
          <tr><td style="background:#f8fafc;"><b>Reste Net Disponible Mois</b></td><td><b>${emp.remainingMonthlyAvailableMru.toStringAsFixed(0)} MRU</b></td></tr>
          ${tx.note.isNotEmpty ? '<tr><td style="background:#f8fafc;"><b>Détail / Note</b></td><td>${tx.note}</td></tr>' : ''}
        </table>
        <div style="display:flex;justify-content:space-between;gap:18px;margin-top:24px;font-size:11px;">
          <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:66px;border-radius:6px;"><b>Signature Employé (${emp.name}) :</b></div>
          <div style="flex:1;border:1px dashed #94a3b8;padding:10px;height:66px;border-radius:6px;"><b>Signature Direction :</b></div>
        </div>
      </div>
    ''';
    printReportA4Html('${tx.id} - ${emp.name}', html);
  }

  // ── Dialogs ─────────────────────────────────────────────────────────────────

  Future<void> _showEmployeeFormDialog(PosStore store,
      {PayrollEmployee? existing}) async {
    final p = FullTekThemes.paletteOf(context);
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final roleCtrl =
        TextEditingController(text: existing?.roleLabel ?? 'Cuisinier / Staff');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final salaryCtrl = TextEditingController(
        text: existing != null ? existing.baseSalaryMru.toStringAsFixed(0) : '');
    final bonusCtrl = TextEditingController(
        text:
            existing != null ? existing.monthlyBonusMru.toStringAsFixed(0) : '0');
    final privPctCtrl = TextEditingController(
        text: existing != null && existing.privilegeDiscountPercent > 0
            ? existing.privilegeDiscountPercent.toStringAsFixed(
                existing.privilegeDiscountPercent % 1 == 0 ? 0 : 1)
            : '0');
    bool enforceSalaryCap = existing?.enforceSalaryCap ?? true;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Text(existing == null
              ? '👨‍💼 Nouvel Employé Paie (421)'
              : '✏️ Modifier ${existing.name} (${existing.accountRef})'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Nom complet *', isDense: true),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: roleCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Poste / Fonction', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Téléphone', isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: salaryCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Salaire mensuel de base (MRU) *',
                              suffixText: 'MRU',
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: bonusCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Primes ce mois (MRU)',
                              suffixText: 'MRU',
                              isDense: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: privPctCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: '⭐ Remise Privilège Employé (%)',
                      hintText: 'Ex: 10, 20, 30 (appliquée auto en caisse)',
                      suffixText: '%',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '🔒 Limitation plafond salaire active',
                      style:
                          TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      enforceSalaryCap
                          ? 'Activé : bloque automatiquement tout achat/avance dépassant son salaire net disponible.'
                          : 'Désactivé (ex: Gérant / Direction) : cet employé peut dépasser son salaire mensuel.',
                      style: const TextStyle(fontSize: 11),
                    ),
                    value: enforceSalaryCap,
                    onChanged: (v) => setD(() => enforceSalaryCap = v),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 12)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler')),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) {
                  setD(() => err = 'Nom requis.');
                  return;
                }
                final sal = double.tryParse(salaryCtrl.text.trim()) ?? 0;
                if (sal <= 0) {
                  setD(() => err = 'Salaire invalide.');
                  return;
                }
                store.upsertPayrollEmployee(
                  existingId: existing?.id,
                  name: nameCtrl.text.trim(),
                  roleLabel: roleCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  baseSalaryMru: sal,
                  monthlyBonusMru:
                      double.tryParse(bonusCtrl.text.trim()) ?? 0,
                  privilegeDiscountPercent:
                      double.tryParse(privPctCtrl.text.trim().replaceAll(',', '.')) ?? 0,
                  enforceSalaryCap: enforceSalaryCap,
                );
                Navigator.of(ctx).pop();
                _toast('✅ Fiche employé enregistrée.');
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    roleCtrl.dispose();
    phoneCtrl.dispose();
    salaryCtrl.dispose();
    bonusCtrl.dispose();
    privPctCtrl.dispose();
  }

  Future<void> _showAdvanceDialog(
      PosStore store, PayrollEmployee emp) async {
    final p = FullTekThemes.paletteOf(context);
    final balances = store.computeTreasuryBalances();
    final amtCtrl = TextEditingController();
    final instCtrl = TextEditingController(text: '2000');
    final noteCtrl = TextEditingController();
    bool convertOverflowToLoan = false;
    String treasuryAcc = 'Caisse Centrale';
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
          final afterAvail = emp.remainingMonthlyAvailableMru - amt;
          final availableNow = emp.remainingMonthlyAvailableMru > 0
              ? emp.remainingMonthlyAvailableMru
              : 0.0;
          final overflowAmt =
              (amt - availableNow) > 0 ? (amt - availableNow) : 0.0;

          void submit({bool printA4 = false, bool print80 = false}) async {
            if (amt <= 0) {
              setD(() => err = 'Saisissez un montant valide.');
              return;
            }
            if (emp.enforceSalaryCap &&
                !convertOverflowToLoan &&
                overflowAmt > 0.01) {
              setD(() => err =
                  '⛔ Plafond salaire dépassé ! Disponible ce mois : ${availableNow.toStringAsFixed(0)} MRU (Avance demandée : ${amt.toStringAsFixed(0)} MRU). Réduisez le montant ou activez « Convertir le surplus en Prêt ».');
              return;
            }
            final treasErr =
                store.checkTreasurySufficientForPayout(treasuryAcc, amt);
            if (treasErr != null) {
              setD(() => err = treasErr);
              return;
            }
            PayrollTransaction? tx;
            if (convertOverflowToLoan && overflowAmt > 0.01) {
              final inst = double.tryParse(instCtrl.text.trim()) ?? 2000;
              if (availableNow > 0.01) {
                store.recordEmployeeAdvance(
                  employeeId: emp.id,
                  amountMru: availableNow,
                  treasuryAccount: treasuryAcc,
                  note:
                      '${noteCtrl.text.trim().isNotEmpty ? '${noteCtrl.text.trim()} · ' : ''}Part avance sur salaire dispo',
                );
              }
              tx = store.recordEmployeeLoan(
                employeeId: emp.id,
                amountMru: overflowAmt,
                monthlyInstallmentMru: inst > 0 ? inst : overflowAmt,
                consolidateWithExisting: true,
                treasuryAccount: treasuryAcc,
                note:
                    '${noteCtrl.text.trim().isNotEmpty ? '${noteCtrl.text.trim()} · ' : ''}Surplus avance converti en prêt',
              );
            } else {
              tx = store.recordEmployeeAdvance(
                employeeId: emp.id,
                amountMru: amt,
                treasuryAccount: treasuryAcc,
                note: noteCtrl.text.trim(),
              );
            }
            if (tx == null) return;
            final updated =
                store.payrollEmployees.firstWhere((e) => e.id == emp.id);
            Navigator.of(ctx).pop();
            _toast(convertOverflowToLoan && overflowAmt > 0.01
                ? '✅ Versé ${amt.toStringAsFixed(0)} MRU à ${emp.name} (dont ${overflowAmt.toStringAsFixed(0)} MRU convertis en Prêt).'
                : '✅ Avance ${amt.toStringAsFixed(0)} MRU accordée à ${emp.name} ($treasuryAcc).');
            if (printA4) {
              _printPayrollVoucherA4OrA5(store, tx, updated, isA5: true);
            } else if (print80) {
              final ticket = [
                '====================================',
                '     BON D\'AVANCE / PRET EMPLOYE',
                '          ${store.tenantName}',
                '------------------------------------',
                'Piece: ${tx.id}',
                'Employe: ${emp.accountRef} - ${emp.name}',
                'Source: $treasuryAcc',
                '------------------------------------',
                'Montant verse:          ${ReceiptFormatter.formatMru(amt)}',
                'Cumul avances mois:     ${ReceiptFormatter.formatMru(updated.currentMonthAdvancesMru)}',
                'Reste salaire dispo:    ${ReceiptFormatter.formatMru(updated.remainingMonthlyAvailableMru)}',
                'Encours pret restant:   ${ReceiptFormatter.formatMru(updated.totalOutstandingLoansMru)}',
                '------------------------------------',
                'Signature Employe :',
                '',
                '______________________________',
                '====================================',
              ].join('\n');
              await store.sendDirectPrintJob(
                  stationKey: 'CAISSE', text: ticket);
            }
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Text('💵 Donner Avance — ${emp.name} (${emp.accountRef})'),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.teal.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              'Salaire Base : ${_fmtMoney(emp.baseSalaryMru)} · Avances déjà prises ce mois : ${_fmtMoney(emp.currentMonthAdvancesMru)}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text(
                              'Retenue Prêt du mois : ${_fmtMoney(emp.effectiveMonthlyLoanInstallmentMru)} · DISPONIBLE RESTANT : ${_fmtMoney(emp.remainingMonthlyAvailableMru)}',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: Colors.teal)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amtCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setD(() => err = null),
                      decoration: const InputDecoration(
                        labelText: 'Montant de l\'avance (MRU) *',
                        suffixText: 'MRU',
                        isDense: true,
                      ),
                    ),
                    if (amt > 0 && afterAvail < 0) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.orange),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '⚠️ Alerte Dépassement : cette avance dépasse le disponible du mois de ${overflowAmt.toStringAsFixed(0)} MRU.',
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.orangeAccent),
                            ),
                            const SizedBox(height: 6),
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              value: convertOverflowToLoan,
                              onChanged: (v) =>
                                  setD(() => convertOverflowToLoan = v),
                              title: Text(
                                '🔄 Convertir le surplus (${overflowAmt.toStringAsFixed(0)} MRU) en Prêt',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (convertOverflowToLoan) ...[
                              const SizedBox(height: 4),
                              TextField(
                                controller: instCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Mensualité de retenue du prêt (MRU/mois)',
                                  suffixText: 'MRU',
                                  isDense: true,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Text('Source de Trésorerie débitée :',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.store.dynamicTreasuryAccounts.map((acc) {
                        final bal = balances[acc] ?? 0;
                        return ChoiceChip(
                          label: Text('$acc (${bal.toStringAsFixed(0)})',
                              style: const TextStyle(fontSize: 11)),
                          selected: treasuryAcc == acc,
                          onSelected: (_) => setD(() => treasuryAcc = acc),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Motif / Note (optionnel)',
                          isDense: true),
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(err!,
                          style: const TextStyle(
                              color: Colors.redAccent, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler')),
              OutlinedButton(
                onPressed: () => submit(print80: true),
                child: const Text('Valider & Ticket 80mm'),
              ),
              OutlinedButton(
                onPressed: () => submit(printA4: true),
                child: const Text('Valider & Bon A5'),
              ),
              FilledButton(
                onPressed: () => submit(),
                child: const Text('Valider Avance'),
              ),
            ],
          );
        },
      ),
    );
    amtCtrl.dispose();
    instCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _showLoanDialog(PosStore store, PayrollEmployee emp) async {
    final p = FullTekThemes.paletteOf(context);
    final balances = store.computeTreasuryBalances();
    final hasExisting = emp.activeLoanBalanceMru > 0.01;
    final amtCtrl = TextEditingController();
    final instCtrl = TextEditingController(
      text: emp.monthlyLoanInstallmentMru > 0
          ? emp.monthlyLoanInstallmentMru.toStringAsFixed(0)
          : '2000',
    );
    final noteCtrl = TextEditingController();
    bool consolidate = true;
    bool deferParallel = false;
    String treasuryAcc = 'Caisse Centrale';
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
          final inst = double.tryParse(instCtrl.text.trim()) ?? 0;

          Future<void> submit({bool printA4 = false, bool print80 = false}) async {
            if (amt <= 0 || inst <= 0) {
              setD(() => err = 'Montant et mensualité > 0 requis.');
              return;
            }
            final tx = store.recordEmployeeLoan(
              employeeId: emp.id,
              amountMru: amt,
              monthlyInstallmentMru: inst,
              consolidateWithExisting: consolidate,
              deferParallelUntilPrimaryPaid: !consolidate && deferParallel,
              treasuryAccount: treasuryAcc,
              note: noteCtrl.text.trim(),
            );
            if (tx == null) return;
            final updated =
                store.payrollEmployees.firstWhere((e) => e.id == emp.id);
            Navigator.of(ctx).pop();
            _toast('✅ Prêt enregistré pour ${emp.name}.');
            if (printA4) {
              _printPayrollVoucherA4OrA5(store, tx, updated, isA5: false);
            } else if (print80) {
              final ticket = [
                '====================================',
                '     BON D\'AVANCE / PRET EMPLOYE',
                '          ${store.tenantName}',
                '------------------------------------',
                'Piece: ${tx.id}',
                'Employe: ${emp.accountRef} - ${emp.name}',
                'Source: $treasuryAcc',
                '------------------------------------',
                'Montant verse:          ${ReceiptFormatter.formatMru(amt)}',
                'Mensualite retenue:     ${ReceiptFormatter.formatMru(inst)}',
                'Reste salaire dispo:    ${ReceiptFormatter.formatMru(updated.remainingMonthlyAvailableMru)}',
                'Encours pret restant:   ${ReceiptFormatter.formatMru(updated.totalOutstandingLoansMru)}',
                '------------------------------------',
                'Signature Employe :',
                '',
                '______________________________',
                '====================================',
              ].join('\n');
              await store.sendDirectPrintJob(
                  stationKey: 'CAISSE', text: ticket);
            }
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Text(
                '🏦 ${hasExisting ? 'Nouveau Prêt / Re-Prêt' : 'Accorder Prêt'} — ${emp.name}'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasExisting) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber.shade700),
                        ),
                        child: Text(
                          '⚠️ Prêt en cours détecté : Reste à rembourser ${_fmtMoney(emp.activeLoanBalanceMru)} (Mensualité actuelle : ${_fmtMoney(emp.monthlyLoanInstallmentMru)}/mois).',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            selected: consolidate,
                            onSelected: (_) => setD(() => consolidate = true),
                            label: Text(
                              'Fusionner / Consolider (${(emp.activeLoanBalanceMru + amt).toStringAsFixed(0)} MRU)',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ),
                          ChoiceChip(
                            selected: !consolidate,
                            onSelected: (_) => setD(() => consolidate = false),
                            label: const Text(
                              'Prêt Séparé en Parallèle',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                      if (!consolidate) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              selected: !deferParallel,
                              onSelected: (_) =>
                                  setD(() => deferParallel = false),
                              label: const Text(
                                'Retenue immédiate dès ce mois',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                            ChoiceChip(
                              selected: deferParallel,
                              onSelected: (_) =>
                                  setD(() => deferParallel = true),
                              label: const Text(
                                'Retenue différée (après fin Prêt #1)',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: amtCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setD(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Montant nouveau prêt (MRU) *',
                              suffixText: 'MRU',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: instCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: consolidate && hasExisting
                                  ? 'Nouvelle mensualité globale'
                                  : 'Mensualité retenue / mois *',
                              suffixText: 'MRU',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('Source de Trésorerie débitée :',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.store.dynamicTreasuryAccounts.map((acc) {
                        final bal = balances[acc] ?? 0;
                        return ChoiceChip(
                          label: Text('$acc (${bal.toStringAsFixed(0)})',
                              style: const TextStyle(fontSize: 11)),
                          selected: treasuryAcc == acc,
                          onSelected: (_) => setD(() => treasuryAcc = acc),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Motif du prêt (Famille, Logement, Santé…)',
                          isDense: true),
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(err!,
                          style: const TextStyle(
                              color: Colors.redAccent, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler')),
              OutlinedButton(
                onPressed: () => submit(print80: true),
                child: const Text('Valider & Ticket 80mm'),
              ),
              OutlinedButton(
                onPressed: () => submit(printA4: true),
                child: const Text('Valider & Bon A4'),
              ),
              FilledButton(
                onPressed: () => submit(),
                child: const Text('Valider Prêt'),
              ),
            ],
          );
        },
      ),
    );
    amtCtrl.dispose();
    instCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _showGlobalMonthlyPayrollClosingDialog(PosStore store) async {
    final p = FullTekThemes.paletteOf(context);
    final balances = store.computeTreasuryBalances();
    final pending = store.payrollEmployees
        .where((e) => e.lastPaidMonth != store.currentMonthKey)
        .toList();
    String treasuryAcc = 'Caisse Centrale';
    final noteCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final totalNet = pending.fold<double>(
            0.0,
            (s, e) =>
                s +
                (e.remainingMonthlyAvailableMru > 0
                    ? e.remainingMonthlyAvailableMru
                    : 0.0),
          );
          return AlertDialog(
            backgroundColor: p.surface,
            title: Text(
                '💸 Clôture Paie Mensuelle 1-Clic (${store.currentMonthKey})'),
            content: SizedBox(
              width: 680,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (pending.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Tous les salariés ont déjà été clôturés pour ce mois.',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      )
                    else ...[
                      Text(
                        '${pending.length} employé(s) à régler · Total Net à décaisser : ${_fmtMoney(totalNet)}',
                        style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.teal),
                      ),
                      const SizedBox(height: 8),
                      DataTable(
                        headingRowHeight: 34,
                        dataRowMinHeight: 36,
                        dataRowMaxHeight: 42,
                        columnSpacing: 12,
                        columns: const [
                          DataColumn(label: Text('Employé', style: TextStyle(fontWeight: FontWeight.w800))),
                          DataColumn(label: Text('Salaire+Pr.', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                          DataColumn(label: Text('Avances', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                          DataColumn(label: Text('Échéance Prêt', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                          DataColumn(label: Text('Net à Payer', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                          DataColumn(label: Text('Reste Prêt', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
                        ],
                        rows: pending.map((e) {
                          final net = e.remainingMonthlyAvailableMru > 0
                              ? e.remainingMonthlyAvailableMru
                              : 0.0;
                          return DataRow(cells: [
                            DataCell(Text('${e.accountRef} · ${e.name}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700))),
                            DataCell(Text(_fmtMoney(e.baseSalaryMru + e.monthlyBonusMru), style: const TextStyle(fontSize: 11.5))),
                            DataCell(Text('-${_fmtMoney(e.currentMonthAdvancesMru)}', style: const TextStyle(fontSize: 11.5, color: Colors.redAccent))),
                            DataCell(Text('-${_fmtMoney(e.effectiveMonthlyLoanInstallmentMru)}', style: const TextStyle(fontSize: 11.5, color: Colors.orangeAccent))),
                            DataCell(Text(_fmtMoney(net), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.teal))),
                            DataCell(Text(_fmtMoney(e.remainingLoanAfterMonthlyPayMru), style: const TextStyle(fontSize: 11.5))),
                          ]);
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      const Text('Compte de Trésorerie débité :',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: widget.store.dynamicTreasuryAccounts.map((acc) {
                          final bal = balances[acc] ?? 0;
                          return ChoiceChip(
                            label: Text('$acc (${bal.toStringAsFixed(0)})',
                                style: const TextStyle(fontSize: 11)),
                            selected: treasuryAcc == acc,
                            onSelected: (_) => setD(() => treasuryAcc = acc),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: noteCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Note globale clôture (optionnel)',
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
                child: const Text('Fermer'),
              ),
              if (pending.isNotEmpty) ...[
                OutlinedButton(
                  onPressed: () {
                    store.payAllEmployeesMonthlySalary(
                      treasuryAccount: treasuryAcc,
                      note: noteCtrl.text.trim(),
                    );
                    Navigator.of(ctx).pop();
                    _toast(
                        '✅ Paie mensuelle réglée pour ${pending.length} salarié(s) (${_fmtMoney(totalNet)}).');
                    _exportPayrollPdf(store);
                  },
                  child: const Text('Tout Payer & PDF A4'),
                ),
                FilledButton(
                  onPressed: () {
                    store.payAllEmployeesMonthlySalary(
                      treasuryAccount: treasuryAcc,
                      note: noteCtrl.text.trim(),
                    );
                    Navigator.of(ctx).pop();
                    _toast(
                        '✅ Paie mensuelle réglée pour ${pending.length} salarié(s) (${_fmtMoney(totalNet)}).');
                  },
                  child: const Text('💸 Valider Clôture 1-Clic'),
                ),
              ],
            ],
          );
        },
      ),
    );
    noteCtrl.dispose();
  }

  Future<void> _showPayDailyWageDialog(
      PosStore store, PayrollEmployee emp) async {
    final p = FullTekThemes.paletteOf(context);
    final balances = store.computeTreasuryBalances();
    final defaultDaily = emp.baseSalaryMru > 0
        ? (emp.baseSalaryMru / 30).round().toDouble()
        : 500.0;
    final rateCtrl =
        TextEditingController(text: defaultDaily.toStringAsFixed(0));
    final daysCtrl = TextEditingController(text: '1');
    final noteCtrl = TextEditingController();
    String treasuryAcc = 'Caisse Centrale';
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final rate = double.tryParse(rateCtrl.text.trim()) ?? 0;
          final days = int.tryParse(daysCtrl.text.trim()) ?? 1;
          final total = (rate * (days < 1 ? 1 : days));
          return AlertDialog(
            backgroundColor: p.surface,
            title: Text('📅 Paiement Journalier — ${emp.name}'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (err != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(err!,
                            style: const TextStyle(
                                color: Colors.redAccent,
                                fontWeight: FontWeight.w700)),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: rateCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Tarif / Jour (MRU) *',
                              suffixText: 'MRU',
                            ),
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 110,
                          child: TextField(
                            controller: daysCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Nb Jours *',
                            ),
                            onChanged: (_) => setD(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [1, 2, 3, 5, 7].map((d) {
                        return ActionChip(
                          label: Text('${d}j',
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800)),
                          onPressed: () {
                            daysCtrl.text = '$d';
                            setD(() {});
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: Colors.teal.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        'TOTAL JOURNALIER À PAYER : ${_fmtMoney(total)}',
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: Colors.teal),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text('Compte Trésorerie débité :',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.store.dynamicTreasuryAccounts.map((acc) {
                        final bal = balances[acc] ?? 0;
                        return ChoiceChip(
                          label: Text('$acc (${bal.toStringAsFixed(0)})',
                              style: const TextStyle(fontSize: 11)),
                          selected: treasuryAcc == acc,
                          onSelected: (_) => setD(() => treasuryAcc = acc),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Note (ex: Extra service soir, Livraison...)',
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
                icon: const Icon(Icons.check_rounded, size: 17),
                label: const Text('Payer Journée'),
                onPressed: () {
                  final r = double.tryParse(rateCtrl.text.trim()) ?? 0;
                  final d = int.tryParse(daysCtrl.text.trim()) ?? 0;
                  if (r <= 0 || d <= 0) {
                    setD(() => err = 'Tarif (> 0) et nombre de jours (> 0) requis.');
                    return;
                  }
                  final tx = store.payEmployeeDailyWage(
                    employeeId: emp.id,
                    dailyRateMru: r,
                    days: d,
                    treasuryAccount: treasuryAcc,
                    note: noteCtrl.text.trim(),
                  );
                  if (tx == null) return;
                  Navigator.of(ctx).pop();
                  _toast(
                      '✅ Journalier ${emp.name} payé (${d}j = ${_fmtMoney(r * d)}).');
                },
              ),
            ],
          );
        },
      ),
    );
    rateCtrl.dispose();
    daysCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _showPaySalaryDialog(
      PosStore store, PayrollEmployee emp) async {
    final p = FullTekThemes.paletteOf(context);
    final balances = store.computeTreasuryBalances();
    String treasuryAcc = 'Caisse Centrale';
    final noteCtrl = TextEditingController();
    final netPay = emp.remainingMonthlyAvailableMru > 0
        ? emp.remainingMonthlyAvailableMru
        : 0.0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Text('💸 Clôture & Paie du Mois — ${emp.name}'),
          content: SizedBox(
            width: 470,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    'Salaire Base : ${_fmtMoney(emp.baseSalaryMru)} + Primes : ${_fmtMoney(emp.monthlyBonusMru)}'),
                Text(
                    'Déduction Avances du mois : -${_fmtMoney(emp.currentMonthAdvancesMru)}',
                    style: const TextStyle(color: Colors.redAccent)),
                Text(
                    'Retenue Prêt du mois : -${_fmtMoney(emp.effectiveMonthlyLoanInstallmentMru)}',
                    style: const TextStyle(color: Colors.orangeAccent)),
                const Divider(),
                Text(
                  'NET À PAYER AU SALARIÉ : ${_fmtMoney(netPay)}',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Colors.teal),
                ),
                const SizedBox(height: 12),
                const Text('Compte Trésorerie débité :',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: widget.store.dynamicTreasuryAccounts.map((acc) {
                    final bal = balances[acc] ?? 0;
                    return ChoiceChip(
                      label: Text('$acc (${bal.toStringAsFixed(0)})',
                          style: const TextStyle(fontSize: 11)),
                      selected: treasuryAcc == acc,
                      onSelected: (_) => setD(() => treasuryAcc = acc),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Note bulletin (optionnel)', isDense: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler')),
            OutlinedButton(
              onPressed: () {
                final tx = store.payEmployeeMonthlySalary(
                  employeeId: emp.id,
                  treasuryAccount: treasuryAcc,
                  note: noteCtrl.text.trim(),
                );
                if (tx == null) return;
                final updated =
                    store.payrollEmployees.firstWhere((e) => e.id == emp.id);
                Navigator.of(ctx).pop();
                _toast('✅ Salaire ${emp.name} payé (${_fmtMoney(netPay)}).');
                _printPayrollVoucherA4OrA5(store, tx, updated, isA5: false);
              },
              child: const Text('Payer & Bulletin A4'),
            ),
            FilledButton(
              onPressed: () {
                store.payEmployeeMonthlySalary(
                  employeeId: emp.id,
                  treasuryAccount: treasuryAcc,
                  note: noteCtrl.text.trim(),
                );
                Navigator.of(ctx).pop();
                _toast('✅ Salaire ${emp.name} payé (${_fmtMoney(netPay)}).');
              },
              child: const Text('Valider Paiement'),
            ),
          ],
        ),
      ),
    );
    noteCtrl.dispose();
  }

  // ── UI Build ────────────────────────────────────────────────────────────────

  Widget _kpiCard(
      PosPalette p, String label, String value, Color accent, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: accent, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(color: p.textMuted, fontSize: 11),
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(value,
                      style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w900),
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final p = FullTekThemes.paletteOf(context);
        final emps = store.payrollEmployees;
        final totalBase =
            emps.fold<double>(0.0, (s, e) => s + e.baseSalaryMru);
        final totalAdv =
            emps.fold<double>(0.0, (s, e) => s + e.currentMonthAdvancesMru);
        final totalLoans =
            emps.fold<double>(0.0, (s, e) => s + e.totalOutstandingLoansMru);
        final totalNet = emps.fold<double>(
            0.0,
            (s, e) =>
                s +
                (e.remainingMonthlyAvailableMru > 0
                    ? e.remainingMonthlyAvailableMru
                    : 0));

        final q = _search.trim().toLowerCase();
        final filteredEmps = emps.where((e) {
          if (q.isEmpty) return true;
          return e.name.toLowerCase().contains(q) ||
              e.accountRef.toLowerCase().contains(q) ||
              e.roleLabel.toLowerCase().contains(q);
        }).toList();

        final filteredTx = store.payrollTransactions.where((t) {
          if (_filterEmpId != null && t.employeeId != _filterEmpId) return false;
          if (q.isEmpty) return true;
          return t.employeeName.toLowerCase().contains(q) ||
              t.note.toLowerCase().contains(q);
        }).toList();

        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.badge_rounded, color: p.primary, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Paie Employés (421), Avances Multiples & Prêts Cumulés',
                          style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Suivi des avances du mois, ré-emprunts (consolidation ou parallèle), décaissement Trésorerie & bulletins A4/80mm',
                          style: TextStyle(color: p.textMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => _showEmployeeFormDialog(store),
                    icon: const Icon(Icons.person_add_rounded, size: 17),
                    label: const Text('+ Nouvel Employé'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _kpiCard(p, 'Masse Salariale Base', _fmtMoney(totalBase),
                      Colors.blue, Icons.groups_rounded),
                  const SizedBox(width: 10),
                  _kpiCard(p, 'Avances du Mois', _fmtMoney(totalAdv),
                      Colors.orangeAccent, Icons.payments_outlined),
                  const SizedBox(width: 10),
                  _kpiCard(p, 'Encours Total Prêts', _fmtMoney(totalLoans),
                      Colors.redAccent, Icons.account_balance_rounded),
                  const SizedBox(width: 10),
                  _kpiCard(p, 'Reste Net à Payer', _fmtMoney(totalNet),
                      Colors.teal, Icons.check_circle_outline),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      selected: _subTab == 0,
                      onSelected: (_) => setState(() => _subTab = 0),
                      label: Text('👥 Fiches Salariés (${emps.length})',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    ChoiceChip(
                      selected: _subTab == 1,
                      onSelected: (_) => setState(() => _subTab = 1),
                      label: Text(
                          '📜 Historique Avances & Prêts (${store.payrollTransactions.length})',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    if (_filterEmpId != null)
                      ActionChip(
                        label: const Text('✕ Retirer filtre salarié'),
                        onPressed: () => setState(() => _filterEmpId = null),
                      ),
                    SizedBox(
                      width: 220,
                      child: TextField(
                        onChanged: (v) => setState(() => _search = v),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search_rounded, size: 18),
                          hintText: 'Rechercher employé…',
                          isDense: true,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _syncingCloud ? null : _manualCloudSync,
                      icon: _syncingCloud
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_sync_rounded, size: 16),
                      label: Text(_syncingCloud ? 'Synchro...' : 'Synchro Cloud'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _exportPayrollCsv(store),
                      icon: const Icon(Icons.table_chart_rounded, size: 16),
                      label: const Text('Excel Paie'),
                    ),
                    FilledButton.icon(
                      onPressed: () => _exportPayrollPdf(store),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: const Text('État Salaires PDF A4'),
                    ),
                    if (emps.isNotEmpty)
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _showGlobalMonthlyPayrollClosingDialog(store),
                        icon: const Icon(Icons.payments_rounded, size: 16),
                        label: const Text('💸 Clôture Paie (1 Clic)'),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: _subTab == 0
                      ? _buildEmployeesTable(store, p, filteredEmps)
                      : _buildTxTable(store, p, filteredTx),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmployeesTable(
      PosStore store, PosPalette p, List<PayrollEmployee> list) {
    if (list.isEmpty) {
      return Center(
        child: Text(
          'Aucun employé enregistré dans la paie. Cliquez sur "+ Nouvel Employé" pour commencer.',
          style: TextStyle(color: p.textMuted),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final e = list[idx];
        final net = e.remainingMonthlyAvailableMru;
        final advCnt = store.employeeAdvanceCountThisMonth(e.id);
        final remAfter = e.remainingLoanAfterMonthlyPayMru;

        Widget metric(String lbl, String val, Color col) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: col.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: col.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(lbl,
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted)),
                  Text(val,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: col)),
                ],
              ),
            );

        final compactBtnStyle = OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        );

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Row 1: Identity + Financial Metrics
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          e.accountRef,
                          style: TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                              color: p.primary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(e.name,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 14,
                                      color: p.textPrimary)),
                              if (e.privilegeDiscountPercent > 0) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                        color: Colors.amber
                                            .withValues(alpha: 0.6)),
                                  ),
                                  child: Text(
                                    '⭐ -${e.privilegeDiscountPercent.toStringAsFixed(e.privilegeDiscountPercent % 1 == 0 ? 0 : 1)}%',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.amber.shade800,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            '${e.roleLabel}${e.phone.isNotEmpty ? ' · ${e.phone}' : ''}',
                            style:
                                TextStyle(color: p.textMuted, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      metric('Base', _fmtMoney(e.baseSalaryMru), p.textPrimary),
                      if (e.monthlyBonusMru > 0)
                        metric('Primes', '+${_fmtMoney(e.monthlyBonusMru)}',
                            p.success),
                      metric(
                        'Avances Mois',
                        e.currentMonthAdvancesMru > 0
                            ? '-${_fmtMoney(e.currentMonthAdvancesMru)}${advCnt > 0 ? ' (${advCnt}x)' : ''}'
                            : '0 MRU',
                        e.currentMonthAdvancesMru > 0
                            ? Colors.orangeAccent
                            : p.textMuted,
                      ),
                      if (e.effectiveMonthlyLoanInstallmentMru > 0 ||
                          e.totalOutstandingLoansMru > 0)
                        metric(
                          'Prêt (Éch. / Reste)',
                          '-${_fmtMoney(e.effectiveMonthlyLoanInstallmentMru)} · ${_fmtMoney(remAfter)}',
                          Colors.amber,
                        ),
                      metric('Net à Payer', _fmtMoney(net),
                          net > 0 ? Colors.teal : Colors.redAccent),
                    ],
                  ),
                ],
              ),
              const Divider(height: 16),
              // Row 2: All Action Buttons cleanly wrapped (ZERO clipping!)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    style: compactBtnStyle,
                    onPressed: () => _showAdvanceDialog(store, e),
                    child: const Text('💵 Avance',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                  OutlinedButton(
                    style: compactBtnStyle,
                    onPressed: () => _showLoanDialog(store, e),
                    child: Text(
                      e.activeLoanBalanceMru > 0 ? '🏦 Re-Prêt' : '🏦 Prêt',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      side: BorderSide(color: p.primary.withValues(alpha: 0.6)),
                    ),
                    onPressed: () => _showPayDailyWageDialog(store, e),
                    child: Text(
                      '📅 Payer Jour',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: p.primary),
                    ),
                  ),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                    ),
                    onPressed: () => _showPaySalaryDialog(store, e),
                    child: const Text('💸 Payer Mois',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                  OutlinedButton.icon(
                    style: compactBtnStyle,
                    onPressed: () => setState(() {
                      _filterEmpId = e.id;
                      _subTab = 1;
                    }),
                    icon: const Icon(Icons.history_rounded, size: 15),
                    label: const Text('Historique',
                        style: TextStyle(fontSize: 11.5)),
                  ),
                  OutlinedButton.icon(
                    style: compactBtnStyle,
                    onPressed: () =>
                        _showEmployeeFormDialog(store, existing: e),
                    icon: const Icon(Icons.edit_rounded, size: 15),
                    label: const Text('Modifier',
                        style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTxTable(
      PosStore store, PosPalette p, List<PayrollTransaction> list) {
    if (list.isEmpty) {
      return Center(
        child: Text(
          'Aucun mouvement de paie enregistré.',
          style: TextStyle(color: p.textMuted),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 38,
          dataRowMinHeight: 42,
          dataRowMaxHeight: 48,
          columnSpacing: 16,
          columns: const [
            DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Pièce', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Type', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Employé', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Compte Trésorerie', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Montant', style: TextStyle(fontWeight: FontWeight.w800)), numeric: true),
            DataColumn(label: Text('Note', style: TextStyle(fontWeight: FontWeight.w800))),
            DataColumn(label: Text('Bon A4/A5', style: TextStyle(fontWeight: FontWeight.w800))),
          ],
          rows: list.map((tx) {
            final emp = store.payrollEmployees.cast<PayrollEmployee?>().firstWhere(
                  (e) => e?.id == tx.employeeId,
                  orElse: () => null,
                );
            return DataRow(cells: [
              DataCell(Text(_fmtDate(tx.createdAt.toLocal()),
                  style: const TextStyle(fontSize: 12))),
              DataCell(Text(tx.id,
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      fontSize: 12))),
              DataCell(Text(tx.type,
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w800))),
              DataCell(Text('${tx.employeeRef} · ${tx.employeeName}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
              DataCell(Text(tx.treasuryAccount,
                  style: const TextStyle(fontSize: 12))),
              DataCell(Text(_fmtMoney(tx.amountMru),
                  style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      color: Colors.redAccent,
                      fontSize: 12))),
              DataCell(ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 230),
                child: Text(tx.note,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12)),
              )),
              DataCell(emp != null
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Bon A4',
                          onPressed: () => _printPayrollVoucherA4OrA5(
                              store, tx, emp,
                              isA5: false),
                          icon: const Icon(Icons.print_rounded, size: 17),
                        ),
                        TextButton(
                          onPressed: () => _printPayrollVoucherA4OrA5(
                              store, tx, emp,
                              isA5: true),
                          child: const Text('A5', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                    )
                  : const Text('—')),
            ]);
          }).toList(),
        ),
      ),
    );
  }
}
