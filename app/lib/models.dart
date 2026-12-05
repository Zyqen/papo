// Modelos de dados (espelham o JSON do servidor).

/// Marca de "cor personalizada" no campo de cor (o resto é o RGB).
const customColorFlag = 0x1000000;

class User {
  final String id;
  final String username;
  final String displayName;
  final String? avatarUrl;

  /// Cor do perfil: 0 a 15 (cores prontas) ou [customColorFlag] + RGB (qualquer cor).
  final int accent;
  final String about;

  /// Imagem da capa do perfil (null = capa com as cores do perfil).
  final String? bannerUrl;

  /// Segunda cor da capa (mesmo formato de [accent]). null = automática.
  final int? accent2;

  /// Desde quando a pessoa está no Papo (null = não veio do servidor).
  final DateTime? createdAt;

  const User({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.accent = 0,
    this.about = '',
    this.bannerUrl,
    this.accent2,
    this.createdAt,
  });

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: j['id'] as String,
        username: (j['username'] ?? '') as String,
        displayName: (j['displayName'] ?? j['username'] ?? '?') as String,
        avatarUrl: j['avatarUrl'] as String?,
        accent: (j['accent'] as num?)?.toInt() ?? 0,
        about: (j['about'] ?? '') as String,
        bannerUrl: j['bannerUrl'] as String?,
        accent2: (j['accent2'] as num?)?.toInt(),
        createdAt: j['createdAt'] is num ? DateTime.fromMillisecondsSinceEpoch((j['createdAt'] as num).toInt()) : null,
      );

  /// O servidor às vezes manda o autor de uma mensagem sem a capa e a data:
  /// junta o que já se sabia ([old]) com o que chegou agora.
  User mergedWith(User? old) {
    if (old == null || old.id != id) return this;
    return User(
      id: id,
      username: username,
      displayName: displayName,
      avatarUrl: avatarUrl,
      accent: accent,
      about: about,
      bannerUrl: bannerUrl ?? (createdAt == null ? old.bannerUrl : null),
      accent2: accent2 ?? (createdAt == null ? old.accent2 : null),
      createdAt: createdAt ?? old.createdAt,
    );
  }

  /// Iniciais para a foto sem imagem: "Dani Prado 🌻" -> "DP" (emoji não conta,
  /// a não ser que o nome seja só emoji).
  String get initials {
    String first(String s) => String.fromCharCode(s.runes.first);
    final all = displayName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (all.isEmpty) return '?';
    final letter = RegExp(r'^[\p{L}\p{N}]', unicode: true);
    final words = all.where(letter.hasMatch).toList();
    if (words.isEmpty) return first(all.first);
    if (words.length == 1) return first(words.first).toUpperCase();
    return (first(words.first) + first(words.last)).toUpperCase();
  }
}

class SelfUser extends User {
  final String statusPref;

  /// E-mail para recuperar a senha (só o dono vê). null = sem e-mail.
  final String? email;

  /// O e-mail já foi confirmado com o código?
  final bool emailVerified;

  /// Verificação em 2 etapas: null (desligada), 'totp' (app autenticador) ou 'email'.
  final String? twoFactor;
  const SelfUser({
    required super.id,
    required super.username,
    required super.displayName,
    super.avatarUrl,
    super.accent,
    super.about,
    super.bannerUrl,
    super.accent2,
    super.createdAt,
    this.statusPref = 'online',
    this.email,
    this.emailVerified = false,
    this.twoFactor,
  });

  factory SelfUser.fromJson(Map<String, dynamic> j) {
    final u = User.fromJson(j);
    return SelfUser(
      id: u.id,
      username: u.username,
      displayName: u.displayName,
      avatarUrl: u.avatarUrl,
      accent: u.accent,
      about: u.about,
      bannerUrl: u.bannerUrl,
      accent2: u.accent2,
      createdAt: u.createdAt,
      statusPref: (j['statusPref'] ?? 'online') as String,
      email: j['email'] as String?,
      emailVerified: j['emailVerified'] == true,
      twoFactor: j['twoFactor'] as String?,
    );
  }
}

/// Senha certa, mas a conta tem verificação em 2 etapas: falta o código.
class TwoFactorChallenge {
  /// 'totp' (app autenticador) ou 'email'.
  final String method;

  /// "Bilhete" que vale 10 minutos para mandar o código.
  final String ticket;

  /// E-mail (escondido) para onde o código foi, no método 'email'.
  final String? email;

  /// O e-mail com o código não pôde ser enviado agora (o motivo).
  final String? emailError;
  const TwoFactorChallenge({required this.method, required this.ticket, this.email, this.emailError});

  static TwoFactorChallenge? fromResponse(Map<String, dynamic> res) {
    final t = res['twoFactor'];
    if (t is! Map) return null;
    return TwoFactorChallenge(
      method: (t['method'] ?? 'totp') as String,
      ticket: t['ticket'] as String,
      email: t['email'] as String?,
      emailError: t['emailError'] as String?,
    );
  }
}

