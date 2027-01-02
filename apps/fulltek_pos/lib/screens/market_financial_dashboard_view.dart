import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/finance_diagnostic_audit_dialog.dart';

/// 📊 Tableau de Bord Financier & Trésorerie Patron (Supermarché — Temps Réel)
/// - Ventes séparées par Poste / Caisse (C1, C2, Back-Office Gros/B2B) × Portefeuilles
/// - Détail Clients à Crédit (411) + Détail Recouvrements Clients (411)
/// - Détail Fournisseurs livrés (Achats 401) + Détail Fournisseurs réglés (Sorties 401)
/// - Détail Avances & Salaires Personnel (421) + Dépenses
/// - Bilan Trésorerie Net Temps Réel + Coffre & Portefeuilles + Export Excel / PDF A4 / WhatsApp Patron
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

class _ClientCreditRow {
  final String clientName;
  final String docRef;
  final String source;
  final double amountMru;
  const _ClientCreditRow({
    required this.clientName,
    required this.docRef,
    required this.source,
    required this.amountMru,
  });
}

class _B2bPaidInvoiceRow {
  final String clientName;
  final String docRef;
  final String dateTimeLabel;
  final String payMethod;
  final double totalTtcMru;
  final double paidMru;
  final double remainingMru;
  final bool isAvoir;
  const _B2bPaidInvoiceRow({
    required this.clientName,
    required this.docRef,
    required this.dateTimeLabel,
    required this.payMethod,
    required this.totalTtcMru,
    required this.paidMru,
    required this.remainingMru,
    this.isAvoir = false,
  });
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

class _SupplierSupplyRow {
  final String supplierName;
  final String docRef;
  final double totalTtcMru;
  final double paidMru;
  final double remainingMru;
  const _SupplierSupplyRow({
    required this.supplierName,
    required this.docRef,
    required this.totalTtcMru,
    required this.paidMru,
    required this.remainingMru,
  });
}

class _SupplierPayoutRow {
  final String supplierName;
  final String method;
  final String docRef;
  final double paidMru;
  const _SupplierPayoutRow({
    required this.supplierName,
    required this.method,
    required this.docRef,
    required this.paidMru,
  });
}

class _PayrollDetailRow {
  final String employeeName;
  final String typeLabel;
  final String account;
  final String note;
  final double amountMru;
  const _PayrollDetailRow({
    required this.employeeName,
    required this.typeLabel,
    required this.account,
    required this.note,
    required this.amountMru,
  });
}

class _OverdueClientRow {
  final String clientName;
  final String phone;
  final String docRef;
  final String dueDateLabel;
  final int overdueDays;
  final double remainingMru;
  const _OverdueClientRow({
    required this.clientName,
    required this.phone,
    required this.docRef,
    required this.dueDateLabel,
    required this.overdueDays,
    required this.remainingMru,
  });
}

class _DiscountDetailRow {
  final String ticketNumber;
  final String cashierName;
  final String clientName;
  final double grossMru;
  final double discountMru;
  final double netMru;
  const _DiscountDetailRow({
    required this.ticketNumber,
    required this.cashierName,
    required this.clientName,
    required this.grossMru,
    required this.discountMru,
    required this.netMru,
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
    Future.microtask(() async {
      await widget.store.fetchBackOfficeData();
      await widget.store.fetchMarketCloudState();
    });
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

  bool get _isAr => widget.store.lang == 'ar';
  String _t(String fr, String ar) => _isAr ? ar : fr;

  String _periodLabel() {
    switch (_period) {
      case _MktFinPeriod.today:
        return _t("Aujourd'hui (En cours)", 'اليوم (جاري)');
      case _MktFinPeriod.yesterday:
        return _t('Hier', 'أمس');
      case _MktFinPeriod.week:
        return _t('7 jours', '7 أيام');
      case _MktFinPeriod.month:
        return _t('Ce mois (30j)', 'هذا الشهر (30 يوم)');
      case _MktFinPeriod.year:
        return _t('Annuel (365j)', 'سنوي (365 يوم)');
      case _MktFinPeriod.all:
        return _t('Tout', 'الكل');
      case _MktFinPeriod.exactDay:
        return '${_t('Jour précis', 'يوم محدد')} : ${_fmtDate(_exactDay)}';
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

  DateTime _parseIso(String raw) {
    final s = raw.trim();
    final dt = DateTime.tryParse(s);
    if (dt == null) return DateTime(2000, 1, 1);
    // Date-only ISO string (ex: "2026-12-18") -> anchor at 12:00 noon so it is NEVER shifted
    // to yesterday by a 05:00 business-day cutoff!
    if (s.length <= 10) {
      return DateTime(dt.year, dt.month, dt.day, 12, 0);
    }
    return dt;
  }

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
        // ── 1. VENTES PAR CAISSE / POSTE + CRÉDITS CLIENTS DÉTAILLÉS ──
        // Unified multi-terminal source of truth: group Market Cloud saleRecords by
        // unique checkout batch (msl-<microseconds>) so C1, C2, C3 ALWAYS display
        // the exact same totals and ticket counts (even if two historical tickets
        // ever collided on the same ticketNumber), enriched with completedOrders
        // split-payment details when matching (ticket + amount + timestamp).
        final orders = store.completedOrders
            .where((o) => !o.isTraining && _inPeriod(o.paidAt ?? o.createdAt))
            .toList();

        final termMap = <String, _TerminalRow>{};
        final termTicketCount = <String, int>{};
        final clientCredits = <_ClientCreditRow>[];
        final seenInvoiceDocs = <String>{};
        final matchedOrderIds = <String>{};

        String srBatchKey(dynamic sr) {
          final rawId = '${sr.id}'.trim();
          final parts = rawId.split('-');
          if (parts.length >= 3 && parts[0] == 'msl') {
            return 'msl-${parts[1]}';
          }
          final soldMs = (sr.soldAt as DateTime).millisecondsSinceEpoch ~/ 2000;
          return '${sr.ticketNumber}|$soldMs|${sr.paymentMethod}|${sr.terminalCode}';
        }

        final srBatches = <String, List<dynamic>>{};
        for (final sr in store.market.saleRecords) {
          if (!_inPeriod(sr.soldAt)) continue;
          srBatches.putIfAbsent(srBatchKey(sr), () => []).add(sr);
        }

        for (final entry in srBatches.entries) {
          final lines = entry.value;
          if (lines.isEmpty) continue;
          final first = lines.first;
          final tKey = '${first.ticketNumber}'.trim().toUpperCase();
          final batchSoldAt = first.soldAt as DateTime;
          final ticketSum = lines.fold<double>(
            0.0,
            (s, x) => s + ((x.lineTotalTtcMru as num).toDouble()),
          );

          // Try to find the exact matching local/cloud PosOrder (for Mixte split breakdown / customer name)
          PosOrder? matchedOrd;
          for (final o in orders) {
            if (matchedOrderIds.contains(o.id)) continue;
            final oBaseTicket =
                o.ticketNumber.trim().split('#').first.toUpperCase();
            if (oBaseTicket != tKey &&
                o.ticketNumber.trim().toUpperCase() != tKey) {
              continue;
            }
            final oTime = o.paidAt ?? o.createdAt;
            if ((o.netTotal - ticketSum).abs() <= 1.5 &&
                oTime.difference(batchSoldAt).inSeconds.abs() <= 180) {
              matchedOrd = o;
              matchedOrderIds.add(o.id);
              break;
            }
          }

          final rawTerm = '${first.terminalCode}'.trim().toUpperCase();
          final fallbackCode = tKey.contains('-')
              ? tKey.split('-').first.trim().toUpperCase()
              : 'C1';
          final code = rawTerm.isNotEmpty
              ? rawTerm
              : (fallbackCode.isEmpty ? 'C1' : fallbackCode);
          final isBoCode = code == 'FAC' ||
              code == 'BL' ||
              code == 'BO' ||
              code == 'BACK-OFFICE';
          if (isBoCode) seenInvoiceDocs.add(tKey);
          final normCode = isBoCode ? 'BACK-OFFICE' : code;
          termTicketCount[normCode] = (termTicketCount[normCode] ?? 0) + 1;
          final row = termMap.putIfAbsent(
            normCode,
            () => _TerminalRow(
              label: isBoCode
                  ? '🏢 Back-Office (Gros / B2B)'
                  : '🖥️ Caisse $normCode',
              count: 0,
              isBackOffice: isBoCode,
            ),
          );

        String resolveCreditClientName(
          PosOrder? ord,
          PaymentEntry pay, [
          String fallbackPayMethod = '',
        ]) {
          final kid = (pay.karniCustomerId ?? '').trim();
          if (kid.isNotEmpty) {
            final kc =
                store.karniCustomers.where((c) => c.id == kid).firstOrNull;
            if (kc != null && kc.name.trim().isNotEmpty) {
              return kc.name.trim();
            }
          }
          final cn = (ord?.customerName ?? '').trim();
          if (cn.isNotEmpty && cn.toLowerCase() != 'client compte 411') {
            return cn;
          }
          final fb = fallbackPayMethod.trim();
          if (fb.isNotEmpty) {
            final cleaned = fb
                .replaceFirst(
                    RegExp(r'^(Compte|Client)\s+', caseSensitive: false), '')
                .trim();
            if (cleaned.isNotEmpty &&
                cleaned.toLowerCase() != 'karni' &&
                cleaned.toLowerCase() != 'crédit' &&
                cleaned.toLowerCase() != 'credit') {
              return cleaned;
            }
          }
          return 'Client Compte 411';
        }

        if (matchedOrd != null && matchedOrd.payments.isNotEmpty) {
            for (final pay in matchedOrd.payments) {
              final ch = _channelKeyFromPaymentMethod(pay.method);
              _addToRow(row, ch, pay.amountMru);
              if (ch == 'credit' && pay.amountMru > 0) {
                clientCredits.add(_ClientCreditRow(
                  clientName: resolveCreditClientName(
                    matchedOrd,
                    pay,
                    '${first.paymentMethod}',
                  ),
                  docRef: matchedOrd.ticketNumber,
                  source: isBoCode ? 'Back-Office' : 'Caisse $normCode',
                  amountMru: pay.amountMru,
                ));
              }
            }
          } else {
            final parsedPays = PaymentMethod.parseEntries(
                '${first.paymentMethod}', ticketSum);
            for (final pay in parsedPays) {
              final ch = _channelKeyFromPaymentMethod(pay.method);
              _addToRow(row, ch, pay.amountMru);
              if (ch == 'credit' && pay.amountMru > 0) {
                clientCredits.add(_ClientCreditRow(
                  clientName: '${first.paymentMethod}',
                  docRef: '${first.ticketNumber}',
                  source: isBoCode ? 'Back-Office' : 'Caisse $normCode',
                  amountMru: pay.amountMru,
                ));
              }
            }
          }
        }

        // Also include any remaining non-Market / Back-Office completedOrders that had no saleRecords batch
        for (final o in orders) {
          if (matchedOrderIds.contains(o.id)) continue;
          final tKey = o.ticketNumber.trim().split('#').first.toUpperCase();
          final rawCode = tKey.contains('-')
              ? tKey.split('-').first.trim().toUpperCase()
              : 'C1';
          final isBoCode =
              rawCode == 'FAC' || rawCode == 'BL' || rawCode == 'BO';
          // Skip stale local PosOrder if saleRecords already contains batches for Market POS terminals
          // unless there are zero saleRecords for that ticket number at all (e.g. direct service/B2B)
          final hasAnySrWithSameTicket = srBatches.values.any((lines) =>
              lines.isNotEmpty &&
              '${lines.first.ticketNumber}'.trim().toUpperCase() == tKey);
          if (!isBoCode && hasAnySrWithSameTicket) continue;

          if (isBoCode) seenInvoiceDocs.add(tKey);
          final code = isBoCode ? 'BACK-OFFICE' : (rawCode.isEmpty ? 'C1' : rawCode);
          termTicketCount[code] = (termTicketCount[code] ?? 0) + 1;
          final row = termMap.putIfAbsent(
            code,
            () => _TerminalRow(
              label: isBoCode ? '🏢 Back-Office (Gros / B2B)' : '🖥️ Caisse $code',
              count: 0,
              isBackOffice: isBoCode,
            ),
          );
          if (o.payments.isEmpty) {
            row.cash += o.netTotal;
          } else {
            for (final pay in o.payments) {
              final ch = _channelKeyFromPaymentMethod(pay.method);
              _addToRow(row, ch, pay.amountMru);
              if (ch == 'credit' && pay.amountMru > 0) {
                String resolvedName = (o.customerName ?? '').trim();
                final kid = (pay.karniCustomerId ?? '').trim();
                if (kid.isNotEmpty) {
                  final kc = store.karniCustomers
                      .where((c) => c.id == kid)
                      .firstOrNull;
                  if (kc != null && kc.name.trim().isNotEmpty) {
                    resolvedName = kc.name.trim();
                  }
                }
                clientCredits.add(_ClientCreditRow(
                  clientName: resolvedName.isNotEmpty
                      ? resolvedName
                      : 'Client Compte 411',
                  docRef: o.ticketNumber,
                  source: isBoCode ? 'Back-Office' : 'Caisse $code',
                  amountMru: pay.amountMru,
                ));
              }
            }
          }
        }

        // Back-Office B2B / Gros Invoices & Avoirs (hors Devis & documents Convertis)
        final b2bInvoices = store.restoInvoices
            .where((inv) =>
                !inv.isDevis &&
                !inv.isConverted &&
                !seenInvoiceDocs.contains(inv.docNumber.trim().toUpperCase()) &&
                _inPeriod(_parseIso(inv.docDate)))
            .toList();

        final b2bPaidInvoices = <_B2bPaidInvoiceRow>[];
        if (b2bInvoices.isNotEmpty) {
          final boRow = termMap.putIfAbsent(
            'BACK-OFFICE',
            () => _TerminalRow(
              label: '🏢 Back-Office (Gros / B2B)',
              count: 0,
              isBackOffice: true,
            ),
          );
          for (final inv in b2bInvoices) {
            final isAvoir = inv.isAvoir || inv.totalTtcMru < 0;
            final clientLabel = inv.clientName.trim().isNotEmpty
                ? inv.clientName.trim()
                : 'Client B2B';
            if (!isAvoir) {
              termTicketCount['BACK-OFFICE'] =
                  (termTicketCount['BACK-OFFICE'] ?? 0) + 1;
              final maxInv = inv.totalTtcMru > 0 ? inv.totalTtcMru : 0.0;
              final paid = maxInv > 0 ? inv.paidMru.clamp(0.0, maxInv) : 0.0;
              final rem = maxInv > 0 ? (maxInv - paid).clamp(0.0, maxInv) : 0.0;
              if (paid > 0) {
                _addToRow(boRow, _channelKeyFromString(inv.payMethod), paid);
                b2bPaidInvoices.add(_B2bPaidInvoiceRow(
                  clientName: clientLabel,
                  docRef: inv.docNumber,
                  dateTimeLabel: inv.docDateTimeLabel,
                  payMethod: inv.payMethod.trim().isNotEmpty
                      ? inv.payMethod.trim()
                      : 'Espèces',
                  totalTtcMru: maxInv,
                  paidMru: paid,
                  remainingMru: rem,
                ));
              }
              if (rem > 0) {
                boRow.credit += rem;
                clientCredits.add(_ClientCreditRow(
                  clientName: clientLabel,
                  docRef: inv.docNumber,
                  source: inv.isBl ? 'BL B2B' : 'Facturation B2B',
                  amountMru: rem,
                ));
              }
            } else {
              // Facture d'Avoir : déduit le remboursement du canal encaissé et/ou réduit le Crédit 411
              final refunded = inv.paidMru < 0 ? inv.paidMru : 0.0;
              final creditReduction = inv.totalTtcMru - refunded;
              if (refunded.abs() > 0.01) {
                _addToRow(boRow, _channelKeyFromString(inv.payMethod), refunded);
                b2bPaidInvoices.add(_B2bPaidInvoiceRow(
                  clientName: clientLabel,
                  docRef: inv.docNumber,
                  dateTimeLabel: inv.docDateTimeLabel,
                  payMethod: inv.payMethod.trim().isNotEmpty
                      ? inv.payMethod.trim()
                      : 'Espèces',
                  totalTtcMru: inv.totalTtcMru,
                  paidMru: refunded,
                  remainingMru: 0,
                  isAvoir: true,
                ));
              }
              if (creditReduction.abs() > 0.01) {
                boRow.credit += creditReduction;
                clientCredits.add(_ClientCreditRow(
                  clientName: clientLabel,
                  docRef: inv.docNumber,
                  source: '↩️ Avoir Client',
                  amountMru: creditReduction,
                ));
              }
            }
          }
        }

        final sortedCodes = termMap.keys.toList()
          ..sort((a, b) {
            if (a == 'BACK-OFFICE') return 1;
            if (b == 'BACK-OFFICE') return -1;
            return a.compareTo(b);
          });
        final terminalRows = <_TerminalRow>[
          for (final code in sortedCodes)
            _TerminalRow(
              label: termMap[code]!.label,
              count: termTicketCount[code] ?? 0,
              isBackOffice: code == 'BACK-OFFICE',
            )
              ..cash = termMap[code]!.cash
              ..bankily = termMap[code]!.bankily
              ..sedad = termMap[code]!.sedad
              ..masrivi = termMap[code]!.masrivi
              ..bimbank = termMap[code]!.bimbank
              ..credit = termMap[code]!.credit,
        ];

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

        // ── 2C. CLIENTS ÉCHUS (ALERTE QUOTIDIENNE : FACTURES & COMPTES 411 À ÉCHÉANCE DÉPASSÉE) ──
        final nowDay = DateTime.now();
        final todayStart = DateTime(nowDay.year, nowDay.month, nowDay.day);
        final overdueClients = <_OverdueClientRow>[];
        final overdueClientNames = <String>{};
        for (final inv in store.restoInvoices) {
          if (inv.isDevis || inv.isAvoir || inv.isConverted || inv.isCredited) {
            continue;
          }
          final matchedCust = store.karniCustomers
              .where((c) =>
                  c.name.trim().toLowerCase() ==
                  inv.clientName.trim().toLowerCase())
              .firstOrNull;
          double rem = inv.remainingMru;
          if (matchedCust != null) {
            final custDue = store.effectiveClientBalanceDueMru(matchedCust);
            if (custDue <= 0.01) continue;
            if (rem > custDue) rem = custDue;
          }
          if (rem <= 0.01) continue;
          final docDt = _parseIso(inv.docDate);
          final termDays = matchedCust?.paymentTermDays ?? 30;
          final dueDt = DateTime(docDt.year, docDt.month, docDt.day)
              .add(Duration(days: termDays));
          final overdueDays = todayStart.difference(dueDt).inDays;
          if (overdueDays >= 0) {
            overdueClientNames.add(inv.clientName.trim().toLowerCase());
            overdueClients.add(_OverdueClientRow(
              clientName: inv.clientName.trim().isNotEmpty
                  ? inv.clientName.trim()
                  : 'Client 411',
              phone: inv.clientPhone.trim().isNotEmpty
                  ? inv.clientPhone.trim()
                  : (matchedCust?.phone ?? ''),
              docRef: inv.docNumber,
              dueDateLabel: _fmtDate(dueDt),
              overdueDays: overdueDays,
              remainingMru: rem,
            ));
          }
        }
        for (final cust in store.karniCustomers) {
          final effDue = store.effectiveClientBalanceDueMru(cust);
          if (effDue <= 0.01) continue;
          if (overdueClientNames.contains(cust.name.trim().toLowerCase())) {
            continue;
          }
          final lastDay = DateTime(
            cust.lastActivity.year,
            cust.lastActivity.month,
            cust.lastActivity.day,
          );
          final termDays = cust.paymentTermDays > 0 ? cust.paymentTermDays : 30;
          final dueDt = lastDay.add(Duration(days: termDays));
          final overdueDays = todayStart.difference(dueDt).inDays;
          if (overdueDays >= 0) {
            overdueClients.add(_OverdueClientRow(
              clientName: cust.name,
              phone: cust.phone,
              docRef: cust.accountRef.isNotEmpty ? cust.accountRef : 'Compte 411',
              dueDateLabel: _fmtDate(dueDt),
              overdueDays: overdueDays,
              remainingMru: effDue,
            ));
          }
        }
        overdueClients.sort((a, b) => b.overdueDays.compareTo(a.overdueDays));
        final totOverdueClientsMru =
            overdueClients.fold<double>(0.0, (s, e) => s + e.remainingMru);

        // ── 2D. ÉTAT DES REMISES (CONTRÔLE QUOTIDIEN / PÉRIODE) ──
        final discountRows = <_DiscountDetailRow>[];
        double totDiscountsMru = 0;
        for (final o in orders) {
          final disc = o.discountAmount + o.lineDiscountsTotalMru;
          if (disc <= 0.01) continue;
          final gross = o.netTotal + disc;
          totDiscountsMru += disc;
          discountRows.add(_DiscountDetailRow(
            ticketNumber: o.ticketNumber,
            cashierName: o.staffName.trim().isNotEmpty ? o.staffName : 'Caisse',
            clientName: (o.customerName ?? '').trim().isNotEmpty
                ? o.customerName!.trim()
                : 'Client Comptoir',
            grossMru: gross,
            discountMru: disc,
            netMru: o.netTotal,
          ));
        }
        discountRows.sort((a, b) => b.discountMru.compareTo(a.discountMru));
        final totCaGlobal = totCollectedSales + totCreditSales;

        // ── 2. RECOUVREMENTS CLIENTS (411 / KARNI) — MÊME SOURCE QUE GRAND LIVRE & COMPTA ──
        final recoveries = <_RecoveryRow>[];
        double recCash = 0,
            recBankily = 0,
            recSedad = 0,
            recMasrivi = 0,
            recBimbank = 0;

        void addRecoveryChannel(String method, double paid) {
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

        final seenClientSettlementKeys = <String>{};
        for (final s in store.thirdPartySettlements) {
          if (s.tierType == 'CLIENT_411' &&
              s.amountMru > 0 &&
              _inPeriod(s.createdAt)) {
            final key =
                '${s.tierName.toLowerCase()}|${s.amountMru.round()}|${s.createdAt.day}';
            seenClientSettlementKeys.add(key);
            recoveries.add(_RecoveryRow(
              clientName: s.tierName,
              method: s.paymentMethod.isEmpty ? 'Espèces' : s.paymentMethod,
              reference:
                  '${s.source}${s.note.isNotEmpty ? ' · ${s.note}' : ''}',
              amountMru: s.amountMru,
            ));
            addRecoveryChannel(s.paymentMethod, s.amountMru);
          }
        }
        for (final ev in store.syncQueue) {
          if (ev.entityType == 'karni' && _inPeriod(ev.createdAt)) {
            final paid = ((ev.payload['paid_mru'] ?? 0) as num).toDouble();
            if (paid > 0) {
              final cname = '${ev.payload['customer_name'] ?? 'Client 411'}';
              final key =
                  '${cname.toLowerCase()}|${paid.round()}|${ev.createdAt.day}';
              if (seenClientSettlementKeys.contains(key)) continue;
              final method = '${ev.payload['pay_method'] ?? 'Espèces'}';
              recoveries.add(_RecoveryRow(
                clientName: cname,
                method: method,
                reference: ev.summary,
                amountMru: paid,
              ));
              addRecoveryChannel(method, paid);
            }
          }
        }
        final totRecoveries =
            recCash + recBankily + recSedad + recMasrivi + recBimbank;

        // ── 3. FOURNISSEURS (401) : LIVRAISONS REÇUES + RÈGLEMENTS VERSÉS (DÉTAIL) ──
        final supplierSupplies = <_SupplierSupplyRow>[];
        final supplierPayouts = <_SupplierPayoutRow>[];
        double supBoughtTotal = 0;
        double supCash = 0,
            supBankily = 0,
            supSedad = 0,
            supMasrivi = 0,
            supBimbank = 0;

        for (final pur in store.restoPurchases) {
          if (_inPeriod(_parseIso(pur.docDate))) {
            if (pur.status.toUpperCase() == 'RETURNED' ||
                pur.totalTtcMru < 0) {
              continue;
            }
            final maxPur = pur.totalTtcMru > 0 ? pur.totalTtcMru : 0.0;
            final rem = maxPur > 0
                ? (maxPur - pur.paidMru).clamp(0.0, maxPur)
                : 0.0;
            supBoughtTotal += pur.totalTtcMru;
            supplierSupplies.add(_SupplierSupplyRow(
              supplierName: pur.supplierName.trim().isEmpty
                  ? 'Fournisseur 401'
                  : pur.supplierName.trim(),
              docRef: pur.docNumber,
              totalTtcMru: pur.totalTtcMru,
              paidMru: pur.paidMru,
              remainingMru: rem,
            ));
            if (pur.paidMru > 0) {
              supplierPayouts.add(_SupplierPayoutRow(
                supplierName: pur.supplierName.trim().isEmpty
                    ? 'Fournisseur 401'
                    : pur.supplierName.trim(),
                method: pur.payMethod.isEmpty ? 'Espèces' : pur.payMethod,
                docRef: pur.docNumber,
                paidMru: pur.paidMru,
              ));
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
        }
        // Also include Market Goods Receipts (réceptions stock) ONLY if not already in restoPurchases
        // (avoids double-counting BR-1001 (ACH-1001) alongside ACH-1001 in both 3A and 3B!)
        final seenPurDocs =
            supplierSupplies.map((s) => s.docRef.trim().toUpperCase()).toSet();
        for (final br in store.market.receipts) {
          if (!_inPeriod(br.receivedAt)) continue;
          final brIdUp = br.id.trim().toUpperCase();
          final brInvUp = br.invoiceRef.trim().toUpperCase();
          if (seenPurDocs.contains(brIdUp) ||
              (brInvUp.isNotEmpty && seenPurDocs.contains(brInvUp))) {
            continue;
          }
          final tot = br.lines.fold<double>(
            0,
            (s, l) => s + (l.qtyUom * l.unitCostUomHtMru),
          );
          final brSupLow = br.supplierName.trim().toLowerCase();
          final dupBySupAndTotal = supplierSupplies.any((s) =>
              s.supplierName.trim().toLowerCase() == brSupLow &&
              (s.totalTtcMru - tot).abs() < 1.0);
          if (dupBySupAndTotal) continue;
          if (true) {
            final isPaidNow = br.paymentMode.toUpperCase() != 'CREDIT_401';
            final paidNow = isPaidNow ? tot : 0.0;
            supBoughtTotal += tot;
            supplierSupplies.add(_SupplierSupplyRow(
              supplierName: br.supplierName.trim().isEmpty
                  ? 'Fournisseur Réception'
                  : br.supplierName.trim(),
              docRef: br.invoiceRef.isNotEmpty ? '${br.id} (${br.invoiceRef})' : br.id,
              totalTtcMru: tot,
              paidMru: paidNow,
              remainingMru: tot - paidNow,
            ));
            if (paidNow > 0) {
              supplierPayouts.add(_SupplierPayoutRow(
                supplierName: br.supplierName.trim().isEmpty
                    ? 'Fournisseur Réception'
                    : br.supplierName.trim(),
                method: br.paymentMode,
                docRef: br.id,
                paidMru: paidNow,
              ));
              switch (_channelKeyFromString(br.paymentMode)) {
                case 'bankily':
                  supBankily += paidNow;
                  break;
                case 'sedad':
                  supSedad += paidNow;
                  break;
                case 'masrivi':
                  supMasrivi += paidNow;
                  break;
                case 'bimbank':
                  supBimbank += paidNow;
                  break;
                default:
                  supCash += paidNow;
                  break;
              }
            }
          }
        }
        // Also include direct Supplier Settlements from Compta / Caisse (thirdPartySettlements)
        for (final s in store.thirdPartySettlements) {
          if (s.tierType != 'CLIENT_411' &&
              s.amountMru > 0 &&
              _inPeriod(s.createdAt)) {
            supplierPayouts.add(_SupplierPayoutRow(
              supplierName: s.tierName,
              method: s.paymentMethod.isEmpty ? 'Espèces' : s.paymentMethod,
              docRef: '${s.source}${s.note.isNotEmpty ? ' · ${s.note}' : ''}',
              paidMru: s.amountMru,
            ));
            switch (_channelKeyFromString(s.paymentMethod)) {
              case 'bankily':
                supBankily += s.amountMru;
                break;
              case 'sedad':
                supSedad += s.amountMru;
                break;
              case 'masrivi':
                supMasrivi += s.amountMru;
                break;
              case 'bimbank':
                supBimbank += s.amountMru;
                break;
              default:
                supCash += s.amountMru;
                break;
            }
          }
        }
        final supMobile = supBankily + supSedad + supMasrivi + supBimbank;
        final supTotal = supCash + supMobile;

        // ── 4. DÉPENSES & SALAIRES / AVANCES PERSONNEL (DÉTAIL EMPLOYÉ PAR EMPLOYÉ) ──
        final expenseRows = <({
          String category,
          String label,
          String method,
          double amountMru,
        })>[];
        double expCash = 0,
            expBankily = 0,
            expSedad = 0,
            expMasrivi = 0,
            expBimbank = 0;
        int expCount = 0;
        for (final e in store.restoExpenses) {
          if (_inPeriod(_parseIso(e.expenseDate))) {
            expCount++;
            expenseRows.add((
              category: e.category.trim().isEmpty ? 'Charge' : e.category.trim(),
              label: e.label.trim().isEmpty ? 'Dépense' : e.label.trim(),
              method: e.payMethod.trim().isEmpty ? 'Espèces' : e.payMethod.trim(),
              amountMru: e.amountMru,
            ));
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

        final payrollRows = <_PayrollDetailRow>[];
        double salCash = 0,
            salBankily = 0,
            salSedad = 0,
            salMasrivi = 0,
            salBimbank = 0,
            salCompTotal = 0;
        for (final tx in store.payrollTransactions) {
          if (_inPeriod(tx.createdAt) && tx.amountMru > 0) {
            final accLow = tx.treasuryAccount.toLowerCase();
            final isNonCashComp = accLow.contains('comp') ||
                accLow.contains('421') ||
                accLow.contains('réajust') ||
                accLow.contains('reajust');
            final tLbl = switch (tx.type) {
              'ADVANCE' =>
                isNonCashComp ? 'Achat interne (421)' : 'Avance salaire',
              'LOAN_NEW' => 'Prêt employé',
              'SALARY_PAYOUT' => 'Paiement salaire',
              _ => tx.type,
            };
            payrollRows.add(_PayrollDetailRow(
              employeeName: tx.employeeName,
              typeLabel: tLbl,
              account: tx.treasuryAccount,
              note: tx.note.isEmpty ? '—' : tx.note,
              amountMru: tx.amountMru,
            ));
            if (isNonCashComp) {
              salCompTotal += tx.amountMru;
            } else {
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
        }
        final salMobile = salBankily + salSedad + salMasrivi + salBimbank;
        final salTotal = salCash + salMobile;

        final outCash = supCash + expCash + salCash;
        final outBankily = supBankily + expBankily + salBankily;
        final outSedad = supSedad + expSedad + salSedad;
        final outMasrivi = supMasrivi + expMasrivi + salMasrivi;
        final outBimbank = supBimbank + expBimbank + salBimbank;
        final outTotal = supTotal + expTotal + salTotal;

        // ── 5. SOLDE NET PAR PORTEFEUILLE ──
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
💳 Crédits Clients (411) : ${_fmt(totCreditSales)} MRU (${clientCredits.length})
📥 Recouvrements Clients 411 : +${_fmt(totRecoveries)} MRU (${recoveries.length})
──────────────────────
📦 Livraisons Fournisseurs reçues : ${_fmt(supBoughtTotal)} MRU (${supplierSupplies.length})
📤 Règlements Fournisseurs (401) : -${_fmt(supTotal)} MRU (${supplierPayouts.length})
📤 Dépenses : -${_fmt(expTotal)} MRU ($expCount)
📤 Salaires & Avances : -${_fmt(salTotal)} MRU (${payrollRows.length})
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
              // ── En-tête + Barre de période (Contraste 100 % lisible) & Exports ──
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
                              Text(
                                _t(
                                  '📊 Tableau de Bord Financier & Trésorerie Patron (Temps Réel)',
                                  '📊 لوحة القيادة المالية وخزينة المدير (مباشر)',
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                _t(
                                  'Ventes par Caisse · Détail Crédits & Recouvrements 411 · Détail Fournisseurs 401 · Détail Salaires & Avances · Solde Net Coffre',
                                  'المبيعات حسب الصندوق · تفاصيل ديون وتحصيلات الزبناء 411 · تفاصيل الموردين 401 · الرواتب والسلف · الرصيد الصافي للخزينة',
                                ),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.88),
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
                        _periodButton(_MktFinPeriod.today,
                            _t("🟢 Aujourd'hui", '🟢 اليوم')),
                        _periodButton(
                            _MktFinPeriod.yesterday, _t('Hier', 'أمس')),
                        _periodButton(
                            _MktFinPeriod.week, _t('7 jours', '7 أيام')),
                        _periodButton(
                            _MktFinPeriod.month, _t('Ce mois', 'هذا الشهر')),
                        _periodButton(
                            _MktFinPeriod.year, _t('Annuel', 'سنوي')),
                        _periodButton(_MktFinPeriod.all, _t('Tout', 'الكل')),
                        InkWell(
                          onTap: _pickExactDay,
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: _period == _MktFinPeriod.exactDay
                                  ? Colors.amber
                                  : const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: _period == _MktFinPeriod.exactDay
                                    ? Colors.amber.shade200
                                    : Colors.white.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              _period == _MktFinPeriod.exactDay
                                  ? '📅 ${_fmtDate(_exactDay)}'
                                  : _t('📅 Jour précis', '📅 يوم محدد'),
                              style: TextStyle(
                                color: _period == _MktFinPeriod.exactDay
                                    ? const Color(0xFF0F172A)
                                    : Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0284C7),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                          ),
                          onPressed: () async {
                            _toast('🔄 Synchronisation Multi-Caisses en cours…');
                            await store.syncPendingToCloud();
                            await store.pushMarketCloudState();
                            await store.fetchMarketCloudState(force: true);
                            await store.fetchBackOfficeData();
                            await store.syncAllForNewPcFromCloud();
                            if (mounted) setState(() {});
                            _toast('✅ Données C1/C2/C3/Back-Office synchronisées !');
                          },
                          icon: const Icon(Icons.sync_rounded, size: 16),
                          label: Text(
                              _t('Sync Multi-Caisses', 'مزامنة الصناديق'),
                              style: const TextStyle(fontSize: 12)),
                        ),
                        if (store.canCurrent(PosPermission.runDiagnosticRepair))
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                            ),
                            onPressed: () => showFinanceDiagnosticAuditDialog(
                                context, store),
                            icon:
                                const Icon(Icons.fact_check_rounded, size: 16),
                            label: const Text('Audit Finances & X/Z',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF15803D),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                          ),
                          onPressed: () => _exportCsv(
                            terminalRows: terminalRows,
                            clientCredits: clientCredits,
                            recoveries: recoveries,
                            supplierSupplies: supplierSupplies,
                            supplierPayouts: supplierPayouts,
                            payrollRows: payrollRows,
                            expTotal: expTotal,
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
                            b2bPaidInvoices: b2bPaidInvoices,
                            clientCredits: clientCredits,
                            recoveries: recoveries,
                            supplierSupplies: supplierSupplies,
                            supplierPayouts: supplierPayouts,
                            payrollRows: payrollRows,
                            totCashSales: totCashSales,
                            totBankilySales: totBankilySales,
                            totSedadSales: totSedadSales,
                            totMasriviSales: totMasriviSales,
                            totBimbankSales: totBimbankSales,
                            totCreditSales: totCreditSales,
                            totCaGlobal: totCaGlobal,
                            totRecoveries: totRecoveries,
                            supBoughtTotal: supBoughtTotal,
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
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 10,
                            runSpacing: 6,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.amberAccent
                                        .withValues(alpha: 0.55),
                                  ),
                                ),
                                child: Text(
                                  '🏷️ Total Remises : ${_fmt(totDiscountsMru)} MRU (${discountRows.length} ticket${discountRows.length > 1 ? 's' : ''})',
                                  style: const TextStyle(
                                    color: Color(0xFFFDE68A),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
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

              // ── 1. VENTES PAR POSTE / CAISSE & PORTEFEUILLES ──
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
                rows: terminalRows.isEmpty
                    ? [
                        [
                          'Aucune vente sur cette période',
                          '0',
                          '0',
                          '0',
                          '0',
                          '0',
                          '0',
                          '0 MRU',
                        ]
                      ]
                    : terminalRows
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
              if (b2bPaidInvoices.isNotEmpty) ...[
                const SizedBox(height: 14),
                _sectionTitle(
                  p,
                  '1B. Détail Factures B2B Encaissées (Back-Office) — ${b2bPaidInvoices.length} pièce(s) · Déjà inclus dans Section 1',
                ),
                _buildTableCard(
                  p,
                  headers: const [
                    ('Client (411)', 4, TextAlign.left),
                    ('N° Facture / Avoir', 3, TextAlign.left),
                    ('Date & Heure', 3, TextAlign.left),
                    ('Mode', 2, TextAlign.center),
                    ('Total TTC', 2, TextAlign.right),
                    ('Encaissé', 2, TextAlign.right),
                  ],
                  rows: b2bPaidInvoices
                      .map((b) => [
                            b.clientName,
                            b.isAvoir ? '↩️ ${b.docRef}' : b.docRef,
                            b.dateTimeLabel,
                            b.payMethod,
                            '${_fmt(b.totalTtcMru)} MRU',
                            '${b.paidMru >= 0 ? '+' : ''}${_fmt(b.paidMru)} MRU',
                          ])
                      .toList(),
                  footer: [
                    'TOTAL FACTURES B2B ENCAISSÉES (inclus en Section 1)',
                    '${b2bPaidInvoices.length} pièce(s)',
                    '',
                    '',
                    '${_fmt(b2bPaidInvoices.fold<double>(0, (s, b) => s + b.totalTtcMru))} MRU',
                    '${_fmt(b2bPaidInvoices.fold<double>(0, (s, b) => s + b.paidMru))} MRU',
                  ],
                  footerColor: const Color(0xFF065F46),
                  footerBg: const Color(0xFFECFDF5),
                ),
              ],
              const SizedBox(height: 14),

              // ── 2. CLIENTS (411) : CRÉDITS ACCORDÉS (DÉTAIL) & RECOUVREMENTS (DÉTAIL) ──
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 960;
                  final creditsBox = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(p,
                          '2A. Clients ayant pris à Crédit (411) — Détail (${clientCredits.length})'),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Client (411)', 4, TextAlign.left),
                          ('Pièce / Ticket', 3, TextAlign.left),
                          ('Origine', 2, TextAlign.center),
                          ('Crédit (MRU)', 3, TextAlign.right),
                        ],
                        rows: clientCredits.isEmpty
                            ? [
                                [
                                  'Aucun crédit client accordé',
                                  '—',
                                  '—',
                                  '0 MRU',
                                ]
                              ]
                            : clientCredits
                                .map((cr) => [
                                      cr.clientName,
                                      cr.docRef,
                                      cr.source,
                                      '${_fmt(cr.amountMru)} MRU',
                                    ])
                                .toList(),
                        footer: [
                          'TOTAL CRÉDITS CLIENTS',
                          '',
                          '',
                          '${_fmt(totCreditSales)} MRU',
                        ],
                        footerColor: const Color(0xFF9A3412),
                        footerBg: const Color(0xFFFFF7ED),
                      ),
                    ],
                  );
                  final recovBox = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(p,
                          '2B. Clients ayant payé (Recouvrements 411) — Détail (${recoveries.length})'),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Client (411)', 4, TextAlign.left),
                          ('Mode', 2, TextAlign.center),
                          ('Référence', 3, TextAlign.left),
                          ('Encaissé', 3, TextAlign.right),
                        ],
                        rows: recoveries.isEmpty
                            ? [
                                [
                                  'Aucun recouvrement sur la période',
                                  '—',
                                  '—',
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
                          'TOTAL RECOUVREMENTS',
                          '',
                          '',
                          '+ ${_fmt(totRecoveries)} MRU',
                        ],
                        footerColor: const Color(0xFF065F46),
                        footerBg: const Color(0xFFECFDF5),
                      ),
                    ],
                  );
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: creditsBox),
                        const SizedBox(width: 14),
                        Expanded(child: recovBox),
                      ],
                    );
                  }
                  return Column(
                    children: [creditsBox, const SizedBox(height: 14), recovBox],
                  );
                },
              ),
              const SizedBox(height: 14),

              // ── 2C. CLIENTS ÉCHUS (ÉCHÉANCES DÉPASSÉES — ALERTE QUOTIDIENNE) & 2D. ÉTAT DES REMISES ──
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 960;
                  final overdueBox = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(
                        p,
                        '2C. ⏰ Clients Échus — Factures & Comptes 411 en Retard (${overdueClients.length})',
                      ),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Client (411)', 4, TextAlign.left),
                          ('Pièce / Échéance', 3, TextAlign.left),
                          ('Retard', 2, TextAlign.center),
                          ('Reste dû', 3, TextAlign.right),
                        ],
                        rows: overdueClients.isEmpty
                            ? [
                                [
                                  '✅ Aucun client échu à ce jour',
                                  '—',
                                  '0 j',
                                  '0 MRU',
                                ]
                              ]
                            : overdueClients
                                .map((oc) => [
                                      '${oc.clientName}${oc.phone.isNotEmpty ? ' · ${oc.phone}' : ''}',
                                      '${oc.docRef} (${oc.dueDateLabel})',
                                      oc.overdueDays == 0
                                          ? 'Échu auj.'
                                          : '+${oc.overdueDays} j',
                                      '${_fmt(oc.remainingMru)} MRU',
                                    ])
                                .toList(),
                        footer: [
                          'TOTAL CLIENTS ÉCHUS',
                          '${overdueClients.length} dossier(s)',
                          '',
                          '${_fmt(totOverdueClientsMru)} MRU',
                        ],
                        footerColor: const Color(0xFF991B1B),
                        footerBg: const Color(0xFFFEF2F2),
                      ),
                    ],
                  );
                  final discPct = totCaGlobal > 0
                      ? (totDiscountsMru * 100 / (totCaGlobal + totDiscountsMru))
                      : 0.0;
                  final discountsBox = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(
                        p,
                        '2D. 🏷️ État des Remises Accordées (${discountRows.length} ticket(s))',
                      ),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Ticket / Client', 4, TextAlign.left),
                          ('Caissier', 2, TextAlign.left),
                          ('Remise', 3, TextAlign.right),
                          ('Net Payé', 3, TextAlign.right),
                        ],
                        rows: discountRows.isEmpty
                            ? [
                                [
                                  'Aucune remise accordée sur la période',
                                  '—',
                                  '0 MRU',
                                  '—',
                                ]
                              ]
                            : discountRows
                                .map((dr) {
                                  final pct = dr.grossMru > 0
                                      ? (dr.discountMru * 100 / dr.grossMru)
                                          .toStringAsFixed(1)
                                      : '0';
                                  return [
                                    '${dr.ticketNumber} · ${dr.clientName}',
                                    dr.cashierName,
                                    '-${_fmt(dr.discountMru)} ($pct%)',
                                    '${_fmt(dr.netMru)} MRU',
                                  ];
                                })
                                .toList(),
                        footer: [
                          'TOTAL REMISES (${discPct.toStringAsFixed(1)}% CA)',
                          '',
                          '-${_fmt(totDiscountsMru)} MRU',
                          '',
                        ],
                        footerColor: const Color(0xFF92400E),
                        footerBg: const Color(0xFFFFFBEB),
                      ),
                    ],
                  );
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: overdueBox),
                        const SizedBox(width: 14),
                        Expanded(child: discountsBox),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      overdueBox,
                      const SizedBox(height: 14),
                      discountsBox,
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),

              // ── 3. FOURNISSEURS (401) : LIVRAISONS REÇUES (DÉTAIL) & RÈGLEMENTS VERSÉS (DÉTAIL) ──
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 960;
                  final supplyBox = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(p,
                          '3A. Fournisseurs ayant livré (Achats / Stock) — Détail (${supplierSupplies.length})'),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Fournisseur (401)', 4, TextAlign.left),
                          ('N° Doc / BR', 3, TextAlign.left),
                          ('Total TTC', 3, TextAlign.right),
                          ('Reste dû', 2, TextAlign.right),
                        ],
                        rows: supplierSupplies.isEmpty
                            ? [
                                [
                                  'Aucune livraison fournisseur sur la période',
                                  '—',
                                  '0 MRU',
                                  '0',
                                ]
                              ]
                            : supplierSupplies
                                .map((s) => [
                                      s.supplierName,
                                      s.docRef,
                                      '${_fmt(s.totalTtcMru)} MRU',
                                      _fmt(s.remainingMru),
                                    ])
                                .toList(),
                        footer: [
                          'TOTAL ACHATS / LIVRAISONS',
                          '',
                          '${_fmt(supBoughtTotal)} MRU',
                          _fmt(supplierSupplies.fold<double>(
                              0, (s, x) => s + x.remainingMru)),
                        ],
                        footerColor: const Color(0xFF1E3A8A),
                        footerBg: const Color(0xFFEFF6FF),
                      ),
                    ],
                  );
                  final payoutBox = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(p,
                          '3B. Fournisseurs ayant pris de l\'argent (Règlements 401) — Détail (${supplierPayouts.length})'),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Fournisseur (401)', 4, TextAlign.left),
                          ('Mode', 2, TextAlign.center),
                          ('Pièce', 3, TextAlign.left),
                          ('Montant Versé', 3, TextAlign.right),
                        ],
                        rows: supplierPayouts.isEmpty
                            ? [
                                [
                                  'Aucun règlement fournisseur versé',
                                  '—',
                                  '—',
                                  '0 MRU',
                                ]
                              ]
                            : supplierPayouts
                                .map((sp) => [
                                      sp.supplierName,
                                      sp.method,
                                      sp.docRef,
                                      '- ${_fmt(sp.paidMru)} MRU',
                                    ])
                                .toList(),
                        footer: [
                          'TOTAL RÈGLEMENTS FOURNISSEURS',
                          '',
                          '',
                          '- ${_fmt(supTotal)} MRU',
                        ],
                        footerColor: const Color(0xFF991B1B),
                        footerBg: const Color(0xFFFEF2F2),
                      ),
                    ],
                  );
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: supplyBox),
                        const SizedBox(width: 14),
                        Expanded(child: payoutBox),
                      ],
                    );
                  }
                  return Column(
                    children: [supplyBox, const SizedBox(height: 14), payoutBox],
                  );
                },
              ),
              const SizedBox(height: 14),

              // ── 4. SALAIRES & AVANCES PERSONNEL (DÉTAIL) + SYNTHÈSE SORTIES ──
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 960;
                  final payrollBox = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(p,
                          '4A. Avances & Salaires Personnel (421) — Détail (${payrollRows.length})'),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Employé', 4, TextAlign.left),
                          ('Type', 3, TextAlign.left),
                          ('Support', 2, TextAlign.center),
                          ('Montant', 3, TextAlign.right),
                        ],
                        rows: payrollRows.isEmpty
                            ? [
                                [
                                  'Aucune avance ou salaire versé',
                                  '—',
                                  '—',
                                  '0 MRU',
                                ]
                              ]
                            : payrollRows.map((pr) {
                                final accL = pr.account.toLowerCase();
                                final isComp = accL.contains('comp') ||
                                    accL.contains('421') ||
                                    accL.contains('réajust') ||
                                    accL.contains('reajust');
                                return [
                                  pr.employeeName,
                                  pr.typeLabel,
                                  pr.account,
                                  isComp
                                      ? 'Retenue ${_fmt(pr.amountMru)} MRU (0 Trés.)'
                                      : '- ${_fmt(pr.amountMru)} MRU',
                                ];
                              }).toList(),
                        footer: [
                          salCompTotal > 0
                              ? 'TOTAL TRÉSORERIE (421) · Retenues : ${_fmt(salCompTotal)} MRU'
                              : 'TOTAL SALAIRES & AVANCES',
                          '',
                          '',
                          salTotal > 0 ? '- ${_fmt(salTotal)} MRU' : '0 MRU (Trés.)',
                        ],
                        footerColor: const Color(0xFF991B1B),
                        footerBg: const Color(0xFFFEF2F2),
                      ),
                    ],
                  );
                  final outSummaryBox = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(p,
                          '4B. Dépenses & Charges (Détail) ($expCount)'),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Nature / Catégorie', 3, TextAlign.left),
                          ('Libellé / Motif', 4, TextAlign.left),
                          ('Mode', 2, TextAlign.center),
                          ('Montant', 3, TextAlign.right),
                        ],
                        rows: expenseRows.isEmpty
                            ? [
                                [
                                  'Aucune dépense / charge sur la période',
                                  '—',
                                  '—',
                                  '0 MRU',
                                ]
                              ]
                            : expenseRows
                                .map((ex) => [
                                      ex.category,
                                      ex.label,
                                      ex.method,
                                      '- ${_fmt(ex.amountMru)} MRU',
                                    ])
                                .toList(),
                        footer: [
                          'TOTAL DÉPENSES & CHARGES',
                          '',
                          '',
                          '- ${_fmt(expTotal)} MRU',
                        ],
                        footerColor: const Color(0xFF991B1B),
                        footerBg: const Color(0xFFFEF2F2),
                      ),
                      const SizedBox(height: 12),
                      _sectionTitle(
                          p, '4C. Récapitulatif Global des Sorties d\'Argent'),
                      _buildTableCard(
                        p,
                        headers: const [
                          ('Catégorie de Sortie', 5, TextAlign.left),
                          ('Espèces', 2, TextAlign.right),
                          ('Mobile/Bq', 2, TextAlign.right),
                          ('Total Sorti', 3, TextAlign.right),
                        ],
                        rows: [
                          [
                            '🚚 Fournisseurs (401) (${supplierPayouts.length})',
                            _fmt(supCash),
                            _fmt(supMobile),
                            '- ${_fmt(supTotal)} MRU',
                          ],
                          [
                            '🧾 Dépenses & Frais ($expCount)',
                            _fmt(expCash),
                            _fmt(expMobile),
                            '- ${_fmt(expTotal)} MRU',
                          ],
                          [
                            '👷 Salaires & Avances (${payrollRows.length})',
                            _fmt(salCash),
                            _fmt(salMobile),
                            '- ${_fmt(salTotal)} MRU',
                          ],
                        ],
                        footer: [
                          'TOTAL SORTIES TRÉSORERIE',
                          '- ${_fmt(outCash)}',
                          '- ${_fmt(outTotal - outCash)}',
                          '- ${_fmt(outTotal)} MRU',
                        ],
                        footerColor: const Color(0xFF991B1B),
                        footerBg: const Color(0xFFFEF2F2),
                      ),
                    ],
                  );
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: payrollBox),
                        const SizedBox(width: 14),
                        Expanded(child: outSummaryBox),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      payrollBox,
                      const SizedBox(height: 14),
                      outSummaryBox,
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),

              // ── 5. COFFRE & PORTEFEUILLES + WHATSAPP PATRON ──
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 900;
                  final coffreCard = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionTitle(p,
                          '5. Répartition Physique Coffre & Portefeuilles (Net en Main)'),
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
                      _sectionTitle(p, '6. Résumé Rapide WhatsApp Patron'),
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
                                    _toast(
                                        '📋 Résumé copié dans le presse-papiers !');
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
              if (store.canCurrent(PosPermission.viewMarginsAndProfit)) ...[
                const SizedBox(height: 16),
                _buildGrossMarginsSection(
                  p,
                  expTotal: expTotal,
                  salTotal: salTotal,
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  ({
    bool isLast,
    List<MapEntry<String, ({double qty, double ca, double cost})>> list,
    double totCa,
    double totCost,
    double totMargin,
    double totPct,
  }) _computeGrossMarginsData() {
    final mkt = widget.store.market;
    final isLast = mkt.marginCostBasis == 'LAST_PURCHASE';
    final artById = {for (final a in mkt.articles) a.id: a};
    final artByName = {
      for (final a in mkt.articles) a.nameFr.trim().toLowerCase(): a,
    };
    final agg = <String, ({double qty, double ca, double cost})>{};

    for (final r in mkt.saleRecords) {
      if (!_inPeriod(r.soldAt)) continue;
      final q = r.baseUnitsDeducted > 0 ? r.baseUnitsDeducted : r.qtySold;
      final art = (r.articleId.isNotEmpty ? artById[r.articleId] : null) ??
          artByName[r.articleName.trim().toLowerCase()];
      final cost =
          art != null ? mkt.costBasisForArticle(art) * q : r.lineCostMru;
      final prev = agg[r.articleName] ?? (qty: 0.0, ca: 0.0, cost: 0.0);
      agg[r.articleName] = (
        qty: prev.qty + q,
        ca: prev.ca + r.lineTotalTtcMru,
        cost: prev.cost + cost,
      );
    }

    for (final inv in widget.store.restoInvoices) {
      final st = inv.status.toUpperCase();
      if (st == 'DRAFT' || st == 'QUOTED' || st == 'CANCELLED' || st == 'VOID') {
        continue;
      }
      final dt = _parseIso(inv.docDate);
      if (!_inPeriod(dt)) continue;
      final isAvoir = inv.isAvoir || inv.totalTtcMru < 0;
      final sign = isAvoir ? -1.0 : 1.0;
      for (final l in inv.items) {
        final q = l.baseUnitsQty;
        final art = (l.articleId.isNotEmpty ? artById[l.articleId] : null) ??
            artByName[l.label.trim().toLowerCase()];
        final cost =
            art != null ? sign * mkt.costBasisForArticle(art) * q : 0.0;
        final prev = agg[l.label] ?? (qty: 0.0, ca: 0.0, cost: 0.0);
        agg[l.label] = (
          qty: prev.qty + sign * q,
          ca: prev.ca + sign * l.lineTotalMru.abs(),
          cost: prev.cost + cost,
        );
      }
    }

    final list = agg.entries.toList()
      ..sort((a, b) =>
          (b.value.ca - b.value.cost).compareTo(a.value.ca - a.value.cost));
    final totCa = list.fold<double>(0, (s, e) => s + e.value.ca);
    final totCost = list.fold<double>(0, (s, e) => s + e.value.cost);
    final totMargin = totCa - totCost;
    final totPct = totCa > 0 ? (totMargin * 100 / totCa) : 0.0;
    return (
      isLast: isLast,
      list: list,
      totCa: totCa,
      totCost: totCost,
      totMargin: totMargin,
      totPct: totPct,
    );
  }

  Widget _buildGrossMarginsSection(
    PosPalette p, {
    required double expTotal,
    required double salTotal,
  }) {
    final mkt = widget.store.market;
    final gm = _computeGrossMarginsData();
    final isLast = gm.isLast;
    final list = gm.list;
    final totCa = gm.totCa;
    final totCost = gm.totCost;
    final totMargin = gm.totMargin;
    final totPct = gm.totPct;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 390,
              child: _sectionTitle(
                p,
                '7. Marges Bénéficiaires Brutes (Top Articles)',
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Base coût : ',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.textMuted),
                ),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'PMP',
                      label: Text('PMP', style: TextStyle(fontSize: 11.5)),
                    ),
                    ButtonSegment(
                      value: 'LAST_PURCHASE',
                      label: Text('Dernier Achat',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                  selected: {mkt.marginCostBasis},
                  onSelectionChanged: (s) {
                    mkt.setMarginCostBasis(s.first);
                    setState(() {});
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF059669).withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
                color: const Color(0xFF059669).withValues(alpha: 0.35)),
          ),
          child: Text(
            'CA : ${totCa.toStringAsFixed(0)} MRU · '
            '${isLast ? 'Coût (Dernier Achat)' : 'Coût (PMP)'} : ${totCost.toStringAsFixed(0)} MRU · '
            'Marge Brute : ${totMargin.toStringAsFixed(0)} MRU (${totPct.toStringAsFixed(1)} %)',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
              color: p.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 8),
        _buildTableCard(
          p,
          headers: [
            ('Article', 4, TextAlign.left),
            ('Qté', 1, TextAlign.right),
            ('P.V Moy.', 2, TextAlign.right),
            (isLast ? 'Dernier Achat' : 'Coût PMP', 2, TextAlign.right),
            ('CA (MRU)', 2, TextAlign.right),
            ('Marge Brute', 2, TextAlign.right),
            ('Marge %', 1, TextAlign.right),
          ],
          rows: list.take(25).map((e) {
            final q = e.value.qty;
            final pvMoy = q.abs() > 0.001 ? e.value.ca / q : 0.0;
            final m = e.value.ca - e.value.cost;
            final pct = e.value.ca > 0 ? (m * 100 / e.value.ca) : 0.0;
            return [
              e.key,
              q.toStringAsFixed(q % 1 == 0 ? 0 : 2),
              pvMoy.toStringAsFixed(1),
              e.value.cost.toStringAsFixed(0),
              e.value.ca.toStringAsFixed(0),
              m.toStringAsFixed(0),
              '${pct.toStringAsFixed(1)} %',
            ];
          }).toList(),
          footer: [
            'TOTAL (${list.length} art.)',
            '',
            '',
            totCost.toStringAsFixed(0),
            totCa.toStringAsFixed(0),
            totMargin.toStringAsFixed(0),
            '${totPct.toStringAsFixed(1)} %',
          ],
          footerColor: const Color(0xFF065F46),
          footerBg: const Color(0xFFECFDF5),
        ),
        const SizedBox(height: 14),
        Builder(builder: (_) {
          final totalCharges = expTotal + salTotal;
          final netProfit = totMargin - totalCharges;
          final netPct = totCa > 0 ? (netProfit * 100 / totCa) : 0.0;
          final isPositive = netProfit >= 0;
          final accent =
              isPositive ? const Color(0xFF059669) : const Color(0xFFDC2626);
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: accent.withValues(alpha: 0.40), width: 1.4),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionTitle(
                  p,
                  '8. Bénéfice Net Théorique (Marge Brute − Toutes Dépenses)',
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _netMetricChip(
                      'Marge Brute (${isLast ? 'Dernier Achat' : 'PMP'})',
                      '${totMargin >= 0 ? '+' : ''}${totMargin.toStringAsFixed(0)} MRU',
                      const Color(0xFF059669),
                      p,
                    ),
                    Text('−',
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: p.textMuted)),
                    _netMetricChip(
                      'Dépenses & Charges',
                      '${expTotal.toStringAsFixed(0)} MRU',
                      const Color(0xFFD97706),
                      p,
                    ),
                    Text('−',
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: p.textMuted)),
                    _netMetricChip(
                      'Salaires & Avances',
                      '${salTotal.toStringAsFixed(0)} MRU',
                      const Color(0xFF7C3AED),
                      p,
                    ),
                    Text('=',
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: p.textMuted)),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'BÉNÉFICE NET THÉORIQUE',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                          Text(
                            '${netProfit >= 0 ? '+' : ''}${netProfit.toStringAsFixed(0)} MRU (${netPct.toStringAsFixed(1)} %)',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Calcul sur la période sélectionnée : Total Charges = ${totalCharges.toStringAsFixed(0)} MRU (Dépenses ${expTotal.toStringAsFixed(0)} + Salaires/Avances ${salTotal.toStringAsFixed(0)})',
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _netMetricChip(
    String label,
    String value,
    Color color,
    PosPalette p,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: p.textMuted,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  /// High-contrast period selector button (always crisp & legible on any theme).
  Widget _periodButton(_MktFinPeriod period, String label) {
    final active = _period == period;
    return InkWell(
      onTap: () => setState(() => _period = period),
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? Colors.amber : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active
                ? Colors.amber.shade200
                : Colors.white.withValues(alpha: 0.35),
            width: active ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFF0F172A) : Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
      ),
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
                fontSize: 14,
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
                        fontSize: 12.2,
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
                      fontSize: 12.2,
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
    required List<_ClientCreditRow> clientCredits,
    required List<_RecoveryRow> recoveries,
    required List<_SupplierSupplyRow> supplierSupplies,
    required List<_SupplierPayoutRow> supplierPayouts,
    required List<_PayrollDetailRow> payrollRows,
    required double expTotal,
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
    buf.writeln(
        'TABLEAU DE BORD FINANCIER;${widget.store.tenantName};${_periodLabel()}');
    buf.writeln('');
    buf.writeln(
        'Poste;Tickets/Docs;Especes;Bankily;Sedad;Masrivi;Bimbank;Credit_411;Total');
    for (final r in terminalRows) {
      buf.writeln(
        '${r.label};${r.count};${r.cash.round()};${r.bankily.round()};${r.sedad.round()};${r.masrivi.round()};${r.bimbank.round()};${r.credit.round()};${r.total.round()}',
      );
    }
    buf.writeln('');
    buf.writeln('CLIENTS A CREDIT 411;Piece;Origine;Montant');
    for (final cr in clientCredits) {
      buf.writeln(
          '${cr.clientName};${cr.docRef};${cr.source};${cr.amountMru.round()}');
    }
    buf.writeln('');
    buf.writeln('RECOUVREMENTS CLIENTS 411;Mode;Reference;Montant');
    for (final rec in recoveries) {
      buf.writeln(
          '${rec.clientName};${rec.method};${rec.reference};${rec.amountMru.round()}');
    }
    buf.writeln('');
    buf.writeln('FOURNISSEURS LIVRES (ACHATS 401);Doc;Total_TTC;Reste_Du');
    for (final s in supplierSupplies) {
      buf.writeln(
          '${s.supplierName};${s.docRef};${s.totalTtcMru.round()};${s.remainingMru.round()}');
    }
    buf.writeln('');
    buf.writeln('REGLEMENTS FOURNISSEURS 401;Mode;Piece;Montant_Verse');
    for (final sp in supplierPayouts) {
      buf.writeln(
          '${sp.supplierName};${sp.method};${sp.docRef};${sp.paidMru.round()}');
    }
    buf.writeln('');
    buf.writeln('SALAIRES & AVANCES 421;Type;Support;Montant');
    for (final pr in payrollRows) {
      buf.writeln(
          '${pr.employeeName};${pr.typeLabel};${pr.account};${pr.amountMru.round()}');
    }
    buf.writeln('');
    buf.writeln('DEPENSES;${expTotal.round()}');
    buf.writeln('');
    buf.writeln('TRESORERIE NETTE PAR SUPPORT;Entrees;Sorties;Solde_Net');
    buf.writeln(
        'Especes;${inCash.round()};${outCash.round()};${(inCash - outCash).round()}');
    buf.writeln(
        'Bankily;${inBankily.round()};${outBankily.round()};${(inBankily - outBankily).round()}');
    buf.writeln(
        'Sedad;${inSedad.round()};${outSedad.round()};${(inSedad - outSedad).round()}');
    buf.writeln(
        'Masrivi;${inMasrivi.round()};${outMasrivi.round()};${(inMasrivi - outMasrivi).round()}');
    buf.writeln(
        'Bimbank;${inBimbank.round()};${outBimbank.round()};${(inBimbank - outBimbank).round()}');
    buf.writeln('TOTAL NET;;;${netTreasury.round()}');

    final gm = _computeGrossMarginsData();
    final salTotalCsv = payrollRows.fold<double>(0, (s, p) {
      final low = p.account.toLowerCase();
      if (low.contains('comp') ||
          low.contains('421') ||
          low.contains('réajust') ||
          low.contains('reajust')) {
        return s;
      }
      return s + p.amountMru;
    });
    final totalChargesCsv = expTotal + salTotalCsv;
    final netProfitCsv = gm.totMargin - totalChargesCsv;
    final netPctCsv = gm.totCa > 0 ? (netProfitCsv * 100 / gm.totCa) : 0.0;
    final costLabelCsv = gm.isLast ? 'Dernier_Achat' : 'Cout_PMP';
    buf.writeln('');
    buf.writeln(
        'MARGES BENEFICIAIRES BRUTES (${gm.isLast ? 'Dernier Prix Achat' : 'PMP'})');
    buf.writeln('Article;Qte;PV_Moy;$costLabelCsv;CA_MRU;Marge_Brute;Marge_%');
    for (final e in gm.list) {
      final q = e.value.qty;
      final pvMoy = q.abs() > 0.001 ? e.value.ca / q : 0.0;
      final m = e.value.ca - e.value.cost;
      final pct = e.value.ca > 0 ? (m * 100 / e.value.ca) : 0.0;
      buf.writeln(
        '"${e.key.replaceAll('"', '""')}";${q.toStringAsFixed(q % 1 == 0 ? 0 : 2)};${pvMoy.toStringAsFixed(1)};${e.value.cost.round()};${e.value.ca.round()};${m.round()};${pct.toStringAsFixed(1)}%',
      );
    }
    buf.writeln(
      'TOTAL (${gm.list.length} art.);;;${gm.totCost.round()};${gm.totCa.round()};${gm.totMargin.round()};${gm.totPct.toStringAsFixed(1)}%',
    );
    buf.writeln('');
    buf.writeln('BENEFICE NET THEORIQUE');
    buf.writeln('Marge Brute;${gm.totMargin.round()}');
    buf.writeln('Depenses & Charges;-${expTotal.round()}');
    buf.writeln('Salaires & Avances;-${salTotalCsv.round()}');
    buf.writeln('Total Charges;-${totalChargesCsv.round()}');
    buf.writeln(
        'BENEFICE NET THEORIQUE;${netProfitCsv.round()};${netPctCsv.toStringAsFixed(1)}%');

    downloadTextFile(
      'bilan_financier_${widget.store.tenantCode.toLowerCase()}.csv',
      buf.toString(),
    );
    _toast('📥 Export Excel / CSV complet téléchargé !');
  }

  void _printPdf({
    required List<_TerminalRow> terminalRows,
    required List<_B2bPaidInvoiceRow> b2bPaidInvoices,
    required List<_ClientCreditRow> clientCredits,
    required List<_RecoveryRow> recoveries,
    required List<_SupplierSupplyRow> supplierSupplies,
    required List<_SupplierPayoutRow> supplierPayouts,
    required List<_PayrollDetailRow> payrollRows,
    required double totCashSales,
    required double totBankilySales,
    required double totSedadSales,
    required double totMasriviSales,
    required double totBimbankSales,
    required double totCreditSales,
    required double totCaGlobal,
    required double totRecoveries,
    required double supBoughtTotal,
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
    final b2bPaidHtml = b2bPaidInvoices.isEmpty
        ? ''
        : '''
<h3>1B. Détail Factures B2B Encaissées (Back-Office — inclus en Section 1)</h3>
<table>
  <thead><tr><th>Client</th><th>N° Pièce</th><th>Date</th><th>Mode</th><th class="r">Total TTC</th><th class="r">Encaissé</th></tr></thead>
  <tbody>
    ${b2bPaidInvoices.map((b) => '<tr><td><b>${esc.convert(b.clientName)}</b></td><td>${esc.convert(b.docRef)}</td><td>${esc.convert(b.dateTimeLabel)}</td><td>${esc.convert(b.payMethod)}</td><td class="r">${_fmt(b.totalTtcMru)} MRU</td><td class="r"><b>${_fmt(b.paidMru)} MRU</b></td></tr>').join()}
    <tr class="tot"><td colspan="4">TOTAL FACTURES B2B ENCAISSÉES</td><td class="r">${_fmt(b2bPaidInvoices.fold<double>(0, (s, b) => s + b.totalTtcMru))} MRU</td><td class="r">${_fmt(b2bPaidInvoices.fold<double>(0, (s, b) => s + b.paidMru))} MRU</td></tr>
  </tbody>
</table>''';
    final crRowsHtml = clientCredits.isEmpty
        ? '<tr><td colspan="4" style="color:#64748b;">Aucun crédit client accordé.</td></tr>'
        : clientCredits
            .map((cr) =>
                '<tr><td><b>${esc.convert(cr.clientName)}</b></td><td>${esc.convert(cr.docRef)}</td><td>${esc.convert(cr.source)}</td><td class="r"><b>${_fmt(cr.amountMru)} MRU</b></td></tr>')
            .join();
    final rRowsHtml = recoveries.isEmpty
        ? '<tr><td colspan="4" style="color:#64748b;">Aucun recouvrement client.</td></tr>'
        : recoveries
            .map((r) =>
                '<tr><td><b>${esc.convert(r.clientName)}</b></td><td>${esc.convert(r.method)}</td><td>${esc.convert(r.reference)}</td><td class="r"><b>+ ${_fmt(r.amountMru)} MRU</b></td></tr>')
            .join();
    final supInHtml = supplierSupplies.isEmpty
        ? '<tr><td colspan="4" style="color:#64748b;">Aucune livraison fournisseur.</td></tr>'
        : supplierSupplies
            .map((s) =>
                '<tr><td><b>${esc.convert(s.supplierName)}</b></td><td>${esc.convert(s.docRef)}</td><td class="r"><b>${_fmt(s.totalTtcMru)} MRU</b></td><td class="r">${_fmt(s.remainingMru)} MRU</td></tr>')
            .join();
    final supOutHtml = supplierPayouts.isEmpty
        ? '<tr><td colspan="4" style="color:#64748b;">Aucun règlement fournisseur versé.</td></tr>'
        : supplierPayouts
            .map((sp) =>
                '<tr><td><b>${esc.convert(sp.supplierName)}</b></td><td>${esc.convert(sp.method)}</td><td>${esc.convert(sp.docRef)}</td><td class="r"><b>- ${_fmt(sp.paidMru)} MRU</b></td></tr>')
            .join();
    final payHtml = payrollRows.isEmpty
        ? '<tr><td colspan="4" style="color:#64748b;">Aucune avance ou salaire versé.</td></tr>'
        : payrollRows
            .map((pr) =>
                '<tr><td><b>${esc.convert(pr.employeeName)}</b></td><td>${esc.convert(pr.typeLabel)}</td><td>${esc.convert(pr.account)}</td><td class="r"><b>- ${_fmt(pr.amountMru)} MRU</b></td></tr>')
            .join();

    final gm = _computeGrossMarginsData();
    final costLblPdf = gm.isLast ? 'Dernier Achat' : 'Coût PMP';
    final gmRowsHtml = gm.list.isEmpty
        ? '<tr><td colspan="7" style="color:#64748b;">Aucune vente sur la période.</td></tr>'
        : gm.list.map((e) {
            final q = e.value.qty;
            final pvMoy = q.abs() > 0.001 ? e.value.ca / q : 0.0;
            final m = e.value.ca - e.value.cost;
            final pct = e.value.ca > 0 ? (m * 100 / e.value.ca) : 0.0;
            return '<tr><td><b>${esc.convert(e.key)}</b></td><td class="r">${q.toStringAsFixed(q % 1 == 0 ? 0 : 2)}</td><td class="r">${pvMoy.toStringAsFixed(1)}</td><td class="r">${_fmt(e.value.cost)}</td><td class="r">${_fmt(e.value.ca)}</td><td class="r"><b>${_fmt(m)}</b></td><td class="r">${pct.toStringAsFixed(1)} %</td></tr>';
          }).join();
    final totChargesPdf = expTotal + salTotal;
    final netProfitPdf = gm.totMargin - totChargesPdf;
    final netPctPdf = gm.totCa > 0 ? (netProfitPdf * 100 / gm.totCa) : 0.0;
    final netBgPdf = netProfitPdf >= 0 ? '#065f46' : '#991b1b';

    final bodyHtml = '''
<style>
  table { width:100%; border-collapse:collapse; margin:6px 0 12px; font-size:10.5px; }
  th { background:#0f172a; color:#fff; padding:5px 7px; text-align:left; }
  th.r, td.r { text-align:right; }
  td { padding:5px 7px; border-bottom:1px solid #e2e8f0; }
  .tot td { background:#ecfdf5; font-weight:900; color:#065f46; border-top:2px solid #0d9488; }
  .out td { background:#fef2f2; font-weight:900; color:#991b1b; border-top:2px solid #dc2626; }
  .net { background:#064e3b; color:#fff; padding:10px 14px; border-radius:8px; display:flex; justify-content:space-between; align-items:center; font-weight:900; margin:8px 0; }
</style>
<h2 style="margin:0 0 3px;">${esc.convert(widget.store.tenantName)} — Bilan Financier &amp; Trésorerie Détaillé</h2>
<div style="color:#475569;font-size:11.5px;margin-bottom:8px;">Période : ${esc.convert(_periodLabel())}</div>
<div class="net">
  <span>⚖️ TRÉSORERIE NETTE (Entrées Encaissées − Sorties)</span>
  <span style="font-size:17px;color:#fde047;">${netTreasury >= 0 ? '+' : ''}${_fmt(netTreasury)} MRU</span>
</div>
<h3>1. Ventes par Poste / Caisse &amp; Portefeuilles</h3>
<table>
  <thead><tr><th>Poste</th><th class="r">Espèces</th><th class="r">Bankily</th><th class="r">Sedad</th><th class="r">Masrivi</th><th class="r">Bimbank</th><th class="r">Crédit 411</th><th class="r">Total</th></tr></thead>
  <tbody>
    $tRowsHtml
    <tr class="tot"><td>TOTAL VENTES (CA)</td><td class="r">${_fmt(totCashSales)}</td><td class="r">${_fmt(totBankilySales)}</td><td class="r">${_fmt(totSedadSales)}</td><td class="r">${_fmt(totMasriviSales)}</td><td class="r">${_fmt(totBimbankSales)}</td><td class="r">${_fmt(totCreditSales)}</td><td class="r">${_fmt(totCaGlobal)} MRU</td></tr>
  </tbody>
</table>
$b2bPaidHtml
<h3>2A. Clients ayant pris à Crédit (411)</h3>
<table><thead><tr><th>Client</th><th>Pièce</th><th>Origine</th><th class="r">Crédit</th></tr></thead><tbody>$crRowsHtml<tr class="tot"><td colspan="3">TOTAL CRÉDITS</td><td class="r">${_fmt(totCreditSales)} MRU</td></tr></tbody></table>
<h3>2B. Recouvrements Clients (411)</h3>
<table><thead><tr><th>Client</th><th>Mode</th><th>Référence</th><th class="r">Encaissé</th></tr></thead><tbody>$rRowsHtml<tr class="tot"><td colspan="3">TOTAL RECOUVREMENTS</td><td class="r">+ ${_fmt(totRecoveries)} MRU</td></tr></tbody></table>
<h3>3A. Fournisseurs ayant livré (Achats 401)</h3>
<table><thead><tr><th>Fournisseur</th><th>N° Doc</th><th class="r">Total TTC</th><th class="r">Reste dû</th></tr></thead><tbody>$supInHtml<tr class="tot"><td colspan="2">TOTAL LIVRAISONS</td><td class="r">${_fmt(supBoughtTotal)} MRU</td><td class="r"></td></tr></tbody></table>
<h3>3B. Règlements Fournisseurs versés (401)</h3>
<table><thead><tr><th>Fournisseur</th><th>Mode</th><th>Pièce</th><th class="r">Versé</th></tr></thead><tbody>$supOutHtml<tr class="out"><td colspan="3">TOTAL RÈGLEMENTS FOURNISSEURS</td><td class="r">- ${_fmt(supTotal)} MRU</td></tr></tbody></table>
<h3>4. Avances &amp; Salaires Personnel (421)</h3>
<table><thead><tr><th>Employé</th><th>Type</th><th>Support</th><th class="r">Montant</th></tr></thead><tbody>$payHtml<tr class="out"><td colspan="3">TOTAL SALAIRES &amp; AVANCES</td><td class="r">- ${_fmt(salTotal)} MRU</td></tr></tbody></table>
<h3>5. Répartition Coffre &amp; Portefeuilles</h3>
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
<h3>6. Marges Bénéficiaires Brutes (${esc.convert(gm.isLast ? 'Base Dernier Prix d\'Achat' : 'Base PMP')})</h3>
<table>
  <thead><tr><th>Article</th><th class="r">Qté</th><th class="r">P.V Moy.</th><th class="r">${esc.convert(costLblPdf)}</th><th class="r">CA (MRU)</th><th class="r">Marge Brute</th><th class="r">Marge %</th></tr></thead>
  <tbody>
    $gmRowsHtml
    <tr class="tot"><td>TOTAL (${gm.list.length} art.)</td><td class="r"></td><td class="r"></td><td class="r">${_fmt(gm.totCost)}</td><td class="r">${_fmt(gm.totCa)}</td><td class="r">${_fmt(gm.totMargin)} MRU</td><td class="r">${gm.totPct.toStringAsFixed(1)} %</td></tr>
  </tbody>
</table>
<h3>7. Bénéfice Net Théorique (Marge Brute − Toutes Dépenses)</h3>
<table>
  <tbody>
    <tr><td>Marge Brute (${esc.convert(gm.isLast ? 'Dernier Achat' : 'PMP')})</td><td class="r"><b>+ ${_fmt(gm.totMargin)} MRU</b></td></tr>
    <tr><td>Dépenses &amp; Charges (période)</td><td class="r">- ${_fmt(expTotal)} MRU</td></tr>
    <tr><td>Salaires &amp; Avances (période)</td><td class="r">- ${_fmt(salTotal)} MRU</td></tr>
    <tr><td><b>Total Charges</b></td><td class="r"><b>- ${_fmt(totChargesPdf)} MRU</b></td></tr>
    <tr style="background:$netBgPdf;color:#fff;font-weight:900;"><td>BÉNÉFICE NET THÉORIQUE</td><td class="r">${netProfitPdf >= 0 ? '+' : ''}${_fmt(netProfitPdf)} MRU (${netPctPdf.toStringAsFixed(1)} %)</td></tr>
  </tbody>
</table>
''';
    printReportA4Html('Bilan Financier — ${widget.store.tenantName}', bodyHtml);
  }
}
