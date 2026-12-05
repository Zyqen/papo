import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// Preferências salvas no aparelho.
class AppSettings extends ChangeNotifier {
  late SharedPreferences _p;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
  }

  String? get serverUrl => _p.getString('serverUrl');
  set serverUrl(String? v) => _set('serverUrl', v);

  /// Já passou para o servidor que vem no app (feito uma vez só).
  bool get movedToBuiltInServer => _p.getBool('movedToBuiltInServer') ?? false;
  set movedToBuiltInServer(bool v) => _set('movedToBuiltInServer', v);

  /// Já perguntamos se a pessoa quer cadastrar e-mail (por conta).
  bool askedEmail(String userId) => _p.getBool('askedEmail_$userId') ?? false;
  void setAskedEmail(String userId) => _set('askedEmail_$userId', true);

  /// Já perguntamos se a pessoa quer confirmar o e-mail (por conta).
  bool askedVerify(String userId) => _p.getBool('askedVerify_$userId') ?? false;
  void setAskedVerify(String userId) => _set('askedVerify_$userId', true);

  String? get token => _p.getString('token');
  set token(String? v) => _set('token', v);

  /// Contas guardadas neste aparelho (a primeira é a usada por último).
  List<SavedAccount> get accounts {
    final raw = _p.getString('accounts');
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List).map((a) => SavedAccount.fromJson((a as Map).cast<String, dynamic>())).toList();
    } catch (_) {
      return const [];
    }
  }

  set accounts(List<SavedAccount> v) => _set('accounts', v.isEmpty ? null : jsonEncode(v.map((a) => a.toJson()).toList()));

  // ---- voz ----
  bool get noiseSuppression => _p.getBool('noiseSuppression') ?? true;
  set noiseSuppression(bool v) => _set('noiseSuppression', v);
  bool get echoCancellation => _p.getBool('echoCancellation') ?? true;
  set echoCancellation(bool v) => _set('echoCancellation', v);
  bool get autoGain => _p.getBool('autoGain') ?? true;
  set autoGain(bool v) => _set('autoGain', v);

  /// voice (64 kbps, voz limpa) | music (128 kbps, sem filtros)
  String get micMode => _p.getString('micMode') ?? 'voice';
  set micMode(String v) => _set('micMode', v);

  String? get audioInputId => _p.getString('audioInputId');
  set audioInputId(String? v) => _set('audioInputId', v);
  String? get audioOutputId => _p.getString('audioOutputId');
  set audioOutputId(String? v) => _set('audioOutputId', v);
  String? get videoInputId => _p.getString('videoInputId');
  set videoInputId(String? v) => _set('videoInputId', v);

  bool get sounds => _p.getBool('sounds') ?? true;
  set sounds(bool v) => _set('sounds', v);

  // ---- vídeo ----
  /// 360 | 540 | 720 | 1080
  int get cameraQuality => _p.getInt('cameraQuality') ?? 720;
  set cameraQuality(int v) => _set('cameraQuality', v);

  /// p720_30 | p1080_30 | p1080_60 | p1440_30 | p1440_60 | p2160_30
  String get screenQuality => _p.getString('screenQuality') ?? 'p1080_30';
  set screenQuality(String v) => _set('screenQuality', v);

  /// vp8 | h264 | vp9 | av1
  String get videoCodec => _p.getString('videoCodec') ?? 'vp8';
  set videoCodec(String v) => _set('videoCodec', v);

  bool get screenAudio => _p.getBool('screenAudio') ?? true;
  set screenAudio(bool v) => _set('screenAudio', v);

  // ---- estado pessoal ----
  bool get selfMuted => _p.getBool('selfMuted') ?? false;
  set selfMuted(bool v) => _set('selfMuted', v);
  bool get selfDeafened => _p.getBool('selfDeafened') ?? false;
  set selfDeafened(bool v) => _set('selfDeafened', v);

  double userVolume(String userId) => _p.getDouble('vol_$userId') ?? 1.0;
  void setUserVolume(String userId, double v) => _set('vol_$userId', v);

  void _set(String key, Object? v) {
    if (v == null) {
      _p.remove(key);
    } else if (v is String) {
      _p.setString(key, v);
    } else if (v is bool) {
      _p.setBool(key, v);
    } else if (v is int) {
      _p.setInt(key, v);
    } else if (v is double) {
      _p.setDouble(key, v);
    }
    notifyListeners();
  }
}
