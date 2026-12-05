import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../config.dart';
import '../models.dart';
import '../services/api.dart';
import '../services/device_name.dart';
import '../services/realtime.dart';
import '../services/settings.dart';
import '../services/sounds.dart';

/// Mensagens de um canal (carregadas sob demanda).
class ChannelFeed extends ChangeNotifier {
  final String channelId;
  ChannelFeed(this.channelId);

  final List<Message> messages = [];
  bool loading = false;
  bool loaded = false;
  bool hasMore = true;
  String? error;

  void touch() => notifyListeners();

  void upsert(Message m) {
    if (m.nonce != null) {
      final i = messages.indexWhere((x) => x.pending && x.nonce == m.nonce);
      if (i >= 0) {
        messages[i] = m;
        notifyListeners();
        return;
      }
    }
    final existing = messages.indexWhere((x) => x.id == m.id);
    if (existing >= 0) {
      messages[existing] = m;
    } else {
      // mantém ordenado por id (ids são ordenáveis por tempo)
      var idx = messages.length;
      while (idx > 0 && !messages[idx - 1].pending && messages[idx - 1].id.compareTo(m.id) > 0) {
        idx--;
      }
      messages.insert(idx, m);
    }
    notifyListeners();
  }

  void remove(String id) {
    messages.removeWhere((m) => m.id == id);
    notifyListeners();
  }
}

class AppState extends ChangeNotifier {
  final AppSettings settings;
  late final Sounds sounds = Sounds(() => settings.sounds && (me?.statusPref ?? 'online') != 'dnd');

  AppState(this.settings);

  Api? api;
  Realtime? _rt;
  SelfUser? me;
  bool booting = true;
  bool realtimeConnected = false;
  String? bootError;

  /// Por que a conta saiu sozinha (mostrado na tela de entrar). null = saiu porque quis.
  String? signedOutReason;

  /// Avisado quando a conta sai deste aparelho (para encerrar a chamada).
  VoidCallback? onSignedOut;

  /// Quantas contas dá para guardar no aparelho.
  static const maxAccounts = 5;

  /// Está na tela de entrar para adicionar mais uma conta (as outras continuam salvas).
  bool addingAccount = false;

  /// Nome de usuário para já vir preenchido na tela de entrar.
  String? loginPrefill;

  List<SavedAccount> get savedAccounts => settings.accounts;

  /// Contas salvas que dá para abrir agora (a sessão ainda vale), menos a aberta.
  List<SavedAccount> get otherAccounts => savedAccounts.where((a) => a.id != me?.id).toList();

  final Map<String, Friend> friends = {};
  final Map<String, String> presences = {};
  final Map<String, Channel> dms = {};
  final List<Server> servers = [];
  final Map<String, VoiceState> voiceStates = {};
  final Map<String, Map<String, DateTime>> typing = {};
  final Map<String, ChannelFeed> _feeds = {};
  final List<IncomingCall> incomingCalls = [];

  /// Canal aberto na tela agora (para marcar como lido).
  String? activeChannelId;
  bool appInForeground = true;

  // Navegação: null = início (amigos/conversas)
  String? selectedServerId;
  final Map<String, String> lastChannelByServer = {};
  String? selectedDmId;

  /// Eventos de chamada repassados ao CallController.
  void Function(String type, Map<String, dynamic> data)? onCallEvent;
  VoidCallback? onRealtimeReady;

  Timer? _typingSweep;

  // ---------------------------------------------------------------------------
  // Inicialização / sessão
  // ---------------------------------------------------------------------------
  /// Endereço do servidor em uso. Sem nada salvo, é o servidor que já vem no app
  /// (config.dart). null = a pessoa pediu para escolher outro (tela "Bem-vindo").
  String? get serverUrl {
    final saved = settings.serverUrl;
    if (saved == null) return defaultServerUrl.isEmpty ? null : normalizeServerUrl(defaultServerUrl);
    return saved.isEmpty ? null : saved;
  }
  bool get loggedIn => me != null;

  /// Quem usava o servidor no PC de casa (versões até 1.1.0) passa sozinho
  /// para o servidor que vem no app. Acontece uma vez só: se depois a pessoa
  /// escolher outro endereço em "Trocar servidor", ele fica valendo.
  void moveToBuiltInServer() {
    if (defaultServerUrl.isEmpty || settings.movedToBuiltInServer) return;
    final saved = settings.serverUrl;
    if (saved != null && (saved.isEmpty || isHomeNetworkServerUrl(saved))) {
      settings.serverUrl = null;
      settings.token = null; // a conta do servidor antigo não vale no novo
    }
    settings.movedToBuiltInServer = true;
  }

