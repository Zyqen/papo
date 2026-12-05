import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart' show lkPlatformIsDesktop;
import 'package:window_manager/window_manager.dart';

/// Tela cheia de verdade: no PC a janela do Papo ocupa o monitor inteiro; no celular
/// somem as barras do sistema (e dá para deixar deitado).
class Fullscreen {
  static bool get _desktop => !kIsWeb && lkPlatformIsDesktop();
  static bool _ready = false;

  /// Chamar uma vez ao abrir o app.
  static Future<void> init() async {
    if (!_desktop) return;
    try {
      await windowManager.ensureInitialized();
      _ready = true;
    } catch (e) {
      debugPrint('Tela cheia indisponível: $e');
    }
  }

  static Future<void> enter({bool landscape = false}) async {
    try {
      if (_desktop) {
        if (_ready) await windowManager.setFullScreen(true);
      } else if (!kIsWeb) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        if (landscape) await setLandscape(true);
      }
    } catch (e) {
      debugPrint('Erro ao entrar em tela cheia: $e');
    }
  }

  /// Celular: true = deitado, false = em pé, null = livre (gira com o aparelho).
  static Future<void> setLandscape(bool? landscape) async {
    if (kIsWeb || _desktop) return;
    await SystemChrome.setPreferredOrientations(switch (landscape) {
      true => const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
      false => const [DeviceOrientation.portraitUp],
      null => const [],
    });
  }

  static Future<void> exit() async {
    try {
      if (_desktop) {
        if (_ready) await windowManager.setFullScreen(false);
      } else if (!kIsWeb) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
        await setLandscape(null);
      }
    } catch (e) {
      debugPrint('Erro ao sair da tela cheia: $e');
    }
  }
}
