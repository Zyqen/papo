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
}
