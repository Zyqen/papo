import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'chat_view.dart' show startDmCall;
import 'common.dart';
import 'image_utils.dart';
import 'navigation.dart';
import 'profile_card.dart';
import 'settings_page.dart';

Future<Uint8List?> _pickIcon() async {
  final f = await FilePicker.pickFile(type: FileType.image, dialogTitle: 'Escolha uma imagem');
  if (f == null) return null;
  return squareThumbnail(await f.readAsBytes());
}

// ---------------------------------------------------------------------------
// Criar sala / entrar com convite
// ---------------------------------------------------------------------------
Future<void> showCreateServerDialog(BuildContext context) => showDialog(context: context, builder: (_) => const _CreateServerDialog());

class _CreateServerDialog extends StatefulWidget {
  const _CreateServerDialog();
  @override
  State<_CreateServerDialog> createState() => _CreateServerDialogState();
}

class _CreateServerDialogState extends State<_CreateServerDialog> {
  bool joining = false;
  bool busy = false;
  String? error;
  Uint8List? icon;
  late final name = TextEditingController(text: 'Sala de ${context.read<AppState>().me?.displayName ?? 'amigos'}');
  final code = TextEditingController();

  Future<void> _submit() async {
    final app = context.read<AppState>();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      Server s;
      if (joining) {
        var c = code.text.trim();
        // aceita o código puro ou um texto com ele no final
        c = c.split(RegExp(r'[\s/]+')).lastWhere((p) => p.isNotEmpty, orElse: () => c);
        s = await app.joinServer(c);
      } else {
        String? iconUrl;
        if (icon != null) iconUrl = (await app.uploadFile(icon!, 'icone.png')).url;
        s = await app.createServer(name.text.trim(), iconUrl: iconUrl);
      }
      if (!mounted) return;
      Navigator.pop(context);
      app.selectServer(s.id);
      final first = s.textChannels.firstOrNull;
      if (first != null && !isWide(context)) openChannel(context, first.id);
    } catch (e) {
      setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(joining ? 'Entrar em uma sala' : 'Criar sua sala', textAlign: TextAlign.center),
      content: SizedBox(
        width: 400,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            joining
                ? 'Cole o código de convite que seu amigo te mandou.'
                : 'Sua sala é onde você e seus amigos conversam por texto, voz e vídeo. Ela já vem com um canal de texto e um de voz.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: P.textMuted),
          ),
          const SizedBox(height: 18),
          if (!joining) ...[
            Center(
              child: InkWell(
                borderRadius: BorderRadius.circular(40),
                onTap: () async {
                  final b = await _pickIcon();
                  if (b != null) setState(() => icon = b);
                },
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: P.textFaint, width: 2),
                    image: icon == null ? null : DecorationImage(image: MemoryImage(icon!), fit: BoxFit.cover),
                  ),
                  child: icon == null
                      ? const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(Icons.add_a_photo_rounded, color: P.textMuted),
                          SizedBox(height: 2),
                          Text('ÍCONE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: P.textMuted)),
                        ])
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text('NOME DA SALA', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: P.textMuted)),
            const SizedBox(height: 6),
            TextField(controller: name, autofocus: true, maxLength: 40, decoration: const InputDecoration(counterText: ''), onSubmitted: (_) => _submit()),
          ] else ...[
            const Text('CÓDIGO DE CONVITE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: P.textMuted)),
            const SizedBox(height: 6),
            TextField(controller: code, autofocus: true, decoration: const InputDecoration(hintText: 'ex.: a8Kd2xQp'), onSubmitted: (_) => _submit()),
          ],
          if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: const TextStyle(color: P.red, fontSize: 13))),
          const SizedBox(height: 18),
          FilledButton(onPressed: busy ? null : _submit, child: Text(busy ? 'Aguarde...' : (joining ? 'Entrar na sala' : 'Criar sala'))),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => setState(() {
              joining = !joining;
              error = null;
            }),
            child: Text(joining ? 'Quero criar minha própria sala' : 'Tenho um convite — entrar numa sala'),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Convite
