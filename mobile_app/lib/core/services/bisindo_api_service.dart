import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../features/translation/models/translation_models.dart';
import '../config/app_config.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  const ApiException(this.message, {this.statusCode});
  @override
  String toString() => message;
}

class BisindoApiService {
  final String baseUrl;
  final String wsUrl;
  final Duration timeout;
  final http.Client _client;

  BisindoApiService({
    String? baseUrl,
    String? wsUrl,
    this.timeout = const Duration(seconds: 12),
    http.Client? client,
  })  : baseUrl = _normalizeBase(baseUrl ?? AppConfig.apiBaseUrl),
        wsUrl = wsUrl ?? _defaultWsUrl(baseUrl ?? AppConfig.apiBaseUrl),
        _client = client ?? http.Client();

  static String _defaultWsUrl(String base) {
    if (AppConfig.wsUrl.isNotEmpty) return AppConfig.wsUrl;
    final uri = Uri.parse(_normalizeBase(base));
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '$scheme://${uri.host}$port${uri.path}/ws/translate';
  }

  static String _normalizeBase(String v) {
    var s = v.trim();
    if (s.endsWith('/')) s = s.substring(0, s.length - 1);
    return s;
  }

  Map<String, String> get _headers => const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Future<GlossToTextResult> glossToText(
    List<String> glosses, {
    String expression = 'netral',
  }) async {
    if (glosses.isEmpty) {
      throw const ApiException('Daftar gloss tidak boleh kosong.');
    }
    final uri = Uri.parse('$baseUrl/translate/gloss-to-text');
    try {
      final response = await _client
          .post(
            uri,
            headers: _headers,
            body: jsonEncode({'glosses': glosses, 'expression': expression}),
          )
          .timeout(timeout);
      final body = _decode(response);
      _ensureSuccess(response.statusCode, body);
      return GlossToTextResult.fromJson(body);
    } on TimeoutException {
      throw const ApiException('Koneksi ke server timeout. Cek jaringan/backend.');
    } on http.ClientException {
      throw const ApiException('Tidak bisa terhubung ke server.');
    }
  }

  Future<TextToGlossResult> textToGloss(String spokenText) async {
    final text = spokenText.trim();
    if (text.length < 2) {
      throw const ApiException('Teks terlalu pendek.');
    }
    final uri = Uri.parse('$baseUrl/translate/text-to-gloss');
    try {
      final response = await _client
          .post(uri, headers: _headers, body: jsonEncode({'spoken_text': text}))
          .timeout(timeout);
      final body = _decode(response);
      _ensureSuccess(response.statusCode, body);
      return TextToGlossResult.fromJson(body);
    } on TimeoutException {
      throw const ApiException('Koneksi ke server timeout. Cek jaringan/backend.');
    } on http.ClientException {
      throw const ApiException('Tidak bisa terhubung ke server.');
    }
  }

  WebSocketChannel connectWebSocket() {
    return WebSocketChannel.connect(Uri.parse(wsUrl));
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      throw const ApiException('Format respons server tidak valid.');
    } catch (_) {
      throw ApiException(
        'Respons server tidak valid (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
  }

  void _ensureSuccess(int statusCode, Map<String, dynamic> body) {
    if (statusCode >= 200 && statusCode < 300 && body['success'] == true) return;
    final msg = (body['error'] ?? body['message'] ?? 'Permintaan gagal.').toString();
    throw ApiException(msg, statusCode: statusCode);
  }

  void dispose() {
    _client.close();
  }
}
