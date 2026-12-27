import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/cloud_sync_service.dart';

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

  Future<void> _signIn() => _run(() async {
        await _sync.signIn();
        if (kIsWeb || !_sync.signedIn) return; // web reloads into the app
        await _syncNow();
      });

  Future<void> _syncNow() async {
    // A device with its own data joining an account another device
    // already filled: say what happens before anything is replaced.
    if (_sync.neverSynced &&
        await _sync.cloudHasData() &&
        await _sync.localHasData()) {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Use your cloud data?'),
          content: const Text(
              'This account already has Coinly data from another device. '
              'Syncing replaces the data on this device with it.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Replace and sync')),
          ],
        ),
      );
      if (ok != true) return _sync.signOut();
    }
    await _sync.sync(first: true);
    if (_sync.lastError != null) throw CloudSyncException(_sync.lastError!);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Cloud Sync')),
      body: ListenableBuilder(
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
                  : 'Use Coinly on your phone and on the web',
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              _sync.signedIn
                  ? _status()
                  : 'Sign in with the same Google account on each device and '
                      'your transactions, accounts, budgets, loans and goals '
                      'stay in sync. If the account already has data, it '
                      'replaces the data on this device.',
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            if (_sync.signedIn && _sync.lastError != null) ...[
              const SizedBox(height: 8),
              Text(_sync.lastError!,
                  style: textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                  textAlign: TextAlign.center),
            ],
            const SizedBox(height: 24),
            if (!_sync.signedIn)
              FilledButton.icon(
                onPressed: _busy ? null : _signIn,
                icon: const Icon(Icons.login),
                label: const Text('Sign in with Google'),
              )
            else ...[
              FilledButton.icon(
                onPressed: _busy || _sync.syncing ? null : () => _run(_syncNow),
                icon: const Icon(Icons.sync),
                label: Text(_sync.syncing ? 'Syncing…' : 'Sync now'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : () => _run(_sync.signOut),
                child: const Text('Sign out (keeps data on this device)'),
              ),
            ],
          ],
        ),
      ),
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
