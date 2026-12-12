import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fulltek_pos/main.dart';
import 'package:fulltek_pos/models/hotel_models.dart';
import 'package:fulltek_pos/services/hotel_police_service.dart';
import 'package:fulltek_pos/services/hotel_store.dart';
import 'package:fulltek_pos/models/backoffice_models.dart';
import 'package:fulltek_pos/models/market_models.dart';
import 'package:fulltek_pos/models/pos_models.dart';
import 'package:fulltek_pos/services/http_bridge.dart';
import 'package:fulltek_pos/services/market_csv_replenish_service.dart';
import 'package:fulltek_pos/services/market_label_scale_service.dart';
import 'package:fulltek_pos/services/receipt_formatter.dart';
import 'package:fulltek_pos/state/pos_store.dart';
import 'package:fulltek_pos/theme/fulltek_themes.dart';
import 'package:fulltek_pos/widgets/qr_code_widget.dart';
import 'package:fulltek_pos/widgets/touch_keyboard.dart';

void main() {
  group('PosStore — Core Full-Tek Resto Business Logic', () {
    test('PIN auth, 9-role RBAC matrix & Manager PIN elevation', () {
      final store = PosStore();
      expect(store.currentStaff, isNull);
      expect(store.loginWithPin('9876'), isFalse);

      // Login as Waiter (2222)
      expect(store.loginWithPin('2222'), isTrue);
      expect(store.currentStaff!.role, PosRole.waiter);
      expect(store.canCurrent(PosPermission.takeOrders), isTrue);
      expect(store.canCurrent(PosPermission.checkout), isFalse);
      expect(store.canCurrent(PosPermission.voidOrComp), isFalse);

      // Add item & attempt comp without Manager PIN -> denied
      store.addItemToActiveOrder(store.menuItems.first);
      final lineId = store.activeOrder!.items.first.lineId;
      expect(
        store.recordReturnRemakeComp(
          lineId: lineId,
          type: 'comp',
          reason: 'Geste client',
        ),
        isFalse,
      );

      // With Manager PIN (9999) -> approved & line becomes free (0 MRU)
      expect(
        store.recordReturnRemakeComp(
          lineId: lineId,
          type: 'comp',
          reason: 'Geste VIP',
          managerPin: '9999',
        ),
        isTrue,
      );
      expect(store.activeOrder!.items.first.isComp, isTrue);
      expect(store.activeOrder!.subtotal, 0);
      expect(store.remakeRecords.length, 1);
      expect(store.remakeRecords.first.approvedBy, contains('Mariem'));
    });

    test('Khaima VIP reservation seating deducts Arboun & mixed payment updates Karni + 80mm receipt', () {
      final store = PosStore();
      expect(store.loginWithPin('7410'), isTrue); // Owner

      // Seat RES-101 (Famille Ould Ahmed, KHAIMA-1, Arboun 2000 MRU)
      final order = store.seatReservation('RES-101');
      expect(order.tableCode, 'KHAIMA-1');
      expect(order.arbounDepositMru, 2000);

      // Add 2x Méchoui (2 * 1400 = 2800) + 2x Ataya (2 * 150 = 300) => Subtotal 3100 - Arboun 2000 = 1100 MRU
      final mechoui = store.menuItems.firstWhere((m) => m.sku == 'RIM-002');
      final ataya = store.menuItems.firstWhere((m) => m.sku == 'DRK-001');
      store.addItemToActiveOrder(mechoui);
      store.addItemToActiveOrder(mechoui);
      store.addItemToActiveOrder(ataya);
      store.addItemToActiveOrder(ataya);

      expect(store.activeOrder!.subtotal, 3100);
      expect(store.activeOrder!.netTotal, 1100);

      // Send to Kitchen (KDS ticket)
      final kdsTicket = store.sendActiveOrderToKitchen();
      expect(kdsTicket, isNotNull);
      expect(kdsTicket, contains('KHAIMA-1'));
      expect(kdsTicket, contains('GRILL'));

      // Mixed payment: 500 Cash + 400 Bankily + 300 Karni = 1200 MRU -> Change 100 MRU
      final karniBefore = store.karniCustomers.first.balanceDueMru;
      final closed = store.completeCheckout([
        const PaymentEntry(method: PaymentMethod.cash, amountMru: 500),
        const PaymentEntry(
            method: PaymentMethod.bankily, amountMru: 400, reference: 'BK-9012'),
        PaymentEntry(
          method: PaymentMethod.karni,
          amountMru: 300,
          karniCustomerId: store.karniCustomers.first.id,
        ),
      ]);

      expect(closed, isNotNull);
      expect(closed!.changeDue, 100);
      expect(store.karniCustomers.first.balanceDueMru, karniBefore + 300);

      // Table K1 freed automatically
      final k1 = store.tables.firstWhere((t) => t.id == 'K1');
      expect(k1.status, TableStatus.free);

      // 80mm bilingual FR/AR receipt formatting
      final receipt = ReceiptFormatter.formatOrderReceipt80mm(order: closed);
      expect(receipt, contains('FULL-TEK RESTO POS'));
      expect(receipt, contains('Arboun / عربون'));
      expect(receipt, contains('Bankily / بنكيلي'));
      expect(receipt, contains('BK-9012'));
      expect(receipt, contains('100 MRU'));

      // Blind Z-Closing: expected cash = 500 - 100 change = 400 MRU
      final z = store.submitBlindClosingZ(
        countedCashMru: 450,
        countedBankilyMru: 400,
        countedMasriviMru: 0,
        countedSedadMru: 0,
      );
      expect(z.expectedCashMru, 400);
      expect(z.cashVarianceMru, 50); // +50 MRU surplus
      expect(z.expectedBankilyMru, 400);
      expect(z.karniIssuedMru, 300);
      expect(store.pendingSyncCount, greaterThanOrEqualTo(2));
    });

    test('Split bill by items moves selected lines to sub-order', () {
      final store = PosStore();
      store.loginWithPin('1234');
      store.openOrSelectTable('T1');
      store.addItemToActiveOrder(store.menuItems[0]);
      store.addItemToActiveOrder(store.menuItems[1]);
      final firstLineId = store.activeOrder!.items.first.lineId;

      final sub = store.splitSelectedLines({firstLineId});
      expect(sub, isNotNull);
      expect(sub!.items.length, 1);
      expect(sub.ticketNumber, endsWith('-S'));
    });

    test('Tiers Hybride Employé-Client (421 <-> 411): Retenue mois, Échelonnement 4 mois & 0 écart Cash', () {
      final store = PosStore();
      store.loginWithPin('1234'); // Caissier
      final sidi = store.upsertPayrollEmployee(
        name: 'Sidi Employé',
        roleLabel: 'Cuisinier',
        baseSalaryMru: 30000,
      );

      // Mode A : Achat interne 4 000 MRU (Retenue mois en cours)
      store.startCounterOrder();
      store.addItemToActiveOrder(store.menuItems.first, customPriceMru: 4000);
      final rA = store.checkoutOrderOnEmployeeAccount(
        employeeId: sidi.id,
        installmentMode: false,
      );
      expect(rA.error, isNull);
      expect(rA.order, isNotNull);
      expect(store.payrollEmployees.first.currentMonthAdvancesMru, 4000);
      expect(store.computeTreasuryBalances()['Cash (Tiroir POS)'], 0.0);

      // Mode B : Achat interne 12 000 MRU échelonné sur 4 mois (3 000 MRU/mois)
      store.startCounterOrder();
      store.addItemToActiveOrder(store.menuItems.first, customPriceMru: 12000);
      // Sans PIN Gérant -> refusé
      final rDenied = store.checkoutOrderOnEmployeeAccount(
        employeeId: sidi.id,
        installmentMode: true,
        installmentMonths: 4,
      );
      expect(rDenied.error, isNotNull);
      // Avec PIN Gérant (9999) -> validé
      final rB = store.checkoutOrderOnEmployeeAccount(
        employeeId: sidi.id,
        installmentMode: true,
        installmentMonths: 4,
        managerPin: '9999',
      );
      expect(rB.error, isNull);
      final empBeforePay = store.payrollEmployees.first;
      expect(empBeforePay.totalOutstandingLoansMru, 12000);
      expect(empBeforePay.effectiveMonthlyLoanInstallmentMru, 3000);
      expect(empBeforePay.remainingMonthlyAvailableMru, 23000); // 30000 - 4000 - 3000
      expect(store.computeTreasuryBalances()['Cash (Tiroir POS)'], 0.0);

      // Clôture salaire fin de mois -> Net payé = 23 000 MRU, reste prêt = 9 000 MRU
      final payTx = store.payEmployeeMonthlySalary(
        employeeId: sidi.id,
        treasuryAccount: 'Bankily',
      );
      expect(payTx, isNotNull);
      expect(payTx!.amountMru, 23000);
      expect(store.payrollEmployees.first.totalOutstandingLoansMru, 9000);
      expect(store.payrollEmployees.first.currentMonthAdvancesMru, 0);
    });

    test('Tiers Hybride Client-Fournisseur (411 <-> 401): Vue consolidée & Compensation OD hors Trésorerie', () {
      final store = PosStore();
      store.loginWithPin('4242');

      // Éts El Baraka : Client 411 (+180 000 MRU) & Fournisseur 401 (-250 000 MRU)
      final client = KarniCustomer(
        id: 'cli-baraka',
        accountRef: '411045',
        name: 'Éts El Baraka',
        phone: '+222 36000000',
        creditLimitMru: 500000,
        balanceDueMru: 180000,
        lastActivity: DateTime.now(),
      );
      final supplier = RestoSupplier(
        id: 12,
        name: 'Éts El Baraka',
        phone: '+222 36000000',
        balanceDueMru: 250000,
      );
      store.karniCustomers.add(client);
      store.restoSuppliers.add(supplier);
      store.linkHybridClientSupplier(client.id, supplier.id);

      final before = store.hybridBalanceFor(
        clientId: client.id,
        supplierId: supplier.id,
      );
      expect(before.clientOwes411, 180000);
      expect(before.weOwe401, 250000);
      expect(before.maxCompensable, 180000);
      expect(before.netConsolidated, -70000);

      // Exécuter la compensation maximale (180 000 MRU)
      final comp = store.compensateClientSupplier(
        clientId: client.id,
        supplierId: supplier.id,
      );
      expect(comp.error, isNull);
      expect(comp.compRef, startsWith('COMP-'));

      final after = store.hybridBalanceFor(
        clientId: client.id,
        supplierId: supplier.id,
      );
      expect(after.clientOwes411, 0);
      expect(after.weOwe401, 70000);
      expect(after.netConsolidated, -70000);

      // Vérifier l'impact STRICT de 0 MRU sur tous les comptes de Trésorerie (580)
      final treasury = store.computeTreasuryBalances();
      for (final v in treasury.values) {
        expect(v, 0.0);
      }
    });

    test('Rapport X Caissier: table ouverte par Serveur, encaissée par Caissier -> créditée au Caissier', () {
      final store = PosStore();
      // 1. Serveur (2222) ouvre Table T1 et envoie en cuisine
      expect(store.loginWithPin('2222'), isTrue);
      final waiterName = store.currentStaff!.name;
      store.openOrSelectTable('T1');
      store.addItemToActiveOrder(store.menuItems.first, customPriceMru: 500);
      store.sendActiveOrderToKitchen();

      // 2. Caissier (1234) se connecte et encaisse Table T1
      expect(store.loginWithPin('1234'), isTrue);
      final cashierName = store.currentStaff!.name;
      expect(cashierName, isNot(waiterName));
      store.openOrSelectTable('T1');
      final closed = store.completeCheckout([
        const PaymentEntry(method: PaymentMethod.cash, amountMru: 500),
      ]);
      expect(closed, isNotNull);
      expect(closed!.cashierName, cashierName);

      // 3. Rapport X du Caissier contient les 500 MRU, pas celui du Serveur
      final reportCashier = store.generateReportX80mm(staffName: cashierName);
      final reportWaiter = store.generateReportX80mm(staffName: waiterName);
      expect(reportCashier, contains('500 MRU'));
      expect(reportWaiter, isNot(contains('500 MRU')));
    });
  });

  group('FullTekPosApp — Widget Integration (5 Themes, FR/AR RTL, Checkout & Z)', () {
    testWidgets('Login PIN, switch Arabic RTL & 5 themes, checkout with 80mm receipt',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final store = PosStore()
        ..accountLoggedIn = true
        ..silentDirectPrintEnabled = false;
      await tester.pumpWidget(FullTekPosApp(store: store));
      await tester.pumpAndSettle();

      // Switch to Arabic -> RTL verified
      await tester.tap(find.byKey(const Key('lang_btn_ar')));
      await tester.pumpAndSettle();
      expect(store.lang, 'ar');
      expect(store.i18n.direction, TextDirection.rtl);

      // Switch back to French & switch theme to Mauritanie Prestige (07)
      await tester.tap(find.byKey(const Key('lang_btn_fr')));
      await tester.pumpAndSettle();
      store.setTheme(FullTekThemeId.mauritaniaPrestige);
      await tester.pumpAndSettle();
      expect(store.themeId, FullTekThemeId.mauritaniaPrestige);

      // Unlock POS using Quick Profile PIN 0000 (Owner)
      await tester.tap(find.byKey(const Key('quick_pin_7410')));
      await tester.pumpAndSettle();

      // Tap first menu item (Thiéboudienne Royal — 450 MRU)
      await tester.tap(find.byKey(const Key('menu_item_M1')));
      await tester.pumpAndSettle();
      if (find.byKey(const Key('confirm_modifiers_btn')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('confirm_modifiers_btn')));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('450 MRU'), findsWidgets);

      // Open Checkout & confirm
      await tester.tap(find.byKey(const Key('open_checkout_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_checkout_btn')));
      await tester.pumpAndSettle();

      // 80mm thermal receipt preview is displayed
      expect(find.byKey(const Key('receipt_80mm_text')), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      // Live Zoom 90% -> 110% -> 100% must never unmount Navigator or block UI
      await tester.tap(find.byKey(const Key('zoom_menu_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('90%'));
      await tester.pumpAndSettle();
      expect(store.uiZoom, closeTo(0.9, 0.01));

      await tester.tap(find.byKey(const Key('zoom_menu_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('80%'));
      await tester.pumpAndSettle();
      expect(store.uiZoom, closeTo(0.8, 0.01));

      await tester.tap(find.byKey(const Key('zoom_menu_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('100% (Normal)'));
      await tester.pumpAndSettle();
      expect(store.uiZoom, closeTo(1.0, 0.01));

      // Navigate to Closing Z & submit blind closing
      await tester.tap(find.byKey(const Key('nav_tab_closing')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('z_counted_cash_input')), '450');
      await tester.tap(find.byKey(const Key('submit_closing_z_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('receipt_80mm_text')), findsOneWidget);
    });

    testWidgets(
      'TouchKeyboardHost switches FR/MAJ/CAPS, Arabic (عربي) and Numeric (123) live',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          TouchKeyboardController.instance.setAutoOpen(false);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final ctrl = TextEditingController();
        TouchKeyboardController.instance.setAutoOpen(true);

        await tester.pumpWidget(
          MaterialApp(
            theme: FullTekThemes.all[FullTekThemeId.emeraldNight]!.toThemeData(),
            builder: (ctx, child) => TouchKeyboardHost(child: child!),
            home: Scaffold(
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: TextField(
                      key: const Key('kb_test_input'),
                      controller: ctrl,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        // Focus field -> keyboard pops up automatically
        await tester.tap(find.byKey(const Key('kb_test_input')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('global_touch_keyboard')), findsOneWidget);

        // Tap Shift (MAJ) -> tap 'a' -> produces uppercase 'A', then auto-returns to lowercase 'z'
        await tester.tap(find.byKey(const Key('touch_kb_shift_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('touch_kb_key_a')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('touch_kb_key_z')));
        await tester.pumpAndSettle();
        expect(ctrl.text, 'Az');

        // Switch to Arabic (عربي) -> tap 'ض' -> inserts Arabic letter
        await tester.tap(find.byKey(const Key('touch_kb_mode_ar')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('touch_kb_key_ض')));
        await tester.pumpAndSettle();
        expect(ctrl.text, 'Azض');

        // Switch to Numeric (123) -> tap '7' and '5' -> inserts '75'
        await tester.tap(find.byKey(const Key('touch_kb_mode_num')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('touch_kb_num_7')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('touch_kb_num_5')));
        await tester.pumpAndSettle();
        expect(ctrl.text, 'Azض75');

        // Tap anywhere outside the input and keyboard -> keyboard hides automatically
        await tester.tapAt(const Offset(1100, 200));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('global_touch_keyboard')), findsNothing);

        // Tap back into the input -> keyboard re-opens automatically
        await tester.tap(find.byKey(const Key('kb_test_input')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('global_touch_keyboard')), findsOneWidget);

        ctrl.dispose();
      },
    );

    test('Bouton Quantite, Offert (Article & Tout le ticket) dans X/Z, et Profils Back-Office', () {
      final store = PosStore(enablePersistence: false);
      expect(store.loginWithPin('7410'), true); // Owner

      // 1. Bouton Quantite: setLineQuantity sets exact quantity directly & is modifiable (10 -> 7)
      final item1 = store.menuItems.first;
      final item2 = store.menuItems[1];
      store.addItemToActiveOrder(item1);
      store.addItemToActiveOrder(item2);
      final line1 = store.activeOrder!.items.first;
      expect(store.setLineQuantity(line1.lineId, 10), true);
      expect(store.activeOrder!.items.first.quantity, 10);
      expect(store.setLineQuantity(line1.lineId, 7), true);
      expect(store.activeOrder!.items.first.quantity, 7);

      // 2. Partial Comp (1 article) + Whole-ticket Comp with auto-close
      expect(
        store.recordOrderCompOrReturn(
          type: 'comp',
          reason: 'Geste VIP',
          lineIds: [line1.lineId],
          wholeOrder: false,
        ),
        true,
      );
      expect(store.activeOrder!.items.first.isComp, true);
      expect(store.unclosedCompCount, 7);

      // Now offer the remaining item as whole-ticket comp + auto-close
      expect(
        store.recordOrderCompOrReturn(
          type: 'comp',
          reason: 'Offert Direction',
          wholeOrder: true,
          autoCloseCompOrder: true,
        ),
        true,
      );
      expect(store.unclosedCompCount, 8);
      expect(store.unclosedCompTotalMru, greaterThan(0));

      // 3. Rapport X & Cloture Z both include Offerts (Comp) + detail section
      final xReport = store.generateReportX80mm();
      expect(xReport, contains('Offerts (Comp):'));
      expect(xReport, contains('DETAIL OFFRES (OFFERTS)'));
      expect(xReport, contains('Geste VIP'));

      final z = store.submitBlindClosingZ(
        countedCashMru: 0,
        countedBankilyMru: 0,
        countedMasriviMru: 0,
        countedSedadMru: 0,
        countedBimbankMru: 0,
        countedClickMru: 0,
      );
      final zReport = store.formatClosingZ80mm(z);
      expect(zReport, contains('Offerts (Comp):'));
      expect(zReport, contains('DETAIL OFFRES (OFFERTS)'));

      // 4. Back-Office Profiles & granular module permissions
      final boAccountant =
          store.profiles.firstWhere((p) => p.id == 'prof-bo-accountant');
      final boStock =
          store.profiles.firstWhere((p) => p.id == 'prof-bo-stock');
      expect(boAccountant.can(PosPermission.accessBackOffice), true);
      expect(boAccountant.can(PosPermission.boAccounting), true);
      expect(boAccountant.can(PosPermission.boSuppliersPurchases), false);
      expect(boStock.can(PosPermission.accessBackOffice), true);
      expect(boStock.can(PosPermission.boSuppliersPurchases), true);
      expect(boStock.can(PosPermission.boAccounting), false);
    });

    test('Menu QR Code encoder, SVG generation & incoming QR order import', () async {
      final store = PosStore(enablePersistence: false);
      expect(store.loginWithPin('7410'), true);

      final genUrl = store.qrMenuUrl();
      final tableUrl = store.qrMenuUrl(tableCode: 'T1');
      expect(genUrl, anyOf(contains('/m/'), contains('menu.full-tek.com/')));
      expect(tableUrl, contains('?table=T1'));

      final matrix = QrCodeEncoder.encode(tableUrl);
      expect(matrix.size, greaterThanOrEqualTo(21));
      final svg = matrix.toSvg(pixelSize: 200);
      expect(svg, contains('<svg'));
      expect(svg, contains('<path'));

      final firstItem = store.menuItems.first;
      store.incomingQrOrders = [
        {
          'orderCode': 'QR-99001',
          'serviceMode': 'takeaway',
          'customerName': 'Karim',
          'customerPhone': '36322225',
          'notes': 'Sans piment',
          'totalMru': firstItem.priceMru * 3,
          'items': [
            {
              'sku': firstItem.sku,
              'nameFr': firstItem.nameFr,
              'qty': 3,
              'unitPrice': firstItem.priceMru,
            },
          ],
        },
        {
          'orderCode': 'QR-99002',
          'serviceMode': 'delivery',
          'customerName': 'Sidi',
          'customerPhone': '46112233',
          'deliveryZone': 'Tevragh Zeina',
          'totalMru': firstItem.priceMru,
          'items': [
            {
              'sku': firstItem.sku,
              'nameFr': firstItem.nameFr,
              'qty': 1,
              'unitPrice': firstItem.priceMru,
            },
          ],
        },
      ];

      // Multi-Caisses: Poste Salle uniquement ignores takeaway & delivery QR orders
      store.setRegisterChannelConfig(
        name: 'Poste Salle',
        dineIn: true,
        takeaway: false,
        delivery: false,
      );
      expect(store.incomingQrTotalCount, 0);

      // Caisse Emporter uniquement sees only QR-99001 (takeaway)
      store.setRegisterChannelConfig(
        name: 'Caisse Emporter',
        dineIn: false,
        takeaway: true,
        delivery: false,
      );
      expect(store.incomingQrTotalCount, 1);

      final accepted = await store
          .acceptIncomingQrOrder(store.incomingQrOrdersForRegister.first);
      expect(accepted, true);
      expect(store.incomingQrTotalCount, 0);
      expect(store.activeOrder, isNotNull);
      expect(store.activeOrder!.ticketNumber, 'QR-99001');
      expect(store.activeOrder!.customerName, 'Karim');
      expect(store.activeOrder!.customerPhone, '36322225');
      expect(store.activeOrder!.items.first.quantity, 3);

      // Kitchen ticket & 80mm receipt both print Client & Tel even in Emporter mode
      final kdsTicket = store.sendActiveOrderToKitchen();
      expect(kdsTicket, contains('Client: Karim'));
      expect(kdsTicket, contains('Tel: 36322225'));

      // GPS extraction & WhatsApp driver share on Delivery order
      final delivOrder = PosOrder(
        id: 'ORD-GPS-1',
        ticketNumber: 'QR-99002',
        staffName: 'Caisse',
        serviceMode: ServiceMode.delivery,
        deliveryZone: DeliveryZone.nouakchottPresets.first,
        customerName: 'Sidi',
        customerPhone: '46112233',
        deliveryAddress:
            'Près Pharmacie · 📍 GPS: https://maps.google.com/?q=18.094512,-15.978421',
        items: store.activeOrder!.items,
        createdAt: DateTime.now(),
      );
      expect(
        delivOrder.gpsMapsUrl,
        'https://maps.google.com/?q=18.094512,-15.978421',
      );
      expect(delivOrder.cleanDeliveryAddress, 'Près Pharmacie');
      expect(delivOrder.whatsappDriverShareUrl, contains('wa.me'));
      final receipt80 = ReceiptFormatter.formatOrderReceipt80mm(order: delivOrder);
      expect(receipt80, contains('Adresse: Près Pharmacie'));
      expect(
        receipt80,
        contains('GPS: https://maps.google.com/?q=18.094512,-15.978421'),
      );
    });

    test('Journal Audit caisse (Mouchard) & Facturation tickets A4', () {
      final store = PosStore(enablePersistence: false);
      expect(store.loginWithPin('7410'), true);

      store.addItemToActiveOrder(store.menuItems.first);
      store.requestAdditionForActiveOrder();
      store.recordCashDrawerOpen(reason: 'Test fond de caisse');
      final total = store.activeOrder!.netTotal;
      final paid = store.completeCheckout([
        PaymentEntry(method: PaymentMethod.cash, amountMru: total),
      ]);
      expect(paid, isNotNull);

      final invNo = store.createInvoiceNumberForOrders([paid!]);
      expect(invNo, startsWith('FAC-'));
      expect(store.invoicedTicketsByOrderId[paid.id], invNo);

      final actions = store.fullAuditTimeline.map((e) => e.action).toSet();
      expect(actions, containsAll(['EDITION NOTE', 'OUVERTURE TIROIR', 'VENTE', 'FACTURATION']));
    });

    test('Hydratation Cloud des ventes historiques (Hier, Semaine, Mois, Année)', () async {
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));
      final fiveDaysAgo = now.subtract(const Duration(days: 5));
      final twentyDaysAgo = now.subtract(const Duration(days: 20));

      final store = PosStore(
        enablePersistence: false,
        httpRequest: (method, url, {headers, body}) async {
          if (url.endsWith('/api/pos/backoffice/summary')) {
            return HttpBridgeResponse(
              200,
              jsonEncode({
                'ok': true,
                'suppliers': [],
                'purchases': [],
                'expenses': [],
                'invoices': [],
                'orders': [
                  {
                    'id': 'ORD-CLOUD-101',
                    'ticket_number': 'FT-HIER-01',
                    'staff_name': 'Fatimetou',
                    'service_mode': 'DINE_IN',
                    'total_mru': 650,
                    'pay_method': 'Cash',
                    'created_at': yesterday.toUtc().toIso8601String(),
                    'paid_at': yesterday.toUtc().toIso8601String(),
                    'items': [
                      {
                        'name': 'Méchoui Royal',
                        'qty': 1,
                        'unit_price': 650,
                      },
                    ],
                  },
                  {
                    'id': 'ORD-CLOUD-102',
                    'ticket_number': 'FT-SEM-02',
                    'staff_name': 'Mariatta',
                    'service_mode': 'TAKEAWAY',
                    'total_mru': 400,
                    'pay_method': 'Bankily',
                    'created_at': fiveDaysAgo.toUtc().toIso8601String(),
                    'paid_at': fiveDaysAgo.toUtc().toIso8601String(),
                    'items': [
                      {
                        'name': 'Chawarma',
                        'qty': 2,
                        'unit_price': 200,
                      },
                    ],
                  },
                  {
                    'id': 'ORD-CLOUD-103',
                    'ticket_number': 'FT-MOIS-03',
                    'staff_name': 'Med Lemine',
                    'service_mode': 'DELIVERY',
                    'delivery_zone': 'Tevragh Zeina',
                    'total_mru': 1200,
                    'pay_method': 'Masrvi',
                    'created_at': twentyDaysAgo.toUtc().toIso8601String(),
                    'paid_at': twentyDaysAgo.toUtc().toIso8601String(),
                    'items': [
                      {
                        'name': 'Thieboudienne',
                        'qty': 2,
                        'unit_price': 600,
                      },
                    ],
                  },
                ],
                'remakes': [
                  {
                    'id': 'RRC-CLOUD-1',
                    'type': 'comp',
                    'orderTicket': 'FT-HIER-01',
                    'itemName': 'Thé Ataya',
                    'quantity': 1,
                    'amountMru': 100,
                    'reason': 'Offert client fidèle',
                    'staffName': 'Fatimetou',
                    'approvedBy': 'Gérant',
                    'createdAt': yesterday.toUtc().toIso8601String(),
                  },
                ],
              }),
            );
          }
          return const HttpBridgeResponse(200, '{}');
        },
      );
      store.cloudJwtToken = 'test-jwt';
      store.accountOffline = false;
      await store.fetchBackOfficeData();

      final tickets = store.completedOrders.map((o) => o.ticketNumber).toSet();
      expect(tickets, containsAll(['FT-HIER-01', 'FT-SEM-02', 'FT-MOIS-03']));
      expect(
        store.fullAuditTimeline.map((e) => e.ticketNumber),
        containsAll(['FT-HIER-01', 'FT-SEM-02', 'FT-MOIS-03']),
      );
      // Historical offerts from yesterday MUST NOT leak into today's X/Z reports!
      final todayX = store.generateReportX80mm();
      expect(todayX, isNot(contains('DETAIL OFFRES (OFFERTS)')));
      expect(todayX, isNot(contains('Offert client fidèle')));
    });

    test(
        'Bons Cuisine séparés (Cuisine/Bar/Grill), Remises (% & MRU, Article & Globale), Carte Privilège, Verrouillage commande payée & Purge options',
        () async {
      final store = PosStore(enablePersistence: false);
      store.loginWithPin('7410'); // Owner
      store.setServiceMode(ServiceMode.delivery);
      store.setDeliveryInfo(
        customerName: 'Sidi',
        customerPhone: '36112233',
        deliveryAddress: 'Tevragh Zeina',
        deliveryDriverName: 'Moussa',
        deliveryDriverPhone: '46998877',
      );

      final notifyUrl =
          store.activeOrder!.whatsappCustomerDriverNotifyUrl('Karim Resto');
      expect(notifyUrl, contains('wa.me/22236112233'));
      expect(Uri.decodeComponent(notifyUrl), contains('Moussa'));
      expect(Uri.decodeComponent(notifyUrl), contains('46998877'));

      // Add items from different stations: KITCHEN, GRILL, BAR
      const itemCuisine = MenuItem(
        id: 'Test-K',
        categoryId: 'cat-1',
        sku: 'SK-K',
        nameFr: 'Thieboudienne Royal',
        nameAr: 'تيبودين',
        nameEn: 'Thieb',
        priceMru: 400,
        kitchenStation: 'KITCHEN',
      );
      const itemGrill = MenuItem(
        id: 'Test-G',
        categoryId: 'cat-1',
        sku: 'SK-G',
        nameFr: 'Brochettes Grill',
        nameAr: 'مشاوي',
        nameEn: 'Grill',
        priceMru: 300,
        kitchenStation: 'GRILL',
      );
      const itemBar = MenuItem(
        id: 'Test-B',
        categoryId: 'cat-1',
        sku: 'SK-B',
        nameFr: 'Jus Bissap',
        nameAr: 'بيساب',
        nameEn: 'Bissap',
        priceMru: 100,
        kitchenStation: 'BAR',
      );

      store.addItemToActiveOrder(itemCuisine);
      store.addItemToActiveOrder(itemGrill);
      store.addItemToActiveOrder(itemBar);

      final kds = ReceiptFormatter.formatKitchenTicket(
        order: store.activeOrder!,
        newItems: store.activeOrder!.items,
      );
      expect(kds, contains('*** BON CUISINE ***'));
      expect(kds, contains('*** BON CUISINE GRILL ***'));
      expect(kds, contains('*** BON BAR / BOISSONS ***'));
      expect(kds, contains('DECOUPER ICI'));

      // Line discount (MRU) + Global fixed discount (MRU) + Privilege card
      final firstLineId = store.activeOrder!.items.first.lineId;
      store.applyLineDiscount(lineId: firstLineId, amountMru: 50);
      expect(store.activeOrder!.lineDiscountsTotalMru, 50);
      expect(store.activeOrder!.subtotal, 750); // (400-50) + 300 + 100

      store.applyOrderFixedDiscountMru(100);
      expect(store.activeOrder!.discountAmount, 100);

      final vipCard = store.savePrivilegeCard(
        name: 'Client Or',
        phone: '36000001',
        cardCode: 'VIP-777',
        tier: 'Or',
        discountPercent: 10,
      );
      store.applyPrivilegeCardToActiveOrder(vipCard);
      expect(store.activeOrder!.privilegeCardCode, 'VIP-777');
      expect(store.activeOrder!.discountPercent, 10);

      // Online paid order lock & unlock for supplement
      store.saveOrderPaymentProof(
        store.activeOrder!,
        method: 'Bankily',
        ref: 'BKL-900',
        receiptDataUrl: 'data:image/png;base64,iVBORw0KGgo=',
        paidMru: store.activeOrder!.netTotal,
        unlocked: false,
      );
      expect(store.isActiveOrderLockedOnlinePaid, isTrue);
      expect(store.addItemToActiveOrder(itemBar), isFalse);

      store.unlockOnlinePaidOrder(store.activeOrder!);
      expect(store.isActiveOrderLockedOnlinePaid, isFalse);
      expect(store.addItemToActiveOrder(itemBar), isTrue);

      // Stock reset to zero & selective purge keeping catalog and clients
      final menuCountBefore = store.menuItems.length;
      final cardsCountBefore = store.privilegeCards.length;
      await store.purgeDatabaseWithOptions(
        purgeSales: true,
        zeroStock: true,
        purgeClients: false,
        purgeCatalog: false,
      );
      expect(store.completedOrders, isEmpty);
      expect(store.ingredients.every((i) => i.currentStock == 0), isTrue);
      expect(store.menuItems.length, menuCountBefore);
      expect(store.privilegeCards.length, cardsCountBefore);

      // Business Day Cutoff Hour (05:00 AM) -> 27/11 at 02:30 AM belongs to 26/11
      store.setXzReportSettings(cutoffHour: 5, blockWhenOpenTables: true);
      final lateNightSale = DateTime(2026, 11, 27, 2, 30);
      expect(
        store.businessDateOf(lateNightSale),
        DateTime(2026, 11, 26),
      );
      expect(
        store.isInBusinessPeriod(
          lateNightSale,
          DateTime(2026, 11, 26),
          DateTime(2026, 11, 26),
        ),
        isTrue,
      );

      // Open table blocking Z & Admin purge of open tables before Closing Z
      store.loginWithPin('1234'); // Cashier
      store.openOrSelectTable(store.tables.first.id);
      store.addItemToActiveOrder(itemCuisine);
      store.sendActiveOrderToKitchenAndPark();
      expect(store.waitingOrders, isNotEmpty);

      // Cashier without Admin PIN cannot purge open tables
      expect(
        store.purgeOpenTablesForClosingZ(
          reason: 'Fin de service',
          managerPin: '0000',
        ),
        isNotNull,
      );
      expect(store.waitingOrders, isNotEmpty);

      // With Manager/Admin PIN (9999), open tables are purged and logged
      expect(
        store.purgeOpenTablesForClosingZ(
          reason: 'Fin de service',
          managerPin: '9999',
        ),
        isNull,
      );
      expect(store.waitingOrders, isEmpty);
    });

    test(
        'Full-Tek Hotel PMS: Réservation -> Check-In -> Room Charge POS -> Folio Split A/B -> Night Audit USALI -> Check-Out',
        () {
      final hotel = HotelStore.forTenant('test_hotel_pms_suite');
      expect(hotel.rooms, isNotEmpty);
      expect(hotel.roomTypes, isNotEmpty);

      final room = hotel.rooms.first;
      final res = hotel.createReservation(
        guestName: 'M. Cheikh Ould Mohamed',
        guestPhone: '36112233',
        companyName: 'Banque Centrale',
        roomId: room.id,
        ratePlanCode: 'BB',
        checkInDate: hotel.businessDate,
        checkOutDate: '2026-12-15',
        nightlyRateMru: 18000,
        autoRouteExtrasToFolioB: true,
        depositMru: 10000,
      );
      expect(res.status, 'CONFIRMED');
      expect(res.totalCreditsMru, 10000);

      // Check-In posts first night on Folio A
      hotel.checkIn(res.id);
      final afterIn = hotel.reservations.firstWhere((r) => r.id == res.id);
      expect(afterIn.isInHouse, isTrue);
      expect(afterIn.totalChargesFor('A'), 18000);

      // POS Room Charge auto-routes to Folio B
      final err = hotel.postRoomCharge(
        reservationId: res.id,
        kind: 'POS_RESTO',
        label: 'Dîner Restaurant #FT-901',
        amountMru: 2500,
        detail: '2× Grillades, 2× Jus',
      );
      expect(err, isNull);
      final afterPos = hotel.reservations.firstWhere((r) => r.id == res.id);
      expect(afterPos.totalChargesFor('B'), 2500);
      expect(afterPos.balanceDueMru, 18000 + 2500 - 10000);

      // Night Audit computes USALI KPIs and rolls Business Date
      final prevDate = hotel.businessDate;
      final audit = hotel.runNightAudit(auditedBy: 'Admin');
      expect(audit.businessDate, prevDate);
      expect(audit.roomRevenueMru, greaterThanOrEqualTo(18000));
      expect(audit.fbRevenueMru, greaterThanOrEqualTo(2500));
      expect(hotel.businessDate, isNot(prevDate));

      // Check-Out marks room SALE for Housekeeping
      hotel.checkOut(res.id);
      expect(hotel.roomById(room.id)!.housekeepingStatus, 'SALE');
    });

    test(
        'Full-Tek Hotel Rack Pro: Drag & Drop, Groupes/Blocs Master Folio, Day-Use, Upgrades & No-Show',
        () {
      final hotel = HotelStore.forTenant('test_hotel_rack_pro_suite');
      final today = hotel.businessDate;
      final dPlus2 = hotel.fmtYmd(
          (DateTime.tryParse(today) ?? DateTime.now()).add(const Duration(days: 2)));
      final dPlus4 = hotel.fmtYmd(
          (DateTime.tryParse(today) ?? DateTime.now()).add(const Duration(days: 4)));

      // 1. Day-Use reservation
      final du = hotel.createReservation(
        guestName: 'M. Day-Use Express',
        roomId: 'RM-101',
        checkInDate: today,
        checkOutDate: today,
        nightlyRateMru: 7500,
        isDayUse: true,
        dayUseSlot: '09:00 - 18:00',
      );
      expect(du.isDayUse, isTrue);
      expect(du.nightsCount, 1);

      // 2. Drag & Drop move on Rack (RM-101 -> RM-102)
      final moveErr = hotel.moveReservationOnRack(
        du.id,
        newRoomId: 'RM-102',
        newCheckInDate: today,
      );
      expect(moveErr, isNull);
      expect(
          hotel.reservations.firstWhere((r) => r.id == du.id).roomId, 'RM-102');

      // 3. Upgrade (RM-102 Standard -> RM-301 Suite VIP, paid +10000 MRU)
      final upgErr = hotel.upgradeReservation(
        du.id,
        newRoomId: 'RM-301',
        complimentary: false,
        supplementPerNightMru: 10000,
        note: 'Upgrade Suite',
      );
      expect(upgErr, isNull);
      final upgRes = hotel.reservations.firstWhere((r) => r.id == du.id);
      expect(upgRes.roomId, 'RM-301');
      expect(upgRes.isUpgraded, isTrue);
      expect(upgRes.totalChargesFor('A'), 10000);

      // 4. No-Show with 1-night penalty
      final ns = hotel.createReservation(
        guestName: 'M. Absent NoShow',
        roomId: 'RM-103',
        checkInDate: today,
        checkOutDate: dPlus2,
        nightlyRateMru: 15000,
      );
      hotel.cancelReservation(ns.id,
          noShow: true, penaltyMru: 15000, reason: 'Non présenté');
      final nsAfter = hotel.reservations.firstWhere((r) => r.id == ns.id);
      expect(nsAfter.status, 'NO_SHOW');
      expect(nsAfter.noShowPenaltyMru, 15000);
      expect(nsAfter.totalChargesFor('A'), 15000);

      // 5. Group Block (3 rooms) + Bulk Check-In + Master Folio Consolidation
      final grp = hotel.createGroupBlock(
        name: 'Délégation Banque Mondiale',
        companyName: 'Banque Mondiale',
        contactName: 'Dr. Aminata',
        checkInDate: dPlus2,
        checkOutDate: dPlus4,
        cutoffDate: today,
        roomIds: const ['RM-101', 'RM-102', 'RM-103'],
        roomingGuestNames: const ['Dr. Aminata', 'M. Moussa', 'Mme Claire'],
      );
      expect(hotel.groupReservations(grp.id).length, 3);
      final checkedIn = hotel.checkInGroup(grp.id);
      expect(checkedIn, 3);
      final transferred = hotel.consolidateGroupToMasterFolio(grp.id);
      expect(transferred, greaterThanOrEqualTo(2));
      final master = hotel
          .groupReservations(grp.id)
          .firstWhere((r) => r.isGroupMaster);
      expect(master.totalChargesFor('A'), greaterThanOrEqualTo(45000));
    });

    test(
        'Full-Tek Hotel Front-Office: OCR MRZ Passeport, Fiche Police PDF/CSV, Signature & Cautions séparées',
        () async {
      final hotel = HotelStore.forTenant('test_hotel_police_caution');
      final res = hotel.createReservation(
        guestName: 'Voyageur Test',
        roomId: 'RM-101',
        checkInDate: hotel.businessDate,
        checkOutDate: '2026-12-18',
        nightlyRateMru: 15000,
      );

      // 1. Real ICAO 9303 Passport MRZ OCR decoding
      final mrz = HotelPoliceService.parseMrz(
        'P<MRTOULD<SALEM<<AHMED<<<<<<<<<<<<<<<<<<<<<<\nB458912034MRT8804123M3205012<<<<<<<<<<<<<<<4',
      );
      expect(mrz, isNotNull);
      expect(mrz!.guestName, 'Ahmed OULD SALEM');
      expect(mrz.idNumber, 'B45891203');
      expect(mrz.nationality, 'Mauritanie');
      expect(mrz.birthDate, '1988-04-12');

      // 2. Save Police Fiche with MRZ + Signature
      hotel.updatePoliceFiche(
        res.id,
        guestName: mrz.guestName,
        idDocType: mrz.idDocType,
        idNumber: mrz.idNumber,
        nationality: mrz.nationality,
        birthDate: mrz.birthDate,
        birthPlace: 'Nouakchott',
        comingFrom: 'Dakar',
        goingTo: 'Nouadhibou',
        signatureDataUrl:
            'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );
      final updated = hotel.reservations.firstWhere((r) => r.id == res.id);
      expect(updated.isPoliceComplete, isTrue);

      // 3. Generate Police Fiche A4 HTML, Register HTML & CSV
      final ficheHtml = HotelPoliceService.buildPoliceFicheHtml(
        hotelName: 'Hôtel Palace',
        hotelAddress: 'Tevragh Zeina',
        hotelPhone: '+222 45 25 11 00',
        roomNumber: '101',
        res: updated,
      );
      expect(ficheHtml, contains('FICHE INDIVIDUELLE DE POLICE'));
      expect(ficheHtml, contains('Ahmed OULD SALEM'));
      final regHtml = HotelPoliceService.buildPoliceRegisterHtml(
        hotelName: 'Hôtel Palace',
        businessDate: hotel.businessDate,
        rows: [updated],
        roomNumberOf: hotel.roomNumberFor,
      );
      expect(regHtml, contains('REGISTRE OFFICIEL DE POLICE'));
      final csv = HotelPoliceService.generatePoliceRegisterCsv(
        rows: [updated],
        roomNumberOf: hotel.roomNumberFor,
      );
      expect(csv, contains('Ahmed OULD SALEM'));
      expect(csv, contains('B45891203'));

      // 4. Separate Security Deposit (Caution): Collect -> Partial Retain -> Refund
      hotel.collectSecurityDeposit(
        res.id,
        amountMru: 10000,
        method: 'Bankily',
        note: 'Caution clé & minibar',
      );
      expect(hotel.totalHeldDepositsMru, 10000);
      hotel.settleSecurityDeposit(
        res.id,
        retainedMru: 2500,
        note: 'Minibar consommé',
      );
      final settled = hotel.reservations.firstWhere((r) => r.id == res.id);
      expect(settled.securityDepositStatus, 'PARTIAL_RETAINED');
      expect(settled.securityDepositRetainedMru, 2500);
      expect(settled.securityDepositRefundedMru, 7500);
      expect(hotel.totalHeldDepositsMru, 0);
      // Balanced Folio B trace (charge 2500 + caution payment 2500 = 0 due)
      expect(settled.totalChargesFor('B'), 2500);
      expect(settled.totalCreditsFor('B'), 2500);
    });

    test(
        'Full-Tek Hotel Folio Pro: Multi-Folios A/B/C, Routage Auto, Fractionnement, Transfert inter-chambres & Avoir',
        () {
      final hotel = HotelStore.forTenant('test_hotel_folio_pro_suite');
      final r1 = hotel.createReservation(
        guestName: 'M. Parent Ch.101',
        roomId: 'RM-101',
        checkInDate: hotel.businessDate,
        checkOutDate: '2026-12-20',
        nightlyRateMru: 15000,
      );
      final r2 = hotel.createReservation(
        guestName: 'Enfants Ch.102',
        roomId: 'RM-102',
        checkInDate: hotel.businessDate,
        checkOutDate: '2026-12-20',
        nightlyRateMru: 15000,
      );
      hotel.checkIn(r1.id);
      hotel.checkIn(r2.id);

      // 1. Auto-routing rules: SPA -> Folio C, POS_RESTO -> Folio B
      hotel.updateFolioRouting(
        r1.id,
        routingRules: const {'SPA': 'C', 'POS_RESTO': 'B'},
        folioPayers: const {'A': 'Entreprise', 'B': 'Client', 'C': 'Agence'},
      );
      expect(
        hotel.postRoomCharge(
          reservationId: r1.id,
          kind: 'SPA',
          label: 'Massage Royal',
          amountMru: 6000,
        ),
        isNull,
      );
      var cur1 = hotel.reservations.firstWhere((r) => r.id == r1.id);
      expect(cur1.totalChargesFor('C'), 6000);

      // 2. Split a 6000 MRU charge 50/50 between Folio C and Folio B
      final spaLine = cur1.folioLines.firstWhere((l) => l.kind == 'SPA');
      expect(
        hotel.splitFolioLine(r1.id, spaLine.id,
            splitAmountMru: 3000, targetFolioCode: 'B'),
        isNull,
      );
      cur1 = hotel.reservations.firstWhere((r) => r.id == r1.id);
      expect(cur1.totalChargesFor('C'), 3000);
      expect(cur1.totalChargesFor('B'), 3000);

      // 3. Inter-room transfer: move restaurant charge from Ch.102 -> Ch.101 Folio A
      hotel.postRoomCharge(
        reservationId: r2.id,
        kind: 'POS_RESTO',
        label: 'Dîner Enfants #99',
        amountMru: 2400,
      );
      final r2Line = hotel.reservations
          .firstWhere((r) => r.id == r2.id)
          .folioLines
          .firstWhere((l) => l.kind == 'POS_RESTO');
      expect(
        hotel.transferFolioLineToRoom(r2.id, r2Line.id, r1.id,
            targetFolioCode: 'A'),
        isNull,
      );
      cur1 = hotel.reservations.firstWhere((r) => r.id == r1.id);
      expect(cur1.folioLines.any((l) => l.label.contains('Dîner Enfants #99')),
          isTrue);

      // 4. Official Credit Note (Avoir) with mandatory reason reduces Folio A balance
      expect(
        hotel.postCreditNote(r1.id,
            folioCode: 'A', amountMru: 2400, reason: 'Geste commercial'),
        isNull,
      );
      cur1 = hotel.reservations.firstWhere((r) => r.id == r1.id);
      expect(cur1.totalCreditsFor('A'), 2400);

      // 5. No-Post lock blocks POS Room Charge
      hotel.updateFolioControls(r1.id, noPost: true, creditLimitMru: 50000);
      final blocked = hotel.postRoomCharge(
        reservationId: r1.id,
        kind: 'POS_RESTO',
        label: 'Bar',
        amountMru: 500,
      );
      expect(blocked, isNotNull);
    });

    test(
        'Full-Tek Hotel Sprint 4: CRM Client 360°, Blacklist, Match & Merge, Corporate Exonéré TVA, Balance Âgée & WhatsApp Journey',
        () {
      final hotel = HotelStore.forTenant('test_hotel_crm_sprint4');

      // 1. Auto-sync Guest CRM + VIP / Blacklist lookup
      final res = hotel.createReservation(
        guestName: 'M. Diplomate VIP',
        guestPhone: '36998877',
        companyName: 'Ambassade Test',
        roomId: 'RM-101',
        checkInDate: hotel.businessDate,
        checkOutDate: '2026-12-20',
        nightlyRateMru: 25000,
      );
      hotel.checkIn(res.id);
      final found = hotel.findGuestProfile(phone: '36998877');
      expect(found, isNotNull);
      expect(hotel.guestStats(found!).staysCount, 1);

      // Mark VIP + Preferences & merge duplicate
      hotel.upsertGuestProfile(found.copyWith(
        vipTier: 'VIP',
        preferences: 'Étage calme',
      ));
      final dup = HotelGuestProfile(
        id: 'GST-DUP-1',
        fullName: 'M. Diplomate Doublon',
        preferences: 'Lit King',
      );
      hotel.upsertGuestProfile(dup);
      hotel.mergeGuestProfiles(found.id, dup.id);
      final merged = hotel.guestProfiles.firstWhere((g) => g.id == found.id);
      expect(merged.preferences, contains('Lit King'));
      expect(hotel.guestProfiles.any((g) => g.id == dup.id), isFalse);

      // 2. Corporate Account (Ambassade Exonéré TVA) + Aging Balance
      final corp = hotel.upsertCorporateAccount(const HotelCorporateAccount(
        id: '',
        code: '',
        name: 'Ambassade Test',
        category: 'AMBASSADE',
        vatExempt: true,
        negotiatedDiscountPct: 15,
        creditLimitMru: 1000000,
      ));
      expect(corp.vatExempt, isTrue);
      final aging = hotel.corporateAging(corp);
      expect(aging.balanceDueMru, greaterThanOrEqualTo(25000));

      // 3. WhatsApp Guest Journey (FR / AR / EN)
      final msgFr = hotel.buildWhatsAppJourneyMessage(
        stage: 'PRE_ARRIVAL_UPSELL',
        res: res,
        hotelName: 'Hôtel Palace',
        lang: 'fr',
      );
      expect(msgFr, contains('Transfert Aéroport'));
      final msgAr = hotel.buildWhatsAppJourneyMessage(
        stage: 'WELCOME_INHOUSE',
        res: res,
        hotelName: 'Hôtel Palace',
        wifiCode: 'PALACE2026',
        lang: 'ar',
      );
      expect(msgAr, contains('PALACE2026'));
    });

    test(
        'Full-Tek Hotel Sprint 5: Yield Management RMS, Saisons/MinLOS/Stop-Sell, Promos, Multi-Devises & Taxe de Séjour',
        () {
      final hotel = HotelStore.forTenant('test_hotel_revenue_sprint5');

      // 1. Dynamic quote with Season (+25% Congrès) + Yield (+20% at 90% occ) + Promo VIP15 + EUR conversion
      final q = hotel.quoteDynamicRate(
        roomTypeId: 'RT-STD',
        ratePlanCode: 'BB',
        checkInDate: '2026-12-21',
        checkOutDate: '2026-12-24', // 3 nights (>= MinLOS 2)
        adults: 2,
        promoCode: 'VIP15',
        currencyCode: 'EUR',
        overrideOccupancyPct: 90,
      );
      expect(q.restrictionBlock, isNull);
      expect(q.seasonAdjMru, greaterThan(0));
      expect(q.yieldAdjMru, greaterThan(0));
      expect(q.promoDiscountMru, greaterThan(0));
      expect(q.grandTotalForeign, greaterThan(0));
      expect(q.currencySymbol, '€');

      // 2. MinLOS restriction blocks 1-night stay during Congrès (MinLOS = 2)
      final blockedMinLos = hotel.quoteDynamicRate(
        roomTypeId: 'RT-STD',
        ratePlanCode: 'RO',
        checkInDate: '2026-12-21',
        checkOutDate: '2026-12-22',
      );
      expect(blockedMinLos.restrictionBlock, contains('MinLOS'));

      // 3. Multi-currency update & conversion
      hotel.updateCurrencyRate('EUR', 44.0);
      expect(hotel.convertToMru(100, 'EUR'), 4400);

      // 4. City Tax & TPT fiscal declaration
      hotel.updateFiscalSettings(
        cityTaxMru: 500,
        tptMru: 100,
        vatPct: 16,
        perAdult: true,
        exemptChildren: true,
      );
      final dec = hotel.computeCityTaxDeclaration();
      expect(dec.totalCityTaxMru, greaterThan(0));
      expect(dec.totalTptMru, greaterThan(0));
    });

    test(
        'Full-Tek Hotel Sprint 6: Night Audit 5 étapes, Forecast 30/60/90j, Budget USALI, Commissions OTA & Audit Trail Anti-Fraude',
        () {
      final hotel = HotelStore.forTenant('test_hotel_night_audit_sprint6');
      final chk = hotel.runPreNightAuditCheck();
      expect(chk.guestLedgerMru, greaterThanOrEqualTo(0));

      // 1. Forecast 30 days
      final fc = hotel.computeForecast(30);
      expect(fc.dailyBreakdown.length, 30);
      expect(fc.bookedRoomNights, greaterThan(0));

      // 2. Budget USALI & OTA Commissions
      hotel.upsertMonthlyBudget(const HotelMonthlyBudget(
        monthKey: '2026-12',
        targetRoomRevMru: 2000000,
        targetFbRevMru: 500000,
      ));
      expect(hotel.budgetForMonth('2026-12').targetRoomRevMru, 2000000);
      hotel.addOtaCommission(
        channel: 'Booking.com',
        reservationCode: 'RES-0001',
        grossAmountMru: 50000,
        commissionPct: 15,
      );
      expect(hotel.otaCommissions.first.commissionMru, 7500);
      expect(hotel.otaCommissions.first.netBankMru, 42500);
      hotel.toggleOtaReconciled(hotel.otaCommissions.first.id);
      expect(hotel.otaCommissions.first.reconciled, isTrue);

      // 3. Night Audit logs immutable entry in Audit Trail
      final rec = hotel.runNightAudit(auditedBy: 'Night Auditor Pro');
      expect(rec.auditedBy, 'Night Auditor Pro');
      expect(
        hotel.auditTrail.any((e) => e.action == 'NIGHT_AUDIT'),
        isTrue,
      );
    });

    test(
        'Full-Tek Hotel Sprint 7: Booking Engine Direct URL, QR Guest Portal Settings & Inbox Workflow',
        () {
      final hotel = HotelStore.forTenant('FT-9001');
      expect(hotel.directBookingPublicUrl, contains('/book/FT-9001'));
      expect(hotel.guestPortalRoomUrl('204'), contains('/guest/FT-9001/204'));

      hotel.updateDirectBookingSettings(
        hotel.directBookingSettings.copyWith(
          wifiSsid: 'Palace-5G',
          wifiPassword: 'VIP2026',
          depositPct: 25,
        ),
      );
      expect(hotel.directBookingSettings.wifiSsid, 'Palace-5G');
      expect(hotel.directBookingSettings.depositPct, 25);

      final req = hotel.addGuestPortalRequest(
        roomNumber: '204',
        guestName: 'M. Client QR',
        category: 'HOUSEKEEPING',
        title: 'Serviettes supplémentaires',
      );
      expect(hotel.pendingGuestRequestsCount, 1);
      hotel.updateGuestRequestStatus(req.id, 'DONE', handledBy: 'Gouvernante');
      expect(hotel.pendingGuestRequestsCount, 0);
    });

    test(
        'Full-Tek Hotel Sprint 3: Housekeeping Task Sheets, DND, Minibar chambre, Maintenance OOO/OOS & Lost & Found',
        () {
      final hotel = HotelStore.forTenant('test_hotel_housekeeping_sprint3');

      // 1. Auto-assign dirty rooms to housekeepers + DND toggle
      hotel.updateHousekeeping('RM-101', 'SALE');
      hotel.updateHousekeeping('RM-102', 'SALE');
      final assigned = hotel.bulkAutoAssignHousekeeping(['Fatima', 'Mariem']);
      expect(assigned, greaterThanOrEqualTo(2));
      expect(hotel.roomById('RM-101')!.assignedHousekeeper, isNotEmpty);

      hotel.assignHousekeeper('RM-102', doNotDisturb: true);
      expect(hotel.roomById('RM-102')!.doNotDisturb, isTrue);

      // 2. Minibar posted from Housekeeping directly onto occupied room Folio
      final res = hotel.createReservation(
        guestName: 'M. Client Minibar',
        roomId: 'RM-101',
        checkInDate: hotel.businessDate,
        checkOutDate: '2026-12-22',
        nightlyRateMru: 15000,
      );
      hotel.checkIn(res.id);
      final mbErr = hotel.postRoomMinibarFromHousekeeping(
        roomId: 'RM-101',
        itemLabel: 'Eau minérale 50cl',
        amountMru: 200,
      );
      expect(mbErr, isNull);

      // 3. Maintenance OOO ticket blocks room, Resolving flips it back to SALE
      final t = hotel.createMaintenanceTicket(
        roomId: 'RM-103',
        category: 'CLIMATISATION',
        priority: 'CRITIQUE',
        description: 'Clim en panne',
        blockMode: 'OOO',
      );
      expect(hotel.roomById('RM-103')!.isOutOfOrder, isTrue);
      hotel.updateMaintenanceTicketStatus(t.id, 'RESOLVED');
      expect(hotel.roomById('RM-103')!.housekeepingStatus, 'SALE');

      // 4. Lost & Found auto-links last guest of room 101
      final lf = hotel.addLostFoundItem(
        roomNumber: '101',
        description: 'Montre bracelet cuir',
        foundBy: 'Fatima',
      );
      expect(lf.guestName, 'M. Client Minibar');
      hotel.updateLostFoundStatus(lf.id, 'RESTITUE');
      expect(hotel.lostFoundItems.first.status, 'RESTITUE');
    });

    test(
        'Full-Tek Hotel Sprint 8: Channel Manager iCal 2-Voies, Anti-Overbooking, Grille ARI Parité, Stop-Sell & OTA VCC',
        () {
      final hotel = HotelStore.forTenant('test_hotel_channel_manager_sprint8');

      // 1. Default OTA channels & URLs
      expect(hotel.otaChannels.length, greaterThanOrEqualTo(4));
      expect(hotel.icalExportUrl(roomNumber: '101'),
          contains('/public/hotel/test_hotel_channel_manager_sprint8/ical/101.ics'));
      expect(hotel.otaWebhookUrl(), contains('/ota-webhook'));

      // 2. Export RFC 5545 iCal (.ics)
      final icsExport = hotel.exportIcalForRoom();
      expect(icsExport, contains('BEGIN:VCALENDAR'));
      expect(icsExport, contains('END:VCALENDAR'));

      // 3. Import iCal (.ics) + deduplication + Anti-Overbooking reassignment
      const sampleIcs = '''BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:airbnb-ext-99001@airbnb.com
DTSTART;VALUE=DATE:20261224
DTEND;VALUE=DATE:20261226
SUMMARY:Reserved - Claire Martin
END:VEVENT
END:VCALENDAR''';
      final imp1 = hotel.importIcalContent(
        icsContent: sampleIcs,
        channelCode: 'AIRBNB',
        roomId: 'RM-101',
      );
      expect(imp1.imported, 1);
      expect(imp1.conflicts, 0);

      // Re-importing same UID must deduplicate
      final impDup = hotel.importIcalContent(
        icsContent: sampleIcs,
        channelCode: 'AIRBNB',
        roomId: 'RM-101',
      );
      expect(impDup.imported, 0);
      expect(impDup.skippedDuplicates, 1);

      // Overlapping UID on RM-101 triggers automatic Anti-Overbooking reassignment to another Standard room
      const overlapIcs = '''BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:booking-ext-99002@booking.com
DTSTART;VALUE=DATE:20261224
DTEND;VALUE=DATE:20261226
SUMMARY:Reserved - Karim Benali
END:VEVENT
END:VCALENDAR''';
      final impOverlap = hotel.importIcalContent(
        icsContent: overlapIcs,
        channelCode: 'BOOKING',
        roomId: 'RM-101',
      );
      expect(impOverlap.imported, 1);
      expect(impOverlap.reassigned, 1);

      // 4. ARI Parity Grid & Global Push
      final grid = hotel.computeAriParityGrid(roomTypeId: 'RT-STD', days: 7);
      expect(grid.length, 7);
      final firstDay = grid.first;
      final directRate = firstDay['directRateMru'] as double;
      final rates = firstDay['channelRates'] as Map<String, double>;
      expect(rates['BOOKING']!, greaterThan(directRate));
      final pushed = hotel.pushAriToChannels(days: 14);
      expect(pushed, greaterThan(0));

      // 5. Real-time OTA Reservation Pull with VCC & Stop-Sell protection
      final pullOk = hotel.pullOtaReservation(
        channelCode: 'BOOKING',
        guestName: 'Sophie Laurent',
        roomTypeId: 'RT-DLX',
        checkIn: '2026-12-27',
        checkOut: '2026-12-29',
        vccLast4: '4821',
        prepaidByVcc: true,
      );
      expect(pullOk.error, isNull);
      expect(pullOk.reservation!.notes, contains('VCC ****4821'));

      hotel.toggleChannelStopSell('BOOKING', true);
      final pullBlocked = hotel.pullOtaReservation(
        channelCode: 'BOOKING',
        guestName: 'Blocked Guest',
        roomTypeId: 'RT-DLX',
        checkIn: '2026-12-27',
        checkOut: '2026-12-29',
      );
      expect(pullBlocked.error, isNotNull);
    });

    test(
        'Full-Tek Hotel Sprint 9: Spa Cabine Clash & Room Charge, Conciergerie Commission & MICE BEO Anti-Clash',
        () {
      final hotel = HotelStore.forTenant('test_hotel_lifestyle_mice_sprint9');

      // Prepare an in-house guest for Room Charge
      final res = hotel.createReservation(
        guestName: 'Mme Mariem VIP',
        roomId: 'RM-201',
        checkInDate: hotel.businessDate,
        checkOutDate: '2026-12-25',
        nightlyRateMru: 22000,
      );
      hotel.checkIn(res.id);

      // 1. Spa appointment + cabin clash guard + 1-click Room Charge to Folio
      final spa1 = hotel.createSpaAppointment(
        date: hotel.businessDate,
        timeSlot: '15:00',
        serviceType: 'MASSAGE',
        serviceName: 'Massage Relaxant 60m',
        cabinOrZone: 'Cabine 1 · Jasmin',
        guestName: 'Mme Mariem VIP',
        roomId: 'RM-201',
        reservationId: res.id,
        amountMru: 4500,
      );
      expect(spa1.error, isNull);

      final spaClash = hotel.createSpaAppointment(
        date: hotel.businessDate,
        timeSlot: '15:00',
        serviceType: 'MASSAGE',
        serviceName: 'Autre Massage',
        cabinOrZone: 'Cabine 1 · Jasmin',
        guestName: 'Visiteur',
        amountMru: 4500,
      );
      expect(spaClash.error, isNotNull);

      final billSpaErr = hotel.billSpaToRoomFolio(spa1.appointment!.id);
      expect(billSpaErr, isNull);
      expect(hotel.spaAppointments.first.billedToFolio, isTrue);

      // 2. Concierge airport transfer + excursion hotel commission + Folio charge
      final trf = hotel.createConciergeTransfer(
        kind: 'ARRIVEE_AEROPORT',
        date: hotel.businessDate,
        time: '14:30',
        flightNumber: 'AF718',
        guestName: 'Mme Mariem VIP',
        roomNumber: '201',
        reservationId: res.id,
        pickupLocation: 'Aéroport NKC',
        dropoffLocation: 'Hôtel Palace',
        driverOrVendor: 'Mohamed VIP',
        priceMru: 3000,
        hotelCommissionPct: 20,
      );
      expect(trf.hotelCommissionMru, 600);
      expect(hotel.billTransferToRoomFolio(trf.id), isNull);

      // 3. MICE Event + Hall Double-Booking Guard
      final ev1 = hotel.createMiceEvent(
        title: 'Sommet Énergie 2026',
        clientName: 'Direction Énergie',
        hallName: 'Salle Plénière Atlas',
        eventDate: hotel.businessDate,
        slot: 'JOURNEE_COMPLETE',
        paxCount: 80,
        layoutStyle: 'THEATRE',
        cateringNotes: 'Pause café + Déjeuner',
        avTechNotes: 'Vidéoprojecteur + 3 micros HF',
        totalAmountMru: 200000,
        depositMru: 80000,
      );
      expect(ev1.error, isNull);
      expect(ev1.event!.balanceDueMru, 120000);

      final evClash = hotel.createMiceEvent(
        title: 'Réunion Concurrente',
        clientName: 'Client B',
        hallName: 'Salle Plénière Atlas',
        eventDate: hotel.businessDate,
        slot: 'MATIN',
        paxCount: 20,
        layoutStyle: 'EN_U',
        totalAmountMru: 50000,
      );
      expect(evClash.error, isNotNull);
    });

    test(
        'Full-Tek Hotel Sprint 10: Concierge WhatsApp FR/AR/EN, Smart Pricing Yield, Anti-Fraude, Multi-Hôtels & Serrures RFID',
        () {
      final hotel = HotelStore.forTenant('test_hotel_intelligence_sprint10');

      // 1. WhatsApp Concierge 24/7 (FR/AR/EN) + auto Housekeeping ticket
      final availReply = hotel.simulateConciergeReply(
        'Avez-vous une chambre disponible et quel est le prix ?',
        lang: 'FR',
      );
      expect(availReply.reply, contains('MRU'));
      expect(availReply.ticketCreated, isFalse);

      final hkReply = hotel.simulateConciergeReply(
        'Bonjour, besoin de serviettes propres svp',
        lang: 'FR',
        roomNumber: '101',
      );
      expect(hkReply.ticketCreated, isTrue);
      expect(hotel.guestPortalRequests.first.category, 'HOUSEKEEPING');

      final arReply = hotel.simulateConciergeReply('أحتاج مناشف', lang: 'AR');
      expect(arReply.reply, contains('التدبير المنزلي'));

      // 2. Smart Pricing Yield recommendations + 1-click apply
      final recs = hotel.generateSmartPricingRecommendations(days: 7);
      expect(recs, isNotEmpty);
      final beforeSeasons = hotel.seasonRules.length;
      expect(hotel.applySmartPricingRecommendation(recs.first.id), isTrue);
      expect(hotel.seasonRules.length, beforeSeasons + 1);

      // 3. Anti-Fraud Audit Scan detects high credit note & resolves it
      final res = hotel.createReservation(
        guestName: 'Client Audit Fraude',
        roomId: 'RM-102',
        checkInDate: hotel.businessDate,
        checkOutDate: '2026-12-26',
        nightlyRateMru: 15000,
      );
      hotel.checkIn(res.id);
      hotel.postCreditNote(
        res.id,
        folioCode: 'A',
        amountMru: 12000,
        reason: 'Test avoir élevé',
      );
      final alerts = hotel.runAntiFraudScan();
      expect(alerts.any((a) => a.category == 'HIGH_CREDIT_NOTE'), isTrue);
      hotel.resolveFraudAlert(alerts.first.id);
      expect(hotel.fraudAlerts.first.resolved, isTrue);

      // 4. Multi-Property Group consolidation
      hotel.upsertGroupProperty(const HotelGroupProperty(
        id: 'PROP-NDB',
        code: 'HTL-NDB',
        name: 'Hôtel Atlantic Nouadhibou',
        city: 'Nouadhibou',
        totalRooms: 20,
        occupiedRooms: 15,
        adrMru: 20000,
        todayRevenueMru: 300000,
        monthlyRevenueMru: 6000000,
      ));
      final grp = hotel.consolidatedGroupKpis('Hôtel Palace Nouakchott');
      expect(grp.propertiesCount, 2);
      expect(grp.totalRooms, greaterThanOrEqualTo(20));

      // 5. RFID / Mobile Key encoding & automatic deactivation on Check-Out
      final keyRes = hotel.encodeRfidKeyCard(
        reservationId: res.id,
        provider: 'TTLOCK',
        generateMobilePin: true,
      );
      expect(keyRes.error, isNull);
      expect(keyRes.card!.status, 'ACTIVE');
      expect(keyRes.card!.mobileKeyPin.length, 6);

      hotel.checkOut(res.id);
      expect(hotel.rfidKeyCards.first.status, 'EXPIRED');
    });

    test(
        'Remise Privilège automatique sur Compte Post-Payé & Pré-Payé (le compte est débité du NET après remise)',
        () {
      final store = PosStore();
      store.loginWithPin('7410');

      // 1. Client POST-PAYÉ avec Carte Privilège -10%
      final postCust = store.addQuickKarniCustomer(
        name: 'Client VIP Postpaid',
        phone: '46001122',
        cardCode: 'VIP-POST-10',
        accountType: 'POSTPAID',
        creditLimitMru: 50000,
      );
      store.savePrivilegeCard(
        name: 'Client VIP Postpaid',
        phone: '46001122',
        cardCode: 'VIP-POST-10',
        discountPercent: 10.0,
      );

      store.startCounterOrder();
      final item = store.menuItems.first;
      store.addItemToActiveOrder(item);
      store.addItemToActiveOrder(item);
      final grossBefore = store.activeOrder!.netTotal;
      final expectedPostNet = grossBefore * 0.90;

      // Even if caller passes grossBefore, completeCheckout safety net applies -10% & adjusts debit!
      final closedPost = store.completeCheckout([
        PaymentEntry(
          method: PaymentMethod.karni,
          amountMru: grossBefore,
          karniCustomerId: postCust.id,
        ),
      ]);
      expect(closedPost, isNotNull);
      expect(closedPost!.discountPercent, 10.0);
      expect(closedPost.netTotal, closeTo(expectedPostNet, 0.01));
      final updatedPost =
          store.karniCustomers.firstWhere((c) => c.id == postCust.id);
      expect(updatedPost.balanceDueMru, closeTo(expectedPostNet, 0.01));

      // 2. Client PRÉ-PAYÉ (dépôt 5000 MRU) avec Carte Privilège -15%
      final preCust = store.addQuickKarniCustomer(
        name: 'Client VIP Prepaid',
        phone: '46003344',
        cardCode: 'VIP-PRE-15',
        accountType: 'PREPAID',
        prepaidBalanceMru: 5000,
        creditLimitMru: 0,
      );
      store.savePrivilegeCard(
        name: 'Client VIP Prepaid',
        phone: '46003344',
        cardCode: 'VIP-PRE-15',
        discountPercent: 15.0,
      );

      store.startCounterOrder();
      store.addItemToActiveOrder(item);
      store.addItemToActiveOrder(item);
      final preGross = store.activeOrder!.netTotal;
      final expectedPreNet = preGross * 0.85;

      store.autoApplyPrivilegeForCustomer(preCust);
      expect(store.activeOrder!.netTotal, closeTo(expectedPreNet, 0.01));
      final closedPre = store.completeCheckout([
        PaymentEntry(
          method: PaymentMethod.karni,
          amountMru: store.activeOrder!.netTotal,
          karniCustomerId: preCust.id,
        ),
      ]);
      expect(closedPre, isNotNull);
      final updatedPre =
          store.karniCustomers.firstWhere((c) => c.id == preCust.id);
      expect(
        updatedPre.prepaidBalanceMru,
        closeTo(5000 - expectedPreNet, 0.01),
      );
    });

    test(
        'Remise Privilège (VIP) appliquée automatiquement sur Compte Employé (421 ↔ 411) : Retenue mois & Échelonnement',
        () {
      final store = PosStore();
      store.loginWithPin('7410');

      // 1. Employé avec Carte Privilège -20% (match téléphone / nom) — Retenue mois en cours
      final emp = store.upsertPayrollEmployee(
        name: 'Sidi Employé VIP',
        roleLabel: 'Serveur',
        phone: '46119988',
        baseSalaryMru: 15000,
      );
      store.savePrivilegeCard(
        name: 'Sidi Employé VIP',
        phone: '46119988',
        cardCode: 'VIP-EMP-20',
        discountPercent: 20.0,
      );

      final item = store.menuItems.first;
      store.startCounterOrder();
      store.addItemToActiveOrder(item);
      store.addItemToActiveOrder(item);
      final grossMru = store.activeOrder!.netTotal;
      final expectedNetMru = grossMru * 0.80;

      final res1 = store.checkoutOrderOnEmployeeAccount(
        employeeId: emp.id,
        installmentMode: false,
      );
      expect(res1.error, isNull);
      expect(res1.order, isNotNull);
      expect(res1.payrollTx, isNotNull);
      expect(res1.order!.discountPercent, 20.0);
      expect(res1.order!.netTotal, closeTo(expectedNetMru, 0.01));
      expect(res1.payrollTx!.amountMru, closeTo(expectedNetMru, 0.01));

      final updatedEmp1 =
          store.payrollEmployees.firstWhere((e) => e.id == emp.id);
      expect(updatedEmp1.currentMonthAdvancesMru, closeTo(expectedNetMru, 0.01));

      // 2. Même employé en Échelonnement 2 mois — la dette prêt doit être basée sur le NET après -20%
      store.startCounterOrder();
      store.addItemToActiveOrder(item);
      store.addItemToActiveOrder(item);
      final res2 = store.checkoutOrderOnEmployeeAccount(
        employeeId: emp.id,
        installmentMode: true,
        installmentMonths: 2,
      );
      expect(res2.error, isNull);
      expect(res2.order, isNotNull);
      expect(res2.order!.discountPercent, 20.0);
      expect(res2.order!.netTotal, closeTo(expectedNetMru, 0.01));
      final updatedEmp2 =
          store.payrollEmployees.firstWhere((e) => e.id == emp.id);
      expect(updatedEmp2.totalOutstandingLoansMru, closeTo(expectedNetMru, 0.01));

      // 3. Employé avec remise configurée DIRECTEMENT sur sa fiche (privilegeDiscountPercent = 15%, sans carte séparée)
      final empDirect = store.upsertPayrollEmployee(
        name: 'TAHA Direct Staff',
        roleLabel: 'Gérant',
        baseSalaryMru: 17500,
        privilegeDiscountPercent: 15.0,
      );
      store.startCounterOrder();
      store.addItemToActiveOrder(item);
      final grossDirect = store.activeOrder!.netTotal;
      final expectedDirectNet = grossDirect * 0.85;
      final res3 = store.checkoutOrderOnEmployeeAccount(
        employeeId: empDirect.id,
        installmentMode: false,
      );
      expect(res3.error, isNull);
      expect(res3.order!.discountPercent, 15.0);
      expect(res3.order!.netTotal, closeTo(expectedDirectNet, 0.01));
      expect(res3.payrollTx!.amountMru, closeTo(expectedDirectNet, 0.01));
      final updatedDirect =
          store.payrollEmployees.firstWhere((e) => e.id == empDirect.id);
      expect(
          updatedDirect.currentMonthAdvancesMru, closeTo(expectedDirectNet, 0.01));
    });

    test(
        'Full-Tek Market Étapes 1 & 2: Taxonomie 3 niveaux (Rayon/Famille/Sous-Famille), Marques, Fiche Article MDM, Multi-UoM EAN-13, PLU Balances & Marges',
        () {
      final store = PosStore();
      final mkt = store.market;

      // 1. Arborescence 3 niveaux + création Rayon -> Famille -> Sous-Famille
      expect(mkt.rayons.length, greaterThanOrEqualTo(7));
      final ray = mkt.upsertTaxonomyNode(
        nameFr: 'Surgelés & Glaces',
        nameAr: 'المجمدات',
        level: 1,
        defaultVatPercent: 16.0,
        targetMarginPercent: 25.0,
      );
      final fam = mkt.upsertTaxonomyNode(
        nameFr: 'Glaces Familiales',
        level: 2,
        parentId: ray.id,
        defaultVatPercent: 16.0,
        targetMarginPercent: 28.0,
      );
      final sf = mkt.upsertTaxonomyNode(
        nameFr: 'Bacs 1L',
        level: 3,
        parentId: fam.id,
        defaultVatPercent: 16.0,
        targetMarginPercent: 30.0,
      );
      expect(mkt.famillesOf(ray.id).any((f) => f.id == fam.id), isTrue);
      expect(mkt.sousFamillesOf(fam.id).any((x) => x.id == sf.id), isTrue);

      // 2. Marques + EAN-13 interne valide (13 chiffres)
      final brand = mkt.upsertBrand(name: 'Oasis RIM', origin: 'Mauritanie');
      expect(mkt.brandById(brand.id)?.name, 'Oasis RIM');

      // 3. Multi-UoM Barcode Resolution (Unité, Alias, Pack de 6, Carton de 24)
      final unitHit = mkt.findByBarcode('6130001000012');
      expect(unitHit, isNotNull);
      expect(unitHit!.article.sku, 'ART-00001');
      expect(unitHit.packaging, isNull);

      final packHit = mkt.findByBarcode('6130001000067');
      expect(packHit, isNotNull);
      expect(packHit!.packaging?.label, 'Pack de 6');
      expect(packHit.packaging?.conversionFactor, 6.0);
      expect(packHit.packaging?.sellingPriceMru, 140.0);

      // 4. Tarifs Détail / Demi-Gros / Gros
      final eau = unitHit.article;
      expect(eau.unitPriceForQty(1), 25.0);
      expect(eau.unitPriceForQty(6), 23.0);
      expect(eau.unitPriceForQty(24), 22.0);

      // 5. Balance PLU Lookup (Pommes Rouges PLU 0105)
      final weighed = mkt.findByPlu('0105');
      expect(weighed, isNotNull);
      expect(weighed!.isWeighed, isTrue);
      expect(weighed.baseUnit, 'kg');
    });

    test(
        'Full-Tek Market Caisse Express: Multiplicateur 5*EAN, Pack de 6 (déduction stock base), Balance EAN-13 (20..29 poids kg)',
        () {
      final store = PosStore();
      final mkt = store.market;

      // 1. Multiplicateur 5*EAN-13
      final multScan = mkt.decodeAndResolveScan('5*6130001000012');
      expect(multScan, isNotNull);
      expect(multScan!.article.sku, 'ART-00001');
      expect(multScan.qty, 5.0);
      expect(multScan.fromScaleBarcode, isFalse);

      // 2. Pack de 6 EAN-13 + déduction stock en unités de base (6 pcs)
      final initialStock = multScan.article.currentStockBaseUnit;
      final packScan = mkt.decodeAndResolveScan('6130001000067');
      expect(packScan, isNotNull);
      expect(packScan!.packaging?.label, 'Pack de 6');
      expect(packScan.overrideUnitPriceMru, 140.0);
      mkt.deductStockForLines([
        (
          articleId: packScan.article.id,
          baseUnitsQty: packScan.qty * (packScan.packaging?.conversionFactor ?? 1),
        ),
      ]);
      final updatedEau =
          mkt.articles.firstWhere((a) => a.id == packScan.article.id);
      expect(updatedEau.currentStockBaseUnit, closeTo(initialStock - 6.0, 0.01));

      // 3. Balance Dibal / Rongta / Aclas EAN-13 poids intégré (20 00105 01250 8 -> 1.250 kg Pommes)
      final scaleScan = mkt.decodeAndResolveScan('2000105012508');
      expect(scaleScan, isNotNull);
      expect(scaleScan!.fromScaleBarcode, isTrue);
      expect(scaleScan.article.pluCode, '0105');
      expect(scaleScan.qty, closeTo(1.250, 0.001));
    });

    test(
        'Full-Tek Market M1 + M2: Bon de Réception (BR), PMP Auto, Lots FEFO (DLC), Carte de Stock & Top Ventes/Marges',
        () {
      final store = PosStore();
      final mkt = store.market;

      // Pick perishable article mkt-002 (Lait Top Lait 1L)
      final artBefore = mkt.articles.firstWhere((a) => a.id == 'mkt-002');
      final stockBefore = artBefore.currentStockBaseUnit;
      final oldPmp = artBefore.effectiveCostMru;

      // 1. M1: Record Goods Receipt of 2 Cartons de 12 (+24 base units) at 480 MRU/Carton (= 40 MRU/unit)
      final earlierDlc = DateTime.now().add(const Duration(days: 3));
      final br = mkt.recordGoodsReceipt(
        supplierName: 'MauriLait Grossiste',
        invoiceRef: 'FAC-401-99',
        paymentMode: 'CREDIT_401',
        lines: [
          MarketGoodsReceiptLine(
            articleId: artBefore.id,
            articleName: artBefore.nameFr,
            uomLabel: 'Carton 12',
            conversionFactor: 12.0,
            qtyUom: 2.0,
            unitCostUomHtMru: 480.0,
            lotNumber: 'LOT-URGENT-FEFO',
            expiryDate: earlierDlc,
          ),
        ],
        staffName: 'Gérant Test',
      );
      expect(br.id, startsWith('BR-'));
      expect(br.totalHtMru, closeTo(960.0, 0.01));

      final artAfterBr = mkt.articles.firstWhere((a) => a.id == 'mkt-002');
      final expectedStock = stockBefore + 24.0;
      final expectedPmp =
          ((stockBefore * oldPmp) + (24.0 * 40.0)) / expectedStock;
      expect(artAfterBr.currentStockBaseUnit, closeTo(expectedStock, 0.01));
      expect(artAfterBr.pmpCostMru, closeTo(expectedPmp, 0.05));

      // Verify Stock Card RECEPTION movement created
      final mvsAfterBr = mkt.movementsForArticle(artBefore.id);
      expect(mvsAfterBr.first.type, 'RECEPTION');
      expect(mvsAfterBr.first.qtyDeltaBase, closeTo(24.0, 0.01));
      expect(mvsAfterBr.first.refDoc, br.id);

      // 2. M1 FEFO + M2 Analytics: Sell 5 units -> must deduct from earliest-expiring lot first
      final lotsBeforeSale = mkt.lotsForArticle(artBefore.id);
      final earliestLotId = lotsBeforeSale.first.id;
      final earliestLotRemBefore = lotsBeforeSale.first.remainingQtyBase;

      mkt.deductStockForSaleLines(
        ticketNumber: 'MKT-9001',
        paymentMethod: 'Espèces',
        staffName: 'Caissier 1',
        lines: [
          (
            articleId: artBefore.id,
            qtySold: 5.0,
            baseUnitsQty: 5.0,
            unitPriceTtcMru: artAfterBr.retailPriceMru,
            lineTotalTtcMru: artAfterBr.retailPriceMru * 5.0,
          ),
        ],
      );

      final updatedEarliestLot =
          mkt.lots.firstWhere((l) => l.id == earliestLotId);
      expect(
        updatedEarliestLot.remainingQtyBase,
        closeTo(earliestLotRemBefore - 5.0, 0.01),
      );

      // Verify Stock Card SALE movement + Top Ventes + CA par Rayon
      final mvsAfterSale = mkt.movementsForArticle(artBefore.id);
      expect(mvsAfterSale.first.type, 'SALE');
      expect(mvsAfterSale.first.qtyDeltaBase, closeTo(-5.0, 0.01));
      expect(mvsAfterSale.first.refDoc, 'MKT-9001');

      final top = mkt.topSellingArticles();
      expect(top, isNotEmpty);
      expect(top.first.articleId, artBefore.id);
      expect(top.first.qtyBase, closeTo(5.0, 0.01));
      expect(mkt.totalSalesRevenueMru, closeTo(artAfterBr.retailPriceMru * 5.0, 0.01));
      expect(mkt.salesByRayon(), isNotEmpty);
    });

    test(
        'Full-Tek Market M3: EAN-13 SVG vectoriel, Étiquettes Gondoles A4/Thermique/Promo & Export PLU Balances (Dibal/Rongta/Aclas)',
        () {
      final store = PosStore();
      final mkt = store.market;
      final eau = mkt.articles.firstWhere((a) => a.sku == 'ART-00001');

      // 1. EAN-13 Check digit & 95-module bit pattern + SVG
      final ean = MarketLabelScaleService.normalizeToEan13('613000100001');
      expect(ean.length, 13);
      expect(MarketLabelScaleService.encodeEan13Bits(ean).length, 95);
      final svg = MarketLabelScaleService.buildEan13Svg(ean);
      expect(svg, contains('<svg'));
      expect(svg, contains('<rect'));

      // 2. Shelf Labels HTML (A4 Gondola, Thermal 58x40, A4 Promo)
      final htmlA4 = MarketLabelScaleService.buildShelfLabelsHtml(
        items: [(article: eau, copies: 2, promoPriceMru: null)],
        format: 'A4_GONDOLA',
        storeName: 'Supermarché Nouakchott',
      );
      expect(htmlA4, contains('Supermarché Nouakchott'));
      expect(htmlA4, contains('<svg'));

      final htmlThermal = MarketLabelScaleService.buildShelfLabelsHtml(
        items: [(article: eau, copies: 1, promoPriceMru: null)],
        format: 'THERMAL_58X40',
        storeName: 'Supermarché Nouakchott',
      );
      expect(htmlThermal, contains('58mm 40mm'));

      final htmlPromo = MarketLabelScaleService.buildShelfLabelsHtml(
        items: [(article: eau, copies: 1, promoPriceMru: 20.0)],
        format: 'A4_PROMO',
        storeName: 'Supermarché Nouakchott',
      );
      expect(htmlPromo, contains('old-price'));
      expect(htmlPromo, contains('-20%'));

      // 3. Scale PLU Exports (Dibal / Rongta / Aclas)
      final dibal = MarketLabelScaleService.exportScalePluCsv(
        articles: mkt.articles,
        scaleBrand: 'DIBAL',
        barcodePrefix: 22,
      );
      expect(dibal, contains('PLU;EAN_PREFIX;NAME;PRICE_MRU'));
      expect(dibal, contains('00105;22;'));

      final rongta = MarketLabelScaleService.exportScalePluCsv(
        articles: mkt.articles,
        scaleBrand: 'RONGTA',
        barcodePrefix: 22,
      );
      expect(rongta, contains('Hotkey,Name,LFCode,Code,BarcodeType'));
      expect(rongta, contains('00105,00105,22,'));

      final aclas = MarketLabelScaleService.exportScalePluCsv(
        articles: mkt.articles,
        scaleBrand: 'ACLAS',
        barcodePrefix: 22,
      );
      expect(aclas, contains('PLU,ItemCode,Name,UnitPrice,Unit,Flag'));
      expect(aclas, contains('00105,'));

      // 4. Round-trip generated scale barcode -> decoded by MarketStore POS scanner
      final sampleBc = MarketLabelScaleService.generateSampleScaleBarcode(
        pluCode: '0105',
        weightKg: 1.750,
        prefix: 22,
      );
      expect(sampleBc.length, 13);
      final decoded = mkt.decodeAndResolveScan(sampleBc);
      expect(decoded, isNotNull);
      expect(decoded!.fromScaleBarcode, isTrue);
      expect(decoded.article.pluCode, '0105');
      expect(decoded.qty, closeTo(1.750, 0.001));
    });

    test(
        'Full-Tek Market M4: Promotions Auto (2+1, -X% Rayon, Prix Choc) & Inventaire au Scan / Démarque (Casse/Périmé)',
        () {
      final store = PosStore();
      final mkt = store.market;
      final eau = mkt.articles.firstWhere((a) => a.id == 'mkt-001'); // 25 MRU

      // 1. Seeded 2+1 promo on Eau Tijirit: qty=3 -> 1 unit free (25 MRU), qty=6 -> 2 units free (50 MRU)
      final hit3 = mkt.bestPromoForLine(
        article: eau,
        qty: 3,
        unitPriceMru: eau.retailPriceMru,
      );
      expect(hit3, isNotNull);
      expect(hit3!.discountMru, closeTo(25.0, 0.01));

      final hit6 = mkt.bestPromoForLine(
        article: eau,
        qty: 6,
        unitPriceMru: eau.retailPriceMru,
      );
      expect(hit6, isNotNull);
      expect(hit6!.discountMru, closeTo(50.0, 0.01));

      // 2. Rayon-level -20% promo beats 2+1 on qty=2 (where 2+1 gives 0)
      mkt.upsertPromotion(
        MarketPromotion(
          id: 'promo-rayon-boissons',
          name: 'Promo -20% Boissons',
          type: 'PERCENT_OFF',
          targetScope: 'RAYON',
          targetId: eau.rayonId ?? '',
          discountPercent: 20.0,
          active: true,
        ),
      );
      final hit2 = mkt.bestPromoForLine(
        article: eau,
        qty: 2,
        unitPriceMru: eau.retailPriceMru,
      );
      expect(hit2, isNotNull);
      expect(hit2!.promo.id, 'promo-rayon-boissons');
      expect(hit2.discountMru, closeTo(10.0, 0.01)); // 2 * 25 * 20% = 10 MRU

      // 3. Cycle Count Inventory / Shrinkage (CASSE -4 units)
      final stockBefore = eau.currentStockBaseUnit;
      final inv = mkt.recordInventorySession(
        note: 'Contrôle Rayon Boissons',
        staffName: 'Gérant Test',
        lines: [
          MarketInventoryCountLine(
            articleId: eau.id,
            sku: eau.sku,
            articleName: eau.nameFr,
            expectedQtyBase: stockBefore,
            countedQtyBase: stockBefore - 4.0,
            unitCostMru: eau.effectiveCostMru,
            reason: 'CASSE',
          ),
        ],
      );
      expect(inv.id, startsWith('INV-'));
      expect(inv.totalShrinkageMru, closeTo(4.0 * eau.effectiveCostMru, 0.01));

      final updatedEau = mkt.articles.firstWhere((a) => a.id == eau.id);
      expect(updatedEau.currentStockBaseUnit, closeTo(stockBefore - 4.0, 0.01));

      final mv = mkt.movementsForArticle(eau.id).first;
      expect(mv.type, 'LOSS');
      expect(mv.qtyDeltaBase, closeTo(-4.0, 0.01));
      expect(mv.refDoc, inv.id);
    });

    test(
        'Full-Tek Market M5: Export/Import Catalogue CSV (Upsert sans doublon) & Réapprovisionnement Auto Min/Max + BC A4',
        () {
      final store = PosStore();
      final mkt = store.market;
      final countBefore = mkt.articles.length;

      // 1. Export full catalog CSV (UTF-8 BOM + header + articles)
      final exported = MarketCsvReplenishService.exportCatalogCsv(mkt);
      expect(exported.startsWith('\uFEFF'), isTrue);
      expect(exported, contains('ART-00001'));

      // 2. Import CSV: 1 update existing (ART-00001 price 25 -> 28) + 1 new article (ART-00999)
      const csvInput =
          'SKU;NOM_FR;EAN13;PRIX_ACHAT_HT;PRIX_DETAIL_TTC;STOCK_ACTUEL;STOCK_MIN;STOCK_MAX;RAYON;MARQUE\n'
          'ART-00001;Eau Minérale Tijirit 1.5L;6130001000012;16;28;0;10;60;Boissons & Eaux;Tijirit\n'
          'ART-00999;Café Moulu Nouakchott 250g;6130009999991;80;110;2;5;30;Épicerie Sucrée & Thé;Nouakchott Roasters\n';
      final res = MarketCsvReplenishService.importCatalogCsv(mkt, csvInput);
      expect(res.updated, 1);
      expect(res.created, 1);
      expect(res.skipped, 0);
      expect(mkt.articles.length, countBefore + 1);

      final updatedEau = mkt.articles.firstWhere((a) => a.sku == 'ART-00001');
      expect(updatedEau.retailPriceMru, closeTo(28.0, 0.01));
      expect(updatedEau.currentStockBaseUnit, closeTo(0.0, 0.01));

      // 3. Auto-Replenishment Min/Max flags ART-00001 as RUPTURE (suggested 60) & ART-00999 as CRITIQUE (suggested 28)
      final suggestions =
          MarketCsvReplenishService.computeReplenishmentSuggestions(mkt);
      final eauSug =
          suggestions.firstWhere((s) => s.article.sku == 'ART-00001');
      expect(eauSug.urgency, 'RUPTURE');
      expect(eauSug.suggestedQtyBase, closeTo(60.0, 0.01));

      final cafeSug =
          suggestions.firstWhere((s) => s.article.sku == 'ART-00999');
      expect(cafeSug.urgency, 'CRITIQUE');
      expect(cafeSug.suggestedQtyBase, closeTo(28.0, 0.01));

      // 4. Printable A4 Purchase Order HTML
      final poHtml = MarketCsvReplenishService.buildPurchaseOrderHtml(
        poNumber: 'BC-1001',
        storeName: 'Supermarché Nouakchott',
        supplierName: 'MauriGrossiste',
        lines: [
          (article: eauSug.article, qtyBase: eauSug.suggestedQtyBase),
          (article: cafeSug.article, qtyBase: cafeSug.suggestedQtyBase),
        ],
      );
      expect(poHtml, contains('BON DE COMMANDE FOURNISSEUR'));
      expect(poHtml, contains('BC-1001'));
      expect(poHtml, contains('ART-00999'));
    });

    test(
        'Full-Tek Market: Bascule Auto Désignation (Détail -> Pack -> Carton) sur Ticket & Date Expiration DLC à la création Article',
        () {
      final store = PosStore();
      final mkt = store.market;

      // 1. Create article with custom Pack/Carton labels & direct DLC date
      final dlc = DateTime.now().add(const Duration(days: 12));
      final art = mkt.upsertArticle(
        MarketArticle(
          id: 'mkt-test-carton-dlc',
          sku: 'ART-00777',
          nameFr: 'Bouteille Eau Minérale Tijirit 1.5L',
          retailPriceMru: 25.0,
          semiWholesalePriceMru: 23.0,
          semiWholesaleMinQty: 6.0,
          semiWholesaleLabel: 'Pack Eau Minérale Tijirit 1.5L',
          wholesalePriceMru: 21.0,
          wholesaleMinQty: 12.0,
          wholesaleLabel: 'Carton Eau Minérale Tijirit 1.5L',
          currentStockBaseUnit: 48.0,
          isPerishable: true,
          expiryAlertDays: 15,
          defaultExpiryDate: dlc,
        ),
        initialLotNumber: 'LOT-TIJ-777',
      );

      // Verify automatic price AND designation switch at qty 1, 6, 12
      expect(art.unitPriceForQty(1), 25.0);
      expect(art.displayLabelForQty(1), 'Bouteille Eau Minérale Tijirit 1.5L');

      expect(art.unitPriceForQty(6), 23.0);
      expect(art.displayLabelForQty(6), 'Pack Eau Minérale Tijirit 1.5L');

      expect(art.unitPriceForQty(12), 21.0);
      expect(art.displayLabelForQty(12), 'Carton Eau Minérale Tijirit 1.5L');

      // Verify Ticket prints "1x Carton ... 252 MRU" while stock deducts 12 base units!
      final b12 = art.displayBreakdownForQty(12, forTicket: true);
      expect(b12.qtyLabel, '1x');
      expect(b12.designation, 'Carton Eau Minérale Tijirit 1.5L');
      expect(b12.displayedUnitPriceMru, closeTo(252.0, 0.01));
      expect(b12.baseUnitsToDeduct, closeTo(12.0, 0.01));

      final b24 = art.displayBreakdownForQty(24, forTicket: true);
      expect(b24.qtyLabel, '2x');
      expect(b24.displayedUnitPriceMru, closeTo(252.0, 0.01));
      expect(b24.baseUnitsToDeduct, closeTo(24.0, 0.01));

      // 2. Verify FEFO lot automatically created from Article Creation DLC
      final lots = mkt.lotsForArticle(art.id);
      expect(lots, isNotEmpty);
      expect(lots.first.lotNumber, 'LOT-TIJ-777');
      expect(lots.first.remainingQtyBase, closeTo(48.0, 0.01));
      expect(lots.first.isExpiringSoon(15), isTrue);

      // 3. Verify Tab-2 Multi-UoM Packaging auto-switch when scanning unit barcode & setting qty=12
      final laitRose = mkt.upsertArticle(
        MarketArticle(
          id: 'mkt-lait-rose-test',
          sku: 'ART-99002',
          nameFr: 'LAIT ROSE 0.5L',
          retailPriceMru: 35.0,
          packagings: const [
            MarketPackagingUnit(
              id: 'pk-carton-rose',
              label: 'CARTON ROSE 12X0.5L',
              conversionFactor: 12,
              sellingPriceMru: 330.0,
            ),
          ],
        ),
      );
      expect(laitRose.unitPriceForQty(1), closeTo(35.0, 0.01));
      expect(laitRose.unitPriceForQty(12) * 12, closeTo(330.0, 0.01));
      final brk12 = laitRose.displayBreakdownForQty(12, forTicket: true);
      expect(brk12.qtyLabel, '1x');
      expect(brk12.designation, 'CARTON ROSE 12X0.5L');
      expect(brk12.displayedUnitPriceMru, closeTo(330.0, 0.01));
      expect(brk12.baseUnitsToDeduct, closeTo(12.0, 0.01));
    });

    test(
        'Full-Tek Market: Import Clients (411 + Soldes), Import Fournisseurs (401) & Borne Self-Scan (BRN-XXXX -> Caisse)',
        () {
      final store = PosStore();
      final mkt = store.market;

      // 1. Import Clients CSV with initial balance & prepaid credit
      final cRes = MarketCsvReplenishService.importClientsCsv(
        store,
        MarketCsvReplenishService.buildClientsTemplateCsv(),
      );
      expect(cRes.created, 2);
      final mohamed = store.karniCustomers
          .firstWhere((c) => c.name == 'Mohamed Ould Ahmed');
      expect(mohamed.balanceDueMru, closeTo(12500.0, 0.01));
      final mariem =
          store.karniCustomers.firstWhere((c) => c.name == 'Mariem Mint Sidi');
      expect(mariem.accountType, 'PREPAID');
      expect(mariem.prepaidBalanceMru, closeTo(25000.0, 0.01));

      // 2. Import Suppliers CSV (401)
      final sRes = MarketCsvReplenishService.importSuppliersCsv(
        store,
        MarketCsvReplenishService.buildSuppliersTemplateCsv(),
      );
      expect(sRes.created, 2);
      expect(
        store.restoSuppliers.any((s) => s.name == 'MauriGrossiste Import'),
        isTrue,
      );

      // 3. Self-Checkout Borne Ticket BRN-1001 creation & 1-scan recall at Caisse
      final eau = mkt.articles.firstWhere((a) => a.sku == 'ART-00001');
      final brn = mkt.createKioskTicket([
        MarketKioskTicketLine(
          articleId: eau.id,
          articleName: eau.nameFr,
          qty: 4,
          unitPriceMru: eau.retailPriceMru,
        ),
      ]);
      expect(brn.id, startsWith('BRN-'));
      expect(brn.totalMru, closeTo(eau.retailPriceMru * 4, 0.01));
      expect(mkt.kioskTickets.length, 1);

      final recalled = mkt.consumeKioskTicketByCode(brn.id);
      expect(recalled, isNotNull);
      expect(recalled!.lines.first.qty, 4);
      expect(mkt.kioskTickets, isEmpty);
    });

    test(
        'Full-Tek Market: Annulations (ligne/ticket), Remboursement Ticket Vendu avec retour stock & Journal Anti-Fraude',
        () {
      final store = PosStore();
      final mkt = store.market;
      final eau = mkt.articles.firstWhere((a) => a.sku == 'ART-00001');
      final stockBefore = eau.currentStockBaseUnit;

      // 1. Log a line void in Anti-Fraud Audit Log
      mkt.recordVoidLog(
        type: 'LINE_VOID',
        refDoc: 'MKT-2001',
        description: '1x ${eau.nameFr}',
        amountMru: eau.retailPriceMru,
        reason: 'Erreur scan caissier',
        staffName: 'Caissier 1',
      );
      expect(mkt.voidLogs.length, 1);
      expect(mkt.voidLogs.first.type, 'LINE_VOID');

      // 2. Perform a sale of 3 units & verify stock deduction
      mkt.deductStockForSaleLines(
        ticketNumber: 'MKT-2002',
        paymentMethod: 'Espèces',
        staffName: 'Caissier 1',
        lines: [
          (
            articleId: eau.id,
            qtySold: 3,
            baseUnitsQty: 3,
            unitPriceTtcMru: eau.retailPriceMru,
            lineTotalTtcMru: eau.retailPriceMru * 3,
          ),
        ],
      );
      expect(
        mkt.articles.firstWhere((a) => a.id == eau.id).currentStockBaseUnit,
        closeTo(stockBefore - 3, 0.01),
      );
      expect(
        mkt.recentSoldTickets.any((t) => t.ticketNumber == 'MKT-2002'),
        isTrue,
      );

      // 3. Refund the sold ticket & verify stock restoration + RETURN movement + SALE_REFUND log
      final refunded = mkt.refundSoldTicket(
        ticketNumber: 'MKT-2002',
        reason: 'Retour client (produit non souhaité)',
        staffName: 'Gérant',
      );
      expect(refunded, isNotNull);
      expect(refunded!.refundedMru, closeTo(eau.retailPriceMru * 3, 0.01));
      expect(refunded.restoredLines, 1);
      expect(
        mkt.articles.firstWhere((a) => a.id == eau.id).currentStockBaseUnit,
        closeTo(stockBefore, 0.01),
      );
      expect(
        mkt.movementsForArticle(eau.id).any((m) => m.type == 'RETURN'),
        isTrue,
      );
      expect(mkt.voidLogs.first.type, 'SALE_REFUND');
      expect(
        mkt.recentSoldTickets.any((t) => t.ticketNumber == 'MKT-2002'),
        isFalse,
      );

      // 4. Single-article return by scan restores stock & logs RETURN + SALE_REFUND
      final artRet = mkt.returnSingleArticleByScan(
        articleId: eau.id,
        qtyBase: 2,
        reason: 'Retour article client au scan',
        staffName: 'Caissier 1',
      );
      expect(artRet, isNotNull);
      expect(artRet!.newStockBase, closeTo(stockBefore + 2, 0.01));
      expect(mkt.voidLogs.first.description, contains('Annulation article'));

      // 5. Mode Tactile vs Mode Clavier PC toggle
      expect(mkt.isKeyboardMode, isFalse);
      mkt.setPosInputMode('KEYBOARD');
      expect(mkt.isKeyboardMode, isTrue);
      mkt.setPosInputMode('TOUCH');
      expect(mkt.isKeyboardMode, isFalse);
    });
  });
}
