import 'package:audioplayers/audioplayers.dart';

/// Sons curtos do app (toque de chamada, entrar/sair da voz, mensagem).
class Sounds {
  final bool Function() enabled;
  Sounds(this.enabled);

  final AudioPlayer _ring = AudioPlayer(playerId: 'ring');
  final AudioPlayer _fx = AudioPlayer(playerId: 'fx');
  String? _ringing;

  Future<void> _play(String file, {double volume = 0.6}) async {
    if (!enabled()) return;
    try {
      await _fx.stop();
      await _fx.setVolume(volume);
      await _fx.play(AssetSource('sounds/$file'));
    } catch (_) {}
  }

  Future<void> join() => _play('join.wav');
  Future<void> leave() => _play('leave.wav');
  Future<void> message() => _play('message.wav', volume: 0.4);
  Future<void> mute() => _play('mute.wav', volume: 0.5);
  Future<void> unmute() => _play('unmute.wav', volume: 0.5);

  /// Toque de chamada recebida (loop) ou de "chamando..." (outgoing).
  Future<void> startRing({bool outgoing = false}) async {
    final file = outgoing ? 'calling.wav' : 'ring.wav';
    if (_ringing == file) return;
    _ringing = file;
    try {
      await _ring.stop();
      await _ring.setReleaseMode(ReleaseMode.loop);
      await _ring.setVolume(outgoing ? 0.35 : 0.8);
      await _ring.play(AssetSource('sounds/$file'));
    } catch (_) {}
  }

  Future<void> stopRing() async {
    _ringing = null;
    try {
      await _ring.stop();
    } catch (_) {}
  }
}
