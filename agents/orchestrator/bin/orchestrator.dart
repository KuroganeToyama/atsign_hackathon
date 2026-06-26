import 'dart:async';
import 'dart:io';
import 'package:at_cli_commons/at_cli_commons.dart';
import 'package:orchestrator/orchestrator.dart';

/// Usage:
///   dart run bin/orchestrator.dart -a @orchestratorAtSign -k path/to/keys.atKeys -n intel
///
/// Required environment variables:
///   RESEARCHER_ATSIGN   e.g. @researcher
///   WRITER_ATSIGN       e.g. @writer
///   ADMIN_ATSIGN        e.g. @admin
///   AUDIT_LOGGER_ATSIGN e.g. @auditlogger
void main(List<String> args) async {
  final researcherAtsign = _require('RESEARCHER_ATSIGN');
  final writerAtsign = _require('WRITER_ATSIGN');
  final adminAtsign = _require('ADMIN_ATSIGN');
  final auditLoggerAtsign = _require('AUDIT_LOGGER_ATSIGN');

  final atClient = (await CLIBase.fromCommandLineArgs(
    args,
    namespace: 'intel',
    hide: CLIBase.hideableArgs,
  ))
      .atClient;

  final agent = OrchestratorAgent(
    atClient: atClient,
    researcherAtsign: researcherAtsign,
    writerAtsign: writerAtsign,
    adminAtsign: adminAtsign,
    auditLoggerAtsign: auditLoggerAtsign,
  );

  await agent.start();

  // Keep process alive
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
