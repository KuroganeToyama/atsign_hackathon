import 'dart:async';
import 'dart:io';
import 'package:at_cli_commons/at_cli_commons.dart';
import 'package:audit_logger/audit_logger.dart';

/// Usage:
///   dart run bin/audit_logger.dart -a @auditLoggerAtSign -k path/to/keys.atKeys -n intel
///
/// Required environment variables:
///   ORCHESTRATOR_ATSIGN   e.g. @orchestrator
///   ADMIN_ATSIGN          e.g. @admin
void main(List<String> args) async {
  final orchestratorAtsign = _require('ORCHESTRATOR_ATSIGN');
  final adminAtsign = _require('ADMIN_ATSIGN');

  final atClient = (await CLIBase.fromCommandLineArgs(
    args,
    namespace: 'intel',
    hide: CLIBase.hideableArgs,
  ))
      .atClient;

  final agent = AuditLoggerAgent(
    atClient: atClient,
    orchestratorAtsign: orchestratorAtsign,
    adminAtsign: adminAtsign,
  );

  await agent.start();
  await Completer<void>().future;
}

String _require(String name) {
  final v = Platform.environment[name];
  if (v == null || v.isEmpty) {
    stderr.writeln('Missing required environment variable: $name');
    exit(1);
  }
  return v;
}
