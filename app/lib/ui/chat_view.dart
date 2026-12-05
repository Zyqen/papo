import 'dart:async';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../services/api.dart' show maxUploadBytes;
import '../state/app_state.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'common.dart';
import 'dialogs.dart' show showUserProfile;
import 'navigation.dart';

/// Tela de conversa (privada ou canal de texto).
class ChatView extends StatefulWidget {
  final String channelId;
  final bool showBack;
  final VoidCallback? onToggleMembers;
  const ChatView({super.key, required this.channelId, this.showBack = false, this.onToggleMembers});

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final scroll = ScrollController();
  Message? replyTo;
  Message? editing;
  late AppState app;

  @override
  void initState() {
    super.initState();
    app = context.read<AppState>();
    _open();
    scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant ChatView old) {
    super.didUpdateWidget(old);
    if (old.channelId != widget.channelId) {
      replyTo = null;
      editing = null;
      _open();
    }
  }

  void _open() {
    app.activeChannelId = widget.channelId;
    app.loadMessages(widget.channelId);
    WidgetsBinding.instance.addPostFrameCallback((_) => app.markRead(widget.channelId));
  }

  @override
  void dispose() {
    if (app.activeChannelId == widget.channelId) app.activeChannelId = null;
    scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (scroll.position.pixels > scroll.position.maxScrollExtent - 400) {
      app.loadMessages(widget.channelId, older: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final channel = app.channelById(widget.channelId);
    if (channel == null) {
      return const Center(child: Text('Este canal não existe mais.', style: TextStyle(color: P.textMuted)));
    }
    final feed = app.feed(widget.channelId);
    return Column(
      children: [
        _Header(channel: channel, showBack: widget.showBack, onToggleMembers: widget.onToggleMembers),
        Expanded(
          child: ListenableBuilder(
            listenable: feed,
            builder: (context, _) => _buildList(context, channel, feed),
          ),
        ),
        _TypingBar(channelId: channel.id),
        _Composer(
          channel: channel,
          replyTo: replyTo,
          editing: editing,
          onCancelReply: () => setState(() => replyTo = null),
          onCancelEdit: () => setState(() => editing = null),
          onSent: () {
            setState(() {
              replyTo = null;
              editing = null;
            });
            if (scroll.hasClients) scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
          },
        ),
      ],
    );
  }

  Widget _buildList(BuildContext context, Channel channel, ChannelFeed feed) {
    if (!feed.loaded && feed.loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }
    if (feed.error != null && feed.messages.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(feed.error!, style: const TextStyle(color: P.textMuted)),
          TextButton(onPressed: () => app.loadMessages(channel.id), child: const Text('Tentar de novo')),
        ]),
      );
    }
    final msgs = feed.messages;
    return ListView.builder(
      controller: scroll,
      reverse: true,
      padding: const EdgeInsets.only(bottom: 12, top: 8),
      itemCount: msgs.length + 1,
      itemBuilder: (context, i) {
        if (i == msgs.length) {
          if (feed.hasMore && feed.loading) {
            return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
          }
          if (!feed.hasMore || msgs.isEmpty) return _Welcome(channel: channel);
          return const SizedBox(height: 40);
        }
        final idx = msgs.length - 1 - i;
        final m = msgs[idx];
        final prev = idx > 0 ? msgs[idx - 1] : null;
        final grouped = prev != null &&
            prev.kind == 'default' &&
            m.kind == 'default' &&
            prev.author.id == m.author.id &&
            m.replyTo == null &&
            m.createdAt - prev.createdAt < 5 * 60 * 1000;
        final newDay = prev == null || !_sameDay(prev.time, m.time);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (newDay) _DaySeparator(m.time),
            MessageTile(
              message: m,
              grouped: grouped && !newDay,
              channel: channel,
              onReply: () => setState(() {
                editing = null;
                replyTo = m;
              }),
              onEdit: () => setState(() {
                replyTo = null;
                editing = m;
              }),
            ),
          ],
        );
      },
    );
  }

  bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
}

class _DaySeparator extends StatelessWidget {
  final DateTime day;
  const _DaySeparator(this.day);
  @override
  Widget build(BuildContext context) {
    const months = ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text('${day.day} de ${months[day.month - 1]} de ${day.year}', style: const TextStyle(fontSize: 12, color: P.textFaint, fontWeight: FontWeight.w600)),
        ),
        const Expanded(child: Divider()),
      ]),
    );
  }
}

