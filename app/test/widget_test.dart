import 'package:flutter_test/flutter_test.dart';
import 'package:papo/config.dart';
import 'package:papo/services/api.dart';
import 'package:papo/services/settings.dart';
import 'package:papo/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('normaliza endereço do servidor', () {
    expect(normalizeServerUrl('192.168.0.10:8080'), 'http://192.168.0.10:8080');
    expect(normalizeServerUrl('localhost:8080/'), 'http://localhost:8080');
    expect(normalizeServerUrl('papo.exemplo.com'), 'https://papo.exemplo.com');
    expect(normalizeServerUrl('http://papo.exemplo.com'), 'http://papo.exemplo.com');
  });

  test('o app já vem com o servidor configurado, e dá para trocar', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = AppSettings();
    await settings.load();
    final app = AppState(settings);

    // Instalação nova: usa o servidor que vem no app (sem tela de endereço).
    expect(defaultServerUrl, isNotEmpty);
    expect(app.serverUrl, normalizeServerUrl(defaultServerUrl));

    // "Trocar servidor": mostra a tela para digitar outro endereço.
    app.forgetServer();
    expect(app.serverUrl, isNull);

    // Endereço escolhido pela pessoa fica salvo.
    settings.serverUrl = 'http://192.168.0.10:8080';
    expect(app.serverUrl, 'http://192.168.0.10:8080');
  });

  test('quem usava o servidor do PC de casa passa sozinho para o servidor do app', () async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'http://192.168.2.110:8080', 'token': 'antigo'});
    final settings = AppSettings();
    await settings.load();
    final app = AppState(settings);

    app.moveToBuiltInServer();
    expect(app.serverUrl, normalizeServerUrl(defaultServerUrl));
    expect(settings.token, isNull);

    // Só uma vez: um endereço escolhido depois em "Trocar servidor" fica valendo.
    settings.serverUrl = 'http://192.168.0.10:8080';
    app.moveToBuiltInServer();
    expect(app.serverUrl, 'http://192.168.0.10:8080');
  });

  test('um servidor na internet escolhido pela pessoa não é trocado', () async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://papo.outrogrupo.com', 'token': 't'});
    final settings = AppSettings();
    await settings.load();
    final app = AppState(settings);

    app.moveToBuiltInServer();
    expect(app.serverUrl, 'https://papo.outrogrupo.com');
    expect(settings.token, 't');
  });

  test('reconhece endereços que só funcionam em casa', () {
    for (final u in ['http://localhost:8080', 'http://127.0.0.1:8080', 'http://192.168.2.110:8080', 'http://10.0.0.5:8080', 'http://172.20.1.2', 'http://meupc.local:8080']) {
      expect(isHomeNetworkServerUrl(u), isTrue, reason: u);
    }
    for (final u in ['https://papo.yagop2709.workers.dev', 'https://8.8.8.8', 'http://172.32.0.1', 'https://papo.site.com']) {
      expect(isHomeNetworkServerUrl(u), isFalse, reason: u);
    }
  });
}
