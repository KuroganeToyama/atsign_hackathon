import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/intel_service.dart';
import 'role_select_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  final IntelService service;
  const AdminDashboardScreen({super.key, required this.service});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  bool _loadingRoster = false;
  bool _loadingLog = false;

  // Add-agent form
  final _addAtSignCtrl = TextEditingController();
  final _addLabelCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    widget.service.onStateChange = () {
      if (mounted) setState(() {});
    };
    widget.service.startListeningAsAdmin();
    _refreshRoster();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _addAtSignCtrl.dispose();
    _addLabelCtrl.dispose();
    widget.service.dispose();
    super.dispose();
  }

  Future<void> _refreshRoster() async {
    setState(() => _loadingRoster = true);
    await widget.service.loadAgentRoster();
    if (mounted) setState(() => _loadingRoster = false);
  }

  Future<void> _refreshLog() async {
    setState(() => _loadingLog = true);
    await widget.service.loadAuditLog();
    if (mounted) setState(() => _loadingLog = false);
  }

  Future<void> _revokeAgent(String atsign) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Revoke Agent'),
        content: Text(
            'Send an immediate revocation signal for $atsign? This will remove them from the authorization registry and notify the Orchestrator.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Revoke')),
        ],
      ),
    );
    if (confirmed != true) return;

    // Remove from registry and send revocation signal
    final newRoster = Map<String, AgentInfo>.from(widget.service.agentRoster)
      ..remove(atsign);
    await widget.service.updateRegistry(newRoster);
    await widget.service.sendRevocationSignal(atsign);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Revocation sent for $atsign')),
      );
    }
  }

  Future<void> _addAgent() async {
    final atSign = _addAtSignCtrl.text.trim();
    final label = _addLabelCtrl.text.trim();
    if (atSign.isEmpty || label.isEmpty) return;

    final normalizedAtSign =
        atSign.startsWith('@') ? atSign : '@$atSign';

    final newRoster = Map<String, AgentInfo>.from(widget.service.agentRoster)
      ..[normalizedAtSign] = AgentInfo(
        atsign: normalizedAtSign,
        label: label,
        authorized: true,
        authorizedAt: DateTime.now().toIso8601String(),
        roles: ['agent'],
      );

    await widget.service.updateRegistry(newRoster);
    _addAtSignCtrl.clear();
    _addLabelCtrl.clear();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$normalizedAtSign authorized')),
      );
    }
  }

  Future<void> _switchRole() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => RoleSelectScreen(
          authenticatedAtsign:
              widget.service.atClient.getCurrentAtSign() ?? '',
          orchestratorAtsign:
              prefs.getString('orchestrator_atsign') ?? '',
          adminAtsign: prefs.getString('admin_atsign') ?? '',
          auditLoggerAtsign:
              prefs.getString('audit_logger_atsign') ?? '',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Intel Pipeline — Administrator'),
        actions: [
          IconButton(
            icon: const Icon(Icons.swap_horiz),
            tooltip: 'Switch Role',
            onPressed: _switchRole,
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(icon: Icon(Icons.group), text: 'Agent Roster'),
            Tab(icon: Icon(Icons.list_alt), text: 'Audit Log'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _buildRosterTab(),
          _buildAuditLogTab(),
        ],
      ),
    );
  }

  // ── Agent Roster Tab ─────────────────────────────────────────────────────

  Widget _buildRosterTab() {
    final svc = widget.service;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Add agent card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Authorize New Agent',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _addAtSignCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Atsign',
                            hintText: '@agentatsign',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _addLabelCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Label',
                            hintText: 'e.g. Researcher',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: _addAgent,
                        child: const Text('Authorize'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text('Authorized Agents',
                  style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.refresh),
                onPressed: _refreshRoster,
                tooltip: 'Refresh',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loadingRoster
                ? const Center(child: CircularProgressIndicator())
                : svc.agentRoster.isEmpty
                    ? const Center(
                        child: Text(
                            'No agents authorized yet. Add one above.',
                            style: TextStyle(color: Colors.grey)))
                    : ListView.separated(
                        itemCount: svc.agentRoster.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final info =
                              svc.agentRoster.values.elementAt(i);
                          return ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFE8EAF6),
                              child: Icon(Icons.smart_toy,
                                  color: Color(0xFF1A237E)),
                            ),
                            title: Text(info.label),
                            subtitle: Text(info.atsign),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Chip(
                                  label: const Text('Authorized',
                                      style: TextStyle(fontSize: 11)),
                                  backgroundColor:
                                      Colors.green.shade100,
                                  padding: EdgeInsets.zero,
                                ),
                                const SizedBox(width: 8),
                                IconButton(
                                  icon: const Icon(Icons.block,
                                      color: Colors.red),
                                  tooltip: 'Revoke',
                                  onPressed: () =>
                                      _revokeAgent(info.atsign),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  // ── Audit Log Tab ────────────────────────────────────────────────────────

  Widget _buildAuditLogTab() {
    final svc = widget.service;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Security & Pipeline Events',
                  style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              FilledButton.icon(
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Refresh'),
                onPressed: _loadingLog ? null : _refreshLog,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loadingLog
                ? const Center(child: CircularProgressIndicator())
                : svc.auditLog.isEmpty
                    ? const Center(
                        child: Text('No audit events yet. Click Refresh.',
                            style: TextStyle(color: Colors.grey)))
                    : ListView.separated(
                        itemCount: svc.auditLog.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final entry = svc.auditLog[i];
                          return _AuditLogTile(entry: entry);
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class _AuditLogTile extends StatelessWidget {
  final AuditLogEntry entry;
  const _AuditLogTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final isSecurityEvent = entry.eventType.contains('fail') ||
        entry.eventType.contains('revoc');
    final color =
        isSecurityEvent ? Colors.red.shade50 : Colors.transparent;

    return Container(
      color: color,
      child: ListTile(
        dense: true,
        leading: Icon(
          _iconFor(entry.eventType),
          size: 20,
          color: isSecurityEvent ? Colors.red : Colors.grey.shade600,
        ),
        title: Text(
          '${_formatTime(entry.timestamp)}  ${_labelFor(entry.eventType)}',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
        subtitle: Text(
          '${entry.actorAtsign}  —  ${entry.detail}',
          style: const TextStyle(fontSize: 12),
        ),
      ),
    );
  }

  IconData _iconFor(String eventType) => switch (eventType) {
        'auth_check_fail' => Icons.gpp_bad,
        'auth_check_pass' => Icons.gpp_good,
        'revocation_received' => Icons.remove_circle_outline,
        'query_received' => Icons.input,
        'task_dispatched' => Icons.send,
        'findings_received' => Icons.inbox,
        'approval_received' => Icons.how_to_vote,
        'report_delivered' => Icons.check_circle_outline,
        _ => Icons.info_outline,
      };

  String _labelFor(String eventType) => switch (eventType) {
        'auth_check_fail' => 'AUTH REJECTED',
        'auth_check_pass' => 'Auth OK',
        'revocation_received' => 'REVOCATION',
        'query_received' => 'Query',
        'task_dispatched' => 'Dispatched',
        'findings_received' => 'Findings',
        'approval_received' => 'Approval',
        'report_delivered' => 'Report Delivered',
        _ => eventType,
      };

  String _formatTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}:'
      '${dt.second.toString().padLeft(2, '0')}';
}
