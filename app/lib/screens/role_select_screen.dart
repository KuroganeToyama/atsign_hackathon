import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:at_client/at_client.dart';
import '../services/intel_service.dart';
import 'user_dashboard_screen.dart';
import 'admin_dashboard_screen.dart';

class RoleSelectScreen extends StatelessWidget {
  final String authenticatedAtsign;
  final String orchestratorAtsign;
  final String adminAtsign;
  final String auditLoggerAtsign;

  const RoleSelectScreen({
    super.key,
    required this.authenticatedAtsign,
    required this.orchestratorAtsign,
    required this.adminAtsign,
    required this.auditLoggerAtsign,
  });

  IntelService _buildService() {
    final atClient = AtClientManager.getInstance().atClient;
    return IntelService(
      atClient: atClient,
      orchestratorAtsign: orchestratorAtsign,
      adminAtsign: adminAtsign,
      auditLoggerAtsign: auditLoggerAtsign,
    );
  }

  void _goToRole(BuildContext context, String role) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_role', role);

    final service = _buildService();
    if (!context.mounted) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => role == 'admin'
            ? AdminDashboardScreen(service: service)
            : UserDashboardScreen(service: service),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.shield, size: 56, color: Color(0xFF1A237E)),
                const SizedBox(height: 24),
                Text(
                  'Welcome, $authenticatedAtsign',
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'How are you using the Intel Pipeline today?',
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 40),
                Row(
                  children: [
                    Expanded(
                      child: _RoleCard(
                        icon: Icons.person_search,
                        title: 'Analyst',
                        description:
                            'Submit research queries, review findings, and receive reports.',
                        onTap: () => _goToRole(context, 'user'),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _RoleCard(
                        icon: Icons.admin_panel_settings,
                        title: 'Administrator',
                        description:
                            'Manage agent authorizations, view audit logs, send revocations.',
                        onTap: () => _goToRole(context, 'admin'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  const _RoleCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 12),
              Text(title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(description,
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
