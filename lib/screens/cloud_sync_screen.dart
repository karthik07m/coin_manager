import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/backup_service.dart';
import '../services/cloud_sync_service.dart';
import '../utilities/responsive.dart';
import '../widgets/google_button_stub.dart'
    if (dart.library.js_interop) '../widgets/google_button_web.dart';

/// Sign in to keep this device in sync with Coinly on your other devices
/// (phone and web).
class CloudSyncScreen extends StatefulWidget {
  static const routeName = '/cloud-sync';
  const CloudSyncScreen({super.key});

  @override
  State<CloudSyncScreen> createState() => _CloudSyncScreenState();
}

class _CloudSyncScreenState extends State<CloudSyncScreen> {
  final _sync = CloudSyncService.instance;
  bool _busy = false;

  // One instance: rebuilding Google's button makes it flicker.
  late final Widget _webButton = googleButton((idToken, nonce) {
    if (!_busy) _signIn(idToken: idToken, nonce: nonce);
  });

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn({String? idToken, String? nonce}) => _run(() async {
        await _sync.signIn(idToken: idToken, nonce: nonce);
        await _syncNow();
      });

  Future<void> _syncNow() async {
    // A device with its own data joining an account another device already
    // filled: the user picks which one stays before anything is replaced.
    var keepLocal = false;
    if (_sync.neverSynced && await _sync.cloudHasData()) {
      final local = await _sync.localEntries();
      if (local > 0) {
        final cloud = await _sync.cloudEntries();
        if (!mounted) return;
        final choice = await _askWhichToKeep(local: local, cloud: cloud);
        if (choice == null) return _sync.signOut();
        keepLocal = choice;
        // The way back from a wrong choice (Settings > Manage Backups).
        if (!keepLocal && !kIsWeb) {
          await BackupService().createBackup();
        }
      }
    }
    await _sync.sync(first: true, keepLocal: keepLocal);
    if (_sync.lastError != null) throw CloudSyncException(_sync.lastError!);
  }

  /// True to keep this device's data, false for the account's, null to stop.
  Future<bool?> _askWhichToKeep({required int local, required int cloud}) {
    const here = kIsWeb ? 'this browser' : 'this phone';
    String entries(int n) => n == 1 ? '1 entry' : '$n entries';
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Which data do you want to keep?'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Both $here and your Coinly account have data. '
                'The one you don\'t choose is replaced.'),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(kIsWeb ? Icons.computer : Icons.smartphone),
              title: const Text('Keep $here\'s data'),
              subtitle: Text('${entries(local)}. Replaces your account and '
                  'your other devices.'),
              onTap: () => Navigator.pop(ctx, true),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cloud_outlined),
              title: const Text('Keep my account\'s data'),
              subtitle: Text('${entries(cloud)}. Replaces what\'s on $here'
                  '${kIsWeb ? '.' : ', after saving a backup of it.'}'),
              onTap: () => Navigator.pop(ctx, false),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
        ],
      ),
    );
  }

  Future<void> _deleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete your sync account?'),
        content: const Text(
            'Your account and the copy of your data in Coinly\'s cloud are '
            'deleted for good, and your devices stop syncing. The data already '
            'on each device stays there.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Delete account',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error))),
        ],
      ),
    );
    if (ok == true && mounted) await _run(_sync.deleteAccount);
  }

  /// What syncing takes, for someone who has never done it.
  static const _steps = [
    'Sign in here with your Google account.',
    kIsWeb
        ? 'On your phone, open Coinly, go to Settings > Cloud Sync and sign '
            'in with the same account.'
        : 'On your computer, open coinlybudget.com/app and sign in with the '
            'same account.',
    'That\'s it. What you add on one shows up on the other.',
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Cloud Sync')),
      body: context.constrainedContent(ListenableBuilder(
        listenable: _sync,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Icon(_sync.signedIn ? Icons.cloud_done : Icons.cloud_sync_outlined,
                size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              _sync.signedIn
                  ? 'Syncing as ${_sync.email ?? 'your Google account'}'
                  : 'Use Coinly on your phone and computer',
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            if (_sync.signedIn)
              Text(_status(),
                  style: textTheme.bodyMedium, textAlign: TextAlign.center)
            else
              for (final (i, step) in _steps.indexed)
                ListTile(
                  leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
                  title: Text(step, style: textTheme.bodyMedium),
                ),
            if (_sync.signedIn && _sync.lastError != null) ...[
              const SizedBox(height: 8),
              Text(_sync.lastError!,
                  style: textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                  textAlign: TextAlign.center),
            ],
            const SizedBox(height: 24),
            if (!_sync.signedIn && kIsWeb)
              SizedBox(
                height: 48,
                child: Center(
                    child:
                        _busy ? const CircularProgressIndicator() : _webButton),
              )
            else if (!_sync.signedIn)
              FilledButton.icon(
                onPressed: _busy ? null : _signIn,
                icon: const Icon(Icons.login),
                label: const Text('Sign in with Google'),
              )
            else ...[
              FilledButton(
                onPressed: _busy ? null : () => Navigator.maybePop(context),
                child: const Text('Done'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy || _sync.syncing ? null : () => _run(_syncNow),
                icon: const Icon(Icons.sync),
                label: Text(_sync.syncing ? 'Syncing…' : 'Sync now'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : () => _run(_sync.signOut),
                child: const Text('Sign out (keeps data on this device)'),
              ),
              TextButton(
                onPressed: _busy ? null : _deleteAccount,
                child: Text('Delete account and cloud data',
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ],
            if (!_sync.signedIn) ...[
              const SizedBox(height: 16),
              Text(
                'Optional. Syncing keeps a copy of your data in Coinly\'s '
                'cloud. Without it, your data stays only on this device.',
                style: textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      )),
    );
  }

  String _status() {
    final last = _sync.lastSynced;
    if (_sync.syncing) return 'Syncing…';
    if (last == null) return 'Not synced yet.';
    return 'Last synced ${DateFormat.yMMMd().add_jm().format(last)}. '
        'Changes sync automatically while the app is open.';
  }
}
