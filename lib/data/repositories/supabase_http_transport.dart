/// Concrete cross-platform HTTP transport for Supabase PostgREST, Auth,
/// Atomic RPCs, and Edge Functions (`DEVELOPMENT` & `PRODUCTION` modes).
///
/// Works identically on Flutter Web PWA and Android APK using `package:http`.
/// Never accepts or sends `service_role` credentials.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'supabase_repositories.dart';

class HttpSupabaseTransport implements SupabaseTransport {
  HttpSupabaseTransport({
    required String baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  })  : _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _client = client ?? http.Client();

  final String _baseUrl;
  final http.Client _client;
  final Duration timeout;

  Uri _buildUri(String path, [Map<String, String>? query]) {
    final normalized = path.startsWith('/') ? path : '/$path';
    final base = Uri.parse('$_baseUrl$normalized');
    if (query == null || query.isEmpty) return base;
    return base.replace(queryParameters: query);
  }

  dynamic _decodeBody(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return raw;
    }
  }

  @override
  Future<SupabaseHttpResponse> getJson(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
  }) async {
    final res = await _client
        .get(_buildUri(path, query), headers: headers)
        .timeout(timeout);
    return SupabaseHttpResponse(
      statusCode: res.statusCode,
      data: _decodeBody(res.body),
    );
  }

  @override
  Future<SupabaseHttpResponse> postJson(
    String path, {
    required Map<String, dynamic> body,
    Map<String, String>? headers,
  }) async {
    final res = await _client
        .post(
          _buildUri(path),
          headers: headers,
          body: jsonEncode(body),
        )
        .timeout(timeout);
    return SupabaseHttpResponse(
      statusCode: res.statusCode,
      data: _decodeBody(res.body),
    );
  }
}