  Future<void> init() async {
    booting = true;
    notifyListeners();
    moveToBuiltInServer();
    final url = serverUrl;
    final token = settings.token;
    if (url != null && token != null) {
      api = _newApi(url, token: token);
      try {
        await _bootstrap();
        unawaited(_refreshSession());
      } on ApiException catch (e) {
        if (e.status == 401) {
          // A sessão acabou (ex.: desconectada em outro aparelho): a conta fica na
          // lista, mas pede a senha de novo.
          final acc = settings.accounts.where((a) => a.token == token).firstOrNull;
          if (acc != null) {
            _saveAccount(acc.withToken(null));
            loginPrefill = acc.username;
            signedOutReason = 'Sua sessão acabou. Entre de novo para continuar.';
          }
          settings.token = null;
          api!.token = null;
          me = null;
        } else {
          bootError = e.message;
        }
      }
    } else if (url != null) {
      api = _newApi(url);
    }
    booting = false;
    notifyListeners();
  }

  Future<void> retryBoot() => init();

  Future<Map<String, dynamic>> checkServer(String input) async {
    final url = normalizeServerUrl(input);
    final probe = Api(url);
    final info = await probe.health();
    if (info['name'] != 'Papo') throw ApiException(0, 'Esse endereço não é um servidor Papo.');
    settings.serverUrl = url;
    api = _newApi(url);
    notifyListeners();
    return info;
  }

  /// Abre a tela para digitar outro endereço de servidor.
  void forgetServer() {
    logout();
    settings.accounts = const []; // as contas eram do outro servidor
    settings.serverUrl = '';
    api = null;
    notifyListeners();
  }

  Api _newApi(String url, {String? token}) => Api(url, token: token)..onUnauthorized = _sessionEnded;

  /// O servidor recusou a sessão deste aparelho: volta para a tela de entrar.
  void _sessionEnded() {
    final m = me;
    if (m == null) return;
    _saveAccount(SavedAccount.of(m, null)); // continua na lista, mas precisa da senha
    loginPrefill = m.username;
    _signOut(reason: 'Sua conta foi desconectada deste aparelho. Entre de novo para continuar.');
  }

  // ---------------------------------------------------------------------------
  // Várias contas
  // ---------------------------------------------------------------------------
  void _saveAccount(SavedAccount acc, {bool toFront = false}) {
    final list = [...settings.accounts];
    final i = list.indexWhere((a) => a.id == acc.id);
    if (i >= 0 && !toFront) {
      list[i] = acc;
    } else {
      if (i >= 0) list.removeAt(i);
      list.insert(0, acc);
    }
    settings.accounts = list.take(maxAccounts).toList();
  }

  /// Guarda (ou atualiza) a conta aberta agora na lista do aparelho.
  void _rememberAccount({bool toFront = false}) {
    final m = me;
    final t = api?.token;
    if (m != null && t != null) _saveAccount(SavedAccount.of(m, t), toFront: toFront);
  }

  /// Tira uma conta (que não é a aberta) do aparelho, encerrando a sessão dela.
  void removeAccount(SavedAccount acc) {
    if (acc.id == me?.id) return logout();
    final url = serverUrl;
    if (acc.token != null && url != null) unawaited(Api(url, token: acc.token).post('/api/auth/logout').catchError((_) => null));
    settings.accounts = settings.accounts.where((a) => a.id != acc.id).toList();
    notifyListeners();
  }

  /// Troca para outra conta guardada. Se a sessão dela acabou, abre a tela de entrar
  /// com o usuário já preenchido.
  Future<void> switchAccount(SavedAccount acc) async {
    if (acc.id == me?.id) return;
    _rememberAccount();
    final url = serverUrl;
    if (url == null) return;
    _clearSession();
    addingAccount = false;
    signedOutReason = null;
    loginPrefill = acc.username;
    if (acc.token == null) {
      settings.token = null;
      api = _newApi(url);
      notifyListeners();
      return;
    }
    booting = true;
    notifyListeners();
    settings.token = acc.token;
    api = _newApi(url, token: acc.token);
    try {
      await _bootstrap();
      unawaited(_refreshSession());
    } on ApiException catch (e) {
      if (e.status == 401) {
        _saveAccount(acc.withToken(null));
        settings.token = null;
        api!.token = null;
        me = null;
        signedOutReason = 'A sessão de @${acc.username} acabou. Entre de novo para continuar.';
      } else {
        bootError = e.message;
      }
    }
    booting = false;
    notifyListeners();
  }

  /// Vai para a tela de entrar para adicionar outra conta (esta continua salva).
  bool startAddingAccount() {
    if (savedAccounts.length >= maxAccounts && savedAccounts.any((a) => a.id == me?.id)) return false;
    _rememberAccount();
    _clearSession();
    settings.token = null;
    api?.token = null;
    addingAccount = true;
    signedOutReason = null;
    loginPrefill = null;
    notifyListeners();
    return true;
  }

  /// Desistiu de adicionar: volta para a última conta usada.
  Future<void> cancelAddingAccount() async {
    addingAccount = false;
    final back = savedAccounts.where((a) => a.token != null).firstOrNull;
    if (back != null) {
      await switchAccount(back);
    } else {
      notifyListeners();
    }
  }