class _Welcome extends StatelessWidget {
  final Channel channel;
  const _Welcome({required this.channel});
  @override
  Widget build(BuildContext context) {
    final dm = channel.isDm;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (dm)
            Avatar(user: channel.recipient, size: 72)
          else
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: P.bg3, borderRadius: BorderRadius.circular(32)),
              child: const Icon(Icons.tag, size: 36, color: P.text),
            ),
          const SizedBox(height: 12),
          Text(dm ? channel.recipient?.displayName ?? '' : 'Bem-vindo ao #${channel.name}!', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            dm
                ? 'Este é o começo da sua conversa privada com @${channel.recipient?.username}.'
                : 'Este é o começo do canal #${channel.name}.${channel.topic.isNotEmpty ? ' ${channel.topic}' : ''}',
            style: const TextStyle(color: P.textMuted),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final Channel channel;
  final bool showBack;
  final VoidCallback? onToggleMembers;
  const _Header({required this.channel, required this.showBack, this.onToggleMembers});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final call = context.watch<CallController>();
    final dm = channel.isDm;
    final r = channel.recipient;
    final inThisCall = call.channelId == channel.id;
    return Container(
      height: 56,
      padding: EdgeInsets.only(left: showBack ? 4 : 16, right: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: P.border))),
      child: Row(
        children: [
          if (showBack) IconButton(tooltip: 'Voltar', icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.maybePop(context)),
          if (dm) ...[
            Avatar(user: r, size: 30, presence: r == null ? null : app.presenceOf(r.id), ringColor: P.bg2),
            const SizedBox(width: 10),
          ] else
            const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.tag, color: P.textFaint, size: 22)),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(dm ? r?.displayName ?? 'Conversa' : channel.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                if (dm && r != null)
                  Text(P.presenceLabel(app.presenceOf(r.id)), style: const TextStyle(fontSize: 12, color: P.textFaint))
                else if (channel.topic.isNotEmpty)
                  Text(channel.topic, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: P.textFaint)),
              ],
            ),
          ),
          if (dm && !inThisCall) ...[
            IconButton(
              tooltip: 'Ligar (voz)',
              icon: const Icon(Icons.call_rounded),
              onPressed: () => startDmCall(context, channel.id, video: false),
            ),
            IconButton(
              tooltip: 'Chamada de vídeo',
              icon: const Icon(Icons.videocam_rounded),
              onPressed: () => startDmCall(context, channel.id, video: true),
            ),
          ],
          if (onToggleMembers != null)
            IconButton(tooltip: 'Membros', icon: const Icon(Icons.people_alt_rounded), onPressed: onToggleMembers),
        ],
      ),
    );
  }
}

/// Inicia (ou entra em) uma chamada privada.
Future<void> startDmCall(BuildContext context, String channelId, {required bool video}) async {
  final app = context.read<AppState>();
  final call = context.read<CallController>();
  final someoneThere = app.voiceIn(channelId).any((v) => v.userId != app.me?.id);
  if (!isWide(context)) openCallPage(context, channelId);
  await call.join(channelId, video: video, ring: !someoneThere);
  if (call.error != null && context.mounted) toast(context, call.error!, error: true);
}

class _TypingBar extends StatelessWidget {
  final String channelId;
  const _TypingBar({required this.channelId});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final ids = app.typingIn(channelId);
    final names = ids.map((id) => app.userById(id)?.displayName ?? 'Alguém').toList();
    String? text;
    if (names.length == 1) text = '${names[0]} está digitando...';
    if (names.length == 2) text = '${names[0]} e ${names[1]} estão digitando...';
    if (names.length > 2) text = 'Várias pessoas estão digitando...';
    return AnimatedSize(
      duration: const Duration(milliseconds: 150),
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 2),
              child: Row(children: [
                const _Dots(),
                const SizedBox(width: 6),
                Expanded(child: Text(text, style: const TextStyle(fontSize: 12, color: P.textMuted, fontWeight: FontWeight.w600))),
              ]),
            ),
    );
  }
}

class _Dots extends StatefulWidget {
  const _Dots();
  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (_, _) => Row(
          children: List.generate(3, (i) {
            final t = ((c.value * 3) - i).clamp(0.0, 1.0);
            final o = 0.35 + 0.65 * (1 - (2 * t - 1).abs());
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: P.text.withValues(alpha: o), shape: BoxShape.circle),
            );
          }),
        ),
      );
}