// ---------------------------------------------------------------------------
Future<void> showInviteDialog(BuildContext context, Server s) => showDialog(context: context, builder: (_) => _InviteDialog(serverId: s.id));

class _InviteDialog extends StatelessWidget {
  final String serverId;
  const _InviteDialog({required this.serverId});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.serverById(serverId);
    if (s == null) return const SizedBox.shrink();
    final owner = s.ownerId == app.me?.id;
    return AlertDialog(
      title: Text('Convidar amigos para ${s.name}'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Mande este código. A pessoa toca em "+" → "Tenho um convite" e cola.', style: TextStyle(color: P.textMuted)),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            decoration: BoxDecoration(color: P.bg0, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Expanded(child: SelectableText(s.inviteCode, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1.5))),
              FilledButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: s.inviteCode));
                  toast(context, 'Código copiado!');
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copiar'),
              ),
            ]),
          ),
          if (owner) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => runWithToast(context, () => app.regenerateInvite(s.id), success: 'Novo código gerado. O antigo não funciona mais.'),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Gerar novo código'),
              ),
            ),
          ],
        ]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Pronto'))],
    );
  }
}

// ---------------------------------------------------------------------------
// Configurações da sala
// ---------------------------------------------------------------------------
Future<void> showServerSettings(BuildContext context, Server s) => showDialog(context: context, builder: (_) => _ServerSettingsDialog(serverId: s.id));

