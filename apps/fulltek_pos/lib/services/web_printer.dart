import 'web_printer_stub.dart'
    if (dart.library.html) 'web_printer_web.dart';

/// Paramètres globaux (synchronisés avec MarketStore)
/// pour activer/désactiver individuellement le Code-Barres et le QR sur tickets 80mm.
bool globalThermalBarcodeQrEnabled = true;
bool globalThermalBarcodeEnabled = true;
bool globalThermalQrEnabled = true;

bool printThermal80mm(
  String title,
  String receiptText, {
  String? logoDataUrl,
  String logoPosition = 'center',
  bool isKitchenTicket = false,
  bool? includeBarcodeQr,
  bool? showBarcode,
  bool? showQr,
}) {
  final masterOn = includeBarcodeQr ?? globalThermalBarcodeQrEnabled;
  return platformPrint80mm(
    title,
    receiptText,
    logoDataUrl: logoDataUrl,
    logoPosition: logoPosition,
    isKitchenTicket: isKitchenTicket,
    includeBarcodeQr: masterOn,
    showBarcode: masterOn && (showBarcode ?? globalThermalBarcodeEnabled),
    showQr: masterOn && (showQr ?? globalThermalQrEnabled),
  );
}
