import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../domain/cloud_gateway.dart';

/// [CloudGatewayClient] over the owner's FastAPI gateway.
///
/// Every call targets `CLOUD_GATEWAY_URL` over HTTPS and maps HTTP failures
/// to [CloudGatewayException] kinds the UI can show. No provider key or
/// note content is ever logged here; the client only carries what the user
/// explicitly sends.
class HttpCloudGatewayClient implements CloudGatewayClient {
  HttpCloudGatewayClient({required String baseUrl, http.Client? client})
    : _baseUrl = _normalizeBase(baseUrl),
      _client = client ?? http.Client();

  final String _baseUrl;
  final http.Client _client;

  static String _normalizeBase(String baseUrl) {
    var trimmed = baseUrl.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Map<String, String> _authHeaders(String accessToken) => {
    'Authorization': 'Bearer $accessToken',
    'Content-Type': 'application/json',
  };

  Map<String, String> get _jsonHeaders => {'Content-Type': 'application/json'};

  Future<Map<String, Object?>> _sendJson(
    Future<http.Response> Function() request,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const CloudGatewayException(
        CloudGatewayErrorKind.network,
        'The cloud gateway took too long to respond.',
      );
    } on SocketException {
      throw const CloudGatewayException(
        CloudGatewayErrorKind.network,
        'Could not reach the cloud gateway. Check your connection.',
      );
    } on http.ClientException {
      throw const CloudGatewayException(
        CloudGatewayErrorKind.network,
        'Could not reach the cloud gateway. Check your connection.',
      );
    }

    Map<String, Object?> body = const {};
    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, Object?>) {
          body = decoded;
        }
      } catch (_) {
        body = const {};
      }
    }

    final status = response.statusCode;
    if (status >= 200 && status < 300) {
      return body;
    }

    final detail = body['detail'] is String ? body['detail'] as String : null;
    final kind = switch (status) {
      400 => CloudGatewayErrorKind.auth,
      401 => CloudGatewayErrorKind.auth,
      402 => CloudGatewayErrorKind.credits,
      403 => CloudGatewayErrorKind.consent,
      429 => CloudGatewayErrorKind.rateLimited,
      502 => CloudGatewayErrorKind.provider,
      >= 500 => CloudGatewayErrorKind.server,
      _ => CloudGatewayErrorKind.unknown,
    };
    throw CloudGatewayException(kind, detail);
  }

  @override
  Future<OtpRequestResult> requestOtp(String email) async {
    final body = await _sendJson(
      () => _client.post(
        Uri.parse('$_baseUrl/v1/auth/otp/request'),
        headers: _jsonHeaders,
        body: jsonEncode({'email': email}),
      ),
    );
    return OtpRequestResult.fromJson(body);
  }

  @override
  Future<CloudSession> verifyOtp(String email, String code) async {
    final body = await _sendJson(
      () => _client.post(
        Uri.parse('$_baseUrl/v1/auth/otp/verify'),
        headers: _jsonHeaders,
        body: jsonEncode({'email': email, 'code': code}),
      ),
    );
    return CloudSession.fromJson(body);
  }

  @override
  Future<CloudSession> refresh(String refreshToken) async {
    final body = await _sendJson(
      () => _client.post(
        Uri.parse('$_baseUrl/v1/auth/refresh'),
        headers: _jsonHeaders,
        body: jsonEncode({'refresh_token': refreshToken}),
      ),
    );
    return CloudSession.fromJson(body);
  }

  @override
  Future<void> logout(String refreshToken) async {
    await _sendJson(
      () => _client.post(
        Uri.parse('$_baseUrl/v1/auth/logout'),
        headers: _jsonHeaders,
        body: jsonEncode({'refresh_token': refreshToken}),
      ),
    );
  }

  @override
  Future<CloudAccount> me(String accessToken) async {
    final body = await _sendJson(
      () => _client.get(
        Uri.parse('$_baseUrl/v1/me'),
        headers: _authHeaders(accessToken),
      ),
    );
    return CloudAccount.fromJson(body);
  }

  @override
  Future<CloudAccount> setConsent(String accessToken, bool granted) async {
    final body = await _sendJson(
      () => _client.put(
        Uri.parse('$_baseUrl/v1/me/consent'),
        headers: _authHeaders(accessToken),
        body: jsonEncode({'granted': granted}),
      ),
    );
    return CloudAccount.fromJson(body);
  }

  @override
  Future<CloudUsage> usage(String accessToken) async {
    final body = await _sendJson(
      () => _client.get(
        Uri.parse('$_baseUrl/v1/usage'),
        headers: _authHeaders(accessToken),
      ),
    );
    return CloudUsage.fromJson(body);
  }

  @override
  Future<CloudAiResult> summarize(
    String accessToken, {
    required String text,
    String? title,
  }) async {
    final payload = <String, Object?>{'text': text};
    if (title != null && title.isNotEmpty) {
      payload['title'] = title;
    }
    final body = await _sendJson(
      () => _client.post(
        Uri.parse('$_baseUrl/v1/ai/summarize'),
        headers: _authHeaders(accessToken),
        body: jsonEncode(payload),
      ),
    );
    return CloudAiResult.fromJson(body);
  }

  @override
  Future<CloudAiResult> complete(String accessToken, String text) async {
    final body = await _sendJson(
      () => _client.post(
        Uri.parse('$_baseUrl/v1/ai/complete'),
        headers: _authHeaders(accessToken),
        body: jsonEncode({'text': text}),
      ),
    );
    return CloudAiResult.fromJson(body);
  }

  void dispose() => _client.close();
}