// ---------------------------------------------------------------------------
// Mensagem
// ---------------------------------------------------------------------------
class MessageTile extends StatefulWidget {
  final Message message;
  final bool grouped;
  final Channel channel;
  final VoidCallback onReply;
  final VoidCallback onEdit;
  const MessageTile({super.key, required this.message, required this.grouped, required this.channel, required this.onReply, required this.onEdit});

  @override
  State<MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<MessageTile> {
  bool hover = false;

  Message get m => widget.message;

  bool _canDelete(AppState app) {
    if (m.author.id == app.me?.id) return true;
    final s = app.serverById(widget.channel.serverId);
    return s != null && s.ownerId == app.me?.id;
  }

  Future<void> _action(String action) async {
    final app = context.read<AppState>();
    switch (action) {
      case 'reply':
        widget.onReply();
      case 'edit':
        widget.onEdit();
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.content));
        if (mounted) toast(context, 'Texto copiado');
      case 'delete':
        final ok = await confirm(context, title: 'Apagar mensagem', message: 'Tem certeza? Isso não pode ser desfeito.', ok: 'Apagar', danger: true);
        if (ok && mounted) await runWithToast(context, () => app.deleteMessage(m));
      case 'retry':
        app.discardFailed(m);
        await runWithToast(context, () => app.sendMessage(m.channelId, m.content, attachments: m.attachments));
      case 'discard':
        app.discardFailed(m);
    }
  }

  List<PopupMenuEntry<String>> _menuItems(AppState app) {
    if (m.failed) return [menuItem('retry', Icons.refresh, 'Tentar enviar de novo'), menuItem('discard', Icons.close, 'Descartar', danger: true)];
    return [
      menuItem('reply', Icons.reply_rounded, 'Responder'),
      if (m.content.isNotEmpty) menuItem('copy', Icons.copy_rounded, 'Copiar texto'),
      if (m.author.id == app.me?.id && m.kind == 'default') menuItem('edit', Icons.edit_rounded, 'Editar'),
      if (_canDelete(app)) menuItem('delete', Icons.delete_outline_rounded, 'Apagar', danger: true),
    ];
  }

  void _openMenu(Offset pos) async {
    final app = context.read<AppState>();
    if (m.pending && !m.failed) return;
    final r = await showContextMenu<String>(context, pos, _menuItems(app));
    if (r != null) _action(r);
  }

  void _openSheet() async {
    final app = context.read<AppState>();
    if (m.pending && !m.failed) return;
    HapticFeedback.selectionClick();
    final r = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: _menuItems(app)
              .whereType<PopupMenuItem<String>>()
              .map((item) => ListTile(title: item.child, onTap: () => Navigator.pop(ctx, item.value)))
              .toList(),
        ),
      ),
    );
    if (r != null) _action(r);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    if (m.kind == 'call') {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 16, 8),
        child: Row(children: [
          const Icon(Icons.call_rounded, color: P.green, size: 18),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: m.author.displayName, style: const TextStyle(fontWeight: FontWeight.w700, color: P.text)),
              const TextSpan(text: ' iniciou uma chamada. '),
              TextSpan(text: formatTime(m.time), style: const TextStyle(fontSize: 12, color: P.textFaint)),
            ]), style: const TextStyle(color: P.textMuted)),
          ),
        ]),
      );
    }
    final wide = isWide(context);
    final mentioned = app.me != null && m.content.toLowerCase().contains('@${app.me!.username}');
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (m.content.isNotEmpty) _RichContent(text: m.content, edited: m.editedAt != null, faded: m.pending, failed: m.failed),
        for (final a in m.attachments) Padding(padding: const EdgeInsets.only(top: 6), child: AttachmentView(attachment: a)),
        if (m.failed)
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Text('Não foi enviada. Toque com o botão direito / segure para tentar de novo.', style: TextStyle(color: P.red, fontSize: 12)),
          ),
      ],
    );

    final content = Container(
      color: mentioned ? P.mention : (hover ? Colors.white.withValues(alpha: 0.025) : null),
      padding: EdgeInsets.fromLTRB(16, widget.grouped ? 2 : 10, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (m.replyTo != null) _ReplyLine(reply: m.replyTo!),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 44,
                child: widget.grouped
                    ? (hover
                        ? Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              '${m.time.hour.toString().padLeft(2, '0')}:${m.time.minute.toString().padLeft(2, '0')}',
                              style: const TextStyle(fontSize: 10.5, color: P.textFaint),
                            ),
                          )
                        : null)
                    : GestureDetector(
                        onTap: () => showUserProfile(context, m.author),
                        child: MouseRegion(cursor: SystemMouseCursors.click, child: Avatar(user: m.author, size: 38)),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!widget.grouped)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            GestureDetector(
                              onTap: () => showUserProfile(context, m.author),
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: Text(
                                  m.author.displayName,
                                  style: TextStyle(fontWeight: FontWeight.w700, color: P.readable(P.accent(m.author.accent)), fontSize: 15),
                                ),
                              ),
                            ),
                            Text(formatTime(m.time), style: const TextStyle(fontSize: 11.5, color: P.textFaint)),
                          ],
                        ),
                      ),
                    body,
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        onSecondaryTapUp: (d) => _openMenu(d.globalPosition),
        onLongPress: wide ? null : _openSheet,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            content,
            if (hover && wide && !m.pending)
              Positioned(
                right: 16,
                top: -10,
                child: Container(
                  decoration: BoxDecoration(color: P.bg3, borderRadius: BorderRadius.circular(8), border: Border.all(color: P.border)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _MiniAction(icon: Icons.reply_rounded, tip: 'Responder', onTap: widget.onReply),
                    if (m.author.id == app.me?.id) _MiniAction(icon: Icons.edit_rounded, tip: 'Editar', onTap: widget.onEdit),
                    Builder(
                      builder: (ctx) => _MiniAction(
                        icon: Icons.more_horiz_rounded,
                        tip: 'Mais',
                        onTap: () {
                          final box = ctx.findRenderObject() as RenderBox;
                          _openMenu(box.localToGlobal(Offset(0, box.size.height)));
                        },
                      ),
                    ),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  const _MiniAction({required this.icon, required this.tip, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(padding: const EdgeInsets.all(6), child: Icon(icon, size: 18, color: P.textMuted)),
        ),
      );
}

class _ReplyLine extends StatelessWidget {
  final ReplyPreview reply;
  const _ReplyLine({required this.reply});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 22, bottom: 4),
        child: Row(children: [
          const Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: P.textFaint),
          const SizedBox(width: 4),
          if (reply.deleted)
            const Text('Mensagem original apagada', style: TextStyle(fontSize: 12.5, color: P.textFaint, fontStyle: FontStyle.italic))
          else ...[
            Avatar(user: reply.author, size: 16),
            const SizedBox(width: 6),
            Text(reply.author?.displayName ?? '', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: P.textMuted)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                reply.content.isEmpty && reply.hasAttachments ? '📎 Anexo' : reply.content.replaceAll('\n', ' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, color: P.textFaint),
              ),
            ),
          ],
        ]),
      );
}

