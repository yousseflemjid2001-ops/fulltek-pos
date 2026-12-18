import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// 📊 Tableau de Bord Financier & Trésorerie Patron (Supermarché — Temps Réel)
/// - Ventes séparées par Poste / Caisse (C1, C2, Back-Office Gros/B2B) × Portefeuilles (Espèces, Bankily, Sedad, Masrivi, Bimbank, Crédit 411)
/// - Recouvrements Clients (411 / Karni) détaillés client par client
/// - Sorties d'argent du jour (Règlements Fournisseurs 401, Dépenses, Salaires & Avances 421)
/// - Bilan Trésorerie Net Temps Réel + Contrôle Physique Coffre & Portefeuilles + Export Excel / PDF A4 / WhatsApp Patron
class MarketFinancialDashboardView extends StatefulWidget {
  final PosStore store;
  const MarketFinancialDashboardView({super.key, required this.store});

  @override
  State<MarketFinancialDashboardView> createState() =>
      _MarketFinancialDashboardViewState();
}

enum _MktFinPeriod { today, yesterday, week, month, year, all, exactDay }

class _TerminalRow {
  final String label;
  final int count;
  final bool isBackOffice;
  double cash = 0;
  double bankily = 0;
  double sedad = 0;
  double masrivi = 0;
  double bimbank = 0;
  double credit = 0;

  _TerminalRow({
    required this.label,
    required this.count,
    this.isBackOffice = false,
  });

  double get collected => cash + bankily + sedad + masrivi + bimbank;
  double get total => collected + credit;
}

class _RecoveryRow {
  final String clientName;
  final String method;
  final String reference;
  final double amountMru;
  const _RecoveryRow({
    required this.clientName,
    required this.method,
    required this.reference,
    required this.amountMru,
  });
}

