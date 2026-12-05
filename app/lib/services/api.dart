import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final int status;
  final String message;
  final String? code;
  ApiException(this.status, this.message, [this.code]);
  @override
  String toString() => message;
}

/// Normaliza o que a pessoa digitou ("192.168.0.5:8080", "papo.site.com") para uma URL.
String normalizeServerUrl(String input) {
  var s = input.trim();
  if (s.isEmpty) return s;
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  if (!s.startsWith('http://') && !s.startsWith('https://')) {
    final host = s.split('/').first.split(':').first;
    final isLocal = host == 'localhost' ||
        RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(host) ||
        host.endsWith('.local') ||
        s.contains(':');
    s = '${isLocal ? 'http' : 'https'}://$s';
  }
  return s;
}

/// Endereço que só funciona dentro de casa (o PC da pessoa ou a rede Wi-Fi).
bool isHomeNetworkServerUrl(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  if (host == 'localhost' || host == '::1' || host == '0.0.0.0' || host.endsWith('.local')) return true;
  final ip = RegExp(r'^(\d+)\.(\d+)\.\d+\.\d+$').firstMatch(host);
  if (ip == null) return false;
  final a = int.parse(ip.group(1)!), b = int.parse(ip.group(2)!);
  return a == 127 || a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31) || (a == 169 && b == 254);
}

/// Limite de tamanho de arquivo do servidor (MAX_UPLOAD_MB, padrão 50).
const maxUploadBytes = 50 * 1024 * 1024;

class Api {
  String baseUrl;
  String? token;
  final http.Client _client = http.Client();

  /// Chamado quando o servidor diz que a sessão deste aparelho não vale mais
  /// (desconectado em outro aparelho, senha trocada...).
  void Function()? onUnauthorized;

  Api(this.baseUrl, {this.token});

  Uri uri(String path, [Map<String, String>? query]) => Uri.parse('$baseUrl$path').replace(queryParameters: query);

  /// URL completa para arquivos enviados ("/uploads/x.png" -> "http://servidor/uploads/x.png").
  String fileUrl(String path) => path.startsWith('http') ? path : '$baseUrl$path';

  Map<String, String> get _headers => {
        if (token != null) 'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  Future<dynamic> _handle(http.Response res, {bool authed = false}) async {
    dynamic data;
    if (res.body.isNotEmpty) {
      try {
        data = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        data = null;
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return data;
    final err = data is Map ? data['error'] : null;
    final code = err is Map ? err['code'] as String? : null;
    if (res.statusCode == 401 && authed && code == 'unauthorized') onUnauthorized?.call();
    throw ApiException(
      res.statusCode,
      err is Map ? (err['message'] ?? 'Erro ${res.statusCode}').toString() : 'Erro ${res.statusCode} no servidor.',
      err is Map ? err['code'] as String? : null,
    );
  }

  Future<dynamic> _send(Future<http.Response> Function() fn) async {
    final authed = token != null;
    try {
      final res = await fn().timeout(const Duration(seconds: 20));
      return await _handle(res, authed: authed);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException(0, 'Sem conexão com o servidor. Verifique sua internet e o endereço do servidor.');
    }
  }

  Future<dynamic> get(String path, [Map<String, String>? query]) => _send(() => _client.get(uri(path, query), headers: _headers));
  Future<dynamic> post(String path, [Object? body]) =>
      _send(() => _client.post(uri(path), headers: _headers, body: jsonEncode(body ?? {})));
  Future<dynamic> patch(String path, [Object? body]) =>
      _send(() => _client.patch(uri(path), headers: _headers, body: jsonEncode(body ?? {})));
  Future<dynamic> delete(String path) => _send(() => _client.delete(uri(path), headers: _headers));

  Future<Map<String, dynamic>> health() async => (await get('/api/health')) as Map<String, dynamic>;

  Future<Map<String, dynamic>> upload(Uint8List bytes, String filename, String mime) async {
    final res = await _send(() => _client.post(
          uri('/api/uploads'),
          headers: {
            if (token != null) 'Authorization': 'Bearer $token',
            'Content-Type': mime,
            'X-Filename': Uri.encodeComponent(filename),
          },
          body: bytes,
        ));
    return res as Map<String, dynamic>;
  }
}

String mimeFromName(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'mp4' => 'video/mp4',
    'webm' => 'video/webm',
    'mov' => 'video/quicktime',
    'mp3' => 'audio/mpeg',
    'ogg' => 'audio/ogg',
    'wav' => 'audio/wav',
    'm4a' => 'audio/mp4',
    'pdf' => 'application/pdf',
    'txt' => 'text/plain',
    'zip' => 'application/zip',
    _ => 'application/octet-stream',
  };
}
