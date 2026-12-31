import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'provider.dart';

/// HTTP adapter for a user-configured free AI endpoint.
///
/// The endpoint must accept a POST request containing:
/// {
///   "instruction": "...",
///   "projectContext": {...},
///   "commandCatalog": [...]
/// }
///
/// It must return the StudioCommandPlan JSON object directly.
/// No paid AI service or API key is hard-coded in this file.
class HttpStudioAiProvider implements StudioAiProvider {
  HttpStudioAiProvider({
    required this.endpoint,
    this.bearerToken,
    this.timeout = const Duration(seconds: 60),
    HttpClient? client,
  }) : _client = client ?? HttpClient(),
       _ownsClient = client == null {
    if (endpoint.scheme != 'https' && endpoint.scheme != 'http') {
      throw ArgumentError.value(
        endpoint,
        'endpoint',
        'AI endpoint must use HTTP or HTTPS.',
      );
    }
    if (endpoint.host.isEmpty) {
      throw ArgumentError.value(endpoint, 'endpoint', 'Endpoint host is required.');
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Timeout must be positive.');
    }
  }

  final Uri endpoint;
  final String? bearerToken;
  final Duration timeout;
  final HttpClient _client;
  final bool _ownsClient;

  static const int _maximumResponseBytes = 1024 * 1024;

  @override
  Future<String> createPlan({
    required String instruction,
    required Map<String, dynamic> projectContext,
    required List<Map<String, dynamic>> commandCatalog,
  }) async {
    final cleanInstruction = instruction.trim();
    if (cleanInstruction.isEmpty || cleanInstruction.length > 12000) {
      throw ArgumentError('Instruction length must be 1..12000 characters.');
    }

    final request = await _client.postUrl(endpoint).timeout(timeout);
    request.headers
      ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8')
      ..set(HttpHeaders.acceptHeader, 'application/json');

    final token = bearerToken?.trim();
    if (token != null && token.isNotEmpty) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }

    request.write(jsonEncode(<String, dynamic>{
      'instruction': cleanInstruction,
      'projectContext': projectContext,
      'commandCatalog': commandCatalog,
    }));

    final response = await request.close().timeout(timeout);
    final bytes = BytesBuilder(copy: false);
    var received = 0;

    await for (final chunk in response.timeout(timeout)) {
      received += chunk.length;
      if (received > _maximumResponseBytes) {
        throw const FormatException('AI response exceeds the 1 MB safety limit.');
      }
      bytes.add(chunk);
    }

    final body = utf8.decode(bytes.takeBytes(), allowMalformed: false).trim();

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final safeBody = body.length > 500 ? body.substring(0, 500) : body;
      throw HttpException(
        'AI endpoint returned HTTP ${response.statusCode}: $safeBody',
        uri: endpoint,
      );
    }

    if (body.isEmpty) {
      throw const FormatException('AI endpoint returned an empty response.');
    }

    // Validate that the response is JSON before passing it to StudioAiAgent.
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'AI endpoint must return a StudioCommandPlan JSON object directly.',
      );
    }

    return body;
  }

  /// Call when this provider is no longer used.
  /// Injected HttpClient instances remain owned by the caller.
  void close() {
    if (_ownsClient) {
      _client.close(force: true);
    }
  }
}
