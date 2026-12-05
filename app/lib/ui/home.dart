import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'account_switcher.dart';
import 'call_view.dart';
import 'chat_view.dart';
import 'common.dart';
import 'dialogs.dart';
import 'friends_page.dart';
import 'members_panel.dart';
import 'navigation.dart';
import 'security_settings.dart';
import 'settings_page.dart';
import 'update_prompt.dart';

/// Tela principal depois de entrar na conta.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  bool showMembers = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Quem ainda não tem e-mail na conta recebe um convite (uma vez) para cadastrar.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await maybeAskForEmail(context);
      if (mounted) await checkForUpdate(context);
    });
    // Quem deixa o Papo aberto o dia todo também fica sabendo das versões novas.
    _updateTimer = Timer.periodic(const Duration(hours: 6), (_) {
      if (mounted) checkForUpdate(context);
    });
  }

  Timer? _updateTimer;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updateTimer?.cancel();
    super.dispose();
  }

  // No celular o app quase nunca é fechado de verdade: ao voltar para ele, procura de novo.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) checkForUpdate(context);
  }

  @override
  Widget build(BuildContext context) {
    final call = context.read<CallController>();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyM, control: true, shift: true): () => call.toggleMute(),
        const SingleActivator(LogicalKeyboardKey.keyD, control: true, shift: true): () => call.toggleDeafen(),
      },
      child: Focus(autofocus: true, child: isWide(context) ? _wide(context) : _narrow(context)),
    );
  }

  Widget _wide(BuildContext context) {
    final app = context.watch<AppState>();
    final width = MediaQuery.sizeOf(context).width;
    final server = app.serverById(app.selectedServerId);
    Channel? current;
    if (server != null) {
      current = app.channelById(app.lastChannelByServer[server.id]) ?? server.textChannels.firstOrNull;
    }
    final members = server != null && current != null && current.isText && showMembers && width >= 1100;
    return Scaffold(
      body: Column(children: [
        const _ConnectionBanner(),
        const UpdateBanner(),
        Expanded(
          child: Row(children: [
            const ServerRail(),
            Container(
              width: 248,
              color: P.bg1,
              child: Column(children: [
                Expanded(child: server == null ? const HomeSidebar() : ServerSidebar(serverId: server.id)),
                const VoicePanel(),
                const UserPanel(),
              ]),
            ),
            Expanded(child: _main(app, server, current)),
            if (members) SizedBox(width: 240, child: MembersPanel(serverId: server.id)),
          ]),
        ),
      ]),
    );
  }

  Widget _main(AppState app, Server? server, Channel? current) {
    if (app.selectedServerId == null) {
      final dm = app.channelById(app.selectedDmId);
      if (dm == null) return const FriendsPage();
      return DmView(key: ValueKey(dm.id), channelId: dm.id);
    }
    if (server == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => app.selectHome());
      return const SizedBox.shrink();
    }
    if (current == null) {
      return Container(
        color: P.bg2,
        child: const Center(child: Text('Esta sala ainda não tem canais.', style: TextStyle(color: P.textMuted))),
      );
    }
    if (current.isVoice) return CallView(key: ValueKey(current.id), channelId: current.id);
    return ChatView(
      key: ValueKey(current.id),
      channelId: current.id,
      onToggleMembers: () => setState(() => showMembers = !showMembers),
    );
  }

  Widget _narrow(BuildContext context) {
    final app = context.watch<AppState>();
    final server = app.serverById(app.selectedServerId);
    return Scaffold(
      backgroundColor: P.bg0,
      body: Column(children: [
        OngoingCallBar(onOpen: () => openCurrentCall(context)),
        Expanded(
          child: SafeArea(
            top: !context.watch<CallController>().inCall,
            bottom: false,
            child: Column(children: [
              const _ConnectionBanner(),
              const UpdateBanner(),
              Expanded(
                child: Row(children: [
                  const ServerRail(),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: const BorderRadius.only(topLeft: Radius.circular(16)),
                      child: Container(color: P.bg1, child: server == null ? const HomeSidebar() : ServerSidebar(serverId: server.id)),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
        const SafeArea(top: false, child: UserPanel()),
      ]),
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner();
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.realtimeConnected) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: const Color(0xFF8A5A00),
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
        const SizedBox(width: 10),
        const Flexible(child: Text('Sem conexão com o servidor. Tentando reconectar...', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
        TextButton(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: Colors.white),
          onPressed: app.reconnectRealtimeIfNeeded,
          child: const Text('Tentar agora'),
        ),
      ]),
    );
  }
}

/// Conversa privada no PC: chamada em cima (quando ativa) e chat embaixo.
class DmView extends StatelessWidget {
  final String channelId;
  const DmView({super.key, required this.channelId});
  @override
  Widget build(BuildContext context) {
    final call = context.watch<CallController>();
    final inCall = call.channelId == channelId;
    return LayoutBuilder(builder: (context, box) {
      return Column(children: [
        if (inCall)
          SizedBox(
            height: (box.maxHeight * 0.55).clamp(300.0, 640.0),
            child: CallView(channelId: channelId),
          ),
        Expanded(child: ChatView(key: ValueKey('chat-$channelId'), channelId: channelId)),
      ]);
    });
  }
}

// ---------------------------------------------------------------------------
// Barra das salas (esquerda)
// ---------------------------------------------------------------------------
class ServerRail extends StatelessWidget {
  const ServerRail({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final call = context.watch<CallController>();
    final narrow = !isWide(context);
    final size = narrow ? 44.0 : 46.0;
    return Container(
      width: narrow ? 66 : 72,
      color: P.bg0,
      child: Column(children: [
        const SizedBox(height: 10),
        _RailItem(
          tooltip: 'Conversas e amigos',
          selected: app.selectedServerId == null,
          badge: app.unreadDmCount + app.pendingIncoming,
          onTap: app.selectHome,
          child: Logo(size: size),
        ),
        Container(width: 30, height: 2, margin: const EdgeInsets.symmetric(vertical: 8), decoration: BoxDecoration(color: P.bg3, borderRadius: BorderRadius.circular(1))),
        Expanded(
          child: ListView(padding: EdgeInsets.zero, children: [
            for (final s in app.servers)
              _RailItem(
                tooltip: s.name,
                selected: app.selectedServerId == s.id,
                unread: s.hasUnread,
                inVoice: call.channel?.serverId == s.id,
                onTap: () => app.selectServer(s.id),
                onSecondary: (pos) => showServerMenu(context, s, pos),
                child: ServerIcon(server: s, size: size, selected: app.selectedServerId == s.id),
              ),
            _RailItem(
              tooltip: 'Criar ou entrar numa sala',
              onTap: () => showCreateServerDialog(context),
              child: Container(
                width: size,
                height: size,
                decoration: const BoxDecoration(color: P.bg3, shape: BoxShape.circle),
                child: const Icon(Icons.add_rounded, color: P.green, size: 26),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _RailItem extends StatefulWidget {
  final String tooltip;
  final Widget child;
  final bool selected;
  final bool unread;
  final bool inVoice;
  final int badge;
  final VoidCallback onTap;
  final void Function(Offset)? onSecondary;
  const _RailItem({
    required this.tooltip,
    required this.child,
    required this.onTap,
    this.selected = false,
    this.unread = false,
    this.inVoice = false,
    this.badge = 0,
    this.onSecondary,
  });
  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    final pill = widget.selected ? 36.0 : (hover ? 18.0 : (widget.unread ? 8.0 : 0.0));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Stack(alignment: Alignment.center, children: [
        Positioned(
          left: 0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 4,
            height: pill,
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.horizontal(right: Radius.circular(4))),
          ),
        ),
        Tooltip(
          message: widget.tooltip,
          preferBelow: false,
          waitDuration: const Duration(milliseconds: 300),
          child: MouseRegion(
            onEnter: (_) => setState(() => hover = true),
            onExit: (_) => setState(() => hover = false),
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: widget.onTap,
              onSecondaryTapUp: widget.onSecondary == null ? null : (d) => widget.onSecondary!(d.globalPosition),
              onLongPressStart: widget.onSecondary == null ? null : (d) => widget.onSecondary!(d.globalPosition),
              child: Stack(clipBehavior: Clip.none, children: [
                widget.child,
                if (widget.badge > 0) Positioned(right: -4, bottom: -2, child: CountBadge(widget.badge)),
                if (widget.inVoice)
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: P.green, shape: BoxShape.circle, border: Border.all(color: P.bg0, width: 2.5)),
                      child: const Icon(Icons.volume_up_rounded, size: 10, color: Colors.white),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Barra lateral: início (amigos + conversas privadas)
// ---------------------------------------------------------------------------
class HomeSidebar extends StatelessWidget {
  const HomeSidebar({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final wide = isWide(context);
    final dms = app.sortedDms;
    return Column(children: [
      _SidebarHeader(
        child: Row(children: [
          const Expanded(child: Text('Conversas', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          IconButton(tooltip: 'Nova conversa', icon: const Icon(Icons.edit_square, size: 20), onPressed: () => showNewDmDialog(context)),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(top: 8, bottom: 12), children: [
          NavTile(
            leading: const Icon(Icons.people_alt_rounded, size: 22, color: P.textMuted),
            title: 'Amigos',
            selected: wide && app.selectedDmId == null,
            bold: app.pendingIncoming > 0,
            trailing: CountBadge(app.pendingIncoming),
            onTap: () {
              if (wide) {
                app.selectDm(null);
              } else {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const Scaffold(body: FriendsPage(showBack: true))));
              }
            },
          ),
          SectionLabel('Mensagens diretas', trailing: _SmallAdd(tip: 'Nova conversa', onTap: () => showNewDmDialog(context))),
          if (dms.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 4, 18, 0),
              child: Text('Suas conversas privadas aparecem aqui. Toque em um amigo para mandar mensagem.', style: TextStyle(color: P.textFaint, fontSize: 12.5)),
            ),
          for (final dm in dms) _DmTile(dm: dm, selected: wide && app.selectedDmId == dm.id),
        ]),
      ),
    ]);
  }
}

class _DmTile extends StatelessWidget {
  final Channel dm;
  final bool selected;
  const _DmTile({required this.dm, required this.selected});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = dm.recipient;
    final presence = u == null ? 'offline' : app.presenceOf(u.id);
    final inCall = app.voiceIn(dm.id).isNotEmpty;
    final typing = app.typingIn(dm.id).isNotEmpty;
    return NavTile(
      leading: Avatar(user: u, size: 34, presence: presence, ringColor: selected ? P.bg4 : P.bg1),
      title: u?.displayName ?? 'Conversa',
      subtitle: typing ? 'digitando...' : (inCall ? 'Em chamada' : (u?.about.isNotEmpty == true && presence != 'offline' ? u!.about : null)),
      bold: dm.unread,
      selected: selected,
      trailing: inCall
          ? const Icon(Icons.call_rounded, size: 18, color: P.green)
          : (dm.unread ? Container(width: 8, height: 8, decoration: const BoxDecoration(color: P.text, shape: BoxShape.circle)) : null),
      onTap: () => openChannel(context, dm.id),
      onSecondaryTap: u == null
          ? null
          : (pos) async {
              final v = await showContextMenu<String>(context, pos, [
                menuItem('profile', Icons.person_rounded, 'Ver perfil'),
                menuItem('call', Icons.call_rounded, 'Ligar'),
                menuItem('video', Icons.videocam_rounded, 'Chamada de vídeo'),
                if (dm.unread) menuItem('read', Icons.mark_chat_read_rounded, 'Marcar como lida'),
              ]);
              if (!context.mounted) return;
              switch (v) {
                case 'profile':
                  await showUserProfile(context, u);
                case 'call':
                case 'video':
                  openChannel(context, dm.id);
                  await startDmCall(context, dm.id, video: v == 'video');
                case 'read':
                  await app.markRead(dm.id);
              }
            },
    );
  }
}

class _SidebarHeader extends StatelessWidget {
  final Widget child;
  const _SidebarHeader({required this.child});
  @override
  Widget build(BuildContext context) => Container(
        height: 52,
        padding: const EdgeInsets.only(left: 16, right: 6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: P.border))),
        child: child,
      );
}

class _SmallAdd extends StatelessWidget {
  final String tip;
  final VoidCallback onTap;
  const _SmallAdd({required this.tip, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.add_rounded, size: 18, color: P.textFaint)),
        ),
      );
}

// ---------------------------------------------------------------------------
// Barra lateral: sala (canais)
// ---------------------------------------------------------------------------
class ServerSidebar extends StatelessWidget {
  final String serverId;
  const ServerSidebar({super.key, required this.serverId});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.serverById(serverId);
    if (s == null) return const SizedBox.shrink();
    final wide = isWide(context);
    final owner = s.ownerId == app.me?.id;
    final current = app.lastChannelByServer[s.id];
    return Column(children: [
      Builder(
        builder: (hctx) => Material(
          color: Colors.transparent,
          child: InkWell(
            onTapUp: (d) {
              final box = hctx.findRenderObject() as RenderBox;
              showServerMenu(context, s, box.localToGlobal(Offset(16, box.size.height)));
            },
            onTap: () {},
            child: _SidebarHeader(
              child: Row(children: [
                Expanded(child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.expand_more_rounded, color: P.textMuted)),
              ]),
            ),
          ),
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(bottom: 12), children: [
          if (s.members.length <= 1)
            Container(
              margin: const EdgeInsets.fromLTRB(10, 12, 10, 0),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: P.bg3, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Sua sala está pronta! 🎉', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                const Text('Chame seus amigos para conversar aqui.', style: TextStyle(color: P.textMuted, fontSize: 12.5)),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () => showInviteDialog(context, s),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: const Text('Convidar'),
                ),
              ]),
            ),
          SectionLabel('Canais de texto', trailing: owner ? _SmallAdd(tip: 'Criar canal de texto', onTap: () => createChannelFlow(context, s, 'text')) : null),
          for (final c in s.textChannels)
            NavTile(
              leading: Icon(Icons.tag_rounded, size: 20, color: c.unread ? P.text : P.textFaint),
              title: c.name,
              bold: c.unread,
              selected: wide && current == c.id,
              onTap: () => openChannel(context, c.id),
              onLongPress: () => showChannelMenu(context, c, _center(context)),
              onSecondaryTap: (pos) => showChannelMenu(context, c, pos),
            ),
          SectionLabel('Canais de voz', trailing: owner ? _SmallAdd(tip: 'Criar canal de voz', onTap: () => createChannelFlow(context, s, 'voice')) : null),
          for (final c in s.voiceChannels) _VoiceChannelTile(channel: c, selected: wide && current == c.id),
        ]),
      ),
    ]);
  }
}

Offset _center(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return Offset(size.width / 2 - 100, size.height / 2 - 80);
}

class _VoiceChannelTile extends StatelessWidget {
  final Channel channel;
  final bool selected;
  const _VoiceChannelTile({required this.channel, required this.selected});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final call = context.watch<CallController>();
    final people = app.voiceIn(channel.id);
    final mine = call.channelId == channel.id;
    final speakers = mine ? (call.room?.activeSpeakers.map((p) => p.identity).toSet() ?? const <String>{}) : const <String>{};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      NavTile(
        leading: Icon(Icons.volume_up_rounded, size: 20, color: mine ? P.green : P.textFaint),
        title: channel.name,
        selected: selected || mine,
        trailing: people.isEmpty ? null : Text('${people.length}', style: const TextStyle(color: P.textFaint, fontSize: 12)),
        onTap: () {
          openChannel(context, channel.id);
          // No PC entra direto na voz (como esperado); no celular mostra a tela antes.
          if (isWide(context) && !mine) call.join(channel.id);
        },
        onLongPress: () => showChannelMenu(context, channel, _center(context)),
        onSecondaryTap: (pos) => showChannelMenu(context, channel, pos),
      ),
      for (final v in people) _VoiceUser(state: v, speaking: speakers.contains(v.userId)),
    ]);
  }
}

class _VoiceUser extends StatelessWidget {
  final VoiceState state;
  final bool speaking;
  const _VoiceUser({required this.state, required this.speaking});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.userById(state.userId);
    return InkWell(
      onTap: u == null ? null : () => showUserProfile(context, u),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(42, 3, 12, 3),
        child: Row(children: [
          Avatar(user: u, size: 24, speaking: speaking),
          const SizedBox(width: 8),
          Expanded(
            child: Text(u?.displayName ?? '...', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: speaking ? P.text : P.textMuted)),
          ),
          if (state.screen)
            Container(
              margin: const EdgeInsets.only(left: 4),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: P.red, borderRadius: BorderRadius.circular(4)),
              child: const Text('AO VIVO', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white)),
            ),
          if (state.video) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.videocam_rounded, size: 15, color: P.textFaint)),
          if (state.muted && !state.deafened) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.mic_off_rounded, size: 15, color: P.red)),
          if (state.deafened) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.headset_off_rounded, size: 15, color: P.red)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Painel "Voz conectada" e painel do usuário (embaixo da barra lateral)
// ---------------------------------------------------------------------------
class VoicePanel extends StatelessWidget {
  const VoicePanel({super.key});
  @override
  Widget build(BuildContext context) {
    final call = context.watch<CallController>();
    final app = context.watch<AppState>();
    if (!call.inCall) return const SizedBox.shrink();
    final c = call.channel;
    final connected = call.status == CallStatus.connected;
    final label = switch (call.status) {
      CallStatus.connecting => 'Conectando...',
      CallStatus.reconnecting => 'Reconectando...',
      _ => 'Voz conectada',
    };
    final place = c == null ? '' : (c.isDm ? 'Chamada com ${c.recipient?.displayName ?? ''}' : '${c.name} / ${app.serverById(c.serverId)?.name ?? ''}');
    return Container(
      decoration: const BoxDecoration(color: Color(0xFF0F1218), border: Border(bottom: BorderSide(color: P.border))),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => openCurrentCall(context),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.signal_cellular_alt_rounded, size: 16, color: connected ? P.green : P.yellow),
                    const SizedBox(width: 4),
                    Text(label, style: TextStyle(color: connected ? P.green : P.yellow, fontWeight: FontWeight.w800, fontSize: 13.5)),
                  ]),
                  Text(place, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: P.textMuted, fontSize: 12)),
                ]),
              ),
            ),
          ),
          IconButton(tooltip: 'Desconectar', onPressed: () => call.leave(), icon: const Icon(Icons.call_end_rounded, color: P.red)),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: _PanelButton(
              icon: call.camera ? Icons.videocam_rounded : Icons.videocam_off_rounded,
              label: 'Câmera',
              active: call.camera,
              onTap: connected ? call.toggleCamera : null,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _PanelButton(
              icon: call.screen ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
              label: call.screen ? 'Parar' : 'Tela',
              active: call.screen,
              onTap: connected ? () => call.toggleScreen(context, () => pickScreenSource(context)) : null,
            ),
          ),
        ]),
      ]),
    );
  }
}

