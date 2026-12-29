import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:google_identity_services_web/id.dart';

import '../services/cloud_sync_service.dart';

/// Google's own sign-in button: the only way a web page gets an ID token.
///
/// Not google_sign_in's renderButton: Google's web tokens carry a nonce, and
/// Supabase refuses them unless it is sent the matching raw value, which that
/// plugin offers no way to set.
Widget googleButton(void Function(String idToken, String nonce) onToken) =>
    _GoogleButton(onToken);

class _GoogleButton extends StatefulWidget {
  const _GoogleButton(this.onToken);
  final void Function(String idToken, String nonce) onToken;

  @override
  State<_GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends State<_GoogleButton> {
  static const _width = 220.0;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _setUp();
  }

  Future<void> _setUp() async {
    // google_sign_in_web already loads Google's script at startup.
    while (!globalContext.has('google')) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
    }
    final random = Random.secure();
    final nonce =
        base64Url.encode(List.generate(32, (_) => random.nextInt(256)));
    id.initialize(IdConfiguration(
      client_id: CloudSyncService.googleWebClientId,
      nonce: sha256.convert(utf8.encode(nonce)).toString(),
      callback: (response) {
        final token = response.credential;
        if (token != null && mounted) widget.onToken(token, nonce);
      },
    ));
    setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: _width,
        height: 44,
        child: _ready
            ? HtmlElementView.fromTagName(
                tagName: 'div',
                onElementCreated: (element) => id.renderButton(
                    element, GsiButtonConfiguration(width: _width)),
              )
            : null,
      );
}
