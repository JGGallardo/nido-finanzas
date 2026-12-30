import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'api_config.dart';
import 'transport.dart';

class ApiException implements Exception {
  const ApiException(this.status, this.code, this.message);
  final int status;
  final String code, message;
  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({http.Client? client, String? baseUrl})
    : _client = client ?? createTransport(),
      baseUrl = baseUrl ?? ApiConfig.resolvedBaseUrl;
  final http.Client _client;
  final String baseUrl;
  final _vault = const FlutterSecureStorage();
  String? _token;
  bool _restored = false;
  int _generation = 0;
  void Function()? onUnauthorized;
  void close() => _client.close();
  Future<void> remember(Map<String, dynamic> data) async {
    _generation++;
    if (kIsWeb || data['access_token'] == null) return;
    _token = data['access_token'] as String;
    _restored = true;
    await _vault.write(key: 'nido_session', value: _token);
  }

  Future<void> forget() async {
    _generation++;
    _token = null;
    _restored = true;
    if (!kIsWeb) await _vault.delete(key: 'nido_session');
  }

  Future<Map<String, dynamic>> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    if (!kIsWeb && !_restored) {
      _token = await _vault.read(key: 'nido_session');
      _restored = true;
    }
    final generation = _generation;
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    request.headers.addAll({
      'Content-Type': 'application/json',
      'X-Nido-Request': '1',
      'X-Nido-Client': kIsWeb ? 'web' : 'native',
      if (!kIsWeb && _token != null) 'Authorization': 'Bearer $_token',
    });
    if (method != 'GET') request.body = jsonEncode(body ?? {});
    try {
      final response = await http.Response.fromStream(
        await _client.send(request),
      ).timeout(const Duration(seconds: 25));
      final value = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode >= 400) {
        final error = ApiException(
          response.statusCode,
          value['error'] as String? ?? 'REQUEST_FAILED',
          value['message'] as String? ?? 'No pudimos completar la solicitud.',
        );
        if (response.statusCode == 401 &&
            error.code == 'UNAUTHENTICATED' &&
            generation == _generation) {
          onUnauthorized?.call();
        }
        throw error;
      }
      return value;
    } on ApiException {
      rethrow;
    } on Object {
      throw const ApiException(
        0,
        'CONNECTION_ERROR',
        'No pudimos conectar con tu familia. Revisá la conexión e intentá nuevamente.',
      );
    }
  }
}
