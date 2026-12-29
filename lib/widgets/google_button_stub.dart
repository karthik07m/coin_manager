import 'package:flutter/widgets.dart';

/// Only the web build uses Google's own button (google_button_web.dart).
Widget googleButton(void Function(String idToken, String nonce) onToken) =>
    const SizedBox.shrink();
