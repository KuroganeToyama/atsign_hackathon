import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'role_select_screen.dart';

/// One-time configuration screen — sets the pipeline Atsigns.
/// Appears after first auth if no config is stored yet.
class ConfigScreen extends StatefulWidget {
  final String authenticatedAtsign;
  const ConfigScreen({super.key, required this.authenticatedAtsign});

  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  final _formKey = GlobalKey<FormState>();
  final _orchestratorCtrl = TextEditingController();
  final _adminCtrl = TextEditingController();
  final _auditLoggerCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _orchestratorCtrl.dispose();
    _adminCtrl.dispose();
    _auditLoggerCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('orchestrator_atsign', _orchestratorCtrl.text.trim());
    await prefs.setString('admin_atsign', _adminCtrl.text.trim());
    await prefs.setString('audit_logger_atsign', _auditLoggerCtrl.text.trim());
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => RoleSelectScreen(
          authenticatedAtsign: widget.authenticatedAtsign,
          orchestratorAtsign: _orchestratorCtrl.text.trim(),
          adminAtsign: _adminCtrl.text.trim(),
          auditLoggerAtsign: _auditLoggerCtrl.text.trim(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pipeline Configuration')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Configure Pipeline Atsigns',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Enter the Atsigns for each pipeline agent. '
                    'These are set once and stored locally.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 24),
                  _atSignField(_orchestratorCtrl, 'Orchestrator Atsign', '@orchestrator'),
                  const SizedBox(height: 16),
                  _atSignField(_adminCtrl, 'Administrator Atsign', '@admin'),
                  const SizedBox(height: 16),
                  _atSignField(_auditLoggerCtrl, 'Audit Logger Atsign', '@auditlogger'),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Save & Continue'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _atSignField(
      TextEditingController ctrl, String label, String hint) {
    return TextFormField(
      controller: ctrl,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
        prefixText: ctrl.text.startsWith('@') ? null : '@',
      ),
      validator: (v) =>
          (v == null || v.trim().isEmpty) ? 'Required' : null,
    );
  }
}
