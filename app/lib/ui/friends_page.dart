import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'chat_view.dart' show startDmCall;
import 'common.dart';
import 'navigation.dart';

/// Lista de amigos: online, todos, pedidos pendentes e adicionar.
class FriendsPage extends StatefulWidget {
  final bool showBack;
  const FriendsPage({super.key, this.showBack = false});
  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  int tab = 0; // 0 online, 1 todos, 2 pendentes, 3 adicionar

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    if (app.friendsWith('accepted').isEmpty) tab = app.pendingIncoming > 0 ? 2 : 3;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final pending = app.pendingIncoming;
    final tabs = <(String, int)>[('Online', 0), ('Todos', 1), ('Pendentes', 2)];
    return Container(
      color: P.bg2,
      child: SafeArea(
        child: Column(children: [
          Container(
            height: 52,
            padding: EdgeInsets.only(left: widget.showBack ? 4 : 16, right: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: P.border))),
            child: Row(children: [
              if (widget.showBack) IconButton(tooltip: 'Voltar', icon: const Icon(Icons.arrow_back_rounded), onPressed: () => Navigator.maybePop(context)),
              const Icon(Icons.people_alt_rounded, color: P.textMuted, size: 22),
              const SizedBox(width: 10),
              const Text('Amigos', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final t in tabs)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: _TabChip(
                          label: t.$1,
                          selected: tab == t.$2,
                          badge: t.$2 == 2 ? pending : 0,
                          onTap: () => setState(() => tab = t.$2),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: _TabChip(label: 'Adicionar amigo', selected: tab == 3, green: true, onTap: () => setState(() => tab = 3)),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
          Expanded(child: tab == 3 ? const _AddFriend() : _FriendList(tab: tab)),
        ]),
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool green;
  final int badge;
  final VoidCallback onTap;
  const _TabChip({required this.label, required this.selected, required this.onTap, this.green = false, this.badge = 0});
  @override
  Widget build(BuildContext context) {
    final bg = green ? (selected ? Colors.transparent : P.green) : (selected ? P.bg4 : Colors.transparent);
    final fg = green ? (selected ? P.green : Colors.white) : (selected ? P.text : P.textMuted);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 14)),
            if (badge > 0) ...[const SizedBox(width: 6), CountBadge(badge)],
          ]),
        ),
      ),
    );
  }
}

class _FriendList extends StatelessWidget {
  final int tab;
  const _FriendList({required this.tab});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    List<Friend> list;
    String title;
    if (tab == 2) {
      list = [...app.friendsWith('incoming'), ...app.friendsWith('outgoing')];
      title = 'Pendentes';
    } else {
      list = app.friendsWith('accepted');
      if (tab == 0) list = list.where((f) => app.presenceOf(f.user.id) != 'offline').toList();
      title = tab == 0 ? 'Online' : 'Todos os amigos';
    }
    if (list.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(tab == 2 ? Icons.mark_email_unread_outlined : Icons.sentiment_satisfied_alt_rounded, size: 64, color: P.textFaint),
            const SizedBox(height: 14),
            Text(
              switch (tab) {
                0 => 'Nenhum amigo online agora.',
                2 => 'Nenhum pedido de amizade pendente.',
                _ => 'Você ainda não tem amigos aqui. Adicione pelo nome de usuário!',
              },
              textAlign: TextAlign.center,
              style: const TextStyle(color: P.textMuted),
            ),
          ]),
        ),
      );
    }
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 20), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
        child: Text('${title.toUpperCase()} — ${list.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: P.textFaint, letterSpacing: 0.5)),
      ),
      for (final f in list) _FriendRow(friend: f),
    ]);
  }
}

class _FriendRow extends StatefulWidget {
  final Friend friend;
  const _FriendRow({required this.friend});
  @override
  State<_FriendRow> createState() => _FriendRowState();
}

class _FriendRowState extends State<_FriendRow> {
  bool hover = false;

  Future<void> _message() async {
    final app = context.read<AppState>();
    final ch = await runWithToast(context, () => app.openDm(widget.friend.user.id));
    if (ch != null && mounted) openChannel(context, ch.id);
  }

  Future<void> _call(bool video) async {
    final app = context.read<AppState>();
    final ch = await runWithToast(context, () => app.openDm(widget.friend.user.id));
    if (ch == null || !mounted) return;
    openChannel(context, ch.id);
    await startDmCall(context, ch.id, video: video);
  }

