import 'package:flutter/material.dart';

import '../utilities/theme_helper.dart';

/// Asks before throwing away unsaved input. True means go ahead.
Future<bool> confirmDiscardChanges(BuildContext context, String message) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: context.appSurface,
      title: const Text('Discard changes?'),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Discard'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          style: ElevatedButton.styleFrom(
            backgroundColor: context.appAccent,
            foregroundColor: Colors.white,
          ),
          child: const Text('Keep editing'),
        ),
      ],
    ),
  );
  return discard == true;
}
