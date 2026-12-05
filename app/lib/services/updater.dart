import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

/// Uma versão nova do Papo publicada no GitHub.
class AppUpdate {
  final String version;
  final String downloadUrl;
  final int size;
  const AppUpdate(this.version, this.downloadUrl, this.size);
}

/// "1.10.0" > "1.9.3"? (compara número por número)
bool isNewerVersion(String candidate, String current) {
  List<int> parts(String v) => v.replaceFirst(RegExp(r'^v'), '').split(RegExp(r'[.+-]')).take(3).map((p) => int.tryParse(p) ?? 0).toList();
  final a = parts(candidate), b = parts(current);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Nome do arquivo certo para este aparelho na página de downloads.
/// [abi] é o processador do Android (ex.: arm64-v8a).
List<String> assetNamesFor({required bool android, String abi = ''}) {
  if (!android) return const ['Papo-Instalador-Windows.exe'];
  return [
    if (abi.startsWith('arm64')) 'Papo-Android-arm64.apk',
    if (abi.startsWith('armeabi')) 'Papo-Android-armv7.apk',
    'Papo-Android.apk', // serve em qualquer celular
  ];
}

/// Escolhe, na resposta do GitHub (release mais nova), a versão e o arquivo deste aparelho.
AppUpdate? pickUpdate(Map<String, dynamic> release, {required String currentVersion, required List<String> assetNames}) {
  final tag = (release['tag_name'] ?? '') as String;
  if (tag.isEmpty || release['draft'] == true || release['prerelease'] == true) return null;
  final version = tag.replaceFirst(RegExp(r'^v'), '');
  if (!isNewerVersion(version, currentVersion)) return null;
  final assets = (release['assets'] as List? ?? const []).cast<Map<String, dynamic>>();
  for (final name in assetNames) {
    for (final a in assets) {
      if (a['name'] == name && a['state'] != 'starter' && a['browser_download_url'] is String) {
        return AppUpdate(version, a['browser_download_url'] as String, (a['size'] ?? 0) as int);
      }
    }
  }
  return null; // os arquivos ainda estão subindo: tenta de novo mais tarde
}

/// Procura versões novas na página de downloads (GitHub Releases), baixa e instala.
/// Funciona no Android (o celular pede para confirmar "Atualizar") e no Windows
/// (instala sozinho e abre o Papo de novo).
class Updater {
  static const _channel = MethodChannel('papo/update');

  static bool get supported => !kIsWeb && updateRepo.isNotEmpty && (Platform.isAndroid || Platform.isWindows);

  /// Devolve a versão nova, se houver. Erros de rede = sem atualização.
  static Future<AppUpdate?> check() async {
    if (!supported) return null;
    try {
      final res = await http.get(
        Uri.parse('https://api.github.com/repos/$updateRepo/releases/latest'),
        headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Papo-app'},
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      final abi = Platform.isAndroid ? (await _channel.invokeMethod<String>('abi') ?? '') : '';
      return pickUpdate(
        jsonDecode(res.body) as Map<String, dynamic>,
        currentVersion: appVersion,
        assetNames: assetNamesFor(android: Platform.isAndroid, abi: abi),
      );
    } catch (_) {
      return null;
    }
  }

  /// Baixa a versão nova (mostrando o progresso de 0 a 1) e abre a instalação.
  static Future<void> downloadAndInstall(AppUpdate update, {void Function(double progress)? onProgress}) async {
    final dir = Platform.isAndroid ? Directory((await _channel.invokeMethod<String>('cacheDir'))!) : Directory.systemTemp;
    final name = Platform.isAndroid ? 'papo-${update.version}.apk' : 'Papo-Instalador-${update.version}.exe';
    final file = File('${dir.path}${Platform.pathSeparator}$name');

    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(update.downloadUrl)));
      if (res.statusCode != 200) throw HttpException('download falhou (${res.statusCode})');
      final total = res.contentLength ?? update.size;
      final sink = file.openWrite();
      var got = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress?.call(got / total);
      }
      await sink.close();
      if (total > 0 && got != total) throw const HttpException('download incompleto');
    } finally {
      client.close();
    }

    if (Platform.isAndroid) {
      await _channel.invokeMethod('install', {'path': file.path});
    } else {
      // O instalador fecha o Papo, atualiza sem perguntar nada e abre o Papo de novo.
      await Process.start(file.path, ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'], mode: ProcessStartMode.detached);
      exit(0);
    }
  }
}
