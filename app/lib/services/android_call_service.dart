import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Serviço nativo do Android que mantém a chamada viva em segundo plano
/// (microfone, câmera e captura de tela). Não faz nada nas outras plataformas.
class AndroidCallService {
  static const _channel = MethodChannel('papo/call_service');
  static bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool _running = false;

  static Future<void> update({bool camera = false, bool screen = false, String text = 'Em chamada'}) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod('start', {'mic': true, 'camera': camera, 'screen': screen, 'text': text});
      _running = true;
    } catch (e) {
      debugPrint('CallService: $e');
    }
  }

  static Future<void> stop() async {
    if (!_supported || !_running) return;
    _running = false;
    try {
      await _channel.invokeMethod('stop');
    } catch (e) {
      debugPrint('CallService: $e');
    }
  }
}
