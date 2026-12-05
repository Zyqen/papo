import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

typedef RealtimeHandler = void Function(String type, Map<String, dynamic> data);

/// Conexão WebSocket com reconexão automática.
class Realtime {
  final String baseUrl;

  /// Sessão usada para conectar (pode ser trocada: vale na próxima reconexão).
  String token;
  final RealtimeHandler onEvent;
  final void Function(bool connected)? onStatus;

  /// Várias tentativas seguidas de reconectar falharam (ex.: a sessão foi encerrada).
  final void Function()? onTrouble;

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _reconnect;
  Timer? _ping;
  int _attempt = 0;
  bool _closed = false;
  bool connected = false;

  Realtime({required this.baseUrl, required this.token, required this.onEvent, this.onStatus, this.onTrouble});

  Uri get _wsUri {
    final u = Uri.parse(baseUrl);
    return u.replace(scheme: u.scheme == 'https' ? 'wss' : 'ws', path: '${u.path}/ws', queryParameters: {'token': token});
  }

  void connect() {
    if (_closed) return;
    _reconnect?.cancel();
    try {
      final ch = WebSocketChannel.connect(_wsUri);
      _ch = ch;
      ch.ready.then((_) {
        if (_closed || _ch != ch) return;
        _attempt = 0;
      }).catchError((_) {
        _scheduleReconnect();
      });
      _sub = ch.stream.listen(
        (raw) {
          try {
            final msg = jsonDecode(raw as String) as Map<String, dynamic>;
            final t = msg['t'] as String? ?? '';
            final d = (msg['d'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
            if (t == 'ready') {
              connected = true;
              onStatus?.call(true);
              _ping?.cancel();
              _ping = Timer.periodic(const Duration(seconds: 30), (_) => send('ping', {}));
            }
            onEvent(t, d);
          } catch (_) {}
        },
        onDone: _onLost,
        onError: (_) => _onLost(),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _onLost() {
    if (connected) {
      connected = false;
      onStatus?.call(false);
    }
    _ping?.cancel();
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_closed) return;
    _reconnect?.cancel();
    _attempt++;
    if (_attempt == 3) onTrouble?.call();
    final delay = min(15000, 500 * pow(2, min(_attempt, 5)).toInt()) + Random().nextInt(500);
    _reconnect = Timer(Duration(milliseconds: delay), () {
      _sub?.cancel();
      connect();
    });
  }

  /// Força reconectar agora (ex.: app voltou do segundo plano).
  void reconnectNow() {
    if (_closed || connected) return;
    _attempt = 0;
    _sub?.cancel();
    _ch?.sink.close();
    connect();
  }

  void send(String t, Map<String, dynamic> d) {
    if (_ch == null) return;
    try {
      _ch!.sink.add(jsonEncode({'t': t, 'd': d}));
    } catch (_) {}
  }

  void close() {
    _closed = true;
    _reconnect?.cancel();
    _ping?.cancel();
    _sub?.cancel();
    _ch?.sink.close();
    connected = false;
  }
}
