import 'package:flutter_test/flutter_test.dart';
import 'package:fulltek_pos/models/market_models.dart';
import 'package:fulltek_pos/state/market_store.dart';

void main() {
  group('Suite de non-régression critique MarketStore (4 scénarios)', () {
    test('Scénario 1 : Intégrité 15 000 articles + familles + SKU uniques', () {
      final store = MarketStore();
      store.articles.clear();
      store.taxonomy.clear();

      for (var f = 1; f <= 15; f++) {
        store.taxonomy.add(MarketTaxonomyNode(
          id: 'fam-$f',
          code: 'FAM-${f.toString().padLeft(2, '0')}',
          nameFr: 'Famille $f',
          level: 2,
        ));
      }

      const total = 15000;
      for (var i = 1; i <= total; i++) {
        store.articles.add(MarketArticle(
          id: 'art-$i',
          sku: 'SKU-${i.toString().padLeft(6, '0')}',
          primaryBarcode: '611000${i.toString().padLeft(7, '0')}',
          nameFr: 'Article Market $i',
          familleId: 'fam-${((i - 1) % 15) + 1}',
          purchasePriceHtMru: 100,
          pmpCostMru: 100,
          retailPriceMru: 150,
          currentStockBaseUnit: 10,
        ));
      }

      expect(store.articles.length, total);
      expect(store.taxonomy.length, 15);
      expect(store.articles.map((a) => a.sku).toSet().length, total);
      expect(store.findByBarcode('6110000015000')?.article.sku, 'SKU-015000');
    });

    test(
        'Scénario 2 : Réception +120 000 -> stock augmente exactement 1x même après replay Cloud & LAN',
        () {
      final store = MarketStore();
      store.articles.clear();
      store.movements.clear();
      store.receipts.clear();

      const artId = 'art-rose-500';
      const initialStock = 1000.0;
      const receiptQty = 120000.0;

      store.upsertArticle(const MarketArticle(
        id: artId,
        sku: 'SKU-ROSE-500',
        primaryBarcode: '4003514008544',
        nameFr: 'ROSE LAIT 500ML',
        purchasePriceHtMru: 25,
        pmpCostMru: 25,
        retailPriceMru: 35,
        currentStockBaseUnit: initialStock,
      ));

      store.recordGoodsReceipt(
        supplierId: 'sup-1',
        supplierName: 'FOURNISSEUR LAIT',
        invoiceRef: 'BL-120K',
        lines: const [
          MarketGoodsReceiptLine(
            articleId: artId,
            articleName: 'ROSE LAIT 500ML',
            uomLabel: 'pcs',
            conversionFactor: 1.0,
            qtyUom: receiptQty,
            unitCostUomHtMru: 25,
          ),
        ],
      );

      final artAfterReceipt = store.articleById(artId)!;
      expect(artAfterReceipt.currentStockBaseUnit, initialStock + receiptQty);
      expect(store.movements.length, 1);

      // Simulate Cloud + LAN replay of the exact same snapshot & movement
      final snapshot = store.exportSnapshot();
      store.mergeTransactionalLedgers(snapshot,
          notify: false, applyStockDeltas: true);
      store.mergeLanPeerSnapshot(snapshot, notify: false);

      expect(
        store.articleById(artId)!.currentStockBaseUnit,
        initialStock + receiptQty,
        reason: 'Le stock ne doit jamais doubler après synchro Cloud/LAN',
      );
      expect(store.movements.length, 1);
      expect(store.diagnoseStockDiscrepancies(), isEmpty);
    });

    test(
        'Scénario 3 : Vente multi-caisses (C1 + C2) + retour fournisseur + diagnostic 100% intègre',
        () async {
      final store = MarketStore();
      store.articles.clear();
      store.movements.clear();
      store.saleRecords.clear();

      const artId = 'art-eau-15';
      store.upsertArticle(const MarketArticle(
        id: artId,
        sku: 'SKU-EAU-15',
        primaryBarcode: '6119990001112',
        nameFr: 'EAU 1.5L',
        purchasePriceHtMru: 20,
        pmpCostMru: 20,
        retailPriceMru: 30,
        currentStockBaseUnit: 100,
      ));

      // Vente C1 (-10, crédit client 411)
      store.deductStockForSaleLines(
        ticketNumber: 'C1-0001',
        paymentMethod: 'Karni',
        staffName: 'Caissier C1',
        lines: const [
          (
            articleId: artId,
            qtySold: 10.0,
            baseUnitsQty: 10.0,
            unitPriceTtcMru: 30.0,
            lineTotalTtcMru: 300.0,
          ),
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 2));

      // Vente C2 (-5, Cash)
      store.deductStockForSaleLines(
        ticketNumber: 'C2-0001',
        paymentMethod: 'Cash',
        staffName: 'Caissier C2',
        lines: const [
          (
            articleId: artId,
            qtySold: 5.0,
            baseUnitsQty: 5.0,
            unitPriceTtcMru: 30.0,
            lineTotalTtcMru: 150.0,
          ),
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 2));

      // Retour fournisseur (-15) via ajustement stock audité
      final beforeReturn = store.articleById(artId)!;
      store.upsertArticle(beforeReturn.copyWith(
        currentStockBaseUnit: beforeReturn.currentStockBaseUnit - 15.0,
      ));

      expect(store.articleById(artId)!.currentStockBaseUnit, 70.0);
      expect(store.saleRecords.length, 2);
      expect(store.diagnoseStockDiscrepancies(), isEmpty);
    });

    test(
        'Scénario 4 : Modification code-barres / prix / désignation -> SKU strictement inchangé',
        () {
      final store = MarketStore();
      store.articles.clear();

      const artId = 'art-edit-1';
      const originalSku = 'SKU-LOCKED-999';
      store.upsertArticle(const MarketArticle(
        id: artId,
        sku: originalSku,
        primaryBarcode: '6110000000001',
        nameFr: 'ANCIEN NOM',
        purchasePriceHtMru: 40,
        pmpCostMru: 40,
        retailPriceMru: 60,
        currentStockBaseUnit: 50,
      ));

      final existing = store.articleById(artId)!;
      store.upsertArticle(existing.copyWith(
        primaryBarcode: '6119999999999',
        nameFr: 'NOUVEAU NOM PRO',
        retailPriceMru: 75,
      ));

      final updated = store.articleById(artId)!;
      expect(updated.sku, originalSku);
      expect(updated.primaryBarcode, '6119999999999');
      expect(updated.nameFr, 'NOUVEAU NOM PRO');
      expect(updated.retailPriceMru, 75.0);
      expect(updated.currentStockBaseUnit, 50.0);
    });
  });
}
