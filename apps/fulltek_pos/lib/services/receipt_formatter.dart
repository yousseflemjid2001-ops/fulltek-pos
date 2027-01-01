import '../models/pos_models.dart';

typedef CashierXzRow = ({
  String name,
  int ordersCount,
  double cashMru,
  double bankilyMru,
  double masriviMru,
  double sedadMru,
  double bimbankMru,
  double clickMru,
  Map<String, double> otherWallets,
  double karniMru,
  double totalMru,
});

/// Generates compact 80mm thermal receipt text (36 columns — zero line-wrapping, bilingual FR/AR)
/// and KDS kitchen tickets / Blind Z-Closing reports ready for ESC/POS.
class ReceiptFormatter {
  static const int width = 36;

  static String _line([String ch = '-']) => ch * width;

  static String _padRow(String left, String right) {
    final space = width - left.length - right.length;
    if (space >= 1) return '$left${' ' * space}$right';
    final maxLeft = width - right.length - 1;
    if (maxLeft > 3 && left.length > maxLeft) {
      return '${left.substring(0, maxLeft - 1)}… $right';
    }
    return '$left $right';
  }

  static List<String> _wrapLines(String text, {String indent = '   '}) {
    final clean = text.trim();
    if (clean.isEmpty) return const [];
    final maxLen = width - indent.length;
    if (clean.length <= maxLen) return ['$indent$clean'];
    final out = <String>[];
    var remaining = clean;
    while (remaining.isNotEmpty) {
      if (remaining.length <= maxLen) {
        out.add('$indent$remaining');
        break;
      }
      var splitAt = remaining.lastIndexOf(' ', maxLen);
      if (splitAt <= 0) splitAt = maxLen;
      out.add('$indent${remaining.substring(0, splitAt).trimRight()}');
      remaining = remaining.substring(splitAt).trimLeft();
    }
    return out;
  }

  static String _center(String text) {
    if (text.length >= width) return text;
    final pad = ((width - text.length) / 2).floor();
    return '${' ' * pad}$text';
  }

  static String formatMru(double v) => '${v.toStringAsFixed(0)} MRU';

  /// Formatage 80mm strictement aligné sur 36 colonnes (identique au moteur Resto —
  /// zéro chevauchement ni retour à la ligne désordonné sur imprimante thermique).
  static String formatMarketReceipt80mm({
    required String ticketNumber,
    required String storeName,
    String address = '',
    String phone = '',
    String nif = '',
    String rc = '',
    String cashierName = 'Caissier',
    String footer = 'Merci de votre visite !',
    required List<({String qtyLabel, String designation, double totalMru})> lines,
    required double totalHt,
    required double totalVat,
    required double netTotal,
    double discountPercent = 0.0,
    double discountMru = 0.0,
    required String paymentMethodLabel,
    List<({String label, double amountMru, String? reference})>? splitPayments,
    double tenderedMru = 0.0,
    double changeDueMru = 0.0,
    bool showTva = false,
  }) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final dateStr =
        '${two(now.day)}/${two(now.month)}/${now.year} ${two(now.hour)}:${two(now.minute)}';

    final buf = StringBuffer();
    buf.writeln(_line('='));
    final cleanStore = storeName.trim();
    if (cleanStore.isNotEmpty) {
      buf.writeln(_center(cleanStore.toUpperCase()));
    }
    final infoParts = <String>[
      if (address.trim().isNotEmpty) address.trim(),
      if (phone.trim().isNotEmpty) phone.trim(),
    ];
    if (infoParts.isNotEmpty) {
      for (final l in _wrapLines(infoParts.join(' · '), indent: '')) {
        buf.writeln(_center(l));
      }
    }
    if (nif.trim().isNotEmpty || rc.trim().isNotEmpty) {
      final taxParts = <String>[
        if (nif.trim().isNotEmpty) 'NIF:${nif.trim()}',
        if (rc.trim().isNotEmpty) 'RC:${rc.trim()}',
      ];
      buf.writeln(_center(taxParts.join(' · ')));
    }
    buf.writeln(_line('-'));
    buf.writeln(_padRow('Ticket: $ticketNumber', dateStr));
    buf.writeln(_padRow('Caisse: $cashierName', '${lines.length} art.'));
    buf.writeln(_line('-'));
    buf.writeln(_padRow('QTE  ARTICLE', 'TOTAL'));
    buf.writeln(_line('-'));

    for (final item in lines) {
      final priceStr = formatMru(item.totalMru);
      final leftFull = '${item.qtyLabel} ${item.designation}';
      final maxLeft = width - priceStr.length - 1;
      if (leftFull.length <= maxLeft) {
        buf.writeln(_padRow(leftFull, priceStr));
      } else {
        // Nom long : affiche la désignation proprement sur 1-2 lignes puis le prix aligné à droite
        final wrapped = _wrapLines(leftFull, indent: '');
        for (var i = 0; i < wrapped.length - 1; i++) {
          buf.writeln(wrapped[i]);
        }
        final lastLine = wrapped.isNotEmpty ? wrapped.last : leftFull;
        if (lastLine.length <= maxLeft) {
          buf.writeln(_padRow(lastLine, priceStr));
        } else {
          buf.writeln(lastLine);
          buf.writeln(_padRow('', priceStr));
        }
      }
    }

    buf.writeln(_line('-'));
    if (discountMru > 0.01) {
      buf.writeln(_padRow(
        discountPercent > 0
            ? 'Remise (${discountPercent.toStringAsFixed(0)}%)'
            : 'Remise',
        '-${formatMru(discountMru)}',
      ));
    }
    if (showTva && totalVat > 0.01) {
      buf.writeln(_padRow('Total HT', formatMru(totalHt)));
      buf.writeln(_padRow('TVA (16%)', formatMru(totalVat)));
    }
    buf.writeln(_line('='));
    buf.writeln(_padRow('NET A PAYER', formatMru(netTotal)));
    buf.writeln(_line('-'));

    if (splitPayments != null && splitPayments.isNotEmpty) {
      buf.writeln(_center('DETAIL MULTI-REGLEMENT'));
      for (final sp in splitPayments) {
        buf.writeln(_padRow(sp.label, formatMru(sp.amountMru)));
      }
      if (changeDueMru > 0.01) {
        buf.writeln(_padRow('Rendu Monnaie', formatMru(changeDueMru)));
      }
    } else {
      buf.writeln(_padRow('Mode', paymentMethodLabel));
      if (paymentMethodLabel == 'Espèces') {
        buf.writeln(_padRow('Recu Especes', formatMru(tenderedMru)));
        buf.writeln(_padRow('Rendu Monnaie', formatMru(changeDueMru)));
      }
    }

