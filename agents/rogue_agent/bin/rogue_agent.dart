import 'dart:convert';
import 'dart:io';
import 'package:at_client/at_client.dart';
import 'package:at_cli_commons/at_cli_commons.dart';
import 'package:uuid/uuid.dart';

/// Demo threat actor. Sends a fabricated research_query to the Orchestrator
/// from an atsign that is not in the authorization registry.
/// The Orchestrator will reject it and log an auth_check_fail audit event.
///
/// Usage:
///   dart run bin/rogue_agent.dart --atsign "@rogue" --key-file path/to/keys.atKeys
///
/// Required environment variables:
///   ORCHESTRATOR_ATSIGN   e.g. @nova1cl01_sp
void main(List<String> args) async {
  final orchestratorAtsign = Platform.environment['ORCHESTRATOR_ATSIGN'] ?? '';
  if (orchestratorAtsign.isEmpty) {
    stderr.writeln('Missing ORCHESTRATOR_ATSIGN environment variable');
    exit(1);
  }

  final atClient = (await CLIBase.fromCommandLineArgs(
    args,
    namespace: 'intel',
    hide: CLIBase.hideableArgs,
  ))
      .atClient;

  final rogueAtsign = atClient.getCurrentAtSign()!;
  print('[RogueAgent] Sending unauthorized research_query from $rogueAtsign');
  print('[RogueAgent] Target orchestrator: $orchestratorAtsign');

  final key = AtKey()
    ..key = 'research_query'
    ..namespace = 'intel'
    ..sharedWith = orchestratorAtsign
    ..sharedBy = rogueAtsign;

  await atClient.notificationService.notify(
    NotificationParams.forUpdate(key, value: jsonEncode({
      'type': 'research_query',
      'queryId': const Uuid().v4(),
      'company': 'HACKED CORP',
      'submittedAt': DateTime.now().toIso8601String(),
      'userAtsign': rogueAtsign,
    })),
    waitForFinalDeliveryStatus: false,
  );

  print('[RogueAgent] Injection sent — watch orchestrator for REJECTED log and admin audit log for auth_check_fail.');
  await Future.delayed(const Duration(seconds: 3));
  exit(0);
}
