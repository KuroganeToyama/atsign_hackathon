import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/intel_service.dart';
import 'role_select_screen.dart';

class UserDashboardScreen extends StatefulWidget {
  final IntelService service;
  const UserDashboardScreen({super.key, required this.service});

  @override
  State<UserDashboardScreen> createState() => _UserDashboardScreenState();
}

class _UserDashboardScreenState extends State<UserDashboardScreen> {
  final _queryCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    widget.service.onStateChange = () {
      if (mounted) setState(() {});
    };
    widget.service.startListeningAsUser();
  }

  @override
  void dispose() {
    widget.service.dispose();
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final company = _queryCtrl.text.trim();
    if (company.isEmpty) return;
    setState(() => _submitting = true);
    try {
      await widget.service.submitQuery(company);
      _queryCtrl.clear();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _decide(String decision) async {
    await widget.service.sendApprovalDecision(decision);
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
    final svc = widget.service;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Intel Pipeline — Analyst'),
        actions: [
          IconButton(
            icon: const Icon(Icons.swap_horiz),
            tooltip: 'Switch Role',
            onPressed: _switchRole,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reset',
            onPressed: () => setState(() {
              svc.status = PipelineStatus.idle;
              svc.pendingBrief = null;
              svc.finalReport = null;
            }),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Query input ──────────────────────────────────────────────
            _QueryInputCard(
              ctrl: _queryCtrl,
              submitting: _submitting,
              enabled: svc.status == PipelineStatus.idle ||
                  svc.status == PipelineStatus.complete ||
                  svc.status == PipelineStatus.rejected ||
                  svc.status == PipelineStatus.failed,
              onSubmit: _submit,
            ),
            const SizedBox(height: 16),
            // ── Pipeline status ──────────────────────────────────────────
            _StatusBanner(status: svc.status),
            const SizedBox(height: 16),
            // ── Content area ─────────────────────────────────────────────
            Expanded(child: _buildContent(svc)),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(IntelService svc) {
    if (svc.status == PipelineStatus.complete && svc.finalReport != null) {
      return _ReportCard(report: svc.finalReport!);
    }
    if (svc.status == PipelineStatus.awaitingApproval &&
        svc.pendingBrief != null) {
      return _FindingsBriefCard(
        brief: svc.pendingBrief!,
        onApprove: () => _decide('approved'),
        onReject: () => _decide('rejected'),
      );
    }
    return const SizedBox.shrink();
  }
}

// ── Sub-widgets ─────────────────────────────────────────────────────────────

class _QueryInputCard extends StatelessWidget {
  final TextEditingController ctrl;
  final bool submitting;
  final bool enabled;
  final VoidCallback onSubmit;

  const _QueryInputCard({
    required this.ctrl,
    required this.submitting,
    required this.enabled,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: ctrl,
                enabled: enabled && !submitting,
                decoration: const InputDecoration(
                  labelText: 'Company name to research',
                  hintText: 'e.g. Anthropic, OpenAI, Google DeepMind',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => enabled ? onSubmit() : null,
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              icon: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.search),
              label: const Text('Research'),
              onPressed: enabled && !submitting ? onSubmit : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final PipelineStatus status;
  const _StatusBanner({required this.status});

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = switch (status) {
      PipelineStatus.idle => ('Ready', Colors.grey.shade300, Icons.circle_outlined),
      PipelineStatus.researching =>
        ('Researching…', Colors.blue.shade100, Icons.manage_search),
      PipelineStatus.awaitingApproval =>
        ('Awaiting your approval', Colors.amber.shade100, Icons.pending_actions),
      PipelineStatus.writing =>
        ('Generating report…', Colors.purple.shade100, Icons.edit_note),
      PipelineStatus.complete =>
        ('Report ready', Colors.green.shade100, Icons.check_circle_outline),
      PipelineStatus.rejected =>
        ('Query rejected', Colors.orange.shade100, Icons.cancel_outlined),
      PipelineStatus.failed =>
        ('Pipeline error', Colors.red.shade100, Icons.error_outline),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Text(label,
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _FindingsBriefCard extends StatelessWidget {
  final FindingsBrief brief;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  const _FindingsBriefCard({
    required this.brief,
    required this.onApprove,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          // Scrollable content
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Findings Brief: ${brief.company}',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const Divider(height: 24),
                  Text(brief.summary),
                  const SizedBox(height: 16),
                  const Text('Key Points:',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...brief.keyPoints.map(
                    (p) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('• '),
                          Expanded(child: Text(p)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          // Pinned action buttons
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.close, color: Colors.red),
                  label: const Text('Reject',
                      style: TextStyle(color: Colors.red)),
                  onPressed: onReject,
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.check),
                  label: const Text('Approve & Generate Report'),
                  onPressed: onApprove,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  final FinalReport report;
  const _ReportCard({required this.report});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.article_outlined, color: Color(0xFF1A237E)),
                const SizedBox(width: 8),
                Text('Intelligence Report: ${report.company}',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
              ],
            ),
            const Divider(height: 24),
            Expanded(
              child: Markdown(
                data: report.reportMarkdown,
                selectable: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