  Future<void> _remove() async {
    final f = widget.friend;
    final app = context.read<AppState>();
    final isFriend = f.status == 'accepted';
    if (isFriend &&
        !await confirm(context, title: 'Remover ${f.user.displayName}?', message: 'Vocês deixam de ser amigos. A conversa continua salva.', ok: 'Remover', danger: true)) {
      return;
    }
    if (!mounted) return;
    await runWithToast(context, () => app.removeFriend(f.user.id));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final f = widget.friend;
    final presence = app.presenceOf(f.user.id);
    final subtitle = switch (f.status) {
      'incoming' => 'Quer ser seu amigo',
      'outgoing' => 'Pedido enviado',
      _ => f.user.about.isNotEmpty && presence != 'offline' ? f.user.about : P.presenceLabel(presence),
    };
    return MouseRegion(
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: Container(
        decoration: BoxDecoration(
          color: hover ? P.bg3 : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: const Border(top: BorderSide(color: P.border, width: 0.5)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: f.status == 'accepted' ? _message : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(children: [
              Avatar(user: f.user, size: 40, presence: presence, ringColor: hover ? P.bg3 : P.bg2),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(f.user.displayName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                    const SizedBox(width: 6),
                    Flexible(child: Text('@${f.user.username}', overflow: TextOverflow.ellipsis, style: const TextStyle(color: P.textFaint, fontSize: 13))),
                  ]),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: P.textMuted, fontSize: 13)),
                ]),
              ),
              if (f.status == 'accepted') ...[
                _RoundAction(icon: Icons.chat_bubble_rounded, tip: 'Mensagem', onTap: _message),
                _RoundAction(icon: Icons.call_rounded, tip: 'Ligar', onTap: () => _call(false)),
                _RoundAction(icon: Icons.videocam_rounded, tip: 'Chamada de vídeo', onTap: () => _call(true)),
                _RoundAction(icon: Icons.person_remove_rounded, tip: 'Remover amigo', danger: true, onTap: _remove),
              ] else if (f.status == 'incoming') ...[
                _RoundAction(icon: Icons.check_rounded, tip: 'Aceitar', color: P.green, onTap: () => runWithToast(context, () => app.acceptFriend(f.user.id))),
                _RoundAction(icon: Icons.close_rounded, tip: 'Recusar', danger: true, onTap: _remove),
              ] else
                _RoundAction(icon: Icons.close_rounded, tip: 'Cancelar pedido', danger: true, onTap: _remove),
            ]),
          ),
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final bool danger;
  final Color? color;
  const _RoundAction({required this.icon, required this.tip, required this.onTap, this.danger = false, this.color});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Tooltip(
          message: tip,
          child: Material(
            color: P.bg1,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(9),
                child: Icon(icon, size: 19, color: color ?? (danger ? P.red : P.textMuted)),
              ),
            ),
          ),
        ),
      );
}

class _AddFriend extends StatefulWidget {
  const _AddFriend();
  @override
  State<_AddFriend> createState() => _AddFriendState();
}

class _AddFriendState extends State<_AddFriend> {
  final ctrl = TextEditingController();
  bool busy = false;
  String? result;
  bool ok = false;

  Future<void> _send() async {
    final name = ctrl.text.trim().replaceFirst('@', '');
    if (name.isEmpty) return;
    setState(() {
      busy = true;
      result = null;
    });
    try {
      final msg = await context.read<AppState>().addFriend(name);
      setState(() {
        ok = true;
        result = msg;
        ctrl.clear();
      });
    } catch (e) {
      setState(() {
        ok = false;
        result = errorText(e);
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<AppState>().me;
    return ListView(padding: const EdgeInsets.all(24), children: [
      const Text('ADICIONAR AMIGO', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      const Text('Digite o nome de usuário da pessoa. Ela precisa ter conta neste mesmo servidor.', style: TextStyle(color: P.textMuted)),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
        decoration: BoxDecoration(
          color: P.bg0,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: result == null ? P.border : (ok ? P.green : P.red)),
        ),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: ctrl,
              autocorrect: false,
              autofocus: isWide(context),
              decoration: const InputDecoration(
                hintText: 'nome.de.usuario',
                prefixIcon: Icon(Icons.alternate_email, color: P.textFaint),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
              onSubmitted: (_) => _send(),
            ),
          ),
          FilledButton(onPressed: busy ? null : _send, child: Text(busy ? 'Enviando...' : 'Enviar pedido')),
        ]),
      ),
      if (result != null) ...[
        const SizedBox(height: 10),
        Text(result!, style: TextStyle(color: ok ? P.green : P.red, fontSize: 13.5)),
      ],
      const SizedBox(height: 32),
      if (me != null)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: P.bg1, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            const Icon(Icons.badge_rounded, color: P.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(TextSpan(children: [
                const TextSpan(text: 'Seu nome de usuário é ', style: TextStyle(color: P.textMuted)),
                TextSpan(text: '@${me.username}', style: const TextStyle(fontWeight: FontWeight.w800)),
                const TextSpan(text: '. Passe para seus amigos te adicionarem.', style: TextStyle(color: P.textMuted)),
              ])),
            ),
          ]),
        ),
    ]);
  }
}
