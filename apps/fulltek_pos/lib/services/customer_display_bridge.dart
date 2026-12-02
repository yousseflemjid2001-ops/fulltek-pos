import 'customer_display_bridge_stub.dart'
    if (dart.library.html) 'customer_display_bridge_web.dart';

/// Opens the dedicated 2nd-screen Customer Facing Display (`customer-display.html`)
/// in a clean browser popup window ready to be dragged to the customer monitor.
void openCustomerDisplayWindow() => platformOpenCustomerDisplayWindow();

/// Broadcasts live cart, wallet QR payment, or thank-you state to the 2nd screen
/// with 0ms latency via BroadcastChannel + localStorage.
void publishCustomerDisplayState(Map<String, dynamic> payload) =>
    platformPublishCustomerDisplayState(payload);