/// Texto com links clicáveis e @menções destacadas.
class _RichContent extends StatelessWidget {
  final String text;
  final bool edited;
  final bool faded;
  final bool failed;
  const _RichContent({required this.text, required this.edited, required this.faded, required this.failed});

  static final _re = RegExp(r'(https?://[^\s<]+)|(@[a-z0-9_.]{3,32})', caseSensitive: false);

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final match in _re.allMatches(text)) {
      if (match.start > last) spans.add(TextSpan(text: text.substring(last, match.start)));
      final s = match.group(0)!;
      if (match.group(1) != null) {
        spans.add(TextSpan(
          text: s,
          style: const TextStyle(color: Color(0xFF60A5FA), decoration: TextDecoration.underline, decorationColor: Color(0xFF60A5FA)),
          recognizer: TapGestureRecognizer()..onTap = () => launchUrl(Uri.parse(s), mode: LaunchMode.externalApplication),
        ));
      } else {
        spans.add(TextSpan(
          text: s,
          style: const TextStyle(color: Color(0xFFC4B5FD), fontWeight: FontWeight.w600, backgroundColor: Color(0x228B5CF6)),
        ));
      }
      last = match.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    if (edited) spans.add(const TextSpan(text: '  (editada)', style: TextStyle(fontSize: 11, color: P.textFaint)));
    final onlyEmoji = text.runes.length <= 6 && !RegExp(r'[A-Za-z0-9]').hasMatch(text) && text.trim().isNotEmpty;
    return Text.rich(
      TextSpan(children: spans),
      style: TextStyle(
        fontSize: onlyEmoji ? 34 : 15,
        height: 1.38,
        color: failed ? P.red : (faded ? P.textMuted : const Color(0xFFDCE1EA)),
      ),
    );
  }
}

class AttachmentView extends StatelessWidget {
  final Attachment attachment;
  const AttachmentView({super.key, required this.attachment});

