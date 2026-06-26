import 'dart:convert';
import 'package:at_client/at_client.dart';
import 'package:uuid/uuid.dart';

class AuditLoggerAgent {
  final AtClient atClient;
  final String orchestratorAtsign;
  final String adminAtsign;

  AuditLoggerAgent({
    required this.atClient,
    required this.orchestratorAtsign,
    required this.adminAtsign,
  });

  Future<void> start() async {
    print('[AuditLogger] Starting as ${atClient.getCurrentAtSign()}');
    print('[AuditLogger] Receiving events from $orchestratorAtsign');
    print('[AuditLogger] Writing logs readable by $adminAtsign');

    atClient.notificationService
        .subscribe(regex: r'audit_event\.intel', shouldDecrypt: true)
        .listen(_handleAuditEvent,
            onError: (e) => print('[AuditLogger] Sub error: $e'));

    print('[AuditLogger] Ready — listening for audit events');
  }

  Future<void> _handleAuditEvent(AtNotification notification) async {
    final payload = _decode(notification.value);
    if (payload == null) return;

    final eventId = payload['eventId'] as String? ?? const Uuid().v4();
    final eventType = payload['eventType'] as String? ?? 'unknown';
    final actorAtsign = payload['actorAtsign'] as String? ?? '';
    final detail = payload['detail'] as String? ?? '';
    final timestamp = payload['timestamp'] as String? ?? DateTime.now().toIso8601String();

    print('[AuditLogger] $timestamp | $eventType | $actorAtsign | $detail');

    // Write persistent log entry on this agent's atsign, shared with admin
    final logKey = AtKey()
      ..key = 'audit_log_$eventId'
      ..namespace = 'intel'
      ..sharedWith = adminAtsign
      ..sharedBy = atClient.getCurrentAtSign()!
      ..metadata = (Metadata()..ttl = 0); // keep forever

    try {
      await atClient.put(logKey, jsonEncode(payload));
    } catch (e) {
      print('[AuditLogger] Failed to persist log entry: $e');
    }
  }

  Map<String, dynamic>? _decode(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      return jsonDecode(value) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }
}
