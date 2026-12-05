import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:papo/config.dart';
import 'package:papo/services/updater.dart';

Map<String, dynamic> release(String tag, List<String> files) => {
      'tag_name': tag,
      'draft': false,
      'prerelease': false,
      'assets': [
        for (final f in files) {'name': f, 'state': 'uploaded', 'size': 10, 'browser_download_url': 'https://exemplo/$f'},
      ],
    };

void main() {
  test('a versão do app é a mesma do pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final v = RegExp(r'^version:\s*([0-9.]+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(appVersion, v);
  });

  test('compara versões número por número', () {
    expect(isNewerVersion('1.2.0', '1.1.9'), isTrue);
    expect(isNewerVersion('v1.10.0', '1.9.3'), isTrue);
    expect(isNewerVersion('1.2.0', '1.2.0'), isFalse);
    expect(isNewerVersion('1.1.0', '1.2.0'), isFalse);
    expect(isNewerVersion('2.0', '1.9.9'), isTrue);
  });

  test('escolhe o arquivo certo para cada aparelho', () {
    final r = release('v9.0.0', ['Papo-Android.apk', 'Papo-Android-arm64.apk', 'Papo-Android-armv7.apk', 'Papo-Instalador-Windows.exe']);
    expect(pickUpdate(r, currentVersion: '1.2.0', assetNames: assetNamesFor(android: true, abi: 'arm64-v8a'))!.downloadUrl, endsWith('arm64.apk'));
    expect(pickUpdate(r, currentVersion: '1.2.0', assetNames: assetNamesFor(android: true, abi: 'armeabi-v7a'))!.downloadUrl, endsWith('armv7.apk'));
    expect(pickUpdate(r, currentVersion: '1.2.0', assetNames: assetNamesFor(android: true, abi: 'x86_64'))!.downloadUrl, endsWith('/Papo-Android.apk'));
    expect(pickUpdate(r, currentVersion: '1.2.0', assetNames: assetNamesFor(android: false))!.downloadUrl, endsWith('.exe'));
    expect(pickUpdate(r, currentVersion: '1.2.0', assetNames: assetNamesFor(android: false))!.version, '9.0.0');
  });

  test('sem novidade, arquivo faltando ou rascunho: nada para atualizar', () {
    expect(pickUpdate(release('v1.2.0', ['Papo-Instalador-Windows.exe']), currentVersion: '1.2.0', assetNames: assetNamesFor(android: false)), isNull);
    expect(pickUpdate(release('v9.0.0', ['Papo-Android.apk']), currentVersion: '1.2.0', assetNames: assetNamesFor(android: false)), isNull);
    expect(pickUpdate({...release('v9.0.0', ['Papo-Instalador-Windows.exe']), 'draft': true}, currentVersion: '1.2.0', assetNames: assetNamesFor(android: false)), isNull);
  });
}
