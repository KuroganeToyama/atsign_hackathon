import 'package:at_client/at_client.dart';
import 'claude_client.dart';

class WriterAgent {
  final AtClient atClient;
  final String orchestratorAtsign;
  final ClaudeClient claude;

  WriterAgent({
    required this.atClient,
    required this.orchestratorAtsign,
    required this.claude,
  });

  Future<void> start() async {
    print('[Writer] Starting as ${atClient.getCurrentAtSign()}');
    print('[Writer] Serving requests from $orchestratorAtsign');

    AtRpc.server(
      atClient: atClient,
      baseNameSpace: 'intel',
      domainNameSpace: 'write_task',
      requestHandler: _handleRequest,
      allowList: {orchestratorAtsign.toAtsign()},
      allowAll: false,
      enableRequestMutex: false,
    ).start();

    print('[Writer] Ready — listening for writing tasks');
  }

  Future<AtRpcResp> _handleRequest(AtRpcReq request, String fromAtSign) async {
    final company = request.payload['company'] as String? ?? '';
    final queryId = request.payload['queryId'] as String? ?? '';
    final findings = request.payload['findings'] as Map<String, dynamic>? ?? {};

    print('[Writer] Received task: "$company" (queryId: $queryId)');

    try {
      final summary = findings['summary'] as String? ?? '';
      final keyPoints = (findings['keyPoints'] as List<dynamic>? ?? [])
          .map((e) => '- $e')
          .join('\n');
      final sources = (findings['sources'] as List<dynamic>? ?? [])
          .take(3)
          .map((s) {
            final src = s as Map<String, dynamic>;
            return '- ${src['title']}: ${src['url']}';
          })
          .join('\n');

      final prompt = '''Write a professional competitive intelligence report for "$company".

Research summary: $summary

Key findings:
$keyPoints

Sources:
$sources

Format the report in Markdown with the following sections:
# Competitive Intelligence Report: $company

## Executive Summary
## Market Position & Competitive Landscape
## Key Findings
## Opportunities & Threats
## Strategic Recommendations
## Sources

Write in a professional, analytical tone suitable for a business executive. Be specific and actionable.''';

      print('[Writer] Generating report with Claude (streaming)...');
      final reportMarkdown =
          await claude.completeStreaming(prompt, maxTokens: 2048);

      print('[Writer] Report generated (${reportMarkdown.length} chars)');

      return AtRpcResp(
        reqId: request.reqId,
        respType: AtRpcRespType.success,
        payload: {
          'queryId': queryId,
          'company': company,
          'reportMarkdown': reportMarkdown,
          'generatedAt': DateTime.now().toIso8601String(),
          'writerAtsign': atClient.getCurrentAtSign(),
        },
      );
    } catch (e, st) {
      print('[Writer] Error: $e\n$st');
      return AtRpcResp(
        reqId: request.reqId,
        respType: AtRpcRespType.error,
        payload: {'error': e.toString()},
        message: e.toString(),
      );
    }
  }
}