class _PanelButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;
  const _PanelButton({required this.icon, required this.label, required this.active, this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: active ? P.primary : P.bg3,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 18, color: onTap == null ? P.textFaint : Colors.white),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: onTap == null ? P.textFaint : Colors.white)),
            ]),
          ),
        ),
      );
}

class UserPanel extends StatelessWidget {
  const UserPanel({super.key});

  Future<void> _status(BuildContext context, Offset pos) async {
    final app = context.read<AppState>();
    final v = await showContextMenu<String>(context, pos, [
      for (final s in const ['online', 'idle', 'dnd', 'invisible'])
        PopupMenuItem(
          value: s,
          height: 40,
          child: Row(children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: P.presence(s), shape: BoxShape.circle)),
            const SizedBox(width: 12),
            Text(P.presenceLabel(s)),
            if (app.me?.statusPref == s) ...[const Spacer(), const Icon(Icons.check_rounded, size: 18, color: P.primary)],
          ]),
        ),
      const PopupMenuDivider(),
      menuItem('profile', Icons.edit_rounded, 'Editar perfil'),
      menuItem('switch', Icons.switch_account_rounded, 'Trocar de conta'),
    ]);
    if (v == null || !context.mounted) return;
    if (v == 'profile') {
      await openSettings(context);
    } else if (v == 'switch') {
      await showAccountSwitcher(context);
    } else {
      await runWithToast(context, () => app.updateProfile({'statusPref': v}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final call = context.watch<CallController>();
    final me = app.me;
    if (me == null) return const SizedBox.shrink();
    return Container(
      height: 58,
      color: const Color(0xFF0F1218),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        Expanded(
          child: Builder(
            builder: (bctx) => InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                final box = bctx.findRenderObject() as RenderBox;
                _status(context, box.localToGlobal(const Offset(0, -280)));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(children: [
                  Avatar(user: me, size: 36, presence: app.presenceOf(me.id), ringColor: const Color(0xFF0F1218)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(me.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      Text(P.presenceLabel(app.presenceOf(me.id)), maxLines: 1, style: const TextStyle(color: P.textFaint, fontSize: 12)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: call.muted ? 'Ativar microfone (Ctrl+Shift+M)' : 'Silenciar (Ctrl+Shift+M)',
          onPressed: call.toggleMute,
          icon: Icon(call.muted ? Icons.mic_off_rounded : Icons.mic_rounded, color: call.muted ? P.red : P.textMuted, size: 21),
        ),
        IconButton(
          tooltip: call.deafened ? 'Voltar a ouvir (Ctrl+Shift+D)' : 'Ensurdecer (Ctrl+Shift+D)',
          onPressed: call.toggleDeafen,
          icon: Icon(call.deafened ? Icons.headset_off_rounded : Icons.headset_rounded, color: call.deafened ? P.red : P.textMuted, size: 21),
        ),
        IconButton(
          tooltip: 'Configurações',
          onPressed: () => openSettings(context),
          icon: const Icon(Icons.settings_rounded, color: P.textMuted, size: 21),
        ),
      ]),
    );
  }
}
