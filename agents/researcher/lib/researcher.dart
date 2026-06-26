import 'dart:convert';
import 'package:at_client/at_client.dart';
import 'tavily_client.dart';
import 'claude_client.dart';

class ResearcherAgent {
  final AtClient atClient;
  final String orchestratorAtsign;
  final TavilyClient tavily;
  final ClaudeClient claude;

  ResearcherAgent({
    required this.atClient,
    required this.orchestratorAtsign,
    required this.tavily,
    required this.claude,
  });

  Future<void> start() async {
    print('[Researcher] Starting as ${atClient.getCurrentAtSign()}');
    print('[Researcher] Serving requests from $orchestratorAtsign');

    AtRpc.server(
      atClient: atClient,
      baseNameSpace: 'intel',
      domainNameSpace: 'research_task',
      requestHandler: _handleRequest,
      allowList: {orchestratorAtsign.toAtsign()},
      allowAll: false,
      enableRequestMutex: false,
    ).start();

    print('[Researcher] Ready — listening for research tasks');
  }

  Future<AtRpcResp> _handleRequest(AtRpcReq request, String fromAtSign) async {
    final company = request.payload['company'] as String? ?? '';
    final queryId = request.payload['queryId'] as String? ?? '';
    print('[Researcher] Received task: "$company" (queryId: $queryId)');

    try {
      // 1. Web search
      print('[Researcher] Searching Tavily for "$company"...');
      final searchQuery =
          '$company competitive intelligence market analysis recent news';
      final results = await tavily.search(searchQuery);
      print('[Researcher] Got ${results.length} search results');

      // 2. Summarize with Claude
      print('[Researcher] Analyzing with Claude...');
      final searchSummary = results
          .take(6)
          .map((r) =>
              '- ${r['title'] ?? ''}: ${r['content'] ?? r['snippet'] ?? ''}')
          .join('\n');

      final prompt = '''You are a competitive intelligence analyst.
Analyze these search results about "$company" and produce a structured brief.

Search results:
$searchSummary

Respond ONLY with valid JSON in exactly this format (no markdown, no extra text):
{
  "company": "$company",
  "summary": "2-3 sentence executive summary of key findings",
  "keyPoints": [
    "Key competitive intelligence point 1",
    "Key competitive intelligence point 2",
    "Key competitive intelligence point 3",
    "Key competitive intelligence point 4",
    "Key competitive intelligence point 5"
  ]
}''';

      final rawResponse = await claude.complete(prompt, maxTokens: 800);

      // Extract JSON if Claude wraps in markdown code fences
      final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(rawResponse);
      final jsonStr = jsonMatch?.group(0) ?? rawResponse;
      final analysis = jsonDecode(jsonStr) as Map<String, dynamic>;

      final sources = results
          .take(5)
          .map((r) => {
                'title': r['title'] ?? '',
                'url': r['url'] ?? '',
                'snippet': _truncate(
                    (r['content'] ?? r['snippet'] ?? '').toString(), 200),
              })
          .toList();

      final findings = {
        'queryId': queryId,
        'company': company,
        'summary': analysis['summary'] ?? '',
        'keyPoints': analysis['keyPoints'] ?? [],
        'sources': sources,
        'generatedAt': DateTime.now().toIso8601String(),
        'researcherAtsign': atClient.getCurrentAtSign(),
      };

      print('[Researcher] Analysis complete for "$company"');

      return AtRpcResp(
        reqId: request.reqId,
        respType: AtRpcRespType.success,
        payload: findings,
      );
    } catch (e, st) {
      print('[Researcher] Error: $e\n$st');
      return AtRpcResp(
        reqId: request.reqId,
        respType: AtRpcRespType.error,
        payload: {'error': e.toString()},
        message: e.toString(),
      );
    }
  }

  String _truncate(String s, int max) => s.length <= max ? s : '${s.substring(0, max)}...';
}