    buf.writeln(_line('-'));
    final cleanFooter =
        footer.trim().isNotEmpty ? footer.trim() : 'Merci de votre visite !';
    if (cleanFooter.length <= 42) {
      buf.writeln(_center(cleanFooter));
    } else {
      for (final l in _wrapLines(cleanFooter, indent: '')) {
        buf.writeln(_center(l));
      }
    }
    return buf.toString();
  }

  /// 2e exemplaire 80mm automatique pour tout transfert sur compte (Client 411,
  /// Fournisseur 401 ou Employé 421) : bon de retrait / décharge à faire signer
  /// et à classer en caisse comme pièce justificative.
  static String formatAccountTransferDischarge80mm({
    required String ticketNumber,
    required String storeName,
    required String accountLabel,
    required String cashierName,
    required List<({String qtyLabel, String name, double totalMru})> lines,
    required double netTotal,
    String terminalCode = '',
    DateTime? printedAt,
  }) {
    final buf = StringBuffer();
    final now = printedAt ?? DateTime.now();
    final dd =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    final hh =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    buf.writeln(_line('='));
    buf.writeln(_center('*** EXEMPLAIRE CAISSE - A SIGNER ***'));
    buf.writeln(_center('DECHARGE TRANSFERT SUR COMPTE'));
    buf.writeln(_line('='));
    if (storeName.trim().isNotEmpty) {
      buf.writeln(_center(storeName.trim().toUpperCase()));
    }
    buf.writeln(_padRow('Ticket: $ticketNumber', '$dd $hh'));
    buf.writeln(_padRow(
      terminalCode.isNotEmpty ? 'Caisse: $terminalCode' : 'Caisse: Market',
      'Par: $cashierName',
    ));
    buf.writeln(_line('-'));
    buf.writeln('Compte : $accountLabel');
    buf.writeln(_line('-'));
    buf.writeln(_padRow('QTE  ARTICLE', 'TOTAL'));
    for (final l in lines) {
      final totalStr = formatMru(l.totalMru);
      final leftMax = width - totalStr.length - 1;
      final prefix = '${l.qtyLabel} ${l.name}';
      final truncated = prefix.length > leftMax
          ? prefix.substring(0, leftMax.clamp(1, prefix.length))
          : prefix;
      buf.writeln(_padRow(truncated, totalStr));
    }
    buf.writeln(_line('-'));
    buf.writeln(_padRow('TOTAL MIS EN COMPTE', formatMru(netTotal)));
    buf.writeln(_line('='));
    buf.writeln('Je reconnais avoir recu les articles');
    buf.writeln('ci-dessus pour imputation en compte.');
    buf.writeln('');
    buf.writeln('Signature du Beneficiaire :');
    buf.writeln('');
    buf.writeln('');
    buf.writeln('....................................');
    buf.writeln('Nom / Tel : ........................');
    buf.writeln(_line('='));
    buf.writeln(_center('A CLASSER EN CAISSE (PIECE COMPTABLE)'));
    buf.writeln(_line('='));
    return buf.toString();
  }

  static String formatOrderReceipt80mm({
    required PosOrder order,
    String storeName = 'RESTAURANT OASIS · TEVRAGH-ZEINA',
    String storeNameAr = 'مطعم الواحة · تفرغ زينة - نواكشوط',
    String address = '',
    String phone = '+222 45 25 11 00',
    String nif = '',
    String rc = '',
    String footer = 'Merci de votre visite ! شكراً لزيارتكم',
    bool showTva = true,
    double tvaRatePercent = 16.0,
    String ticketLanguageMode = 'BILINGUAL', // FR | AR | BILINGUAL
  }) {
    final buf = StringBuffer();
    if (order.isTraining) {
      buf.writeln('*** TICKET FORMATION - NON VALIDE ***');
    }
    final cleanStore = storeName.trim();
    if (cleanStore.isNotEmpty) {
      buf.writeln(_center(cleanStore.toUpperCase()));
    }
    final infoParts = <String>[
      if (address.trim().isNotEmpty) address.trim(),
      if (phone.trim().isNotEmpty) phone.trim(),
    ];
    if (infoParts.isNotEmpty) {
      buf.writeln(_center(infoParts.join(' · ')));
    }
    if (nif.trim().isNotEmpty || rc.trim().isNotEmpty) {
      final taxParts = <String>[
        if (nif.trim().isNotEmpty) 'NIF:${nif.trim()}',
        if (rc.trim().isNotEmpty) 'RC:${rc.trim()}',
      ];
      buf.writeln(_center(taxParts.join(' · ')));
    }
    buf.writeln(_line());
    final modeLabel = switch (order.serviceMode) {
      ServiceMode.dineIn =>
        order.tableCode != null ? 'Table ${order.tableCode}' : 'Sur place',
      ServiceMode.takeaway =>
        'Emporter${order.takeawayNumber != null ? ' #${order.takeawayNumber}' : ''}',
      ServiceMode.delivery =>
        'Livraison (${order.deliveryZone?.nameFr ?? 'Nkc'})',
    };
    buf.writeln(_padRow('#${order.ticketNumber}', modeLabel));
    if (order.customerName != null && order.customerName!.trim().isNotEmpty) {
      buf.writeln('Client: ${order.customerName!.trim()}');
    }
    if (order.customerPhone != null &&
        order.customerPhone!.trim().isNotEmpty) {
      buf.writeln('Tel: ${order.customerPhone!.trim()}');
    }
    if (order.privilegeCardCode != null &&
        order.privilegeCardCode!.trim().isNotEmpty) {
      buf.writeln('Carte Privilege: ${order.privilegeCardCode!.trim()}');
    }
    if (order.serviceMode == ServiceMode.delivery) {
      if (order.cleanDeliveryAddress.isNotEmpty) {
        for (final l in _wrapLines('Adresse: ${order.cleanDeliveryAddress}',
            indent: '')) {
          buf.writeln(l);
        }
      }
      if (order.gpsMapsUrl != null && order.gpsMapsUrl!.isNotEmpty) {
        buf.writeln('GPS: ${order.gpsMapsUrl!}');
      }
      if (order.deliveryDriverName != null &&
          order.deliveryDriverName!.trim().isNotEmpty) {
        buf.writeln('Livreur: ${order.deliveryDriverName!.trim()}');
      }
    }

    final dt = order.paidAt ?? order.createdAt;
    final dateStr =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final effectiveCashier =
        (order.cashierName != null && order.cashierName!.trim().isNotEmpty)
            ? order.cashierName!.trim()
            : order.staffName;
    buf.writeln('$dateStr · $effectiveCashier');
    buf.writeln(_line());

    final langMode = ticketLanguageMode.toUpperCase();
    final isArOnly = langMode == 'AR';
    final isFrOnly = langMode == 'FR';

    for (final line in order.items) {
      final takeawayTag =
          (line.isTakeaway && order.serviceMode != ServiceMode.takeaway)
              ? ' [EMP]'
              : '';
      final arName = line.item.nameAr.trim();
      final frName = line.item.nameFr.trim();
      final primaryName =
          (isArOnly && arName.isNotEmpty) ? arName : frName;
      final qtyName = '${line.quantity}x $primaryName$takeawayTag';
      final priceStr = line.isComp ? 'OFFERT' : formatMru(line.lineTotal);
      buf.writeln(_padRow(qtyName, priceStr));
      if (!isFrOnly &&
          !isArOnly &&
          arName.isNotEmpty &&
          arName != frName) {
        buf.writeln('  $arName');
      }
      for (final m in line.selectedModifiers) {
        final extra =
            m.extraPriceMru > 0 ? ' (+${formatMru(m.extraPriceMru)})' : '';
        buf.writeln(' + ${m.nameFr}$extra');
      }
      if (!line.isComp && line.lineDiscountMru > 0) {
        buf.writeln(' Remise: -${formatMru(line.lineDiscountMru)}');
      }
      if (line.kitchenNote != null && line.kitchenNote!.isNotEmpty) {
        for (final l in _wrapLines('* ${line.kitchenNote!}', indent: ' ')) {
          buf.writeln(l);
        }
      }
    }

    if (order.orderComment != null && order.orderComment!.trim().isNotEmpty) {
      for (final l in _wrapLines('NOTE: ${order.orderComment!.trim()}',
          indent: '')) {
        buf.writeln(l);
      }
    }
    buf.writeln(_line());
    final hasExtras = order.discountAmount > 0 ||
        order.arbounDepositMru > 0 ||
        order.deliveryFeeMru > 0 ||
        (showTva && tvaRatePercent > 0);
    if (hasExtras) {
      buf.writeln(_padRow('Sous-total:', formatMru(order.subtotal)));
    }
    if (order.discountAmount > 0) {
      final discLabel = order.discountAmountFixedMru > 0
          ? 'Remise:'
          : 'Remise (${order.discountPercent.toStringAsFixed(0)}%):';
      buf.writeln(_padRow(
        discLabel,
        '-${formatMru(order.discountAmount)}',
      ));
    }
    if (order.arbounDepositMru > 0) {
      buf.writeln(_padRow(
        'Arboun / عربون:',
        '-${formatMru(order.arbounDepositMru)}',
      ));
    }
    if (order.deliveryFeeMru > 0) {
      buf.writeln(_padRow('Livraison:', formatMru(order.deliveryFeeMru)));
    }
    if (showTva && tvaRatePercent > 0) {
      final tvaAmt = order.grossTotal <= 0
          ? 0
          : (order.grossTotal * tvaRatePercent / (100.0 + tvaRatePercent))
              .round();
      final rateLabel = tvaRatePercent == tvaRatePercent.roundToDouble()
          ? tvaRatePercent.toStringAsFixed(0)
          : tvaRatePercent.toStringAsFixed(1);
      buf.writeln(_padRow('Dont TVA $rateLabel%:', formatMru(tvaAmt.toDouble())));
    }
    buf.writeln(_padRow('TOTAL TTC:', formatMru(order.netTotal)));
    buf.writeln(_line());

    for (final p in order.payments) {
      final String label = switch (p.method) {
        PaymentMethod.cash => 'Especes / Cash',
        PaymentMethod.bankily => 'Bankily / بنكيلي',
        PaymentMethod.masrivi => 'Masrivi / مصرفي',
        PaymentMethod.sedad => 'Sedad / سداد',
        PaymentMethod.bimbank => 'Bimbank',
        PaymentMethod.click => 'Click',
        PaymentMethod.otherWallet => p.displayLabel,
        PaymentMethod.karni => isArOnly
            ? 'كَرْنَ'
            : (isFrOnly ? 'Credit Karni' : 'Credit Karni / كَرْنَ'),
      };
      buf.writeln(_padRow(label, formatMru(p.amountMru)));
      if (p.reference != null && p.reference!.isNotEmpty) {
        buf.writeln(' Ref: ${p.reference}');
      }
    }
    if (order.changeDue > 0) {
      buf.writeln(_padRow('Monnaie rendue:', formatMru(order.changeDue)));
    }
    if (footer.trim().isNotEmpty) {
      String cleanFooter = footer.trim();
      if (isFrOnly) {
        cleanFooter = cleanFooter
            .replaceAll(RegExp(r'[\u0600-\u06FF\u0750-\u077F]+'), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
      } else if (isArOnly &&
          !RegExp(r'[\u0600-\u06FF]').hasMatch(cleanFooter)) {
        cleanFooter = 'شكراً لزيارتكم';
      }
      if (cleanFooter.isNotEmpty) {
        buf.writeln(_center(cleanFooter));
      }
    }
    if (order.isTraining) {
      buf.writeln('*** TICKET FORMATION - NON VALIDE ***');
    }
    buf.writeln(_line('='));
    return buf.toString();
  }

  /// 80mm Pre-bill / Addition ticket printed BEFORE checkout ("L'Addition")
  static String formatAdditionReceipt80mm({
    required PosOrder order,
    String restaurantName = 'FULL-TEK RESTO POS',
    String restaurantNameAr = 'مطعم فل-تك',
    String address = 'Tevragh-Zeina · Nouakchott',
    String phone = '+222 45 25 00 00',
    String nif = '',
    String rc = '',
    bool showTva = true,
    double tvaRatePercent = 16.0,
  }) {
    final buf = StringBuffer();
    buf.writeln(_line('='));
    if (order.isTraining) {
      buf.writeln(_center('*** MODE FORMATION ***'));
    }
    buf.writeln(_center('*** NOTE / ADDITION ***'));
    buf.writeln(_center('NOTE SANS ENCAISSEMENT / الفاتورة المبدئية'));
    buf.writeln(_center(restaurantName));
    if (restaurantNameAr.trim().isNotEmpty) {
      buf.writeln(_center(restaurantNameAr));
    }
    if (address.trim().isNotEmpty || phone.trim().isNotEmpty) {
      buf.writeln(_center([address.trim(), phone.trim()]
          .where((s) => s.isNotEmpty)
          .join(' · ')));
    }
    if (nif.trim().isNotEmpty || rc.trim().isNotEmpty) {
      final taxParts = <String>[
        if (nif.trim().isNotEmpty) 'NIF: ${nif.trim()}',
        if (rc.trim().isNotEmpty) 'RC: ${rc.trim()}',
      ];
      buf.writeln(_center(taxParts.join(' · ')));
    }
    buf.writeln(_line('='));
    buf.writeln(_padRow(
      'Ticket: ${order.ticketNumber}',
      order.tableCode != null ? 'Table: ${order.tableCode}' : 'COMPTOIR',
    ));
    final dt = DateTime.now();
    final dateStr =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final effectiveServer =
        (order.serverName != null && order.serverName!.trim().isNotEmpty)
            ? order.serverName!.trim()
            : order.staffName;
    buf.writeln('Date: $dateStr');
    buf.writeln('Serveur: $effectiveServer');
    if (order.customerName != null && order.customerName!.trim().isNotEmpty) {
      buf.writeln('Client: ${order.customerName!.trim()}');
    }
    if (order.customerPhone != null &&
        order.customerPhone!.trim().isNotEmpty) {
      buf.writeln('Tel: ${order.customerPhone!.trim()}');
    }
    if (order.privilegeCardCode != null &&
        order.privilegeCardCode!.trim().isNotEmpty) {
      buf.writeln('Carte Privilege: ${order.privilegeCardCode!.trim()}');
    }
    if (order.serviceMode == ServiceMode.delivery) {
      if (order.cleanDeliveryAddress.isNotEmpty) {
        for (final l
            in _wrapLines('Adresse: ${order.cleanDeliveryAddress}', indent: '')) {
          buf.writeln(l);
        }
      }
      if (order.gpsMapsUrl != null && order.gpsMapsUrl!.isNotEmpty) {
        buf.writeln('GPS: ${order.gpsMapsUrl!}');
      }
    }
    buf.writeln(_line());

    for (final line in order.items) {
      final takeawayTag =
          (line.isTakeaway && order.serviceMode != ServiceMode.takeaway)
              ? ' [EMPORTER]'
              : '';
      final qtyName = '${line.quantity}x ${line.item.nameFr}$takeawayTag';
      final priceStr = line.isComp ? 'OFFERT' : formatMru(line.lineTotal);
      buf.writeln(_padRow(qtyName, priceStr));
      final arName = line.item.nameAr.trim();
      if (arName.isNotEmpty && arName != line.item.nameFr.trim()) {
        buf.writeln('  $arName');
      }
      if (line.item.nameAr.isNotEmpty) {
        buf.writeln('   ${line.item.nameAr}');
      }
      for (final m in line.selectedModifiers) {
        final extra =
            m.extraPriceMru > 0 ? ' (+${formatMru(m.extraPriceMru)})' : '';
        buf.writeln('   + ${m.nameFr}$extra');
      }
    }

    if (order.orderComment != null && order.orderComment!.trim().isNotEmpty) {
      buf.writeln(_line());
      for (final l in _wrapLines('COMMENTAIRE: ${order.orderComment!.trim()}',
          indent: '')) {
        buf.writeln(l);
      }
    }
    buf.writeln(_line());
    buf.writeln(_padRow('Sous-total / المجموع:', formatMru(order.subtotal)));
    if (order.discountAmount > 0) {
      final discLabel = order.discountAmountFixedMru > 0
          ? 'Remise globale:'
          : 'Remise (${order.discountPercent.toStringAsFixed(0)}%):';
      buf.writeln(_padRow(
        discLabel,
        '-${formatMru(order.discountAmount)}',
      ));
    }
    if (order.arbounDepositMru > 0) {
      buf.writeln(_padRow(
        'Arboun / عربون:',
        '-${formatMru(order.arbounDepositMru)}',
      ));
    }
    if (order.deliveryFeeMru > 0) {
      buf.writeln(_padRow('Frais livraison:', formatMru(order.deliveryFeeMru)));
    }
    if (showTva && tvaRatePercent > 0) {
      final tvaAmt = order.grossTotal <= 0
          ? 0
          : (order.grossTotal * tvaRatePercent / (100.0 + tvaRatePercent))
              .round();
      final htAmt = order.grossTotal - tvaAmt;
      final rateLabel = tvaRatePercent == tvaRatePercent.roundToDouble()
          ? tvaRatePercent.toStringAsFixed(0)
          : tvaRatePercent.toStringAsFixed(1);
      buf.writeln(_line());
      buf.writeln(_padRow('Sous-total HT:', formatMru(htAmt)));
      buf.writeln(_padRow('Dont TVA $rateLabel %:', formatMru(tvaAmt.toDouble())));
    }
    buf.writeln(_line('='));
    buf.writeln(_padRow('TOTAL A PAYER:', formatMru(order.netTotal)));
    buf.writeln(_line('='));
    buf.writeln(_center('DOCUMENT NON PAYE - MERCI'));
    buf.writeln(_line('='));
    return buf.toString();
  }

  /// Ticket spécial BORNE CLIENT (Kiosk) avec un TRÈS GRAND NUMÉRO D'ORDRE,
  /// différent du ticket de caisse classique : à présenter au caissier pour payer.
  static String formatKioskOrderTicket80mm({
    required PosOrder order,
    required String restaurantName,
    String? restaurantNameAr,
    String? phone,
  }) {
    final buf = StringBuffer();
    final dt = order.createdAt.toLocal();
    final dtStr =
        '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    buf.writeln(_line('='));
    buf.writeln(_center(restaurantName.toUpperCase()));
    if ((restaurantNameAr ?? '').trim().isNotEmpty) {
      buf.writeln(_center(restaurantNameAr!.trim()));
    }
    if ((phone ?? '').trim().isNotEmpty) {
      buf.writeln(_center('Tel: ${phone!.trim()}'));
    }
    buf.writeln(_line('='));
    buf.writeln(_center('*** TICKET BORNE CLIENT ***'));
    buf.writeln(_center('VOTRE NUMERO D\'ORDRE :'));
    buf.writeln('');
    buf.writeln(_center('*************************'));
    buf.writeln(_center('*      ${order.ticketNumber}      *'));
    buf.writeln(_center('*************************'));
    buf.writeln('');
    buf.writeln(_center('PRESENTEZ CE TICKET EN CAISSE'));
    buf.writeln(_center('POUR REGLER ET LANCER LA CUISINE'));
    buf.writeln(_center('قدم هذه التذكرة عند الصندوق للدفع'));
    buf.writeln(_line('='));
    buf.writeln(_padRow('Date/Heure:', dtStr));
    buf.writeln(_padRow(
      'Mode:',
      order.serviceMode == ServiceMode.dineIn
          ? 'SUR PLACE (BORNE)'
          : 'A EMPORTER (BORNE)',
    ));
    buf.writeln(_line('-'));
    for (final line in order.items) {
      final qtyStr = '${line.quantity}x ';
      final priceStr = formatMru(line.lineTotal);
      final maxName = width - qtyStr.length - priceStr.length - 1;
      final name = line.item.nameFr.length > maxName
          ? line.item.nameFr.substring(0, maxName)
          : line.item.nameFr;
      buf.writeln(_padRow('$qtyStr$name', priceStr));
      for (final m in line.selectedModifiers) {
        buf.writeln('   + ${m.nameFr}');
      }
      if ((line.kitchenNote ?? '').trim().isNotEmpty) {
        buf.writeln('   * ${line.kitchenNote!.trim()}');
      }
    }
    buf.writeln(_line('='));
    buf.writeln(_padRow('TOTAL A REGLER EN CAISSE:', formatMru(order.netTotal)));
    buf.writeln(_line('='));
    buf.writeln(_center('NON PAYE - PASSER A LA CAISSE'));
    buf.writeln(_center('Puis suivez ${order.ticketNumber} sur l\'ecran TV'));
    buf.writeln(_line('='));
    return buf.toString();
  }

  static String formatKitchenTicket({
    required PosOrder order,
    required List<OrderItem> newItems,
  }) {
    const kWidth = 30;
    String kLine([String ch = '-']) => ch * kWidth;
    String kPad(String left, String right) {
      final sp = kWidth - left.length - right.length;
      return sp >= 1 ? '$left${' ' * sp}$right' : '$left $right';
    }

    final targetLabel = switch (order.serviceMode) {
      ServiceMode.dineIn =>
        order.tableCode != null ? 'TABLE: ${order.tableCode}' : 'COMPTOIR',
      ServiceMode.takeaway =>
        'EMPORTER${order.takeawayNumber != null ? ' N°${order.takeawayNumber}' : ''}',
      ServiceMode.delivery =>
        'LIVRAISON - ${order.deliveryZone?.nameFr ?? 'Nouakchott'}',
    };
    final kitchenServer =
        (order.serverName != null && order.serverName!.trim().isNotEmpty)
            ? order.serverName!.trim()
            : order.staffName;
    final nowTime =
        '${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}';

    // Group items by kitchen station: Cuisine / Bar / Cuisine Grill
    final byStation = <String, List<OrderItem>>{};
    for (final item in newItems) {
      final st = item.item.kitchenStation.trim().isEmpty
          ? 'KITCHEN'
          : item.item.kitchenStation.trim().toUpperCase();
      byStation.putIfAbsent(st, () => []).add(item);
    }

    String stationLabel(String st) {
      switch (st) {
        case 'BAR':
          return 'BON BAR / BOISSONS';
        case 'GRILL':
        case 'CUISINE GRILL':
        case 'CUISINE_GRILL':
          return 'BON CUISINE GRILL';
        case 'PASTRY':
          return 'BON PATISSERIE / DESSERT';
        case 'KITCHEN':
        case 'CUISINE':
        default:
          return 'BON CUISINE';
      }
    }

    final buf = StringBuffer();
    var stationIndex = 0;
    for (final entry in byStation.entries) {
      if (stationIndex > 0) {
        buf.writeln('');
        buf.writeln('........ DECOUPER ICI ........');
        buf.writeln('');
      }
      stationIndex++;
      buf.writeln(kLine('='));
      if (order.isTraining) {
        buf.writeln('*** FORMATION ***');
      }
      buf.writeln('*** ${stationLabel(entry.key)} ***');
      buf.writeln(kPad(targetLabel, order.ticketNumber));
      buf.writeln(kPad('Serveur: $kitchenServer', nowTime));
      if (order.customerName != null && order.customerName!.trim().isNotEmpty) {
        buf.writeln('Client: ${order.customerName!.trim()}');
      }
      if (order.customerPhone != null &&
          order.customerPhone!.trim().isNotEmpty) {
        buf.writeln('Tel: ${order.customerPhone!.trim()}');
      }
      if (order.privilegeCardCode != null &&
          order.privilegeCardCode!.trim().isNotEmpty) {
        buf.writeln('Carte Privilege: ${order.privilegeCardCode!.trim()}');
      }
      if (order.serviceMode == ServiceMode.delivery &&
          order.deliveryDriverName != null &&
          order.deliveryDriverName!.trim().isNotEmpty) {
        final drvPhone = (order.deliveryDriverPhone != null &&
                order.deliveryDriverPhone!.trim().isNotEmpty)
            ? ' (${order.deliveryDriverPhone!.trim()})'
            : '';
        buf.writeln('Livreur: ${order.deliveryDriverName!.trim()}$drvPhone');
      }
      if (order.orderComment != null && order.orderComment!.trim().isNotEmpty) {
        buf.writeln(kLine());
        buf.writeln('COMMENTAIRE: ${order.orderComment!.trim()}');
      }
      buf.writeln(kLine('='));
      for (final i in entry.value) {
        final takeawayTag =
            (i.isTakeaway && order.serviceMode != ServiceMode.takeaway)
                ? ' [EMPORTER]'
                : '';
        buf.writeln(
            '[${i.item.kitchenStation}] ${i.quantity}x ${i.item.nameFr.toUpperCase()}$takeawayTag');
        if (i.item.nameAr.trim().isNotEmpty) {
          buf.writeln('   ${i.item.nameAr}');
        }
        for (final m in i.selectedModifiers) {
          buf.writeln('   + ${m.nameFr}');
        }
        if (i.kitchenNote != null && i.kitchenNote!.isNotEmpty) {
          buf.writeln('   >>> ${i.kitchenNote}');
        }
        buf.writeln(kLine('-'));
      }
      buf.writeln(kLine('='));
    }
    return buf.toString();
  }

  /// 80mm Kitchen Cancellation Ticket ("Ticket d'annulation cuisine")
  static String formatKitchenCancellationTicket({
    required PosOrder order,
    required OrderItem cancelledLine,
    required int cancelledQty,
    required String reason,
    required String requestedBy,
    required String approvedBy,
  }) {
    final buf = StringBuffer();
    buf.writeln(_line('*'));
    if (order.isTraining) {
      buf.writeln(_center('*** FORMATION ***'));
    }
    buf.writeln(_center('*** ANNULATION CUISINE / إلغاء طلب ***'));
    buf.writeln(_line('*'));
    final targetLabel = switch (order.serviceMode) {
      ServiceMode.dineIn =>
        order.tableCode != null ? 'TABLE: ${order.tableCode}' : 'COMPTOIR',
      ServiceMode.takeaway =>
        'EMPORTER${order.takeawayNumber != null ? ' N°${order.takeawayNumber}' : ''}',
      ServiceMode.delivery =>
        'LIVRAISON - ${order.deliveryZone?.nameFr ?? 'Nouakchott'}',
    };
    final now = DateTime.now();
    final hm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    buf.writeln(_padRow(targetLabel, order.ticketNumber));
    buf.writeln(_padRow('Demande par: $requestedBy', hm));
    buf.writeln('Autorise par: $approvedBy');
    buf.writeln(_line());
    buf.writeln(
        '[${cancelledLine.item.kitchenStation}] -${cancelledQty}x ${cancelledLine.item.nameFr} (ANNULE)');
    if (cancelledLine.item.nameAr.isNotEmpty) {
      buf.writeln('   ${cancelledLine.item.nameAr}');
    }
    for (final m in cancelledLine.selectedModifiers) {
      buf.writeln('   + ${m.nameFr}');
    }
    buf.writeln(_line());
    for (final l in _wrapLines('MOTIF: $reason')) {
      buf.writeln(l);
    }
    buf.writeln(_line('*'));
    return buf.toString();
  }

  static String formatReportX80mm({
    required String scopeLabel,
    required int ordersCount,
    required int openTablesCount,
    required int remakesCount,
    required double cashMru,
    required double bankilyMru,
    required double masriviMru,
    required double sedadMru,
    required double bimbankMru,
    required double clickMru,
    Map<String, double> otherWallets = const {},
    required double karniMru,
    double walletCashbackMru = 0,
    int compCount = 0,
    double compTotalMru = 0,
    int returnCount = 0,
    double returnTotalMru = 0,
    List<({String label, int qty, double amountMru, String reason})> compDetails =
        const [],
    String restaurantName = 'FULL-TEK RESTO POS',
    bool showByFamily = false,
    bool showByArticle = false,
    bool showByCustomer = false,
    List<({String name, int qty, double totalMru})> byFamily = const [],
    List<({String name, int qty, double totalMru})> byArticle = const [],
    List<({String name, int ordersCount, double totalMru})> byCustomer =
        const [],
    List<CashierXzRow> byCashier = const [],
    DateTime? firstSaleAt,
    DateTime? lastSaleAt,
    double clientCashInMru = 0,
    double supplierCashOutMru = 0,
    List<ThirdPartySettlement> clientSettlements = const [],
    List<ThirdPartySettlement> supplierSettlements = const [],
    List<({String label, double amountMru})> accountSalesDetails = const [],
  }) {
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final otherSum = otherWallets.values.fold(0.0, (s, v) => s + v);
    final totalSales = cashMru +
        bankilyMru +
        masriviMru +
        sedadMru +
        bimbankMru +
        clickMru +
        otherSum +
        karniMru;
    final drawerCashExpected =
        (cashMru + clientCashInMru - supplierCashOutMru).clamp(0.0, double.infinity);
    final buf = StringBuffer();
    buf.writeln(_line('='));
    buf.writeln(_center('*** RAPPORT X / قراءة X ***'));
    buf.writeln(_center('LECTURE INTERMEDIAIRE (SANS CLOTURE)'));
    buf.writeln(_center(restaurantName));
    buf.writeln(_line('='));
    String fmtHm(DateTime? d) => d == null
        ? '--:--'
        : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    buf.writeln('Date: $dateStr');
    if (firstSaleAt != null || lastSaleAt != null) {
      buf.writeln(_padRow(
          '1ere vente: ${fmtHm(firstSaleAt)}', 'Dern.: ${fmtHm(lastSaleAt)}'));
    }
    buf.writeln('Perimetre: $scopeLabel');
    buf.writeln(_padRow('Tickets encaisses:', '$ordersCount'));
    buf.writeln(_padRow('Tables en cours:', '$openTablesCount'));
    buf.writeln(_padRow('Offerts (Comp):',
        '$compCount (${formatMru(compTotalMru)})'));
    buf.writeln(_padRow('Retours/Annul.:',
        '$returnCount (${formatMru(returnTotalMru)})'));
    if (remakesCount > compCount + returnCount) {
      buf.writeln(_padRow(
          'Remakes cuisine:', '${remakesCount - compCount - returnCount}'));
    }
    buf.writeln(_line());
    buf.writeln(_padRow('Ventes Especes:', formatMru(cashMru)));
    buf.writeln(
        _padRow('+ 411 Cash Caisse:', '+${formatMru(clientCashInMru)}'));
    buf.writeln(
        _padRow('- 401/421 Cash Cai:', '-${formatMru(supplierCashOutMru)}'));
    if (walletCashbackMru > 0) {
      buf.writeln(_padRow(
          '  dont rendu s/Wallets:', '-${formatMru(walletCashbackMru)}'));
    }
    buf.writeln(_padRow('TIROIR ESPECES THEOR.:', formatMru(drawerCashExpected)));
    buf.writeln(_line());
    buf.writeln(_padRow('Bankily:', formatMru(bankilyMru)));
    buf.writeln(_padRow('Masrivi:', formatMru(masriviMru)));
    buf.writeln(_padRow('Sedad:', formatMru(sedadMru)));
    buf.writeln(_padRow('Bimbank:', formatMru(bimbankMru)));
    buf.writeln(_padRow('Click:', formatMru(clickMru)));
    for (final e in otherWallets.entries) {
      buf.writeln(_padRow('${e.key}:', formatMru(e.value)));
    }
    buf.writeln(_padRow('Karni emis (Credit):', formatMru(karniMru)));
    buf.writeln(_line('='));
    buf.writeln(_padRow('TOTAL CA VENTES (X):', formatMru(totalSales)));
    buf.writeln(_line('='));
    _appendAccountSalesSection(buf, accountSalesDetails);
    _appendThirdPartySettlementsSections(
      buf,
      clientSettlements: clientSettlements,
      supplierSettlements: supplierSettlements,
    );
    _appendCompDetailsSection(buf, compDetails);
    _appendByCashierSection(buf, byCashier);
    _appendBreakdownSections(
      buf,
      showByFamily: showByFamily,
      showByArticle: showByArticle,
      showByCustomer: showByCustomer,
      byFamily: byFamily,
      byArticle: byArticle,
      byCustomer: byCustomer,
    );
    buf.writeln(_center('COMPTEURS NON REMIS A ZERO'));
    buf.writeln(_line('='));
    return buf.toString();
  }

  static void _appendByCashierSection(
    StringBuffer buf,
    List<CashierXzRow> byCashier,
  ) {
    if (byCashier.isEmpty) return;
    buf.writeln(_center('--- DETAIL PAR CAISSIER ---'));
    for (final c in byCashier) {
      buf.writeln(_padRow(
          '${c.name} (${c.ordersCount} cmd)', formatMru(c.totalMru)));
      if (c.cashMru > 0) {
        buf.writeln(_padRow('  Especes:', formatMru(c.cashMru)));
      }
      if (c.bankilyMru > 0) {
        buf.writeln(_padRow('  Bankily:', formatMru(c.bankilyMru)));
      }
      if (c.masriviMru > 0) {
        buf.writeln(_padRow('  Masrivi:', formatMru(c.masriviMru)));
      }
      if (c.sedadMru > 0) {
        buf.writeln(_padRow('  Sedad:', formatMru(c.sedadMru)));
      }
      if (c.bimbankMru > 0) {
        buf.writeln(_padRow('  Bimbank:', formatMru(c.bimbankMru)));
      }
      if (c.clickMru > 0) {
        buf.writeln(_padRow('  Click:', formatMru(c.clickMru)));
      }
      for (final e in c.otherWallets.entries) {
        if (e.value > 0) {
          buf.writeln(_padRow('  ${e.key}:', formatMru(e.value)));
        }
      }
      if (c.karniMru > 0) {
        buf.writeln(_padRow('  Karni:', formatMru(c.karniMru)));
      }
    }
    buf.writeln(_line());
  }

  static void _appendCompDetailsSection(
    StringBuffer buf,
    List<({String label, int qty, double amountMru, String reason})> compDetails,
  ) {
    if (compDetails.isEmpty) return;
    buf.writeln(_center('--- DETAIL OFFRES (OFFERTS) ---'));
    for (final c in compDetails) {
      final name = c.label.length > 20
          ? '${c.label.substring(0, 18)}..'
          : c.label;
      buf.writeln(_padRow('${c.qty}x $name', '-${formatMru(c.amountMru)}'));
      if (c.reason.trim().isNotEmpty) {
        buf.writeln('   Motif: ${c.reason.trim()}');
      }
    }
    buf.writeln(_line());
  }

  static void _appendBreakdownSections(
    StringBuffer buf, {
    required bool showByFamily,
    required bool showByArticle,
    required bool showByCustomer,
    required List<({String name, int qty, double totalMru})> byFamily,
    required List<({String name, int qty, double totalMru})> byArticle,
    required List<({String name, int ordersCount, double totalMru})> byCustomer,
  }) {
    if (showByFamily) {
      buf.writeln(_center('--- VENTES PAR FAMILLE ---'));
      if (byFamily.isEmpty) {
        buf.writeln('  (Aucune vente)');
      } else {
        for (final f in byFamily) {
          final label = f.name.length > 21
              ? '${f.name.substring(0, 19)}..'
              : f.name;
          buf.writeln(_padRow('${f.qty}x $label', formatMru(f.totalMru)));
        }
      }
      buf.writeln(_line());
    }
    if (showByArticle) {
      buf.writeln(_center('--- VENTES PAR ARTICLE ---'));
      if (byArticle.isEmpty) {
        buf.writeln('  (Aucune vente)');
      } else {
        for (final a in byArticle) {
          final label = a.name.length > 21
              ? '${a.name.substring(0, 19)}..'
              : a.name;
          buf.writeln(_padRow('${a.qty}x $label', formatMru(a.totalMru)));
        }
      }
      buf.writeln(_line());
    }
    if (showByCustomer) {
      buf.writeln(_center('--- VENTES PAR CLIENT ---'));
      if (byCustomer.isEmpty) {
        buf.writeln('  (Aucun client)');
      } else {
        for (final c in byCustomer) {
          final label = c.name.length > 20
              ? '${c.name.substring(0, 18)}..'
              : c.name;
          buf.writeln(
              _padRow('$label (${c.ordersCount})', formatMru(c.totalMru)));
        }
      }
      buf.writeln(_line());
    }
  }

  static void _appendAccountSalesSection(
    StringBuffer buf,
    List<({String label, double amountMru})> items,
  ) {
    if (items.isEmpty) return;
    buf.writeln(_center('--- VENTES SUR COMPTE (411/401/421) ---'));
    double total = 0;
    for (final it in items) {
      total += it.amountMru;
      final amtStr = formatMru(it.amountMru);
      final maxLeft = width - amtStr.length - 1;
      final lbl = it.label.length > maxLeft
          ? '${it.label.substring(0, (maxLeft - 2).clamp(1, it.label.length))}..'
          : it.label;
      buf.writeln(_padRow(lbl, amtStr));
    }
    buf.writeln(_padRow('Total Credit Emis:', formatMru(total)));
    buf.writeln(_line());
  }

  static void _appendThirdPartySettlementsSections(
    StringBuffer buf, {
    required List<ThirdPartySettlement> clientSettlements,
    required List<ThirdPartySettlement> supplierSettlements,
  }) {
    buf.writeln(_center('--- REGLEMENTS CLIENTS (411) ---'));
    if (clientSettlements.isEmpty) {
      buf.writeln('  (Aucun reglement client)');
    } else {
      double sumC = 0;
      for (final s in clientSettlements) {
        sumC += s.amountMru;
        final rawName = '${s.tierRef} ${s.tierName}'.trim();
        final shortName =
            rawName.length > 17 ? '${rawName.substring(0, 15)}..' : rawName;
        final rawMeth = s.paymentMethod.trim();
        final methShort = rawMeth.toLowerCase().startsWith('compe')
            ? 'Comp.'
            : (rawMeth.length > 5 ? rawMeth.substring(0, 5) : rawMeth);
        final srcTag = s.isFromCaisse ? 'Cai' : 'BO';
        buf.writeln(_padRow(
            '$shortName ($methShort/$srcTag)', '+${formatMru(s.amountMru)}'));
      }
      buf.writeln(_padRow('Total Encaisse 411:', '+${formatMru(sumC)}'));
    }
    buf.writeln(_line());

    buf.writeln(_center('--- PAIEMENTS FOURNISSEURS (401) ---'));
    if (supplierSettlements.isEmpty) {
      buf.writeln('  (Aucun paiement fournisseur)');
    } else {
      double sumF = 0;
      for (final s in supplierSettlements) {
        sumF += s.amountMru;
        final rawName = '${s.tierRef} ${s.tierName}'.trim();
        final shortName =
            rawName.length > 15 ? '${rawName.substring(0, 13)}..' : rawName;
        final rawMeth = s.paymentMethod.trim();
        final methShort = rawMeth.toLowerCase().startsWith('compe')
            ? 'Comp.'
            : (rawMeth.length > 5 ? rawMeth.substring(0, 5) : rawMeth);
        final srcTag = s.isFromCaisse ? 'Cai' : 'BO';
        buf.writeln(_padRow(
            '$shortName ($methShort/$srcTag)', '-${formatMru(s.amountMru)}'));
      }
      buf.writeln(_padRow('Total Decaisse 401:', '-${formatMru(sumF)}'));
    }
    buf.writeln(_line());
  }

  static String formatClosingZReport(
    CashClosingZ z, {
    int compCount = 0,
    double compTotalMru = 0,
    int returnCount = 0,
    double returnTotalMru = 0,
    List<({String label, int qty, double amountMru, String reason})> compDetails =
        const [],
    bool showByFamily = false,
    bool showByArticle = false,
    bool showByCustomer = false,
    List<({String name, int qty, double totalMru})> byFamily = const [],
    List<({String name, int qty, double totalMru})> byArticle = const [],
    List<({String name, int ordersCount, double totalMru})> byCustomer =
        const [],
    List<CashierXzRow> byCashier = const [],
    DateTime? firstSaleAt,
    DateTime? lastSaleAt,
    double? clientCashInMru,
    double? supplierCashOutMru,
    List<ThirdPartySettlement> clientSettlements = const [],
    List<ThirdPartySettlement> supplierSettlements = const [],
    List<({String label, double amountMru})> accountSalesDetails = const [],
  }) {
    final effClientCashIn = clientCashInMru ?? z.clientCashInMru;
    final effSupplierCashOut = supplierCashOutMru ?? z.supplierCashOutMru;
    final buf = StringBuffer();
    final zDt = z.closedAt;
    final zDate =
        '${zDt.day.toString().padLeft(2, '0')}/${zDt.month.toString().padLeft(2, '0')}/${zDt.year}';
    String fmtHmZ(DateTime? d) => d == null
        ? '--:--'
        : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    buf.writeln(_line('='));
    buf.writeln(_center('CLOTURE Z AVEUGLE · FULL-TEK'));
    buf.writeln(_line('='));
    buf.writeln(_padRow('Date: $zDate', 'ID: ${z.id}'));
    buf.writeln(_padRow(
        'Ouverture: ${fmtHmZ(firstSaleAt)}', 'Cloture: ${fmtHmZ(zDt)}'));
    buf.writeln(_padRow('Caissier:', z.cashierName));
    buf.writeln(_padRow('Commandes:', '${z.ordersCount}'));
    buf.writeln(_padRow('Offerts (Comp):',
        '$compCount (${formatMru(compTotalMru)})'));
    buf.writeln(_padRow('Retours/Annul.:',
        '$returnCount (${formatMru(returnTotalMru)})'));
    if (z.remakesCount > compCount + returnCount) {
      buf.writeln(_padRow(
          'Remakes cuisine:', '${z.remakesCount - compCount - returnCount}'));
    }
    buf.writeln(_line());
    buf.writeln(_padRow('Ventes Especes:', formatMru(z.effectiveSalesCashMru)));
    buf.writeln(
        _padRow('+ Regl. Clients 411:', '+${formatMru(effClientCashIn)}'));
    buf.writeln(
        _padRow('- Paiem. Fourn. 401:', '-${formatMru(effSupplierCashOut)}'));
    buf.writeln(_padRow('Especes theoriques:', formatMru(z.expectedCashMru)));
    buf.writeln(_padRow('Especes comptees:', formatMru(z.countedCashMru)));
    final sign = z.cashVarianceMru >= 0 ? '+' : '';
    buf.writeln(
        _padRow('ECART CAISSE:', '$sign${formatMru(z.cashVarianceMru)}'));
    buf.writeln(_line());
    buf.writeln(_padRow('Bankily:', formatMru(z.expectedBankilyMru)));
    buf.writeln(_padRow('Masrivi:', formatMru(z.expectedMasriviMru)));
    buf.writeln(_padRow('Sedad:', formatMru(z.expectedSedadMru)));
    buf.writeln(_padRow('Bimbank:', formatMru(z.expectedBimbankMru)));
    buf.writeln(_padRow('Click:', formatMru(z.expectedClickMru)));
    final allOtherKeys = <String>{
      ...z.otherWalletsExpected.keys,
      ...z.otherWalletsCounted.keys,
    };
    for (final k in allOtherKeys) {
      final exp = z.otherWalletsExpected[k] ?? 0.0;
      buf.writeln(_padRow('$k:', formatMru(exp)));
    }
    buf.writeln(_padRow('Karni emis (Credit):', formatMru(z.karniIssuedMru)));
    buf.writeln(_line('='));
    buf.writeln(_padRow('TOTAL CA JOUR:', formatMru(z.totalExpectedMru)));
    buf.writeln(_line('='));
    _appendAccountSalesSection(buf, accountSalesDetails);
    _appendThirdPartySettlementsSections(
      buf,
      clientSettlements: clientSettlements,
      supplierSettlements: supplierSettlements,
    );
    _appendByCashierSection(buf, byCashier);
    _appendCompDetailsSection(buf, compDetails);
    _appendBreakdownSections(
      buf,
      showByFamily: showByFamily,
      showByArticle: showByArticle,
      showByCustomer: showByCustomer,
      byFamily: byFamily,
      byArticle: byArticle,
      byCustomer: byCustomer,
    );
    return buf.toString();
  }
}
