import 'dart:async';
import 'dart:convert';
import 'package:at_client/at_client.dart';
import 'package:uuid/uuid.dart';

enum PipelineStatus { idle, researching, awaitingApproval, writing, complete, rejected, failed }

class FindingsBrief {
  final String queryId;
  final String company;
  final String summary;
  final List<String> keyPoints;
  final List<Map<String, dynamic>> sources;

  FindingsBrief({
    required this.queryId,
    required this.company,
    required this.summary,
    required this.keyPoints,
    required this.sources,
  });

  factory FindingsBrief.fromJson(Map<String, dynamic> j) => FindingsBrief(
        queryId: j['queryId'] as String? ?? '',
        company: j['company'] as String? ?? '',
        summary: j['summary'] as String? ?? '',
        keyPoints: (j['keyPoints'] as List<dynamic>? ?? []).cast<String>(),
        sources: (j['sources'] as List<dynamic>? ?? [])
            .cast<Map<String, dynamic>>(),
      );
}

class FinalReport {
  final String queryId;
  final String company;
  final String reportMarkdown;

  FinalReport({
    required this.queryId,
    required this.company,
    required this.reportMarkdown,
  });

  factory FinalReport.fromJson(Map<String, dynamic> j) => FinalReport(
        queryId: j['queryId'] as String? ?? '',
        company: j['company'] as String? ?? '',
        reportMarkdown: j['reportMarkdown'] as String? ?? '',
      );
}

class AuditLogEntry {
  final String eventId;
  final String eventType;
  final String actorAtsign;
  final String? queryId;
  final String detail;
  final DateTime timestamp;
  final Map<String, dynamic> metadata;

  AuditLogEntry({
    required this.eventId,
    required this.eventType,
    required this.actorAtsign,
    this.queryId,
    required this.detail,
    required this.timestamp,
    required this.metadata,
  });

  factory AuditLogEntry.fromJson(Map<String, dynamic> j) => AuditLogEntry(
        eventId: j['eventId'] as String? ?? '',
        eventType: j['eventType'] as String? ?? '',
        actorAtsign: j['actorAtsign'] as String? ?? '',
        queryId: j['queryId'] as String?,
        detail: j['detail'] as String? ?? '',
        timestamp: DateTime.tryParse(j['timestamp'] as String? ?? '') ?? DateTime.now(),
        metadata: j['metadata'] as Map<String, dynamic>? ?? {},
      );
}

class AgentInfo {
  final String atsign;
  final String label;
  final bool authorized;
  final String authorizedAt;
  final List<String> roles;

  AgentInfo({
    required this.atsign,
    required this.label,
    required this.authorized,
    required this.authorizedAt,
    required this.roles,
  });
}

/// Central service layer. A single instance is created after auth and shared
/// across all screens. Screens register [onStateChange] and call setState().
class IntelService {
  final AtClient atClient;
  final String orchestratorAtsign;
  final String adminAtsign;
  final String auditLoggerAtsign;

  // Public state — screens read these
  PipelineStatus status = PipelineStatus.idle;
  FindingsBrief? pendingBrief;
  FinalReport? finalReport;
  List<AuditLogEntry> auditLog = [];
  Map<String, AgentInfo> agentRoster = {};
  String? currentQueryId;

  VoidCallback? onStateChange;
  final List<StreamSubscription> _subscriptions = [];

  IntelService({
    required this.atClient,
    required this.orchestratorAtsign,
    required this.adminAtsign,
    required this.auditLoggerAtsign,
  });

  void startListeningAsAdmin() {
    _subscriptions.add(
      atClient.notificationService
          .subscribe(regex: r'audit_event\.intel', shouldDecrypt: true)
          .listen(_onAuditEvent, onError: (e) => _log('audit_event error: $e')),
    );
  }

  void _onAuditEvent(AtNotification notification) {
    try {
      final data = Map<String, dynamic>.from(
          jsonDecode(notification.value ?? '{}') as Map);
      final entry = AuditLogEntry.fromJson(data);
      auditLog = [entry, ...auditLog];
      _notify();
    } catch (e) {
      _log('_onAuditEvent parse error: $e');
    }
  }