  @override
  Widget build(BuildContext context) {
    final a = attachment;
    final url = fileUrl(context, a.url);
    if (a.isImage) {
      const maxW = 380.0, maxH = 320.0;
      double? w, h;
      if (a.width != null && a.height != null && a.width! > 0) {
        final scale = [maxW / a.width!, maxH / a.height!, 1.0].reduce((x, y) => x < y ? x : y);
        w = a.width! * scale;
        h = a.height! * scale;
      }
      return GestureDetector(
        onTap: () => Navigator.of(context).push(PageRouteBuilder(
          opaque: false,
          barrierColor: Colors.black87,
          pageBuilder: (_, _, _) => _ImageViewer(url: url, name: a.name),
        )),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxW, maxHeight: maxH),
            child: Image.network(
              url,
              width: w,
              height: h,
              fit: BoxFit.cover,
              loadingBuilder: (c, child, p) => p == null ? child : Container(width: w ?? 200, height: h ?? 150, color: P.bg3),
              errorBuilder: (_, _, _) => _FileCard(a: a, url: url),
            ),
          ),
        ),
      );
    }
    return _FileCard(a: a, url: url);
  }
}

class _FileCard extends StatelessWidget {
  final Attachment a;
  final String url;
  const _FileCard({required this.a, required this.url});
  @override
  Widget build(BuildContext context) {
    final icon = a.isVideo
        ? Icons.movie_rounded
        : a.type.startsWith('audio/')
            ? Icons.audiotrack_rounded
            : a.type == 'application/pdf'
                ? Icons.picture_as_pdf_rounded
                : Icons.insert_drive_file_rounded;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Material(
        color: P.bg3,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Icon(icon, size: 34, color: P.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF60A5FA), fontWeight: FontWeight.w600)),
                  Text(formatBytes(a.size), style: const TextStyle(color: P.textFaint, fontSize: 12)),
                ]),
              ),
              const Icon(Icons.download_rounded, color: P.textMuted),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ImageViewer extends StatelessWidget {
  final String url;
  final String name;
  const _ImageViewer({required this.url, required this.name});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: InteractiveViewer(maxScale: 6, child: Center(child: Image.network(url))),
            ),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: SafeArea(
              child: Row(children: [
                IconButton.filledTonal(
                  tooltip: 'Abrir original',
                  onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
              ]),
            ),
          ),
        ]),
      );
}

// ---------------------------------------------------------------------------
// Caixa de mensagem
// ---------------------------------------------------------------------------
class _PendingFile {
  final String name;
  final Uint8List bytes;
  _PendingFile(this.name, this.bytes);
  bool get isImage => RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false).hasMatch(name);
}

class _Composer extends StatefulWidget {
  final Channel channel;
  final Message? replyTo;
  final Message? editing;
  final VoidCallback onCancelReply;
  final VoidCallback onCancelEdit;
  final VoidCallback onSent;
  const _Composer({
    required this.channel,
    required this.replyTo,
    required this.editing,
    required this.onCancelReply,
    required this.onCancelEdit,
    required this.onSent,
  });

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final ctrl = TextEditingController();
  final focus = FocusNode();
  final files = <_PendingFile>[];
  bool sending = false;

  @override
  void initState() {
    super.initState();
    focus.onKeyEvent = _onKey;
  }

  @override
  void didUpdateWidget(covariant _Composer old) {
    super.didUpdateWidget(old);
    if (widget.editing != null && widget.editing != old.editing) {
      ctrl.text = widget.editing!.content;
      focus.requestFocus();
    } else if (widget.editing == null && old.editing != null) {
      ctrl.clear();
    }
    if (widget.replyTo != null && widget.replyTo != old.replyTo) focus.requestFocus();
    if (widget.channel.id != old.channel.id) {
      ctrl.clear();
      files.clear();
    }
  }

