import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

String? _cached;

/// Nome deste aparelho para a lista "Aparelhos conectados"
/// (ex.: "Android · Samsung SM-A515F", "Windows · PC-DA-SALA", "iPhone").
Future<String> deviceName() async {
  if (_cached != null) return _cached!;
  var name = 'Papo';
  try {
    if (kIsWeb) {
      name = 'Navegador';
    } else if (Platform.isAndroid) {
      final model = await const MethodChannel('papo/device').invokeMethod<String>('model');
      name = model == null || model.trim().isEmpty ? 'Android' : 'Android · ${model.trim()}';
    } else if (Platform.isIOS) {
      name = 'iPhone';
    } else {
      final os = Platform.isWindows ? 'Windows' : (Platform.isMacOS ? 'Mac' : 'Linux');
      final host = Platform.localHostname.trim();
      name = host.isEmpty || host == 'localhost' ? os : '$os · $host';
    }
  } catch (_) {
    if (!kIsWeb) name = Platform.operatingSystem;
  }
  return _cached = name.length > 60 ? name.substring(0, 60) : name;
}