  void startListeningAsUser() {
    _subscriptions.add(
      atClient.notificationService
          .subscribe(regex: r'findings_brief\.intel', shouldDecrypt: true)
          .listen(_onFindingsBrief, onError: (e) => _log('findings_brief error: $e')),
    );
    _subscriptions.add(
      atClient.notificationService
          .subscribe(regex: r'final_report\.intel', shouldDecrypt: true)
          .listen(_onFinalReport, onError: (e) => _log('final_report error: $e')),
    );
  }

  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
  }

  // ── User actions ─────────────────────────────────────────────────────────

  Future<void> submitQuery(String company) async {
    currentQueryId = const Uuid().v4();
    status = PipelineStatus.researching;
    pendingBrief = null;
    finalReport = null;
    _notify();

    final key = AtKey()
      ..key = 'research_query'
      ..namespace = 'intel'
      ..sharedWith = orchestratorAtsign
      ..sharedBy = atClient.getCurrentAtSign()!;

    final payload = jsonEncode({
      'type': 'research_query',
      'queryId': currentQueryId,
      'company': company,
      'submittedAt': DateTime.now().toIso8601String(),
      'userAtsign': atClient.getCurrentAtSign(),
    });

    await atClient.notificationService.notify(
      NotificationParams.forUpdate(key, value: payload),
      waitForFinalDeliveryStatus: false,
    );
  }

  Future<void> sendApprovalDecision(String decision) async {
    if (currentQueryId == null) return;

    status = decision == 'approved' ? PipelineStatus.writing : PipelineStatus.rejected;
    _notify();

    final key = AtKey()
      ..key = 'approval_decision'
      ..namespace = 'intel'
      ..sharedWith = orchestratorAtsign
      ..sharedBy = atClient.getCurrentAtSign()!;

    final payload = jsonEncode({
      'type': 'approval_decision',
      'queryId': currentQueryId,
      'decision': decision,
      'userAtsign': atClient.getCurrentAtSign(),
      'decidedAt': DateTime.now().toIso8601String(),
    });

    await atClient.notificationService.notify(
      NotificationParams.forUpdate(key, value: payload),
      waitForFinalDeliveryStatus: false,
    );
  }

  // ── Admin actions ────────────────────────────────────────────────────────

  Future<void> loadAgentRoster() async {
    final key = AtKey()
      ..key = 'authorized_agents'
      ..namespace = 'intel'
      ..sharedWith = orchestratorAtsign
      ..sharedBy = adminAtsign;

    try {
      final result = await atClient.get(
        key,
        getRequestOptions: GetRequestOptions()..useRemoteAtServer = true,
      );
      if (result.value != null) {
        final data = jsonDecode(result.value as String) as Map<String, dynamic>;
        final agents = data['agents'] as Map<String, dynamic>? ?? {};
        agentRoster = {
          for (final entry in agents.entries)
            entry.key: AgentInfo(
              atsign: entry.key,
              label: (entry.value as Map)['label'] as String? ?? entry.key,
              authorized: true,
              authorizedAt: (entry.value as Map)['authorizedAt'] as String? ?? '',
              roles: ((entry.value as Map)['roles'] as List<dynamic>? ?? [])
                  .cast<String>(),
            )
        };
        _notify();
      }
    } catch (e) {
      _log('loadAgentRoster error: $e');
    }
  }

  Future<void> updateRegistry(Map<String, AgentInfo> roster) async {
    final key = AtKey()
      ..key = 'authorized_agents'
      ..namespace = 'intel'
      ..sharedWith = orchestratorAtsign
      ..sharedBy = adminAtsign;

    final payload = {
      'version': 1,
      'updatedAt': DateTime.now().toIso8601String(),
      'updatedBy': adminAtsign,
      'agents': {
        for (final info in roster.values)
          info.atsign: {
            'label': info.label,
            'authorizedAt': info.authorizedAt,
            'roles': info.roles,
          }
      },
    };

    await atClient.put(
      key,
      jsonEncode(payload),
      putRequestOptions: PutRequestOptions()..useRemoteAtServer = true,
    );
    agentRoster = roster;
    _notify();
  }

  Future<void> sendRevocationSignal(String targetAtsign) async {
    final key = AtKey()
      ..key = 'revocation_signal'
      ..namespace = 'intel'
      ..sharedWith = orchestratorAtsign
      ..sharedBy = adminAtsign;

    final payload = jsonEncode({
      'type': 'revocation_signal',
      'targetAtsign': targetAtsign,
      'adminAtsign': adminAtsign,
      'reason': 'Revoked via Admin Dashboard',
      'revokedAt': DateTime.now().toIso8601String(),
    });

    await atClient.notificationService.notify(
      NotificationParams.forUpdate(key, value: payload),
      waitForFinalDeliveryStatus: false,
    );

    // Remove from local roster immediately
    agentRoster.remove(targetAtsign);
    _notify();
  }

  Future<void> loadAuditLog() async {
    try {
      final logKey = AtKey()
        ..key = 'audit_log'
        ..namespace = 'intel'
        ..sharedWith = atClient.getCurrentAtSign()!
        ..sharedBy = orchestratorAtsign;

      final result = await atClient.get(
        logKey,
        getRequestOptions: GetRequestOptions()..useRemoteAtServer = true,
      );

      if (result.value != null) {
        final raw = jsonDecode(result.value as String) as List<dynamic>;
        final entries = raw
            .map((e) => AuditLogEntry.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        entries.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        auditLog = entries;
        _notify();
      }
    } catch (e) {
      _log('loadAuditLog error: $e');
    }
  }

  // ── Internal ─────────────────────────────────────────────────────────────

  void _onFindingsBrief(AtNotification notification) {
    try {
      final data = jsonDecode(notification.value ?? '{}') as Map<String, dynamic>;
      pendingBrief = FindingsBrief.fromJson(data);
      status = PipelineStatus.awaitingApproval;
      _notify();
    } catch (e) {
      _log('_onFindingsBrief parse error: $e');
    }
  }

  void _onFinalReport(AtNotification notification) {
    try {
      final data = jsonDecode(notification.value ?? '{}') as Map<String, dynamic>;
      finalReport = FinalReport.fromJson(data);
      status = PipelineStatus.complete;
      _notify();
    } catch (e) {
      _log('_onFinalReport parse error: $e');
    }
  }

  void _notify() => onStateChange?.call();
  // ignore: avoid_print
  void _log(String msg) => print('[IntelService] $msg');
}

typedef VoidCallback = void Function();