  /// Entra na conta. Se ela tiver verificação em 2 etapas, devolve o que falta
  /// (o código) em vez de entrar.
  Future<TwoFactorChallenge?> login(String username, String password) async {
    final res = await api!.post('/api/auth/login', {
      'username': username,
      'password': password,
      'device': await deviceName(),
    }) as Map<String, dynamic>;
    final challenge = TwoFactorChallenge.fromResponse(res);
    if (challenge != null) return challenge;
    await _afterAuth(res);
    return null;
  }

  /// Segunda etapa: código do app autenticador, do e-mail ou de recuperação.
  Future<void> completeTwoFactor(String ticket, String code) async {
    final res = await api!.post('/api/auth/2fa', {'ticket': ticket, 'code': code.trim(), 'device': await deviceName()}) as Map<String, dynamic>;
    await _afterAuth(res);
  }

  /// Manda de novo o código por e-mail. Devolve o e-mail (escondido).
  Future<String> resendTwoFactorCode(String ticket) async {
    final res = await api!.post('/api/auth/2fa/resend', {'ticket': ticket}) as Map<String, dynamic>;
    return (res['email'] ?? '') as String;
  }

  Future<void> register(String username, String displayName, String password, {required String email}) async {
    final res = await api!.post('/api/auth/register', {
      'username': username,
      'displayName': displayName,
      'password': password,
      'email': email,
      'device': await deviceName(),
    }) as Map<String, dynamic>;
    await _afterAuth(res);
  }

  /// "Esqueci a senha": pede o código por e-mail. Devolve o e-mail (escondido) para onde foi.
  Future<String> requestPasswordCode(String login) async {
    final res = await api!.post('/api/auth/forgot', {'login': login.trim()}) as Map<String, dynamic>;
    return (res['email'] ?? '') as String;
  }

  /// Confere o código do e-mail, troca a senha e já entra na conta (ou devolve a
  /// segunda etapa, se a conta tiver verificação em 2 etapas).
  Future<TwoFactorChallenge?> resetPassword(String login, String code, String newPassword) async {
    final res = await api!.post('/api/auth/reset', {
      'login': login.trim(),
      'code': code.trim(),
      'password': newPassword,
      'device': await deviceName(),
    }) as Map<String, dynamic>;
    final challenge = TwoFactorChallenge.fromResponse(res);
    if (challenge != null) return challenge;
    await _afterAuth(res);
    return null;
  }

  /// Renova a sessão sem pedir senha (a sessão vale 1 ano a partir de cada abertura do app).
  Future<void> _refreshSession() async {
    try {
      final res = await api!.post('/api/auth/refresh', {'device': await deviceName()}) as Map<String, dynamic>;
      _useToken(res['token']);
    } catch (_) {
      // Sem problema: a sessão atual continua valendo.
    }
  }

  Future<void> _afterAuth(Map<String, dynamic> res) async {
    signedOutReason = null;
    addingAccount = false;
    loginPrefill = null;
    final token = res['token'] as String;
    settings.token = token;
    api!.token = token;
    await _bootstrap();
    notifyListeners();
  }

  Future<void> _bootstrap() async {
    final results = await Future.wait([
      api!.get('/api/me'),
      api!.get('/api/friends'),
      api!.get('/api/dms'),
      api!.get('/api/servers'),
    ]);
    me = SelfUser.fromJson(results[0] as Map<String, dynamic>);
    friends
      ..clear()
      ..addEntries((results[1] as List).map((f) {
        final fr = Friend.fromJson(f as Map<String, dynamic>);
        return MapEntry(fr.user.id, fr);
      }));
    dms
      ..clear()
      ..addEntries((results[2] as List).map((c) {
        final ch = Channel.fromJson(c as Map<String, dynamic>);
        return MapEntry(ch.id, ch);
      }));
    servers
      ..clear()
      ..addAll((results[3] as List).map((s) => Server.fromJson(s as Map<String, dynamic>)));
    bootError = null;
    _rememberAccount(toFront: true);
    _connectRealtime();
    _typingSweep?.cancel();
    _typingSweep = Timer.periodic(const Duration(seconds: 2), (_) => _sweepTyping());
  }

  void _connectRealtime() {
    _rt?.close();
    _rt = Realtime(
      baseUrl: api!.baseUrl,
      token: api!.token!,
      onEvent: _onEvent,
      onStatus: (c) {
        realtimeConnected = c;
        notifyListeners();
      },
      // Não consegue reconectar: confere se a sessão ainda vale (se não valer, sai).
      onTrouble: () => api?.get('/api/me').catchError((_) => null),
    )..connect();
  }

  void reconnectRealtimeIfNeeded() => _rt?.reconnectNow();