  @override
  void dispose() {
    ctrl.dispose();
    focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final desktop = !kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.linux) || kIsWeb;
    if (desktop && e.logicalKey == LogicalKeyboardKey.enter && !HardwareKeyboard.instance.isShiftPressed) {
      _send();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      if (widget.editing != null) widget.onCancelEdit();
      if (widget.replyTo != null) widget.onCancelReply();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _pick() async {
    final picked = await FilePicker.pickFiles(dialogTitle: 'Enviar arquivos');
    if (picked.isEmpty) return;
    var tooBig = false;
    final added = <_PendingFile>[];
    for (final f in picked) {
      if (files.length + added.length >= 10) break;
      final len = f.lengthSync() ?? await f.length() ?? 0;
      if (len > maxUploadBytes) {
        tooBig = true;
        continue;
      }
      added.add(_PendingFile(f.name, await f.readAsBytes()));
    }
    if (!mounted) return;
    setState(() => files.addAll(added));
    if (tooBig) toast(context, 'Arquivos acima de ${formatBytes(maxUploadBytes)} foram ignorados.', error: true);
  }

  Future<void> _send() async {
    final app = context.read<AppState>();
    final text = ctrl.text.trimRight();
    if (sending) return;
    if (widget.editing != null) {
      if (text.trim().isEmpty) return;
      final m = widget.editing!;
      widget.onSent();
      await runWithToast(context, () => app.editMessage(m, text));
      return;
    }
    if (text.trim().isEmpty && files.isEmpty) return;
    setState(() => sending = true);
    try {
      final atts = <Attachment>[];
      for (final f in files) {
        int? w, h;
        if (f.isImage && f.bytes.length < 20 * 1024 * 1024) {
          try {
            final codec = await ui.instantiateImageCodec(f.bytes);
            final frame = await codec.getNextFrame();
            w = frame.image.width;
            h = frame.image.height;
            frame.image.dispose();
          } catch (_) {}
        }
        atts.add(await app.uploadFile(f.bytes, f.name, width: w, height: h));
      }
      final reply = widget.replyTo?.id;
      ctrl.clear();
      setState(() => files.clear());
      widget.onSent();
      await app.sendMessage(widget.channel.id, text, attachments: atts, replyToId: reply);
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => sending = false);
    }
    focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final ch = widget.channel;
    final hint = ch.isDm ? 'Conversar com @${ch.recipient?.username ?? ''}' : 'Mensagem em #${ch.name}';
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Container(
          decoration: BoxDecoration(color: P.bg3, borderRadius: BorderRadius.circular(14)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.replyTo != null || widget.editing != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: P.border))),
                  child: Row(children: [
                    Icon(widget.editing != null ? Icons.edit_rounded : Icons.reply_rounded, size: 16, color: P.textMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.editing != null ? 'Editando mensagem' : 'Respondendo a ${widget.replyTo!.author.displayName}',
                        style: const TextStyle(fontSize: 13, color: P.textMuted, fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cancelar',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: widget.editing != null ? widget.onCancelEdit : widget.onCancelReply,
                    ),
                  ]),
                ),
              if (files.isNotEmpty)
                SizedBox(
                  height: 96,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (final f in files)
                        Container(
                          width: 120,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(color: P.bg2, borderRadius: BorderRadius.circular(10)),
                          child: Stack(children: [
                            Positioned.fill(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: f.isImage
                                    ? Image.memory(f.bytes, fit: BoxFit.cover)
                                    : Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                                            const Icon(Icons.insert_drive_file_rounded, color: P.primary),
                                            Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
                                          ]),
                                        ),
                                      ),
                              ),
                            ),
                            Positioned(
                              right: 2,
                              top: 2,
                              child: InkWell(
                                onTap: () => setState(() => files.remove(f)),
                                child: Container(
                                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                  padding: const EdgeInsets.all(3),
                                  child: const Icon(Icons.close, size: 14),
                                ),
                              ),
                            ),
                          ]),
                        ),
                    ],
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (widget.editing == null)
                    IconButton(
                      tooltip: 'Enviar arquivo ou foto',
                      icon: const Icon(Icons.add_circle_rounded, color: P.textMuted),
                      onPressed: sending ? null : _pick,
                    )
                  else
                    const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      focusNode: focus,
                      minLines: 1,
                      maxLines: 8,
                      textCapitalization: TextCapitalization.sentences,
                      keyboardType: TextInputType.multiline,
                      decoration: InputDecoration(
                        hintText: hint,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                      onChanged: (v) {
                        if (v.isNotEmpty && widget.editing == null) app.sendTyping(ch.id);
                      },
                    ),
                  ),
                  ListenableBuilder(
                    listenable: ctrl,
                    builder: (_, _) {
                      final canSend = ctrl.text.trim().isNotEmpty || files.isNotEmpty;
                      return IconButton(
                        tooltip: 'Enviar',
                        onPressed: canSend && !sending ? _send : null,
                        icon: sending
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(Icons.send_rounded, color: canSend ? P.primary : P.textFaint),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
