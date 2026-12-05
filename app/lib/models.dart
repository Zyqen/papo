// Modelos de dados (espelham o JSON do servidor).

class User {
  final String id;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final int accent;
  final String about;

  const User({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.accent = 0,
    this.about = '',
  });

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: j['id'] as String,
        username: (j['username'] ?? '') as String,
        displayName: (j['displayName'] ?? j['username'] ?? '?') as String,
        avatarUrl: j['avatarUrl'] as String?,
        accent: (j['accent'] ?? 0) as int,
        about: (j['about'] ?? '') as String,
      );

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    String first(String s) => String.fromCharCode(s.runes.first);
    if (parts.length == 1) return first(parts.first).toUpperCase();
    return (first(parts.first) + first(parts.last)).toUpperCase();
  }
}

class SelfUser extends User {
  final String statusPref;

  /// E-mail para recuperar a senha (só o dono vê). null = sem e-mail.
  final String? email;
  const SelfUser({
    required super.id,
    required super.username,
    required super.displayName,
    super.avatarUrl,
    super.accent,
    super.about,
    this.statusPref = 'online',
    this.email,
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
      statusPref: (j['statusPref'] ?? 'online') as String,
      email: j['email'] as String?,
    );
  }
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