class _ServerSettingsDialog extends StatefulWidget {
  final String serverId;
  const _ServerSettingsDialog({required this.serverId});
  @override
  State<_ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<_ServerSettingsDialog> {
  late final AppState app = context.read<AppState>();
  late final name = TextEditingController(text: app.serverById(widget.serverId)?.name);
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>().serverById(widget.serverId);
    if (s == null) return const SizedBox.shrink();
    return AlertDialog(
      title: const Text('Configurações da sala'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            ServerIcon(server: s, size: 72, selected: true),
            const SizedBox(width: 16),
            Expanded(
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final b = await _pickIcon();
                          if (b == null || !context.mounted) return;
                          setState(() => busy = true);
                          await runWithToast(context, () async {
                            final att = await app.uploadFile(b, 'icone.png');
                            await app.updateServer(s.id, iconUrl: att.url);
                          });
                          if (mounted) setState(() => busy = false);
                        },
                  child: const Text('Trocar ícone'),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          const Text('NOME DA SALA', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: P.textMuted)),
          const SizedBox(height: 6),
          TextField(controller: name, maxLength: 40, decoration: const InputDecoration(counterText: '')),
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 8),
          Row(children: [
            const Expanded(child: Text('Apagar a sala e todas as mensagens.', style: TextStyle(color: P.textMuted, fontSize: 13))),
            TextButton(
              onPressed: () async {
                if (!await confirm(context, title: 'Apagar "${s.name}"?', message: 'Isso não pode ser desfeito. Todos os canais e mensagens somem.', ok: 'Apagar sala', danger: true)) {
                  return;
                }
                if (!context.mounted) return;
                Navigator.pop(context);
                await runWithToast(context, () => app.deleteServer(s.id));
              },
              child: const Text('Apagar sala', style: TextStyle(color: P.red)),
            ),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar', style: TextStyle(color: P.textMuted))),
        FilledButton(
          onPressed: () async {
            final n = name.text.trim();
            if (n.isNotEmpty && n != s.name) await runWithToast(context, () => app.updateServer(s.id, name: n));
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

/// Menu da sala (clique direito no ícone ou no título).
Future<void> showServerMenu(BuildContext context, Server s, Offset pos) async {
  final app = context.read<AppState>();
  final owner = s.ownerId == app.me?.id;
  final v = await showContextMenu<String>(context, pos, [
    menuItem('invite', Icons.person_add_alt_1_rounded, 'Convidar pessoas'),
    if (owner) menuItem('text', Icons.tag_rounded, 'Criar canal de texto'),
    if (owner) menuItem('voice', Icons.volume_up_rounded, 'Criar canal de voz'),
    if (owner) menuItem('settings', Icons.settings_rounded, 'Configurações da sala'),
    if (!owner) menuItem('leave', Icons.logout_rounded, 'Sair da sala', danger: true),
  ]);
  if (!context.mounted || v == null) return;
  switch (v) {
    case 'invite':
      await showInviteDialog(context, s);
    case 'text':
    case 'voice':
      await createChannelFlow(context, s, v);
    case 'settings':
      await showServerSettings(context, s);
    case 'leave':
      if (!await confirm(context, title: 'Sair de "${s.name}"?', message: 'Você só volta com um novo convite.', ok: 'Sair', danger: true)) return;
      if (!context.mounted) return;
      final call = context.read<CallController>();
      if (call.channel?.serverId == s.id) await call.leave();
      if (context.mounted) await runWithToast(context, () => app.leaveServer(s.id));
  }
}

// ---------------------------------------------------------------------------
// Canais
// ---------------------------------------------------------------------------
Future<void> createChannelFlow(BuildContext context, Server s, String type) async {
  final n = await prompt(
    context,
    title: type == 'voice' ? 'Novo canal de voz' : 'Novo canal de texto',
    hint: type == 'voice' ? 'ex.: Jogando' : 'ex.: memes',
    ok: 'Criar canal',
    maxLength: 40,
  );
  if (n == null || n.isEmpty || !context.mounted) return;
  final app = context.read<AppState>();
  final ch = await runWithToast(context, () => app.createChannel(s.id, n, type));
  if (ch != null && context.mounted && type == 'text') openChannel(context, ch.id);
}

Future<void> showChannelMenu(BuildContext context, Channel c, Offset pos) async {
  final app = context.read<AppState>();
  final s = app.serverById(c.serverId);
  if (s == null) return;
  final owner = s.ownerId == app.me?.id;
  final v = await showContextMenu<String>(context, pos, [
    if (c.isText && c.unread) menuItem('read', Icons.mark_chat_read_rounded, 'Marcar como lido'),
    menuItem('invite', Icons.person_add_alt_1_rounded, 'Convidar pessoas'),
    if (owner) menuItem('rename', Icons.edit_rounded, 'Renomear canal'),
    if (owner && c.isText) menuItem('topic', Icons.short_text_rounded, 'Editar descrição'),
    if (owner) menuItem('delete', Icons.delete_rounded, 'Apagar canal', danger: true),
  ]);
  if (!context.mounted || v == null) return;
  switch (v) {
    case 'read':
      await app.markRead(c.id);
    case 'invite':
      await showInviteDialog(context, s);
    case 'rename':
      final n = await prompt(context, title: 'Renomear canal', initial: c.name, maxLength: 40);
      if (n != null && n.isNotEmpty && context.mounted) await runWithToast(context, () => app.updateChannel(c.id, name: n));
    case 'topic':
      final t = await prompt(context, title: 'Descrição do canal', initial: c.topic, maxLength: 200, hint: 'Sobre o que é este canal?');
      if (t != null && context.mounted) await runWithToast(context, () => app.updateChannel(c.id, topic: t));
    case 'delete':
      if (!await confirm(context, title: 'Apagar #${c.name}?', message: 'As mensagens deste canal serão apagadas.', ok: 'Apagar', danger: true)) return;
      if (context.mounted) await runWithToast(context, () => app.deleteChannel(c.id));
  }
}

// ---------------------------------------------------------------------------
// Nova conversa privada
// ---------------------------------------------------------------------------
Future<void> showNewDmDialog(BuildContext context) async {
  final app = context.read<AppState>();
  final friends = app.friendsWith('accepted');
  final picked = await showDialog<User>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Nova conversa'),
      content: SizedBox(
        width: 380,
        height: friends.isEmpty ? 80 : 360,
        child: friends.isEmpty
            ? const Center(child: Text('Adicione amigos primeiro para conversar no privado.', textAlign: TextAlign.center, style: TextStyle(color: P.textMuted)))
            : ListView(children: [
                for (final f in friends)
                  ListTile(
                    leading: Avatar(user: f.user, size: 36, presence: app.presenceOf(f.user.id), ringColor: P.bg2),
                    title: Text(f.user.displayName),
                    subtitle: Text('@${f.user.username}', style: const TextStyle(color: P.textFaint)),
                    onTap: () => Navigator.pop(ctx, f.user),
                  ),
              ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: P.textMuted)))],
    ),
  );
  if (picked == null || !context.mounted) return;
  final ch = await runWithToast(context, () => app.openDm(picked.id));
  if (ch != null && context.mounted) openChannel(context, ch.id);
}

// ---------------------------------------------------------------------------
// Perfil de alguém
// ---------------------------------------------------------------------------
/// Mostra o perfil de alguém: janela no PC, folha que sobe de baixo no celular.
Future<void> showUserProfile(BuildContext context, User u) {
  if (isWide(context)) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: SizedBox(width: 380, child: SingleChildScrollView(child: _ProfileView(userId: u.id, fallback: u))),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: _ProfileView(userId: u.id, fallback: u),
      ),
    ),
  );
}

