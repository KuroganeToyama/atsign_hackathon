import 'dart:async';
import 'dart:convert';
import 'package:at_client/at_client.dart';
import 'package:uuid/uuid.dart';
import 'auth_cache.dart';

enum SessionState {
  receivedQuery,
  researchDispatched,
  awaitingApproval,
  approved,
  writeDispatched,
  complete,
  rejected,
  failed,
}

class QuerySession {
  final String queryId;
  final String company;
  final String userAtsign;
  SessionState state;
  Map<String, dynamic>? findings;
  final DateTime createdAt = DateTime.now();

  QuerySession({
    required this.queryId,
    required this.company,
    required this.userAtsign,
    this.state = SessionState.receivedQuery,
  });
}

class OrchestratorAgent {
  final AtClient atClient;
  final String researcherAtsign;
  final String writerAtsign;
  final String adminAtsign;
  final String auditLoggerAtsign;

  late final AuthorizationCache _authCache;
  final Map<String, QuerySession> _sessions = {};

  late final AtRpcClient _researcherClient;
  late final AtRpcClient _writerClient;

  OrchestratorAgent({
    required this.atClient,
    required this.researcherAtsign,
    required this.writerAtsign,
    required this.adminAtsign,
    required this.auditLoggerAtsign,
  }) {
    _authCache = AuthorizationCache(
      atClient: atClient,
      adminAtsign: adminAtsign,
      orchestratorAtsign: atClient.getCurrentAtSign()!,
    );
  }

  Future<void> start() async {
    final selfAtsign = atClient.getCurrentAtSign()!;
    print('[Orchestrator] Starting as $selfAtsign');
    print('[Orchestrator] Researcher: $researcherAtsign');
    print('[Orchestrator] Writer:     $writerAtsign');
    print('[Orchestrator] Admin:      $adminAtsign');
    print('[Orchestrator] AuditLog:   $auditLoggerAtsign');

    // AtRpcClient constructor calls rpc.start() automatically
    _researcherClient = AtRpcClient(
      serverAtsign: researcherAtsign,
      atClient: atClient,
      baseNameSpace: 'intel',
      domainNameSpace: 'research_task',
    );

    _writerClient = AtRpcClient(
      serverAtsign: writerAtsign,
      atClient: atClient,
      baseNameSpace: 'intel',
      domainNameSpace: 'write_task',
    );

    _setupSubscriptions();
    print('[Orchestrator] Ready — listening for queries');
  }

  void _setupSubscriptions() {
    atClient.notificationService
        .subscribe(regex: r'research_query\.intel', shouldDecrypt: true)
        .listen(_handleResearchQuery,
            onError: (e) => print('[Orchestrator] Sub error: $e'));

    atClient.notificationService
        .subscribe(regex: r'approval_decision\.intel', shouldDecrypt: true)
        .listen(_handleApprovalDecision,
            onError: (e) => print('[Orchestrator] Sub error: $e'));

    atClient.notificationService
        .subscribe(regex: r'revocation_signal\.intel', shouldDecrypt: true)
        .listen(_handleRevocationSignal,
            onError: (e) => print('[Orchestrator] Sub error: $e'));
  }

  Future<void> _handleResearchQuery(AtNotification notification) async {
    final senderAtsign = notification.from;
    print('[Orchestrator] research_query from $senderAtsign');

    if (!await _authCache.isAuthorized(senderAtsign)) {
      print('[Orchestrator] REJECTED — unauthorized: $senderAtsign');
      await _sendAuditEvent(
        eventType: 'auth_check_fail',
        actorAtsign: senderAtsign,
        detail: 'Unauthorized research_query rejected',
        metadata: {'rejectedAtsign': senderAtsign},
      );
      return;
    }

    final payload = _decodePayload(notification.value);
    if (payload == null) return;

    final queryId = payload['queryId'] as String? ?? const Uuid().v4();
    final company = payload['company'] as String? ?? '';
    final userAtsign = payload['userAtsign'] as String? ?? senderAtsign;

    final session = QuerySession(
        queryId: queryId, company: company, userAtsign: userAtsign);
    _sessions[queryId] = session;

    await _sendAuditEvent(
      eventType: 'auth_check_pass',
      actorAtsign: senderAtsign,
      queryId: queryId,
      detail: 'Research query authorized for "$company"',
    );

    // Run the pipeline in a detached future so the subscription listener
    // remains responsive to other notifications.
    unawaited(_runPipeline(session));
  }

