import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

Future<bool> requestBrowserCompassPermission() async {
  try {
    final jsWindow = web.window as JSObject;
    if (!jsWindow.has('DeviceOrientationEvent')) return true;

    final orientation = jsWindow['DeviceOrientationEvent'];
    if (orientation == null) return true;
    final orientationObject = orientation as JSObject;

    final requestPermission = orientationObject.getProperty<JSFunction?>(
      'requestPermission'.toJS,
    );
    if (requestPermission == null) return true;

    final promise = requestPermission.callAsFunction(orientationObject);
    if (promise == null) return true;
    final status = await (promise as JSPromise<JSString>).toDart;
    return status.toDart == 'granted';
  } catch (_) {
    return false;
  }
}

void listenForBrowserHeading(void Function(double) onHeading) {
  web.EventStreamProviders.deviceOrientationEvent.forTarget(web.window).listen((
    event,
  ) {
    final jsEvent = event as JSObject;

    final webkitHeading = jsEvent.getProperty<JSAny?>(
      'webkitCompassHeading'.toJS,
    );
    if (webkitHeading != null && webkitHeading.isA<JSNumber>()) {
      final heading = (webkitHeading as JSNumber).toDartDouble;
      if (heading.isFinite) {
        onHeading(((heading % 360) + 360) % 360);
      }
      return;
    }

    final alpha = event.alpha;
    if (alpha != null && alpha.isFinite) {
      onHeading(((360 - alpha) % 360 + 360) % 360);
    }
  });
}
