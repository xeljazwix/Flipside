import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// Whether Flipside runs on an iPhone. Android stays the default everywhere,
/// tests included.
bool get onIPhone => debugOnIPhone ?? Platform.isIOS;

@visibleForTesting
bool? debugOnIPhone;

/// How the app calls the device it runs on.
String get deviceNoun => onIPhone ? 'iPhone' : 'phone';

/// Safari's identity. Google and Spotify turn away sign-ins from a plain iOS
/// web view, which does not name a browser.
const kIPhoneSafari = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) '
    'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1';