  Future<void> _runPipeline(QuerySession session) async {
    final queryId = session.queryId;
    try {
      // ── Step 1: Dispatch to Researcher ──────────────────────────────────
      session.state = SessionState.researchDispatched;
      await _sendAuditEvent(
        eventType: 'task_dispatched',
        actorAtsign: atClient.getCurrentAtSign()!,
        queryId: queryId,
        detail: 'Research task dispatched to $researcherAtsign',
        metadata: {'targetAgent': researcherAtsign},
      );

      print('[Orchestrator] Calling researcher for "${session.company}"');
      final findings = await _researcherClient.call({
        'queryId': queryId,
        'company': session.company,
        'userAtsign': session.userAtsign,
      }).timeout(const Duration(minutes: 3), onTimeout: () {
        throw TimeoutException('Researcher timed out', const Duration(minutes: 3));
      });

      session.findings = findings;
      session.state = SessionState.awaitingApproval;

      await _sendAuditEvent(
        eventType: 'findings_received',
        actorAtsign: researcherAtsign,
        queryId: queryId,
        detail: 'Findings received for "${session.company}"',
      );

      // ── Step 2: Forward findings brief to user ────────────────────────
      await _sendNotification(
        keyName: 'findings_brief',
        toAtsign: session.userAtsign,
        payload: {'type': 'findings_brief', 'queryId': queryId, ...findings},
      );
      print('[Orchestrator] Findings brief sent to ${session.userAtsign}');

      // ── Step 3: Wait for user approval (polled via _sessions) ────────
      final approvalCompleter = Completer<String>();
      _pendingApprovals[queryId] = approvalCompleter;

      final decision = await approvalCompleter.future
          .timeout(const Duration(minutes: 10), onTimeout: () => 'rejected');

      _pendingApprovals.remove(queryId);

      if (decision != 'approved') {
        session.state = SessionState.rejected;
        print('[Orchestrator] Query $queryId rejected by user');
        return;
      }

      // ── Step 4: Dispatch to Writer ─────────────────────────────────────
      session.state = SessionState.writeDispatched;
      await _sendAuditEvent(
        eventType: 'task_dispatched',
        actorAtsign: atClient.getCurrentAtSign()!,
        queryId: queryId,
        detail: 'Writing task dispatched to $writerAtsign',
        metadata: {'targetAgent': writerAtsign},
      );

      print('[Orchestrator] Calling writer for "${session.company}"');
      final report = await _writerClient.call({
        'queryId': queryId,
        'company': session.company,
        'findings': session.findings ?? {},
      }).timeout(const Duration(minutes: 5), onTimeout: () {
        throw TimeoutException('Writer timed out', const Duration(minutes: 5));
      });

      session.state = SessionState.complete;

      await _sendAuditEvent(
        eventType: 'report_delivered',
        actorAtsign: writerAtsign,
        queryId: queryId,
        detail: 'Final report delivered for "${session.company}"',
      );

      // ── Step 5: Deliver final report to user ─────────────────────────
      await _sendNotification(
        keyName: 'final_report',
        toAtsign: session.userAtsign,
        payload: {'type': 'final_report', 'queryId': queryId, ...report},
      );
      print('[Orchestrator] Final report delivered for "$queryId"');
    } catch (e) {
      session.state = SessionState.failed;
      print('[Orchestrator] Pipeline failed for $queryId: $e');
    }
  }

  // Completers waiting for user approval, keyed by queryId.
  final Map<String, Completer<String>> _pendingApprovals = {};

