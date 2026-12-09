import 'dart:js_interop';

import 'package:web/web.dart' as web;

void triggerBrowserHaptic() {
  try {
    web.window.navigator.vibrate(35.toJS);
  } catch (_) {
    // Browsers such as iOS Safari may expose no vibration hardware.
  }
}
