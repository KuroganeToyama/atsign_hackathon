import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'welcome_auth_screen.dart';

/// Mandatory first-run gate. Blocks all access until the user confirms
/// they have (or will get) an Atsign via the Starter Pack.
class AtsignGateScreen extends StatelessWidget {
  const AtsignGateScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.security, size: 56, color: Color(0xFF1A237E)),
                const SizedBox(height: 24),
                Text(
                  'Using this app requires an Atsign.',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Text(
                  'If you already have an Atsign, click "Continue."\n\n'
                  'Or, get free, temporary Atsigns via the Starter Pack:\n'
                  '  1. Click "Get My Starter Pack" below or visit '
                  'https://my.atsign.com/starterpack_app in your browser.\n'
                  '  2. Enter your email address.\n'
                  '  3. Verify your email with a one-time passcode.\n'
                  '  4. Come back to the app and click "Continue."',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 32),
                FilledButton.icon(
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Get My Starter Pack'),
                  onPressed: () => launchUrl(
                    Uri.parse('https://my.atsign.com/starterpack_app'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const WelcomeAuthScreen()),
                  ),
                  child: const Text('Continue'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
