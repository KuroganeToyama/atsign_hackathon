import 'dart:convert';
import 'package:http/http.dart' as http;

class ClaudeClient {
  final String apiKey;
  static const _model = 'claude-sonnet-4-6';
  static const _apiUrl = 'https://api.anthropic.com/v1/messages';
  final http.Client _client;

  ClaudeClient({required this.apiKey}) : _client = http.Client();

  /// Non-streaming call for researcher analysis/summarization.
  Future<String> complete(String prompt, {int maxTokens = 1024}) async {
    final response = await _client.post(
      Uri.parse(_apiUrl),
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': apiKey,
        'anthropic-version': '2023-06-01',
      },
      body: jsonEncode({
        'model': _model,
        'max_tokens': maxTokens,
        'messages': [
          {'role': 'user', 'content': prompt}
        ],
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('Claude API error ${response.statusCode}: ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final content = data['content'] as List<dynamic>;
    return content.first['text'] as String;
  }

  /// Streaming call for writer report generation.
  /// Buffers all SSE chunks and returns the complete text.
  Future<String> completeStreaming(String prompt, {int maxTokens = 2048}) async {
    final request = http.Request('POST', Uri.parse(_apiUrl));
    request.headers.addAll({
      'Content-Type': 'application/json',
      'x-api-key': apiKey,
      'anthropic-version': '2023-06-01',
    });
    request.body = jsonEncode({
      'model': _model,
      'max_tokens': maxTokens,
      'stream': true,
      'messages': [
        {'role': 'user', 'content': prompt}
      ],
    });

    final streamedResponse = await _client.send(request);

    if (streamedResponse.statusCode != 200) {
      final body = await streamedResponse.stream.bytesToString();
      throw Exception('Claude streaming error ${streamedResponse.statusCode}: $body');
    }

    final buffer = StringBuffer();
    await for (final chunk
        in streamedResponse.stream.transform(utf8.decoder)) {
      for (final line in chunk.split('\n')) {
        if (!line.startsWith('data: ') || line.contains('[DONE]')) continue;
        try {
          final data = jsonDecode(line.substring(6)) as Map<String, dynamic>;
          if (data['type'] == 'content_block_delta') {
            final delta = data['delta'] as Map<String, dynamic>?;
            buffer.write(delta?['text'] ?? '');
          }
        } catch (_) {
          // Skip malformed SSE lines
        }
      }
    }

    return buffer.toString();
  }

  void close() => _client.close();
}
