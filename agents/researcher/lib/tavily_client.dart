import 'dart:convert';
import 'package:http/http.dart' as http;

class TavilyClient {
  final String apiKey;
  final http.Client _client;

  TavilyClient({required this.apiKey}) : _client = http.Client();

  Future<List<Map<String, dynamic>>> search(String query) async {
    final response = await _client.post(
      Uri.parse('https://api.tavily.com/search'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $apiKey',
      },
      body: jsonEncode({
        'query': query,
        'search_depth': 'advanced',
        'max_results': 8,
        'include_answer': true,
        'include_raw_content': false,
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('Tavily search failed ${response.statusCode}: ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final results = data['results'] as List<dynamic>? ?? [];
    return results.cast<Map<String, dynamic>>();
  }

  void close() => _client.close();
}
