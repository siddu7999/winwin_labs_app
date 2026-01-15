import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:winwin_labs_app/services/auth_token_provider.dart';

class ApiException implements Exception {
  const ApiException({this.statusCode, required this.message});

  final int? statusCode;
  final String message;

  @override
  String toString() => 'ApiException(${statusCode ?? 'unknown'}): $message';
}

class ApiClient {
  ApiClient._();
  static final ApiClient _instance = ApiClient._();
  factory ApiClient() => _instance;

  Future<_RequestContext> _prepare({bool requireAuth = true}) async {
    final baseUrl = dotenv.env['BASE_URL'];
    if (baseUrl == null || baseUrl.isEmpty) {
      throw const ApiException(message: 'BASE_URL not configured');
    }

    String? token;
    if (requireAuth) {
      token = await AuthTokenProvider.accessToken();
      if (token == null || token.isEmpty) {
        throw const ApiException(message: 'Please sign in again to continue');
      }
    }

    return _RequestContext(baseUrl: baseUrl, token: token);
  }

  Uri _resolveUri(String baseUrl, String path, Map<String, String>? queryParameters) {
    final String resolvedPath = path.startsWith('http')
        ? path
        : path.startsWith('/') ? '$baseUrl$path' : '$baseUrl/$path';
    return Uri.parse(resolvedPath).replace(queryParameters: queryParameters);
  }

  Future<http.Response> get(
    String path, {
    Map<String, String>? queryParameters,
    bool requireAuth = true,
    Map<String, String>? headers,
  }) async {
    final ctx = await _prepare(requireAuth: requireAuth);
    final uri = _resolveUri(ctx.baseUrl, path, queryParameters);
    return _handleRequest(() => http.get(uri, headers: ctx.headers(headers)));
  }

  Future<http.Response> post(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    bool requireAuth = true,
    Map<String, String>? headers,
  }) async {
    final ctx = await _prepare(requireAuth: requireAuth);
    final uri = _resolveUri(ctx.baseUrl, path, queryParameters);
    final encodedBody = _encodeBody(body);
    return _handleRequest(
      () => http.post(uri, headers: ctx.headers(headers, hasBody: encodedBody != null), body: encodedBody),
    );
  }

  Future<http.Response> put(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    bool requireAuth = true,
    Map<String, String>? headers,
  }) async {
    final ctx = await _prepare(requireAuth: requireAuth);
    final uri = _resolveUri(ctx.baseUrl, path, queryParameters);
    final encodedBody = _encodeBody(body);
    return _handleRequest(
      () => http.put(uri, headers: ctx.headers(headers, hasBody: encodedBody != null), body: encodedBody),
    );
  }

  Future<http.Response> _handleRequest(Future<http.Response> Function() action) async {
    try {
      final response = await action();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          statusCode: response.statusCode,
          message: _extractMessage(response.body) ??
              'Request failed with status ${response.statusCode}',
        );
      }
      return response;
    } on ApiException {
      rethrow;
    } on SocketException {
      throw const ApiException(message: 'Network error. Please check your connection.');
    } catch (error) {
      throw ApiException(message: 'Unexpected error: $error');
    }
  }

  String? _extractMessage(String? body) {
    if (body == null || body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return decoded['detail']?.toString() ??
            decoded['message']?.toString() ??
            decoded['error']?.toString();
      }
    } catch (_) {}
    return null;
  }

  String? _encodeBody(Object? body) {
    if (body == null) return null;
    if (body is String) return body;
    return jsonEncode(body);
  }
}

class _RequestContext {
  _RequestContext({required this.baseUrl, this.token});

  final String baseUrl;
  final String? token;

  Map<String, String> headers(Map<String, String>? overrides, {bool hasBody = false}) {
    final map = <String, String>{};
    if (hasBody) {
      map['Content-Type'] = 'application/json';
    }
    if (token != null && token!.isNotEmpty) {
      map['Authorization'] = 'Bearer $token';
    }
    if (overrides != null) {
      map.addAll(overrides);
    }
    return map;
  }
}
