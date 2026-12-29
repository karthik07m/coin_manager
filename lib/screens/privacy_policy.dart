import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utilities/responsive.dart';

/// Short in-app summary. The published policy is the full, authoritative
/// version (it is what Google reviews for Drive access), so keep the two
/// consistent when either changes.
class PrivacyPolicyScreen extends StatelessWidget {
  static const routeName = '/privacy-policy';
  static final Uri policyUrl =
      Uri.parse('https://coinlybudget.com/privacy.html');

  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy Policy'),
      ),
      body: context.constrainedContent(SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '''
Privacy Policy

Effective: December 29, 2026

Your data stays on your device
Your transactions, accounts, budgets, debts, goals and receipts are stored on your device. We keep a copy on our servers only if you turn on Cloud Sync. Coinly has no ads, and we do not track what you do in the app.

AI assistant (optional)
Many messages are understood on your device. When a message needs cloud processing, Coinly sends the text you typed, your currency and time zone, and your category and account names to a function hosted on Supabase, which uses Anthropic (Claude) to prepare a draft. Your transaction history and balances are not sent. The app signs in anonymously so it can apply a monthly limit on AI requests. You can turn the AI assistant off in Settings.

Google Drive backup (optional)
If you connect Google Drive, Coinly can only see the backup files it creates in your Drive. Backups go to your own Drive, not to us. You can disconnect at any time.

Cloud Sync (optional)
If you sign in to Cloud Sync, your email address, Google account ID and Coinly records are stored in a database we run on Supabase, so your phone and the web app show the same data. Only your account can reach them in the app, but they are not end-to-end encrypted. Receipt images are not copied. Signing out stops syncing. To delete your account and the cloud copy, use "Delete account and cloud data" on the Cloud Sync screen, or email us.

Receipts, voice and app lock
Receipt text is read on your device by Google ML Kit, and your receipts are not sent to Google. ML Kit does send Google technical data, such as device model, app version, an installation ID and error codes. Voice input uses your phone's speech service. Biometric unlock is handled by your device.

Contact
support@coinlybudget.com
''',
              style: TextStyle(fontSize: 16, height: 1.5),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                policyUrl,
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Read the full privacy policy'),
            ),
          ],
        ),
      )),
    );
  }
}