  /// Sai da conta neste aparelho (e avisa o servidor, que tira o aparelho da lista).
  /// A conta sai também da lista de contas salvas.
  void logout() {
    final a = api;
    if (a?.token != null) unawaited(a!.post('/api/auth/logout').catchError((_) => null));
    final id = me?.id;
    if (id != null) settings.accounts = settings.accounts.where((x) => x.id != id).toList();
    loginPrefill = null;
    _signOut();
  }

  void _signOut({String? reason}) {
    _clearSession();
    signedOutReason = reason;
    addingAccount = false;
    settings.token = null;
    api?.token = null;
    notifyListeners();
  }

  /// Fecha a conta aberta neste app (conexão, conversas, chamada), sem mexer nas salvas.
  void _clearSession() {
    onSignedOut?.call();
    if (incomingCalls.isNotEmpty) sounds.stopRing();
    _rt?.close();
    _rt = null;
    _typingSweep?.cancel();
    me = null;
    friends.clear();
    presences.clear();
    dms.clear();
    servers.clear();
    voiceStates.clear();
    typing.clear();
    _feeds.clear();
    incomingCalls.clear();
    selectedServerId = null;
    selectedDmId = null;
    lastChannelByServer.clear();
    activeChannelId = null;
    realtimeConnected = false;
    bootError = null;
  }

  void send(String t, Map<String, dynamic> d) => _rt?.send(t, d);

  // ---------------------------------------------------------------------------
  // Consultas
  // ---------------------------------------------------------------------------
  String presenceOf(String userId) {
    if (userId == me?.id) {
      final p = me!.statusPref;
      return p == 'invisible' ? 'offline' : (realtimeConnected ? p : 'offline');
    }
    return presences[userId] ?? 'offline';
  }

  Server? serverById(String? id) => id == null ? null : servers.where((s) => s.id == id).firstOrNull;

  Channel? channelById(String? id) {
    if (id == null) return null;
    final dm = dms[id];
    if (dm != null) return dm;
    for (final s in servers) {
      for (final c in s.channels) {
        if (c.id == id) return c;
      }
    }
    return null;
  }

  List<Channel> get sortedDms {
    final list = dms.values.toList();
    list.sort((a, b) => (b.lastMessageId ?? b.id).compareTo(a.lastMessageId ?? a.id));
    return list;
  }

  List<Friend> friendsWith(String status) {
    final list = friends.values.where((f) => f.status == status).toList();
    list.sort((a, b) => a.user.displayName.toLowerCase().compareTo(b.user.displayName.toLowerCase()));
    return list;
  }

  int get pendingIncoming => friends.values.where((f) => f.status == 'incoming').length;
  int get unreadDmCount => dms.values.where((c) => c.unread).length;

  List<VoiceState> voiceIn(String channelId) {
    final list = voiceStates.values.where((v) => v.channelId == channelId).toList();
    list.sort((a, b) => a.joinedAt.compareTo(b.joinedAt));
    return list;
  }

  User? userById(String id) {
    if (me?.id == id) return me;
    final f = friends[id];
    if (f != null) return f.user;
    for (final dm in dms.values) {
      if (dm.recipient?.id == id) return dm.recipient;
    }
    for (final s in servers) {
      for (final m in s.members) {
        if (m.user.id == id) return m.user;
      }
    }
    return null;
  }

  List<String> typingIn(String channelId) {
    final map = typing[channelId];
    if (map == null) return const [];
    final now = DateTime.now();
    return map.entries.where((e) => now.difference(e.value).inSeconds < 6).map((e) => e.key).toList();
  }

  ChannelFeed feed(String channelId) => _feeds.putIfAbsent(channelId, () => ChannelFeed(channelId));

  // ---------------------------------------------------------------------------
  // Navegação
  // ---------------------------------------------------------------------------
  void selectHome() {
    selectedServerId = null;
    notifyListeners();
  }

  void selectServer(String id) {
    selectedServerId = id;
    final s = serverById(id);
    if (s != null && !lastChannelByServer.containsKey(id)) {
      final first = s.textChannels.firstOrNull;
      if (first != null) lastChannelByServer[id] = first.id;
    }
    notifyListeners();
  }

  void selectServerChannel(String serverId, String channelId) {
    selectedServerId = serverId;
    lastChannelByServer[serverId] = channelId;
    notifyListeners();
  }

