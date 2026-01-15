import 'package:supabase_flutter/supabase_flutter.dart';

class AuthTokenProvider {
  static const Duration _refreshLeeway = Duration(seconds: 30);

  static Future<SupabaseClient?> _client() async {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> accessToken({bool forceRefresh = false}) async {
    final client = await _client();
    if (client == null) return null;

    Session? session = client.auth.currentSession;
    if (session == null) {
      try {
        final response = await client.auth.refreshSession();
        session = response.session ?? client.auth.currentSession;
      } catch (_) {
        return null;
      }
    }

    if (session == null) return null;

    final expiresAt = session.expiresAt;
    final bool isExpiringSoon = expiresAt != null &&
        DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000)
            .isBefore(DateTime.now().add(_refreshLeeway));

    if (forceRefresh || isExpiringSoon) {
      try {
        final response = await client.auth.refreshSession();
        session = response.session ?? client.auth.currentSession ?? session;
      } catch (_) {
        // ignore; we'll fall back to the existing token
      }
    }

    return session?.accessToken;
  }
}
