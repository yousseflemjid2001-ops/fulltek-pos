import 'web_printer_stub.dart'
    if (dart.library.html) 'web_printer_web.dart';

/// Paramètre global (synchronisé avec MarketStore.printBarcodeQrOnThermalTicket)
/// pour activer/désactiver l'impression du Code-Barres + QR sur tickets 80mm (économie de papier).
bool globalThermalBarcodeQrEnabled = true;

bool printThermal80mm(
  String title,
  String receiptText, {
  String? logoDataUrl,
  String logoPosition = 'center',
  bool isKitchenTicket = false,
  bool? includeBarcodeQr,
}) =>
    platformPrint80mm(
      title,
      receiptText,
      logoDataUrl: logoDataUrl,
      logoPosition: logoPosition,
      isKitchenTicket: isKitchenTicket,
      includeBarcodeQr: includeBarcodeQr ?? globalThermalBarcodeQrEnabled,
    );