  Future<void> _handleApprovalDecision(AtNotification notification) async {
    final senderAtsign = notification.from;
    if (!await _authCache.isAuthorized(senderAtsign)) {
      await _sendAuditEvent(
        eventType: 'auth_check_fail',
        actorAtsign: senderAtsign,
        detail: 'Unauthorized approval_decision rejected',
      );
      return;
    }

    final payload = _decodePayload(notification.value);
    if (payload == null) return;

    final queryId = payload['queryId'] as String? ?? '';
    final decision = payload['decision'] as String? ?? 'rejected';

    await _sendAuditEvent(
      eventType: 'approval_received',
      actorAtsign: senderAtsign,
      queryId: queryId,
      detail: 'User decision: $decision for "${_sessions[queryId]?.company}"',
      metadata: {'decision': decision},
    );

    _pendingApprovals[queryId]?.complete(decision);
  }

  Future<void> _handleRevocationSignal(AtNotification notification) async {
    final senderAtsign = notification.from;
    final payload = _decodePayload(notification.value);
    final targetAtsign = payload?['targetAtsign'] as String? ?? '';

    _authCache.invalidate();

    await _sendAuditEvent(
      eventType: 'revocation_received',
      actorAtsign: senderAtsign,
      detail: 'Revocation received for $targetAtsign — cache cleared',
      metadata: {'revokedAtsign': targetAtsign},
    );

    print('[Orchestrator] Revoked $targetAtsign — auth cache cleared');
  }

  Future<void> _sendNotification({
    required String keyName,
    required String toAtsign,
    required Map<String, dynamic> payload,
  }) async {
    final key = AtKey()
      ..key = keyName
      ..namespace = 'intel'
      ..sharedWith = toAtsign
      ..sharedBy = atClient.getCurrentAtSign()!;

    await atClient.notificationService.notify(
      NotificationParams.forUpdate(key, value: jsonEncode(payload)),
      waitForFinalDeliveryStatus: false,
    );
  }

  Future<void> _sendAuditEvent({
    required String eventType,
    required String actorAtsign,
    String? queryId,
    required String detail,
    Map<String, dynamic>? metadata,
  }) async {
    print('[Audit] >> $eventType to adminAtsign=$adminAtsign');
    try {
      final eventId = const Uuid().v4();
      final event = {
        'type': 'audit_event',
        'eventId': eventId,
        'eventType': eventType,
        'actorAtsign': actorAtsign,
        'queryId': queryId,
        'detail': detail,
        'timestamp': DateTime.now().toIso8601String(),
        'metadata': metadata ?? {},
      };

      final self = atClient.getCurrentAtSign()!;
      final logKey = AtKey()
        ..key = 'audit_log'
        ..namespace = 'intel'
        ..sharedWith = adminAtsign
        ..sharedBy = self;

      // Read existing log, append new event, write back.
      List<dynamic> entries = [];
      try {
        final existing = await atClient.get(
          logKey,
          getRequestOptions: GetRequestOptions()..useRemoteAtServer = true,
        );
        if (existing.value != null) {
          entries = jsonDecode(existing.value as String) as List<dynamic>;
        }
      } catch (_) {}

      entries.add(event);
      if (entries.length > 200) entries = entries.sublist(entries.length - 200);

      await atClient.put(
        logKey,
        jsonEncode(entries),
        putRequestOptions: PutRequestOptions()..useRemoteAtServer = true,
      );

      // Also notify for real-time updates when admin view is open.
      final notifKey = AtKey()
        ..key = 'audit_event'
        ..namespace = 'intel'
        ..sharedWith = adminAtsign
        ..sharedBy = self;

      await atClient.notificationService.notify(
        NotificationParams.forUpdate(notifKey, value: jsonEncode(event)),
        waitForFinalDeliveryStatus: false,
      );
      print('[Audit] $eventType — $detail');
    } catch (e) {
      print('[Audit] Write failed ($eventType): $e');
    }
  }

  Map<String, dynamic>? _decodePayload(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      return jsonDecode(value) as Map<String, dynamic>;
    } catch (e) {
      print('[Orchestrator] Failed to decode payload: $e');
      return null;
    }
  }
}