/// Como está a segurança da conta (tela Segurança).
class SecurityInfo {
  final String? email;
  final bool emailVerified;
  final String? twoFactor;
  final int backupCodesLeft;
  final bool loginAlerts;

  /// O servidor consegue mandar e-mails?
  final bool emailConfigured;
  const SecurityInfo({
    this.email,
    this.emailVerified = false,
    this.twoFactor,
    this.backupCodesLeft = 0,
    this.loginAlerts = true,
    this.emailConfigured = false,
  });
  factory SecurityInfo.fromJson(Map<String, dynamic> j) => SecurityInfo(
        email: j['email'] as String?,
        emailVerified: j['emailVerified'] == true,
        twoFactor: j['twoFactor'] as String?,
        backupCodesLeft: (j['backupCodesLeft'] as num?)?.toInt() ?? 0,
        loginAlerts: j['loginAlerts'] != false,
        emailConfigured: j['emailConfigured'] == true,
      );
}

/// Um aparelho com a conta aberta.
class DeviceSession {
  final String id;
  final String device;
  final String place;
  final DateTime createdAt;
  final DateTime lastSeenAt;
  final bool current;
  final bool online;
  const DeviceSession({
    required this.id,
    required this.device,
    required this.place,
    required this.createdAt,
    required this.lastSeenAt,
    this.current = false,
    this.online = false,
  });
  factory DeviceSession.fromJson(Map<String, dynamic> j) => DeviceSession(
        id: j['id'] as String,
        device: (j['device'] ?? '') as String,
        place: (j['place'] ?? '') as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch((j['createdAt'] as num?)?.toInt() ?? 0),
        lastSeenAt: DateTime.fromMillisecondsSinceEpoch((j['lastSeenAt'] as num?)?.toInt() ?? 0),
        current: j['current'] == true,
        online: j['online'] == true,
      );
}

/// Conta guardada neste aparelho (para trocar de conta sem digitar a senha).
class SavedAccount {
  final String id;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final int accent;

  /// Sessão da conta. null = precisa entrar de novo (a sessão acabou).
  final String? token;
  const SavedAccount({required this.id, required this.username, required this.displayName, this.avatarUrl, this.accent = 0, this.token});

  factory SavedAccount.of(User u, String? token) =>
      SavedAccount(id: u.id, username: u.username, displayName: u.displayName, avatarUrl: u.avatarUrl, accent: u.accent, token: token);

  User get user => User(id: id, username: username, displayName: displayName, avatarUrl: avatarUrl, accent: accent);

  SavedAccount withToken(String? t) =>
      SavedAccount(id: id, username: username, displayName: displayName, avatarUrl: avatarUrl, accent: accent, token: t);

  factory SavedAccount.fromJson(Map<String, dynamic> j) => SavedAccount(
        id: j['id'] as String,
        username: (j['username'] ?? '') as String,
        displayName: (j['displayName'] ?? j['username'] ?? '?') as String,
        avatarUrl: j['avatarUrl'] as String?,
        accent: (j['accent'] as num?)?.toInt() ?? 0,
        token: j['token'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'accent': accent,
        'token': token,
      };
}

class Friend {
  final User user;
  final String status; // accepted | incoming | outgoing
  const Friend(this.user, this.status);
  factory Friend.fromJson(Map<String, dynamic> j) => Friend(User.fromJson(j['user'] as Map<String, dynamic>), j['status'] as String);
}

class Channel {
  final String id;
  final String? serverId;
  final String type; // text | voice | dm
  String name;
  String topic;
  final int position;
  String? lastMessageId;
  String? lastReadId;
  User? recipient; // só em DMs

  Channel({
    required this.id,
    required this.type,
    this.serverId,
    this.name = '',
    this.topic = '',
    this.position = 0,
    this.lastMessageId,
    this.lastReadId,
    this.recipient,
  });

  factory Channel.fromJson(Map<String, dynamic> j) => Channel(
        id: j['id'] as String,
        serverId: j['serverId'] as String?,
        type: j['type'] as String,
        name: (j['name'] ?? '') as String,
        topic: (j['topic'] ?? '') as String,
        position: (j['position'] ?? 0) as int,
        lastMessageId: j['lastMessageId'] as String?,
        lastReadId: j['lastReadId'] as String?,
        recipient: j['recipient'] is Map ? User.fromJson(j['recipient'] as Map<String, dynamic>) : null,
      );

  bool get isVoice => type == 'voice';
  bool get isDm => type == 'dm';
  bool get isText => type == 'text';
  bool get unread => lastMessageId != null && (lastReadId == null || lastMessageId!.compareTo(lastReadId!) > 0);
}

class Member {
  final User user;
  final String role;
  const Member(this.user, this.role);
  factory Member.fromJson(Map<String, dynamic> j) => Member(User.fromJson(j['user'] as Map<String, dynamic>), (j['role'] ?? 'member') as String);
  Member copyWithUser(User u) => Member(u, role);
}

class Server {
  final String id;
  String name;
  String? iconUrl;
  final String ownerId;
  String inviteCode;
  List<Channel> channels;
  List<Member> members;

