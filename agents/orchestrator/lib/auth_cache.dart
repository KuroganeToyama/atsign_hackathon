import 'dart:convert';
import 'package:at_client/at_client.dart';

class AuthorizationCache {
  final AtClient atClient;
  final String adminAtsign;
  final String orchestratorAtsign;

  Set<String> _whitelist = {};
  DateTime _lastFetched = DateTime.fromMillisecondsSinceEpoch(0);
  static const _ttl = Duration(seconds: 30);

  AuthorizationCache({
    required this.atClient,
    required this.adminAtsign,
    required this.orchestratorAtsign,
  });

  Future<bool> isAuthorized(String rawAtsign) async {
    final atsign = _normalize(rawAtsign);
    if (DateTime.now().difference(_lastFetched) > _ttl) {
      await _refresh();
    }
    return _whitelist.contains(atsign);
  }

  void invalidate() {
    _lastFetched = DateTime.fromMillisecondsSinceEpoch(0);
    print('[Auth] Cache invalidated — will re-fetch on next check');
  }

  Future<Map<String, dynamic>> getRegistry() async {
    try {
      final key = AtKey()
        ..key = 'authorized_agents'
        ..namespace = 'intel'
        ..sharedWith = orchestratorAtsign.toAtsign().toString()
        ..sharedBy = adminAtsign.toAtsign().toString();

      final result = await atClient.get(
        key,
        getRequestOptions: GetRequestOptions()..useRemoteAtServer = true,
      );
      if (result.value != null) {
        return Map<String, dynamic>.from(
            jsonDecode(result.value as String) as Map);
      }
    } catch (e) {
      print('[Auth] Could not fetch registry: $e');
    }
    return {'agents': {}};
  }

  Future<void> _refresh() async {
    try {
      final data = await getRegistry();
      final agents =
          Map<String, dynamic>.from((data['agents'] as Map?) ?? {});
      _whitelist = Set<String>.from(agents.keys.map(_normalize));
      _lastFetched = DateTime.now();
      print('[Auth] Registry refreshed: $_whitelist');
    } catch (e) {
      print('[Auth] Refresh failed: $e — retaining cached whitelist');
    }
  }

  String _normalize(String atsign) =>
      atsign.startsWith('@') ? atsign.toLowerCase() : '@${atsign.toLowerCase()}';
}