class _MarketFinancialDashboardViewState
    extends State<MarketFinancialDashboardView> {
  _MktFinPeriod _period = _MktFinPeriod.today;
  DateTime _exactDay = DateTime.now();

  @override
  void initState() {
    super.initState();
    _exactDay = widget.store.currentBusinessDate;
    Future.microtask(() => widget.store.fetchBackOfficeData());
  }

  String _fmt(double v) {
    final rounded = v.round();
    final s = rounded.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final pos = s.length - i;
      if (i > 0 && pos % 3 == 0) buf.write(' ');
      buf.write(s[i]);
    }
    return rounded < 0 ? '-${buf.toString()}' : buf.toString();
  }

  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _periodLabel() {
    switch (_period) {
      case _MktFinPeriod.today:
        return "Aujourd'hui (En cours)";
      case _MktFinPeriod.yesterday:
        return 'Hier';
      case _MktFinPeriod.week:
        return '7 jours';
      case _MktFinPeriod.month:
        return 'Ce mois (30j)';
      case _MktFinPeriod.year:
        return 'Annuel (365j)';
      case _MktFinPeriod.all:
        return 'Tout';
      case _MktFinPeriod.exactDay:
        return 'Jour précis : ${_fmtDate(_exactDay)}';
    }
  }

  bool _inPeriod(DateTime dt) {
    final store = widget.store;
    final today = store.currentBusinessDate;
    switch (_period) {
      case _MktFinPeriod.today:
        return store.isInBusinessPeriod(dt, today, today);
      case _MktFinPeriod.yesterday:
        final y = today.subtract(const Duration(days: 1));
        return store.isInBusinessPeriod(dt, y, y);
      case _MktFinPeriod.week:
        return store.isInBusinessPeriod(
            dt, today.subtract(const Duration(days: 6)), today);
      case _MktFinPeriod.month:
        return store.isInBusinessPeriod(
            dt, today.subtract(const Duration(days: 29)), today);
      case _MktFinPeriod.year:
        return store.isInBusinessPeriod(
            dt, today.subtract(const Duration(days: 364)), today);
      case _MktFinPeriod.exactDay:
        final d = DateTime(_exactDay.year, _exactDay.month, _exactDay.day);
        return store.isInBusinessPeriod(dt, d, d);
      case _MktFinPeriod.all:
        return true;
    }
  }

  DateTime _parseIso(String raw) =>
      DateTime.tryParse(raw.trim()) ?? DateTime(2000, 1, 1);

  String _channelKeyFromString(String raw) {
    final s = raw.toLowerCase();
    if (s.contains('bankily')) return 'bankily';
    if (s.contains('sedad')) return 'sedad';
    if (s.contains('masrivi')) return 'masrivi';
    if (s.contains('bimbank') || s.contains('bim')) return 'bimbank';
    if (s.contains('karni') || s.contains('crédit') || s.contains('credit')) {
      return 'credit';
    }
    return 'cash';
  }

  String _channelKeyFromPaymentMethod(PaymentMethod m) {
    switch (m) {
      case PaymentMethod.cash:
        return 'cash';
      case PaymentMethod.bankily:
        return 'bankily';
      case PaymentMethod.sedad:
        return 'sedad';
      case PaymentMethod.masrivi:
        return 'masrivi';
      case PaymentMethod.bimbank:
        return 'bimbank';
      case PaymentMethod.karni:
        return 'credit';
      default:
        return 'cash';
    }
  }

  void _addToRow(_TerminalRow row, String channel, double amt) {
    switch (channel) {
      case 'bankily':
        row.bankily += amt;
        break;
      case 'sedad':
        row.sedad += amt;
        break;
      case 'masrivi':
        row.masrivi += amt;
        break;
      case 'bimbank':
        row.bimbank += amt;
        break;
      case 'credit':
        row.credit += amt;
        break;
      default:
        row.cash += amt;
        break;
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pickExactDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _exactDay,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) {
      setState(() {
        _exactDay = picked;
        _period = _MktFinPeriod.exactDay;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final store = widget.store;

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        // ── 1. VENTES PAR CAISSE / POSTE ──
        final orders = store.completedOrders
            .where((o) => !o.isTraining && _inPeriod(o.paidAt ?? o.createdAt))
            .toList();

        final termMap = <String, _TerminalRow>{};
        final termTicketCount = <String, int>{};

        for (final o in orders) {
          final rawCode = o.ticketNumber.contains('-')
              ? o.ticketNumber.split('-').first.trim().toUpperCase()
              : 'C1';
          final code = rawCode.isEmpty ? 'C1' : rawCode;
          termTicketCount[code] = (termTicketCount[code] ?? 0) + 1;
          final row = termMap.putIfAbsent(
            code,
            () => _TerminalRow(label: 'Caisse $code', count: 0),
          );
          if (o.payments.isEmpty) {
            row.cash += o.netTotal;
          } else {
            for (final pay in o.payments) {
              _addToRow(
                row,
                _channelKeyFromPaymentMethod(pay.method),
                pay.amountMru,
              );
            }
          }
        }

        final sortedCodes = termMap.keys.toList()..sort();
        final terminalRows = <_TerminalRow>[
          for (final code in sortedCodes)
            _TerminalRow(
              label: '🖥️ Caisse $code',
              count: termTicketCount[code] ?? 0,
            )
              ..cash = termMap[code]!.cash
              ..bankily = termMap[code]!.bankily
              ..sedad = termMap[code]!.sedad
              ..masrivi = termMap[code]!.masrivi
              ..bimbank = termMap[code]!.bimbank
              ..credit = termMap[code]!.credit,
        ];

        // Back-Office B2B / Gros Invoices
        final b2bInvoices = store.restoInvoices
            .where((inv) =>
                inv.docType.toUpperCase() != 'DEVIS' &&
                inv.docType.toUpperCase() != 'AVOIR' &&
                _inPeriod(_parseIso(inv.docDate)))
            .toList();

        final boRow = _TerminalRow(
          label: '🏢 Back-Office (Gros / B2B)',
          count: b2bInvoices.length,
          isBackOffice: true,
        );
        for (final inv in b2bInvoices) {
          final paid = inv.paidMru.clamp(0.0, inv.totalTtcMru);
          final rem = (inv.totalTtcMru - paid).clamp(0.0, inv.totalTtcMru);
          if (paid > 0) {
            _addToRow(boRow, _channelKeyFromString(inv.payMethod), paid);
          }
          if (rem > 0) {
            boRow.credit += rem;
          }
        }
        if (b2bInvoices.isNotEmpty || terminalRows.isEmpty) {
          terminalRows.add(boRow);
        }

        double totCashSales = 0,
            totBankilySales = 0,
            totSedadSales = 0,
            totMasriviSales = 0,
            totBimbankSales = 0,
            totCreditSales = 0;
        for (final r in terminalRows) {
          totCashSales += r.cash;
          totBankilySales += r.bankily;
          totSedadSales += r.sedad;
          totMasriviSales += r.masrivi;
          totBimbankSales += r.bimbank;
          totCreditSales += r.credit;
        }
        final totCollectedSales = totCashSales +
            totBankilySales +
            totSedadSales +
            totMasriviSales +
            totBimbankSales;
        final totCaGlobal = totCollectedSales + totCreditSales;

        // ── 2. RECOUVREMENTS CLIENTS (411 / KARNI) ──
        final recoveries = <_RecoveryRow>[];
        double recCash = 0,
            recBankily = 0,
            recSedad = 0,
            recMasrivi = 0,
            recBimbank = 0;

        // From Karni settlements logged in syncQueue
        for (final ev in store.syncQueue) {
          if (ev.entityType == 'karni' && _inPeriod(ev.createdAt)) {
            final paid = ((ev.payload['paid_mru'] ?? 0) as num).toDouble();
            if (paid > 0) {
              final cname = '${ev.payload['customer_name'] ?? 'Client 411'}';
              final method = '${ev.payload['pay_method'] ?? 'Espèces'}';
              recoveries.add(_RecoveryRow(
                clientName: cname,
                method: method,
                reference: ev.summary,
                amountMru: paid,
              ));
              switch (_channelKeyFromString(method)) {
                case 'bankily':
                  recBankily += paid;
                  break;
                case 'sedad':
                  recSedad += paid;
                  break;
                case 'masrivi':
                  recMasrivi += paid;
                  break;
                case 'bimbank':
                  recBimbank += paid;
                  break;
                default:
                  recCash += paid;
                  break;
              }
            }
          }
        }
        final totRecoveries =
            recCash + recBankily + recSedad + recMasrivi + recBimbank;

        // ── 3. SORTIES D'ARGENT (FOURNISSEURS 401 · DÉPENSES · SALAIRES 421) ──
        double supCash = 0,
            supBankily = 0,
            supSedad = 0,
            supMasrivi = 0,
            supBimbank = 0;
        int supCount = 0;
        for (final pur in store.restoPurchases) {
          if (pur.paidMru > 0 && _inPeriod(_parseIso(pur.docDate))) {
            supCount++;
            switch (_channelKeyFromString(pur.payMethod)) {
              case 'bankily':
                supBankily += pur.paidMru;
                break;
              case 'sedad':
                supSedad += pur.paidMru;
                break;
              case 'masrivi':
                supMasrivi += pur.paidMru;
                break;
              case 'bimbank':
                supBimbank += pur.paidMru;
                break;
              default:
                supCash += pur.paidMru;
                break;
            }
          }
        }
        final supMobile = supBankily + supSedad + supMasrivi + supBimbank;
        final supTotal = supCash + supMobile;

        double expCash = 0,
            expBankily = 0,
            expSedad = 0,
            expMasrivi = 0,
            expBimbank = 0;
        int expCount = 0;
        for (final e in store.restoExpenses) {
          if (_inPeriod(_parseIso(e.expenseDate))) {
            expCount++;
            switch (_channelKeyFromString(e.payMethod)) {
              case 'bankily':
                expBankily += e.amountMru;
                break;
              case 'sedad':
                expSedad += e.amountMru;
                break;
              case 'masrivi':
                expMasrivi += e.amountMru;
                break;
              case 'bimbank':
                expBimbank += e.amountMru;
                break;
              default:
                expCash += e.amountMru;
                break;
            }
          }
        }
        final expMobile = expBankily + expSedad + expMasrivi + expBimbank;
        final expTotal = expCash + expMobile;

        double salCash = 0,
            salBankily = 0,
            salSedad = 0,
            salMasrivi = 0,
            salBimbank = 0;
        int salCount = 0;
        for (final tx in store.payrollTransactions) {
          if (_inPeriod(tx.createdAt) && tx.amountMru > 0) {
            salCount++;
            switch (_channelKeyFromString(tx.treasuryAccount)) {
              case 'bankily':
                salBankily += tx.amountMru;
                break;
              case 'sedad':
                salSedad += tx.amountMru;
                break;
              case 'masrivi':
                salMasrivi += tx.amountMru;
                break;
              case 'bimbank':
                salBimbank += tx.amountMru;
                break;
              default:
                salCash += tx.amountMru;
                break;
            }
          }
        }
        final salMobile = salBankily + salSedad + salMasrivi + salBimbank;
        final salTotal = salCash + salMobile;

        final outCash = supCash + expCash + salCash;
        final outBankily = supBankily + expBankily + salBankily;
        final outSedad = supSedad + expSedad + salSedad;
        final outMasrivi = supMasrivi + expMasrivi + salMasrivi;
        final outBimbank = supBimbank + expBimbank + salBimbank;
        final outTotal = supTotal + expTotal + salTotal;

        // ── 4. SOLDE NET PAR PORTEFEUILLE ──
        final inCash = totCashSales + recCash;
        final inBankily = totBankilySales + recBankily;
        final inSedad = totSedadSales + recSedad;
        final inMasrivi = totMasriviSales + recMasrivi;
        final inBimbank = totBimbankSales + recBimbank;
        final inTotal = totCollectedSales + totRecoveries;
        final netTreasury = inTotal - outTotal;

        // WhatsApp summary text
        final termLinesWa = terminalRows
            .map((r) => '${r.label} : ${_fmt(r.total)} MRU (${r.count})')
            .join('\n');
        final waMessage = '''📊 *BILAN FINANCIER — ${store.tenantName.toUpperCase()}*
📅 ${_periodLabel()} (Temps Réel)
──────────────────────
$termLinesWa
✅ *CA Total : ${_fmt(totCaGlobal)} MRU*
💳 Dont Crédits Clients (411) : ${_fmt(totCreditSales)} MRU
📥 Recouvrements Clients 411 : +${_fmt(totRecoveries)} MRU
──────────────────────
📤 Fournisseurs (401) : -${_fmt(supTotal)} MRU
📤 Dépenses : -${_fmt(expTotal)} MRU
📤 Salaires & Avances : -${_fmt(salTotal)} MRU
──────────────────────
💰 *TRÉSORERIE NETTE : ${netTreasury >= 0 ? '+' : ''}${_fmt(netTreasury)} MRU*
• Espèces : ${_fmt(inCash - outCash)} MRU
• Bankily : ${_fmt(inBankily - outBankily)} MRU
• Sedad : ${_fmt(inSedad - outSedad)} MRU
• Masrivi : ${_fmt(inMasrivi - outMasrivi)} MRU
• Bimbank : ${_fmt(inBimbank - outBimbank)} MRU''';

        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── En-tête + Barre de période & Exports ──
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [
                      Color(0xFF0B132B),
                      Color(0xFF0F3D3E),
                      Color(0xFF0D9488),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.account_balance_wallet_rounded,
                            color: Colors.amber, size: 26),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '📊 Tableau de Bord Financier & Trésorerie Patron (Temps Réel)',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                'Ventes par Caisse & Portefeuilles · Recouvrements 411 · Sorties (Fournisseurs, Dépenses, Salaires) · Solde Net Coffre',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _periodChip(_MktFinPeriod.today, "🟢 Aujourd'hui"),
                        _periodChip(_MktFinPeriod.yesterday, 'Hier'),
                        _periodChip(_MktFinPeriod.week, '7 jours'),
                        _periodChip(_MktFinPeriod.month, 'Ce mois'),
                        _periodChip(_MktFinPeriod.year, 'Annuel'),
                        _periodChip(_MktFinPeriod.all, 'Tout'),
                        ActionChip(
                          backgroundColor: _period == _MktFinPeriod.exactDay
                              ? Colors.amber
                              : Colors.white.withValues(alpha: 0.14),
                          label: Text(
                            _period == _MktFinPeriod.exactDay
                                ? '📅 ${_fmtDate(_exactDay)}'
                                : '📅 Jour précis',
                            style: TextStyle(
                              color: _period == _MktFinPeriod.exactDay
                                  ? const Color(0xFF0F172A)
                                  : Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          onPressed: _pickExactDay,
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF15803D),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                          ),
                          onPressed: () => _exportCsv(
                            terminalRows: terminalRows,
                            recoveries: recoveries,
                            supTotal: supTotal,
                            expTotal: expTotal,
                            salTotal: salTotal,
                            inCash: inCash,
                            outCash: outCash,
                            inBankily: inBankily,
                            outBankily: outBankily,
                            inSedad: inSedad,
                            outSedad: outSedad,
                            inMasrivi: inMasrivi,
                            outMasrivi: outMasrivi,
                            inBimbank: inBimbank,
                            outBimbank: outBimbank,
                            netTreasury: netTreasury,
                          ),
                          icon: const Icon(Icons.table_view_rounded, size: 16),
                          label: const Text('Excel / CSV',
                              style: TextStyle(fontSize: 12)),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                          ),
                          onPressed: () => _printPdf(
                            terminalRows: terminalRows,
                            recoveries: recoveries,
                            totCashSales: totCashSales,
                            totBankilySales: totBankilySales,
                            totSedadSales: totSedadSales,
                            totMasriviSales: totMasriviSales,
                            totBimbankSales: totBimbankSales,
                            totCreditSales: totCreditSales,
                            totCaGlobal: totCaGlobal,
                            totRecoveries: totRecoveries,
                            supCash: supCash,
                            supMobile: supMobile,
                            supTotal: supTotal,
                            expCash: expCash,
                            expMobile: expMobile,
                            expTotal: expTotal,
                            salCash: salCash,
                            salMobile: salMobile,
                            salTotal: salTotal,
                            outCash: outCash,
                            outTotal: outTotal,
                            inCash: inCash,
                            inBankily: inBankily,
                            outBankily: outBankily,
                            inSedad: inSedad,
                            outSedad: outSedad,
                            inMasrivi: inMasrivi,
                            outMasrivi: outMasrivi,
                            inBimbank: inBimbank,
                            outBimbank: outBimbank,
                            inTotal: inTotal,
                            netTreasury: netTreasury,
                          ),
                          icon: const Icon(Icons.picture_as_pdf_rounded,
                              size: 16),
                          label: const Text('PDF A4',
                              style: TextStyle(fontSize: 12)),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                          ),
                          onPressed: () {
                            openExternalUrl(
                              'https://wa.me/?text=${Uri.encodeComponent(waMessage)}',
                            );
                          },
                          icon: const Icon(Icons.chat_rounded, size: 16),
                          label: const Text('WhatsApp Patron',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ── Bandeau Bilan Trésorerie Net ──
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: netTreasury >= 0
                        ? const [Color(0xFF064E3B), Color(0xFF0F766E)]
                        : const [Color(0xFF7F1D1D), Color(0xFFDC2626)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '⚖️ BILAN TRÉSORERIE NET EN TEMPS RÉEL (ENTRÉES ENCAISSÉES − SORTIES)',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Ventes Encaissées (${_fmt(totCollectedSales)}) + Recouvrements 411 (${_fmt(totRecoveries)}) − Sorties (${_fmt(outTotal)})  ·  Crédits Clients accordés hors caisse : ${_fmt(totCreditSales)} MRU',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${netTreasury >= 0 ? '+' : ''}${_fmt(netTreasury)} MRU',
                      style: const TextStyle(
                        color: Color(0xFFFDE047),
                        fontWeight: FontWeight.w900,
                        fontSize: 22,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ── TABLEAU 1 : VENTES PAR POSTE / CAISSE & PORTEFEUILLES ──
              _sectionTitle(
                  p, '1. Ventes Séparées par Poste / Caisse & Portefeuilles'),
              _buildTableCard(
                p,
                headers: const [
                  ('Poste / Caisse', 4, TextAlign.left),
                  ('Espèces', 2, TextAlign.right),
                  ('Bankily', 2, TextAlign.right),
                  ('Sedad', 2, TextAlign.right),
                  ('Masrivi', 2, TextAlign.right),
                  ('Bimbank', 2, TextAlign.right),
                  ('Crédit 411', 2, TextAlign.right),
                  ('Total Poste', 3, TextAlign.right),
                ],
                rows: terminalRows
                    .map((r) => [
                          '${r.label} (${r.count})',
                          _fmt(r.cash),
                          _fmt(r.bankily),
                          _fmt(r.sedad),
                          _fmt(r.masrivi),
                          _fmt(r.bimbank),
                          _fmt(r.credit),
                          '${_fmt(r.total)} MRU',
                        ])
                    .toList(),
                footer: [
                  'TOTAL GÉNÉRAL VENTES (CA)',
                  _fmt(totCashSales),
                  _fmt(totBankilySales),
                  _fmt(totSedadSales),
                  _fmt(totMasriviSales),
                  _fmt(totBimbankSales),
                  _fmt(totCreditSales),
                  '${_fmt(totCaGlobal)} MRU',
                ],
                footerColor: const Color(0xFF065F46),
                footerBg: const Color(0xFFECFDF5),
              ),
              const SizedBox(height: 14),

              // ── TABLEAU 2 : RECOUVREMENTS CLIENTS (411 / KARNI) ──
              _sectionTitle(p,
                  '2. Recouvrements Clients (411 / Karni) — Encaissés sur la Période (${recoveries.length})'),
              _buildTableCard(
                p,
                headers: const [
                  ('Client (411)', 4, TextAlign.left),
                  ('Mode', 2, TextAlign.center),
                  ('Référence / Libellé', 5, TextAlign.left),
                  ('Montant Encaissé', 3, TextAlign.right),
                ],
                rows: recoveries.isEmpty
                    ? [
                        [
                          'Aucun recouvrement client sur cette période',
                          '—',
                          'Les règlements Karni / 411 apparaissent ici automatiquement',
                          '0 MRU',
                        ]
                      ]
                    : recoveries
                        .map((r) => [
                              r.clientName,
                              r.method,
                              r.reference,
                              '+ ${_fmt(r.amountMru)} MRU',
                            ])
                        .toList(),
                footer: [
                  'TOTAL RECOUVREMENTS CLIENTS',
                  '',
                  '',
                  '+ ${_fmt(totRecoveries)} MRU',
                ],
                footerColor: const Color(0xFF065F46),
                footerBg: const Color(0xFFECFDF5),
              ),
              const SizedBox(height: 14),

              // ── TABLEAU 3 : SORTIES D'ARGENT ──
              _sectionTitle(p,
                  '3. Sorties de Trésorerie (Fournisseurs 401 · Dépenses · Salaires & Avances)'),
              _buildTableCard(
                p,
                headers: const [
                  ('Catégorie de Sortie', 4, TextAlign.left),
                  ('Synthèse', 4, TextAlign.left),
                  ('Espèces', 2, TextAlign.right),
                  ('Mobile / Banque', 2, TextAlign.right),
                  ('Total Sorti', 3, TextAlign.right),
                ],
                rows: [
                  [
                    '🚚 Règlements Fournisseurs (401)',
                    '$supCount règlement(s) enregistré(s)',
                    _fmt(supCash),
                    _fmt(supMobile),
                    '${_fmt(supTotal)} MRU',
                  ],
                  [
                    '🧾 Dépenses & Frais Généraux',
                    '$expCount dépense(s) sur la période',
                    _fmt(expCash),
                    _fmt(expMobile),
                    '${_fmt(expTotal)} MRU',
                  ],
                  [
                    '👷 Salaires & Avances Personnel (421)',
                    '$salCount mouvement(s) de paie/avance',
                    _fmt(salCash),
                    _fmt(salMobile),
                    '${_fmt(salTotal)} MRU',
                  ],
                ],
                footer: [
                  'TOTAL SORTIES DE TRÉSORERIE',
                  '',
                  '- ${_fmt(outCash)}',
                  '- ${_fmt(outTotal - outCash)}',
                  '- ${_fmt(outTotal)} MRU',
                ],
                footerColor: const Color(0xFF991B1B),
                footerBg: const Color(0xFFFEF2F2),
              ),
              const SizedBox(height: 14),

              // ── TABLEAU 4 : COFFRE & PORTEFEUILLES + WHATSAPP PATRON ──
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 900;
                  final coffreCard = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(p,
                          '4. Répartition Physique Coffre & Portefeuilles (Net en Main)'),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Support', 4, TextAlign.left),
                          ('Entrées', 2, TextAlign.right),
                          ('Sorties', 2, TextAlign.right),
                          ('Solde Net', 3, TextAlign.right),
                        ],
                        rows: [
                          [
                            '💵 Espèces (Tiroirs + Coffre)',
                            _fmt(inCash),
                            _fmt(outCash),
                            '${_fmt(inCash - outCash)} MRU',
                          ],
                          [
                            '📱 Bankily',
                            _fmt(inBankily),
                            _fmt(outBankily),
                            '${_fmt(inBankily - outBankily)} MRU',
                          ],
                          [
                            '📱 Sedad',
                            _fmt(inSedad),
                            _fmt(outSedad),
                            '${_fmt(inSedad - outSedad)} MRU',
                          ],
                          [
                            '📱 Masrivi',
                            _fmt(inMasrivi),
                            _fmt(outMasrivi),
                            '${_fmt(inMasrivi - outMasrivi)} MRU',
                          ],
                          [
                            '📱 Bimbank',
                            _fmt(inBimbank),
                            _fmt(outBimbank),
                            '${_fmt(inBimbank - outBimbank)} MRU',
                          ],
                        ],
                        footer: [
                          'TOTAL TRÉSORERIE NETTE',
                          _fmt(inTotal),
                          _fmt(outTotal),
                          '${_fmt(netTreasury)} MRU',
                        ],
                        footerColor: const Color(0xFF065F46),
                        footerBg: const Color(0xFFECFDF5),
                      ),
                    ],
                  );
                  final waCard = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(p, '5. Résumé Rapide WhatsApp Patron'),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: const Color(0xFF86EFAC)),
                              ),
                              child: SelectableText(
                                waMessage,
                                style: const TextStyle(
                                  fontFamily: 'Consolas',
                                  fontSize: 12,
                                  height: 1.4,
                                  color: Color(0xFF14532D),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF16A34A),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () {
                                    openExternalUrl(
                                      'https://wa.me/?text=${Uri.encodeComponent(waMessage)}',
                                    );
                                  },
                                  icon:
                                      const Icon(Icons.send_rounded, size: 16),
                                  label: const Text('Envoyer sur WhatsApp'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(
                                        ClipboardData(text: waMessage));
                                    _toast('📋 Résumé copié dans le presse-papiers !');
                                  },
                                  icon:
                                      const Icon(Icons.copy_rounded, size: 16),
                                  label: const Text('Copier le texte'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 6, child: coffreCard),
                        const SizedBox(width: 14),
                        Expanded(flex: 5, child: waCard),
                      ],
                    );
                  }
                  return Column(
                    children: [coffreCard, const SizedBox(height: 14), waCard],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _periodChip(_MktFinPeriod period, String label) {
    final active = _period == period;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: active ? const Color(0xFF0F172A) : Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
      selected: active,
      selectedColor: Colors.amber,
      backgroundColor: Colors.white.withValues(alpha: 0.14),
      onSelected: (_) => setState(() => _period = period),
    );
  }

  Widget _sectionTitle(PosPalette p, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 18,
            decoration: BoxDecoration(
              color: const Color(0xFF0D9488),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: p.textPrimary,
                fontWeight: FontWeight.w900,
                fontSize: 14.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableCard(
    PosPalette p, {
    required List<(String label, int flex, TextAlign align)> headers,
    required List<List<String>> rows,
    required List<String> footer,
    required Color footerColor,
    required Color footerBg,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: const Color(0xFF0F172A),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: headers
                  .map((h) => Expanded(
                        flex: h.$2,
                        child: Text(
                          h.$1,
                          textAlign: h.$3,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 11.5,
                          ),
                        ),
                      ))
                  .toList(),
            ),
          ),
          ...rows.asMap().entries.map((entry) {
            final idx = entry.key;
            final cells = entry.value;
            return Container(
              color: idx.isEven ? p.surface : p.bg.withValues(alpha: 0.45),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: List.generate(headers.length, (i) {
                  final isLast = i == headers.length - 1;
                  return Expanded(
                    flex: headers[i].$2,
                    child: Text(
                      i < cells.length ? cells[i] : '',
                      textAlign: headers[i].$3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.textPrimary,
                        fontWeight: (i == 0 || isLast)
                            ? FontWeight.w800
                            : FontWeight.w500,
                        fontSize: 12.5,
                      ),
                    ),
                  );
                }),
              ),
            );
          }),
          Container(
            color: footerBg,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: List.generate(headers.length, (i) {
                return Expanded(
                  flex: headers[i].$2,
                  child: Text(
                    i < footer.length ? footer[i] : '',
                    textAlign: headers[i].$3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: footerColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 12.5,
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  void _exportCsv({
    required List<_TerminalRow> terminalRows,
    required List<_RecoveryRow> recoveries,
    required double supTotal,
    required double expTotal,
    required double salTotal,
    required double inCash,
    required double outCash,
    required double inBankily,
    required double outBankily,
    required double inSedad,
    required double outSedad,
    required double inMasrivi,
    required double outMasrivi,
    required double inBimbank,
    required double outBimbank,
    required double netTreasury,
  }) {
    final buf = StringBuffer();
    buf.writeln('TABLEAU DE BORD FINANCIER;${widget.store.tenantName};${_periodLabel()}');
    buf.writeln('');
    buf.writeln('Poste;Tickets/Docs;Especes;Bankily;Sedad;Masrivi;Bimbank;Credit_411;Total');
    for (final r in terminalRows) {
      buf.writeln(
        '${r.label};${r.count};${r.cash.round()};${r.bankily.round()};${r.sedad.round()};${r.masrivi.round()};${r.bimbank.round()};${r.credit.round()};${r.total.round()}',
      );
    }
    buf.writeln('');
    buf.writeln('RECOUVREMENTS CLIENTS 411;Mode;Reference;Montant');
    for (final rec in recoveries) {
      buf.writeln(
          '${rec.clientName};${rec.method};${rec.reference};${rec.amountMru.round()}');
    }
    buf.writeln('');
    buf.writeln('SORTIES;Montant');
    buf.writeln('Fournisseurs 401;${supTotal.round()}');
    buf.writeln('Depenses;${expTotal.round()}');
    buf.writeln('Salaires & Avances;${salTotal.round()}');
    buf.writeln('');
    buf.writeln('TRESORERIE NETTE PAR SUPPORT;Entrees;Sorties;Solde_Net');
    buf.writeln('Especes;${inCash.round()};${outCash.round()};${(inCash - outCash).round()}');
    buf.writeln('Bankily;${inBankily.round()};${outBankily.round()};${(inBankily - outBankily).round()}');
    buf.writeln('Sedad;${inSedad.round()};${outSedad.round()};${(inSedad - outSedad).round()}');
    buf.writeln('Masrivi;${inMasrivi.round()};${outMasrivi.round()};${(inMasrivi - outMasrivi).round()}');
    buf.writeln('Bimbank;${inBimbank.round()};${outBimbank.round()};${(inBimbank - outBimbank).round()}');
    buf.writeln('TOTAL NET;;;${netTreasury.round()}');

    downloadTextFile(
      'bilan_financier_${widget.store.tenantCode.toLowerCase()}.csv',
      buf.toString(),
    );
    _toast('📥 Export Excel / CSV téléchargé !');
  }

  void _printPdf({
    required List<_TerminalRow> terminalRows,
    required List<_RecoveryRow> recoveries,
    required double totCashSales,
    required double totBankilySales,
    required double totSedadSales,
    required double totMasriviSales,
    required double totBimbankSales,
    required double totCreditSales,
    required double totCaGlobal,
    required double totRecoveries,
    required double supCash,
    required double supMobile,
    required double supTotal,
    required double expCash,
    required double expMobile,
    required double expTotal,
    required double salCash,
    required double salMobile,
    required double salTotal,
    required double outCash,
    required double outTotal,
    required double inCash,
    required double inBankily,
    required double outBankily,
    required double inSedad,
    required double outSedad,
    required double inMasrivi,
    required double outMasrivi,
    required double inBimbank,
    required double outBimbank,
    required double inTotal,
    required double netTreasury,
  }) {
    const esc = HtmlEscape();
    final tRowsHtml = terminalRows
        .map((r) => '''
<tr>
  <td><b>${esc.convert(r.label)}</b> (${r.count})</td>
  <td class="r">${_fmt(r.cash)}</td>
  <td class="r">${_fmt(r.bankily)}</td>
  <td class="r">${_fmt(r.sedad)}</td>
  <td class="r">${_fmt(r.masrivi)}</td>
  <td class="r">${_fmt(r.bimbank)}</td>
  <td class="r">${_fmt(r.credit)}</td>
  <td class="r"><b>${_fmt(r.total)} MRU</b></td>
</tr>''')
        .join();
    final rRowsHtml = recoveries.isEmpty
        ? '<tr><td colspan="4" style="color:#64748b;">Aucun recouvrement client sur la période.</td></tr>'
        : recoveries
            .map((r) => '''
<tr>
  <td><b>${esc.convert(r.clientName)}</b></td>
  <td>${esc.convert(r.method)}</td>
  <td>${esc.convert(r.reference)}</td>
  <td class="r"><b>+ ${_fmt(r.amountMru)} MRU</b></td>
</tr>''')
            .join();

    final bodyHtml = '''
<style>
  table { width:100%; border-collapse:collapse; margin:8px 0 14px; font-size:11px; }
  th { background:#0f172a; color:#fff; padding:6px 8px; text-align:left; }
  th.r, td.r { text-align:right; }
  td { padding:6px 8px; border-bottom:1px solid #e2e8f0; }
  .tot td { background:#ecfdf5; font-weight:900; color:#065f46; border-top:2px solid #0d9488; }
  .out td { background:#fef2f2; font-weight:900; color:#991b1b; border-top:2px solid #dc2626; }
  .net { background:#064e3b; color:#fff; padding:12px 16px; border-radius:8px; display:flex; justify-content:space-between; align-items:center; font-weight:900; margin:10px 0; }
</style>
<h2 style="margin:0 0 4px;">${esc.convert(widget.store.tenantName)} — Bilan Financier &amp; Trésorerie</h2>
<div style="color:#475569;font-size:12px;margin-bottom:10px;">Période : ${esc.convert(_periodLabel())}</div>
<div class="net">
  <span>⚖️ TRÉSORERIE NETTE (Entrées Encaissées − Sorties)</span>
  <span style="font-size:18px;color:#fde047;">${netTreasury >= 0 ? '+' : ''}${_fmt(netTreasury)} MRU</span>
</div>
<h3>1. Ventes par Poste / Caisse &amp; Portefeuilles</h3>
<table>
  <thead><tr><th>Poste</th><th class="r">Espèces</th><th class="r">Bankily</th><th class="r">Sedad</th><th class="r">Masrivi</th><th class="r">Bimbank</th><th class="r">Crédit 411</th><th class="r">Total</th></tr></thead>
  <tbody>
    $tRowsHtml
    <tr class="tot"><td>TOTAL VENTES (CA)</td><td class="r">${_fmt(totCashSales)}</td><td class="r">${_fmt(totBankilySales)}</td><td class="r">${_fmt(totSedadSales)}</td><td class="r">${_fmt(totMasriviSales)}</td><td class="r">${_fmt(totBimbankSales)}</td><td class="r">${_fmt(totCreditSales)}</td><td class="r">${_fmt(totCaGlobal)} MRU</td></tr>
  </tbody>
</table>
<h3>2. Recouvrements Clients (411 / Karni)</h3>
<table>
  <thead><tr><th>Client</th><th>Mode</th><th>Référence</th><th class="r">Montant</th></tr></thead>
  <tbody>
    $rRowsHtml
    <tr class="tot"><td colspan="3">TOTAL RECOUVREMENTS</td><td class="r">+ ${_fmt(totRecoveries)} MRU</td></tr>
  </tbody>
</table>
<h3>3. Sorties de Trésorerie</h3>
<table>
  <thead><tr><th>Catégorie</th><th class="r">Espèces</th><th class="r">Mobile / Banque</th><th class="r">Total Sorti</th></tr></thead>
  <tbody>
    <tr><td>Règlements Fournisseurs (401)</td><td class="r">${_fmt(supCash)}</td><td class="r">${_fmt(supMobile)}</td><td class="r"><b>${_fmt(supTotal)} MRU</b></td></tr>
    <tr><td>Dépenses &amp; Frais Généraux</td><td class="r">${_fmt(expCash)}</td><td class="r">${_fmt(expMobile)}</td><td class="r"><b>${_fmt(expTotal)} MRU</b></td></tr>
    <tr><td>Salaires &amp; Avances Personnel</td><td class="r">${_fmt(salCash)}</td><td class="r">${_fmt(salMobile)}</td><td class="r"><b>${_fmt(salTotal)} MRU</b></td></tr>
    <tr class="out"><td>TOTAL SORTIES</td><td class="r">- ${_fmt(outCash)}</td><td class="r">- ${_fmt(outTotal - outCash)}</td><td class="r">- ${_fmt(outTotal)} MRU</td></tr>
  </tbody>
</table>
<h3>4. Répartition Coffre &amp; Portefeuilles</h3>
<table>
  <thead><tr><th>Support</th><th class="r">Entrées</th><th class="r">Sorties</th><th class="r">Solde Net</th></tr></thead>
  <tbody>
    <tr><td>Espèces</td><td class="r">${_fmt(inCash)}</td><td class="r">${_fmt(outCash)}</td><td class="r"><b>${_fmt(inCash - outCash)} MRU</b></td></tr>
    <tr><td>Bankily</td><td class="r">${_fmt(inBankily)}</td><td class="r">${_fmt(outBankily)}</td><td class="r"><b>${_fmt(inBankily - outBankily)} MRU</b></td></tr>
    <tr><td>Sedad</td><td class="r">${_fmt(inSedad)}</td><td class="r">${_fmt(outSedad)}</td><td class="r"><b>${_fmt(inSedad - outSedad)} MRU</b></td></tr>
    <tr><td>Masrivi</td><td class="r">${_fmt(inMasrivi)}</td><td class="r">${_fmt(outMasrivi)}</td><td class="r"><b>${_fmt(inMasrivi - outMasrivi)} MRU</b></td></tr>
    <tr><td>Bimbank</td><td class="r">${_fmt(inBimbank)}</td><td class="r">${_fmt(outBimbank)}</td><td class="r"><b>${_fmt(inBimbank - outBimbank)} MRU</b></td></tr>
    <tr class="tot"><td>TOTAL NET</td><td class="r">${_fmt(inTotal)}</td><td class="r">${_fmt(outTotal)}</td><td class="r">${_fmt(netTreasury)} MRU</td></tr>
  </tbody>
</table>
''';
    printReportA4Html('Bilan Financier — ${widget.store.tenantName}', bodyHtml);
  }
}