  Server({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.inviteCode,
    this.iconUrl,
    this.channels = const [],
    this.members = const [],
  });

  factory Server.fromJson(Map<String, dynamic> j) => Server(
        id: j['id'] as String,
        name: j['name'] as String,
        iconUrl: j['iconUrl'] as String?,
        ownerId: j['ownerId'] as String,
        inviteCode: (j['inviteCode'] ?? '') as String,
        channels: ((j['channels'] ?? []) as List).map((c) => Channel.fromJson(c as Map<String, dynamic>)).toList(),
        members: ((j['members'] ?? []) as List).map((m) => Member.fromJson(m as Map<String, dynamic>)).toList(),
      );

  List<Channel> get textChannels => channels.where((c) => c.isText).toList();
  List<Channel> get voiceChannels => channels.where((c) => c.isVoice).toList();
  bool get hasUnread => channels.any((c) => c.isText && c.unread);
}

class Attachment {
  final String url;
  final String name;
  final String type;
  final int size;
  final int? width;
  final int? height;

  const Attachment({required this.url, required this.name, required this.type, required this.size, this.width, this.height});

  factory Attachment.fromJson(Map<String, dynamic> j) => Attachment(
        url: j['url'] as String,
        name: (j['name'] ?? 'arquivo') as String,
        type: (j['type'] ?? 'application/octet-stream') as String,
        size: (j['size'] ?? 0) as int,
        width: j['width'] as int?,
        height: j['height'] as int?,
      );

  Map<String, dynamic> toJson() => {
        'url': url,
        'name': name,
        'type': type,
        'size': size,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
      };

  bool get isImage => type.startsWith('image/');
  bool get isVideo => type.startsWith('video/');
}

class ReplyPreview {
  final String id;
  final User? author;
  final String content;
  final bool deleted;
  final bool hasAttachments;
  const ReplyPreview({required this.id, this.author, this.content = '', this.deleted = false, this.hasAttachments = false});
  factory ReplyPreview.fromJson(Map<String, dynamic> j) => ReplyPreview(
        id: j['id'] as String,
        author: j['author'] is Map ? User.fromJson(j['author'] as Map<String, dynamic>) : null,
        content: (j['content'] ?? '') as String,
        deleted: j['deleted'] == true,
        hasAttachments: j['hasAttachments'] == true,
      );
}

class Message {
  final String id;
  final String channelId;
  User author;
  String content;
  final List<Attachment> attachments;
  final String kind; // default | call
  final int createdAt;
  int? editedAt;
  final ReplyPreview? replyTo;
  final String? nonce;
  bool pending;
  bool failed;

  Message({
    required this.id,
    required this.channelId,
    required this.author,
    required this.content,
    required this.createdAt,
    this.attachments = const [],
    this.kind = 'default',
    this.editedAt,
    this.replyTo,
    this.nonce,
    this.pending = false,
    this.failed = false,
  });

  factory Message.fromJson(Map<String, dynamic> j) => Message(
        id: j['id'] as String,
        channelId: j['channelId'] as String,
        author: User.fromJson(j['author'] as Map<String, dynamic>),
        content: (j['content'] ?? '') as String,
        attachments: ((j['attachments'] ?? []) as List).map((a) => Attachment.fromJson(a as Map<String, dynamic>)).toList(),
        kind: (j['kind'] ?? 'default') as String,
        createdAt: (j['createdAt'] ?? 0) as int,
        editedAt: j['editedAt'] as int?,
        replyTo: j['replyTo'] is Map ? ReplyPreview.fromJson(j['replyTo'] as Map<String, dynamic>) : null,
        nonce: j['nonce'] as String?,
      );

  DateTime get time => DateTime.fromMillisecondsSinceEpoch(createdAt);
}

class VoiceState {
  final String userId;
  final String channelId;
  final String? serverId;
  final bool muted;
  final bool deafened;
  final bool video;
  final bool screen;
  final int joinedAt;

  const VoiceState({
    required this.userId,
    required this.channelId,
    this.serverId,
    this.muted = false,
    this.deafened = false,
    this.video = false,
    this.screen = false,
    this.joinedAt = 0,
  });

  factory VoiceState.fromJson(Map<String, dynamic> j) => VoiceState(
        userId: j['userId'] as String,
        channelId: j['channelId'] as String,
        serverId: j['serverId'] as String?,
        muted: j['muted'] == true,
        deafened: j['deafened'] == true,
        video: j['video'] == true,
        screen: j['screen'] == true,
        joinedAt: (j['joinedAt'] ?? 0) as int,
      );
}

class IncomingCall {
  final String channelId;
  final User from;
  final bool video;
  const IncomingCall({required this.channelId, required this.from, required this.video});
  factory IncomingCall.fromJson(Map<String, dynamic> j) => IncomingCall(
        channelId: j['channelId'] as String,
        from: User.fromJson(j['from'] as Map<String, dynamic>),
        video: j['video'] == true,
      );
}