class _ProfileView extends StatefulWidget {
  final String userId;
  final User fallback;
  const _ProfileView({required this.userId, required this.fallback});
  @override
  State<_ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<_ProfileView> {
  /// Perfil completo buscado no servidor (capa, cores, desde quando).
  User? fresh;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().fetchUser(widget.userId).then((u) {
      if (mounted) setState(() => fresh = u);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final live = app.userById(widget.userId);
    // o que está na memória vale mais (atualiza ao vivo); o buscado completa o resto
    var u = live ?? fresh ?? widget.fallback;
    final f = fresh;
    if (f != null) u = u.mergedWith(f);
    final isMe = u.id == app.me?.id;
    final friend = app.friends[u.id];

    Future<void> dm({bool call = false, bool video = false}) async {
      final ch = await runWithToast(context, () => app.openDm(u.id));
      if (ch == null || !context.mounted) return;
      Navigator.pop(context);
      openChannel(context, ch.id);
      if (call) await startDmCall(context, ch.id, video: video);
    }

    final Widget action;
    if (isMe) {
      action = FilledButton.icon(
        onPressed: () {
          Navigator.pop(context);
          openSettings(context);
        },
        icon: const Icon(Icons.edit_rounded, size: 18),
        label: const Text('Editar perfil'),
      );
    } else if (friend?.status == 'accepted') {
      action = Row(children: [
        Expanded(child: FilledButton.icon(onPressed: () => dm(), icon: const Icon(Icons.chat_bubble_rounded, size: 18), label: const Text('Mensagem'))),
        const SizedBox(width: 8),
        IconButton.filledTonal(tooltip: 'Ligar', onPressed: () => dm(call: true), icon: const Icon(Icons.call_rounded)),
        const SizedBox(width: 4),
        IconButton.filledTonal(tooltip: 'Vídeo', onPressed: () => dm(call: true, video: true), icon: const Icon(Icons.videocam_rounded)),
      ]);
    } else if (friend?.status == 'incoming') {
      action = FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: P.green),
        onPressed: () => runWithToast(context, () => app.acceptFriend(u.id), success: 'Agora vocês são amigos!'),
        icon: const Icon(Icons.check_rounded),
        label: const Text('Aceitar pedido de amizade'),
      );
    } else if (friend?.status == 'outgoing') {
      action = const OutlinedButton(onPressed: null, child: Text('Pedido de amizade enviado'));
    } else {
      action = FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: P.green),
        onPressed: () => runWithToast(context, () => app.addFriend(u.username)),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Adicionar amigo'),
      );
    }
    return ProfileCard(user: u, presence: app.presenceOf(u.id), actions: [action]);
  }
}
