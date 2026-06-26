import 'dart:async';
import 'dart:io';
import 'package:at_cli_commons/at_cli_commons.dart';
import 'package:researcher/researcher.dart';
import 'package:researcher/tavily_client.dart';
import 'package:researcher/claude_client.dart';

/// Usage:
///   dart run bin/researcher.dart -a @researcherAtSign -k path/to/keys.atKeys -n intel
///
/// Required environment variables:
///   ORCHESTRATOR_ATSIGN   e.g. @orchestrator
///   TAVILY_API_KEY
///   CLAUDE_API_KEY
void main(List<String> args) async {
  final orchestratorAtsign = _require('ORCHESTRATOR_ATSIGN');
  final tavilyKey = _require('TAVILY_API_KEY');
  final claudeKey = _require('CLAUDE_API_KEY');

  final atClient = (await CLIBase.fromCommandLineArgs(
    args,
    namespace: 'intel',
    hide: CLIBase.hideableArgs,
  ))
      .atClient;

  final agent = ResearcherAgent(
    atClient: atClient,
    orchestratorAtsign: orchestratorAtsign,
    tavily: TavilyClient(apiKey: tavilyKey),
    claude: ClaudeClient(apiKey: claudeKey),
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