  void selectDm(String? dmId) {
    selectedServerId = null;
    selectedDmId = dmId;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Mensagens
  // ---------------------------------------------------------------------------
  Future<void> loadMessages(String channelId, {bool older = false}) async {
    final f = feed(channelId);
    if (f.loading) return;
    if (older && (!f.hasMore || f.messages.isEmpty)) return;
    if (!older && f.loaded) return;
    f.loading = true;
    f.error = null;
    f.touch();
    try {
      final before = older ? f.messages.firstWhere((m) => !m.pending, orElse: () => f.messages.first).id : null;
      final list = await api!.get('/api/channels/$channelId/messages', {
        'limit': '50',
        'before': ?before,
      }) as List;
      final msgs = list.map((m) => Message.fromJson(m as Map<String, dynamic>)).toList();
      if (older) {
        f.messages.insertAll(0, msgs.where((m) => !f.messages.any((x) => x.id == m.id)));
      } else {
        final pending = f.messages.where((m) => m.pending).toList();
        final live = f.messages.where((m) => !m.pending && !msgs.any((x) => x.id == m.id)).toList();
        f.messages
          ..clear()
          ..addAll(msgs)
          ..addAll(live)
          ..addAll(pending);
        f.messages.sort((a, b) => a.pending == b.pending ? a.id.compareTo(b.id) : (a.pending ? 1 : -1));
      }
      f.hasMore = msgs.length >= 50;
      f.loaded = true;
    } on ApiException catch (e) {
      f.error = e.message;
    } finally {
      f.loading = false;
      f.touch();
    }
  }

  Future<void> sendMessage(String channelId, String content, {List<Attachment> attachments = const [], String? replyToId}) async {
    final nonce = '${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(9999)}';
    final f = feed(channelId);
    final local = Message(
      id: 'pending-$nonce',
      channelId: channelId,
      author: me!,
      content: content,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      attachments: attachments,
      nonce: nonce,
      pending: true,
    );
    f.messages.add(local);
    f.touch();
    try {
      final res = await api!.post('/api/channels/$channelId/messages', {
        'content': content,
        'nonce': nonce,
        if (attachments.isNotEmpty) 'attachments': attachments.map((a) => a.toJson()).toList(),
        'replyTo': ?replyToId,
      });
      final msg = Message.fromJson(res as Map<String, dynamic>);
      f.upsert(msg);
      _bumpChannel(channelId, msg.id, read: true);
    } catch (e) {
      local.failed = true;
      local.pending = true;
      f.touch();
      rethrow;
    }
  }

  void discardFailed(Message m) {
    feed(m.channelId).remove(m.id);
  }

  Future<void> editMessage(Message m, String content) async {
    final res = await api!.patch('/api/messages/${m.id}', {'content': content});
    feed(m.channelId).upsert(Message.fromJson(res as Map<String, dynamic>));
  }

  Future<void> deleteMessage(Message m) async {
    await api!.delete('/api/messages/${m.id}');
    feed(m.channelId).remove(m.id);
  }

  Future<Attachment> uploadFile(Uint8List bytes, String name, {int? width, int? height}) async {
    final mime = mimeFromName(name);
    final res = await api!.upload(bytes, name, mime);
    return Attachment(
      url: res['url'] as String,
      name: (res['name'] ?? name) as String,
      type: (res['type'] ?? mime) as String,
      size: (res['size'] ?? bytes.length) as int,
      width: width,
      height: height,
    );
  }

  final Map<String, DateTime> _lastTypingSent = {};
  void sendTyping(String channelId) {
    final last = _lastTypingSent[channelId];
    if (last != null && DateTime.now().difference(last).inMilliseconds < 3000) return;
    _lastTypingSent[channelId] = DateTime.now();
    send('typing', {'channelId': channelId});
  }

  Future<void> markRead(String channelId) async {
    final c = channelById(channelId);
    if (c == null || !c.unread) return;
    c.lastReadId = c.lastMessageId;
    notifyListeners();
    try {
      await api!.post('/api/channels/$channelId/read', {'messageId': c.lastMessageId});
    } catch (_) {}
  }

  void _bumpChannel(String channelId, String messageId, {bool read = false}) {
    final c = channelById(channelId);
    if (c == null) return;
    if (c.lastMessageId == null || messageId.compareTo(c.lastMessageId!) > 0) c.lastMessageId = messageId;
    if (read) c.lastReadId = c.lastMessageId;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Amigos e conversas
  // ---------------------------------------------------------------------------
  Future<String> addFriend(String username) async {
    final res = await api!.post('/api/friends', {'username': username}) as Map<String, dynamic>;
    final f = Friend.fromJson(res);
    friends[f.user.id] = f;
    notifyListeners();
    return f.status;
  }

  Future<void> acceptFriend(String userId) async {
    final res = await api!.post('/api/friends/$userId/accept') as Map<String, dynamic>;
    final f = Friend.fromJson(res);
    friends[f.user.id] = f;
    notifyListeners();
  }

  Future<void> removeFriend(String userId) async {
    await api!.delete('/api/friends/$userId');
    friends.remove(userId);
    notifyListeners();
  }

  Future<Channel> openDm(String userId) async {
    final existing = dms.values.where((c) => c.recipient?.id == userId).firstOrNull;
    if (existing != null) return existing;
    final res = await api!.post('/api/dms', {'userId': userId}) as Map<String, dynamic>;
    final c = Channel.fromJson(res);
    dms[c.id] = c;
    notifyListeners();
    return c;
  }

  // ---------------------------------------------------------------------------
  // Salas
  // ---------------------------------------------------------------------------
  void _putServer(Server s) {
    final i = servers.indexWhere((x) => x.id == s.id);
    if (i >= 0) {
      servers[i] = s;
    } else {
      servers.add(s);
    }
    notifyListeners();
  }

  Future<Server> createServer(String name, {String? iconUrl}) async {
    final res = await api!.post('/api/servers', {'name': name, 'iconUrl': ?iconUrl}) as Map<String, dynamic>;
    final s = Server.fromJson(res);
    _putServer(s);
    return s;
  }

  Future<Server> joinServer(String code) async {
    final res = await api!.post('/api/servers/join', {'inviteCode': code}) as Map<String, dynamic>;
    final s = Server.fromJson(res);
    _putServer(s);
    return s;
  }

  Future<void> updateServer(String id, {String? name, String? iconUrl}) async {
    final res = await api!.patch('/api/servers/$id', {'name': ?name, 'iconUrl': ?iconUrl});
    _putServer(Server.fromJson(res as Map<String, dynamic>));
  }

  Future<void> deleteServer(String id) async {
    await api!.delete('/api/servers/$id');
    _removeServer(id);
  }

  Future<void> leaveServer(String id) async {
    await api!.post('/api/servers/$id/leave');
    _removeServer(id);
  }

  Future<void> kickMember(String serverId, String userId) async {
    await api!.delete('/api/servers/$serverId/members/$userId');
  }

  Future<String> regenerateInvite(String serverId) async {
    final res = await api!.post('/api/servers/$serverId/invite') as Map<String, dynamic>;
    final code = res['inviteCode'] as String;
    serverById(serverId)?.inviteCode = code;
    notifyListeners();
    return code;
  }

  Future<Channel> createChannel(String serverId, String name, String type) async {
    final res = await api!.post('/api/servers/$serverId/channels', {'name': name, 'type': type}) as Map<String, dynamic>;
    final c = Channel.fromJson(res);
    final s = serverById(serverId);
    if (s != null && !s.channels.any((x) => x.id == c.id)) {
      s.channels = [...s.channels, c];
      notifyListeners();
    }
    return c;
  }

  Future<void> updateChannel(String id, {String? name, String? topic}) async {
    await api!.patch('/api/channels/$id', {'name': ?name, 'topic': ?topic});
  }

  Future<void> deleteChannel(String id) async {
    await api!.delete('/api/channels/$id');
  }

  void _removeServer(String id) {
    servers.removeWhere((s) => s.id == id);
    if (selectedServerId == id) selectedServerId = null;
    lastChannelByServer.remove(id);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Perfil
  // ---------------------------------------------------------------------------
  /// Perfil completo de alguém (com capa e desde quando está no Papo).
  Future<User> fetchUser(String id) async => User.fromJson((await api!.get('/api/users/$id')) as Map<String, dynamic>);

  Future<void> updateProfile(Map<String, dynamic> changes) async {
    final res = await api!.patch('/api/me', changes) as Map<String, dynamic>;
    // Trocar a senha encerra as outras sessões e devolve uma nova para este aparelho.
    me = SelfUser.fromJson(res);
    _useToken(res['token']);
    _rememberAccount();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Segurança
  // ---------------------------------------------------------------------------
  void _applySelf(Map<String, dynamic> res) {
    if (res['id'] is String) {
      me = SelfUser.fromJson(res);
      _rememberAccount();
    }
    notifyListeners();
  }

  Future<SecurityInfo> securityInfo() async => SecurityInfo.fromJson(await api!.get('/api/me/security') as Map<String, dynamic>);

  /// Manda o código para confirmar o e-mail. Devolve o e-mail (escondido), ou null se já estava confirmado.
  Future<String?> sendEmailCode() async {
    final res = await api!.post('/api/me/email/send-code') as Map<String, dynamic>;
    if (res['alreadyVerified'] == true) {
      await refreshMe();
      return null;
    }
    return (res['email'] ?? '') as String;
  }

  Future<void> verifyEmail(String code) async => _applySelf(await api!.post('/api/me/email/verify', {'code': code.trim()}) as Map<String, dynamic>);

  Future<void> refreshMe() async => _applySelf(await api!.get('/api/me') as Map<String, dynamic>);

  /// App autenticador, passo 1: devolve (chave, link otpauth://) para o QR code.
  Future<(String, String)> startTotpSetup(String password) async {
    final res = await api!.post('/api/me/2fa/totp/setup', {'password': password}) as Map<String, dynamic>;
    return (res['secret'] as String, res['uri'] as String);
  }

  /// App autenticador, passo 2: confere o primeiro código e liga. Devolve os códigos de recuperação.
  Future<List<String>> enableTotp(String code) async {
    final res = await api!.post('/api/me/2fa/totp/enable', {'code': code.trim()}) as Map<String, dynamic>;
    _applySelf(res);
    return (res['backupCodes'] as List).cast<String>();
  }

  /// Liga a verificação por e-mail. Devolve os códigos de recuperação.
  Future<List<String>> enableEmailTwoFactor(String password) async {
    final res = await api!.post('/api/me/2fa/email/enable', {'password': password}) as Map<String, dynamic>;
    _applySelf(res);
    return (res['backupCodes'] as List).cast<String>();
  }

  Future<void> disableTwoFactor(String password) async =>
      _applySelf(await api!.post('/api/me/2fa/disable', {'password': password}) as Map<String, dynamic>);

  Future<List<String>> newBackupCodes(String password) async {
    final res = await api!.post('/api/me/2fa/backup-codes', {'password': password}) as Map<String, dynamic>;
    return (res['backupCodes'] as List).cast<String>();
  }

  Future<List<DeviceSession>> deviceSessions() async =>
      (await api!.get('/api/me/sessions') as List).map((s) => DeviceSession.fromJson(s as Map<String, dynamic>)).toList();

  Future<void> disconnectDevice(String id) async => api!.delete('/api/me/sessions/${Uri.encodeComponent(id)}');

  /// Desconecta todos os outros aparelhos (este continua, com uma sessão nova).
  Future<void> disconnectOtherDevices() async {
    final res = await api!.post('/api/me/sessions/logout-others') as Map<String, dynamic>;
    _useToken(res['token']);
  }

  void _useToken(Object? token) {
    if (token is String && token.isNotEmpty) {
      settings.token = token;
      api!.token = token;
      _rt?.token = token; // a conexão em tempo real continua; ao reconectar usa a nova
      _rememberAccount();
    }
  }

  // ---------------------------------------------------------------------------
  // Chamadas recebidas
  // ---------------------------------------------------------------------------
  void dismissIncoming(String channelId, {bool decline = false}) {
    incomingCalls.removeWhere((c) => c.channelId == channelId);
    if (decline) send('call.decline', {'channelId': channelId});
    if (incomingCalls.isEmpty) sounds.stopRing();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Eventos em tempo real
  // ---------------------------------------------------------------------------
  void _sweepTyping() {
    var changed = false;
    final now = DateTime.now();
    for (final map in typing.values) {
      final before = map.length;
      map.removeWhere((_, t) => now.difference(t).inSeconds >= 6);
      if (map.length != before) changed = true;
    }
    if (changed) notifyListeners();
  }

  void _applyUserUpdate(User u) {
    final f = friends[u.id];
    if (f != null) friends[u.id] = Friend(u, f.status);
    for (final dm in dms.values) {
      if (dm.recipient?.id == u.id) dm.recipient = u;
    }
    for (final s in servers) {
      s.members = s.members.map((m) => m.user.id == u.id ? m.copyWithUser(u) : m).toList();
    }
    for (final feed in _feeds.values) {
      var touched = false;
      for (final m in feed.messages) {
        if (m.author.id == u.id) {
          m.author = u;
          touched = true;
        }
      }
      if (touched) feed.touch();
    }
  }

  void _onEvent(String t, Map<String, dynamic> d) {
    switch (t) {
      case 'ready':
        presences
          ..clear()
          ..addAll((d['presences'] as Map? ?? {}).cast<String, String>());
        voiceStates.clear();
        for (final v in (d['voiceStates'] as List? ?? [])) {
          final vs = VoiceState.fromJson(v as Map<String, dynamic>);
          voiceStates[vs.userId] = vs;
        }
        incomingCalls
          ..clear()
          ..addAll((d['calls'] as List? ?? []).map((c) => IncomingCall.fromJson(c as Map<String, dynamic>)));
        if (incomingCalls.isNotEmpty) sounds.startRing();
        // Ao reconectar, recarrega o que pode ter mudado enquanto estava offline.
        _refreshAfterReconnect();
        onRealtimeReady?.call();
        break;

      case 'presence':
        presences[d['userId'] as String] = d['status'] as String;
        break;

      case 'self.update':
        me = SelfUser.fromJson(d);
        _rememberAccount(); // nome e foto atualizados na lista de contas
        break;

      case 'session.revoked':
        // Confere antes de sair: se a sessão deste aparelho ainda vale (ex.: acabou de
        // ganhar uma nova), só reconecta. Se não vale, o servidor responde 401 e sai.
        api?.get('/api/me').catchError((_) => null);
        return;

      case 'user.update':
        _applyUserUpdate(User.fromJson(d));
        break;

      case 'friend.update':
        final f = Friend.fromJson(d);
        final wasIncoming = friends[f.user.id]?.status;
        friends[f.user.id] = f;
        if (f.status == 'incoming' && wasIncoming != 'incoming') sounds.message();
        break;

      case 'friend.remove':
        friends.remove(d['userId']);
        break;

      case 'dm.create':
        final c = Channel.fromJson(d);
        dms.putIfAbsent(c.id, () => c);
        break;

      case 'message.create':
        final m = Message.fromJson(d);
        feed(m.channelId).upsert(m);
        final mine = m.author.id == me?.id;
        final viewing = activeChannelId == m.channelId && appInForeground;
        _bumpChannel(m.channelId, m.id, read: mine || viewing);
        if (viewing && !mine) markRead(m.channelId);
        typing[m.channelId]?.remove(m.author.id);
        if (!mine && !viewing) {
          final c = channelById(m.channelId);
          final mentioned = me != null && m.content.toLowerCase().contains('@${me!.username}');
          if (c != null && (c.isDm || mentioned)) sounds.message();
        }
        break;

      case 'message.update':
        feed(d['channelId'] as String).upsert(Message.fromJson(d));
        break;

      case 'message.delete':
        feed(d['channelId'] as String).remove(d['id'] as String);
        break;

      case 'typing':
        if (d['userId'] != me?.id) {
          typing.putIfAbsent(d['channelId'] as String, () => {})[d['userId'] as String] = DateTime.now();
        }
        break;

      case 'server.create':
      case 'server.update':
        _putServer(Server.fromJson(d));
        break;

      case 'server.delete':
        _removeServer(d['id'] as String);
        break;

      case 'server.member.add':
        final s = serverById(d['serverId'] as String);
        final mem = Member.fromJson(d['member'] as Map<String, dynamic>);
        if (s != null && !s.members.any((m) => m.user.id == mem.user.id)) s.members = [...s.members, mem];
        break;

      case 'server.member.remove':
        final s = serverById(d['serverId'] as String);
        if (s != null) s.members = s.members.where((m) => m.user.id != d['userId']).toList();
        break;

      case 'channel.create':
      case 'channel.update':
        final c = Channel.fromJson(d);
        final s = serverById(c.serverId);
        if (s != null) {
          final i = s.channels.indexWhere((x) => x.id == c.id);
          if (i >= 0) {
            c.lastReadId ??= s.channels[i].lastReadId;
            s.channels = [...s.channels]..[i] = c;
          } else {
            s.channels = [...s.channels, c]..sort((a, b) => a.position.compareTo(b.position));
          }
        }
        break;

      case 'channel.delete':
        final s = serverById(d['serverId'] as String);
        if (s != null) s.channels = s.channels.where((c) => c.id != d['id']).toList();
        if (lastChannelByServer[d['serverId']] == d['id']) lastChannelByServer.remove(d['serverId']);
        break;

      case 'voice.state':
        final uid = d['userId'] as String;
        if (d['channelId'] == null) {
          voiceStates.remove(uid);
        } else {
          voiceStates[uid] = VoiceState.fromJson(d);
        }
        onCallEvent?.call(t, d);
        break;

      case 'call.incoming':
        final call = IncomingCall.fromJson(d);
        incomingCalls.removeWhere((c) => c.channelId == call.channelId);
        incomingCalls.add(call);
        sounds.startRing();
        break;

      case 'call.end':
        incomingCalls.removeWhere((c) => c.channelId == d['channelId']);
        if (incomingCalls.isEmpty) sounds.stopRing();
        onCallEvent?.call(t, d);
        break;

      case 'call.accepted':
      case 'call.declined':
        onCallEvent?.call(t, d);
        break;

      default:
        return;
    }
    notifyListeners();
  }

  bool _refreshing = false;
  Future<void> _refreshAfterReconnect() async {
    if (_refreshing || api?.token == null) return;
    _refreshing = true;
    try {
      final results = await Future.wait([api!.get('/api/friends'), api!.get('/api/dms'), api!.get('/api/servers')]);
      friends
        ..clear()
        ..addEntries((results[0] as List).map((f) {
          final fr = Friend.fromJson(f as Map<String, dynamic>);
          return MapEntry(fr.user.id, fr);
        }));
      for (final c in (results[1] as List)) {
        final ch = Channel.fromJson(c as Map<String, dynamic>);
        dms[ch.id] = ch;
      }
      servers
        ..clear()
        ..addAll((results[2] as List).map((s) => Server.fromJson(s as Map<String, dynamic>)));
      // Busca mensagens novas dos canais já abertos.
      for (final f in _feeds.values) {
        if (!f.loaded) continue;
        final last = f.messages.lastWhere((m) => !m.pending, orElse: () => f.messages.isEmpty ? _dummy : f.messages.first);
        if (identical(last, _dummy)) continue;
        try {
          final list = await api!.get('/api/channels/${f.channelId}/messages', {'after': last.id, 'limit': '100'}) as List;
          for (final m in list) {
            f.upsert(Message.fromJson(m as Map<String, dynamic>));
          }
        } catch (_) {}
      }
      notifyListeners();
    } catch (_) {
    } finally {
      _refreshing = false;
    }
  }

  static final Message _dummy = Message(
    id: '',
    channelId: '',
    author: const User(id: '', username: '', displayName: ''),
    content: '',
    createdAt: 0,
  );

  @override
  void dispose() {
    _rt?.close();
    _typingSweep?.cancel();
    super.dispose();
  }
}
