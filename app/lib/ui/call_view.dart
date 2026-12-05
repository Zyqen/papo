import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'common.dart';
import 'screen_fullscreen.dart';
import 'settings_page.dart';

/// Tela de um canal de voz / chamada privada.
class CallView extends StatelessWidget {
  final String channelId;
  final bool showBack;
  const CallView({super.key, required this.channelId, this.showBack = false});

  @override
  Widget build(BuildContext context) {
    final call = context.watch<CallController>();
    final app = context.watch<AppState>();
    final channel = app.channelById(channelId);
    if (channel == null) return const Center(child: Text('Canal não encontrado.'));
    final inThis = call.channelId == channelId;
    return Container(
      color: const Color(0xFF0D0F14),
      child: SafeArea(
        child: Column(
          children: [
            _CallTopBar(channel: channel, showBack: showBack),
            Expanded(child: inThis ? const _Stage() : _JoinPrompt(channel: channel)),
            if (inThis) const CallControls(),
          ],
        ),
      ),
    );
  }
}

String channelTitle(Channel c) => c.isDm ? (c.recipient?.displayName ?? 'Chamada') : c.name;

class _CallTopBar extends StatefulWidget {
  final Channel channel;
  final bool showBack;
  const _CallTopBar({required this.channel, required this.showBack});
  @override
  State<_CallTopBar> createState() => _CallTopBarState();
}

class _CallTopBarState extends State<_CallTopBar> {
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final call = context.watch<CallController>();
    final inThis = call.channelId == widget.channel.id;
    String status = '';
    Color statusColor = P.textFaint;
    if (inThis) {
      switch (call.status) {
        case CallStatus.connecting:
          status = 'Conectando...';
          statusColor = P.yellow;
        case CallStatus.reconnecting:
          status = 'Reconectando...';
          statusColor = P.yellow;
        case CallStatus.connected:
          status = call.connectedAt != null ? formatDuration(DateTime.now().difference(call.connectedAt!)) : '';
          statusColor = P.green;
        case CallStatus.idle:
          break;
      }
    }
    return Container(
      height: 52,
      padding: EdgeInsets.only(left: widget.showBack ? 4 : 16, right: 12),
      child: Row(children: [
        if (widget.showBack) IconButton(icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 28), tooltip: 'Minimizar', onPressed: () => Navigator.maybePop(context)),
        Icon(widget.channel.isDm ? Icons.call_rounded : Icons.volume_up_rounded, color: P.textMuted, size: 20),
        const SizedBox(width: 8),
        Flexible(child: Text(channelTitle(widget.channel), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
        if (status.isNotEmpty) ...[
          const SizedBox(width: 10),
          Container(width: 8, height: 8, decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(status, style: TextStyle(color: statusColor, fontSize: 13, fontWeight: FontWeight.w600)),
        ],
        const Spacer(),
        if (inThis && call.participantCount > 0)
          Row(children: [
            const Icon(Icons.people_alt_rounded, size: 18, color: P.textFaint),
            const SizedBox(width: 4),
            Text('${call.participantCount}', style: const TextStyle(color: P.textMuted)),
          ]),
      ]),
    );
  }
}

class _JoinPrompt extends StatelessWidget {
  final Channel channel;
  const _JoinPrompt({required this.channel});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final call = context.watch<CallController>();
    final people = app.voiceIn(channel.id);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (people.isEmpty)
            Container(
              width: 96,
              height: 96,
              decoration: const BoxDecoration(gradient: P.brandGradient, shape: BoxShape.circle),
              child: const Icon(Icons.graphic_eq_rounded, size: 48, color: Colors.white),
            )
          else
            SizedBox(
              height: 72,
              width: 72.0 + (people.take(6).length - 1) * 50,
              child: Stack(children: [
                for (final (i, v) in people.take(6).indexed)
                  Positioned(
                    left: i * 50.0,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(color: Color(0xFF0D0F14), shape: BoxShape.circle),
                      child: Avatar(user: app.userById(v.userId), size: 64),
                    ),
                  ),
              ]),
            ),
          const SizedBox(height: 20),
          Text(channelTitle(channel), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            people.isEmpty ? 'Ninguém aqui ainda. Entre e chame a galera!' : '${people.map((v) => app.userById(v.userId)?.displayName ?? '?').join(', ')} ${people.length == 1 ? 'está' : 'estão'} aqui',
            textAlign: TextAlign.center,
            style: const TextStyle(color: P.textMuted),
          ),
          if (call.error != null) ...[
            const SizedBox(height: 12),
            Text(call.error!, textAlign: TextAlign.center, style: const TextStyle(color: P.red)),
          ],
          const SizedBox(height: 24),
          Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: P.green, minimumSize: const Size(170, 48)),
              onPressed: () => call.join(channel.id),
              icon: const Icon(Icons.call_rounded),
              label: const Text('Entrar com voz'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(170, 48)),
              onPressed: () => call.join(channel.id, video: true),
              icon: const Icon(Icons.videocam_rounded),
              label: const Text('Entrar com vídeo'),
            ),
          ]),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Palco (grade de vídeos)
// ---------------------------------------------------------------------------
class _Stage extends StatelessWidget {
  const _Stage();

  @override
  Widget build(BuildContext context) {
    final call = context.watch<CallController>();
    if (call.status == CallStatus.connecting && call.room == null) {
      return const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Conectando à chamada...', style: TextStyle(color: P.textMuted)),
        ]),
      );
    }
    final tiles = call.tiles;
    final channel = call.channel;
    if (call.outgoingRinging && call.isDmCall && (call.room?.remoteParticipants.isEmpty ?? true)) {
      return _Ringing(user: channel?.recipient);
    }
    final focused = tiles.where((t) => t.key == call.focusedKey).firstOrNull;
    return Column(children: [
      if (call.notice != null) _NoticeBar(text: call.notice!, onClose: call.clearNotice),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: focused != null ? _FocusLayout(focused: focused, others: tiles.where((t) => t != focused).toList()) : _Grid(tiles: tiles),
        ),
      ),
    ]);
  }
}

class _NoticeBar extends StatelessWidget {
  final String text;
  final VoidCallback onClose;
  const _NoticeBar({required this.text, required this.onClose});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(8, 4, 8, 0),
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: BoxDecoration(color: P.bg3, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: P.yellow),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
          IconButton(tooltip: 'Fechar', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 18), onPressed: onClose),
        ]),
      );
}

class _Ringing extends StatefulWidget {
  final User? user;
  const _Ringing({this.user});
  @override
  State<_Ringing> createState() => _RingingState();
}

class _RingingState extends State<_Ringing> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedBuilder(
            animation: c,
            builder: (_, child) => Container(
              padding: EdgeInsets.all(10 + 14 * sin(c.value * pi)),
              decoration: BoxDecoration(shape: BoxShape.circle, color: P.primary.withValues(alpha: 0.12 + 0.12 * sin(c.value * pi))),
              child: child,
            ),
            child: Avatar(user: widget.user, size: 110),
          ),
          const SizedBox(height: 24),
          Text(widget.user?.displayName ?? '', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('Chamando...', style: TextStyle(color: P.textMuted, fontSize: 15)),
        ]),
      );
}

class _Grid extends StatelessWidget {
  final List<CallTile> tiles;
  const _Grid({required this.tiles});
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final n = max(1, tiles.length);
      // Escolhe o número de colunas que deixa cada quadro maior (proporção 16:9).
      var best = 1;
      var bestArea = 0.0;
      for (var cols = 1; cols <= n; cols++) {
        final rows = (n / cols).ceil();
        var w = (box.maxWidth - (cols - 1) * 8) / cols;
        var h = w * 9 / 16;
        if (h * rows + (rows - 1) * 8 > box.maxHeight) {
          h = (box.maxHeight - (rows - 1) * 8) / rows;
          w = h * 16 / 9;
        }
        if (w * h > bestArea) {
          bestArea = w * h;
          best = cols;
        }
      }
      final rows = (n / best).ceil();
      var w = (box.maxWidth - (best - 1) * 8) / best;
      var h = w * 9 / 16;
      if (h * rows + (rows - 1) * 8 > box.maxHeight) {
        h = (box.maxHeight - (rows - 1) * 8) / rows;
        w = h * 16 / 9;
      }
      return Center(
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [for (final t in tiles) SizedBox(width: w, height: h, child: ParticipantTile(tile: t, key: ValueKey(t.key)))],
        ),
      );
    });
  }
}

class _FocusLayout extends StatelessWidget {
  final CallTile focused;
  final List<CallTile> others;
  const _FocusLayout({required this.focused, required this.others});
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final side = box.maxWidth > 900 && box.maxWidth / box.maxHeight > 1.4;
      final strip = others.isEmpty
          ? null
          : side
              ? SizedBox(
                  width: 220,
                  child: ListView(children: [
                    for (final t in others) Padding(padding: const EdgeInsets.only(bottom: 8), child: SizedBox(height: 124, child: ParticipantTile(tile: t, key: ValueKey(t.key), compact: true))),
                  ]),
                )
              : SizedBox(
                  height: 100,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final t in others) Padding(padding: const EdgeInsets.only(right: 8), child: SizedBox(width: 168, child: ParticipantTile(tile: t, key: ValueKey(t.key), compact: true))),
                  ]),
                );
      final main = ParticipantTile(tile: focused, key: ValueKey(focused.key), focused: true);
      if (strip == null) return main;
      return side
          ? Row(children: [Expanded(child: main), const SizedBox(width: 8), strip])
          : Column(children: [Expanded(child: main), const SizedBox(height: 8), strip]);
    });
  }
}

class ParticipantTile extends StatefulWidget {
  final CallTile tile;
  final bool compact;
  final bool focused;
  const ParticipantTile({super.key, required this.tile, this.compact = false, this.focused = false});
  @override
  State<ParticipantTile> createState() => _ParticipantTileState();
}

class _ParticipantTileState extends State<ParticipantTile> {
  bool hover = false;

  Participant get p => widget.tile.participant;

  @override
  void initState() {
    super.initState();
    p.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant ParticipantTile old) {
    super.didUpdateWidget(old);
    if (old.tile.participant != p) {
      old.tile.participant.removeListener(_changed);
      p.addListener(_changed);
    }
  }

  @override
  void dispose() {
    p.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  User? _user(AppState app) {
    final u = app.userById(p.identity);
    if (u != null) return u;
    Map<String, dynamic> meta = {};
    try {
      meta = jsonDecode(p.metadata ?? '{}') as Map<String, dynamic>;
    } catch (_) {}
    return User(id: p.identity, username: (meta['username'] ?? '') as String, displayName: p.name.isEmpty ? '?' : p.name, avatarUrl: meta['avatarUrl'] as String?, accent: (meta['accent'] ?? 0) as int);
  }

  Future<void> _menu(Offset pos) async {
    final call = context.read<CallController>();
    if (widget.tile.isLocal) {
      call.focus(widget.tile.key);
      return;
    }
    await showDialog(context: context, builder: (_) => _VolumeDialog(userId: p.identity, name: p.name));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final call = context.read<CallController>();
    final user = _user(app);
    final track = widget.tile.videoTrack;
    final screen = widget.tile.isScreen;
    final local = widget.tile.isLocal;
    // O mudo vem do Papo (no Android, com o som da tela ligado, o microfone fica aberto
    // levando só o som da tela, mas a pessoa continua no mudo).
    final selfMuted = local ? call.muted : (app.voiceStates[p.identity]?.muted ?? false);
    final micOff = selfMuted || !p.isMicrophoneEnabled();
    final speaking = p.isSpeaking && !screen && !selfMuted;

    Widget content;
    if (track != null) {
      content = VideoTrackRenderer(
        track,
        fit: screen || widget.focused ? VideoViewFit.contain : VideoViewFit.cover,
        mirrorMode: local && !screen && call.cameraPosition == CameraPosition.front ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off,
      );
    } else if (screen && local) {
      content = const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.screen_share_rounded, size: 40, color: P.primary),
          SizedBox(height: 8),
          Text('Você está compartilhando a tela', style: TextStyle(color: P.textMuted)),
        ]),
      );
    } else {
      content = LayoutBuilder(
        builder: (_, box) => Center(child: Avatar(user: user, size: min(96, box.maxHeight * 0.45), speaking: speaking)),
      );
    }

    final name = local ? '${user?.displayName ?? 'Você'} (você)' : (user?.displayName ?? p.name);
    // Tela de outra pessoa: dá para abrir em tela cheia (botão, ou dois toques).
    final canFullscreen = screen && !local && track != null;
    final touch = !kIsWeb && lkPlatformIsMobile();
    final showButtons = !widget.compact && (hover || (touch && canFullscreen));
    return MouseRegion(
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        onTap: () => call.focus(widget.tile.key),
        onDoubleTap: canFullscreen ? () => openScreenFullscreen(context, p.identity) : () => call.focus(widget.tile.key),
        onSecondaryTapUp: (d) => _menu(d.globalPosition),
        onLongPress: () => _menu(Offset.zero),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: track != null ? Colors.black : P.bg3,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: speaking ? P.green : Colors.transparent, width: 2.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(children: [
            Positioned.fill(child: content),
            Positioned(
              left: 8,
              bottom: 8,
              right: 8,
              child: Row(children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(6)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (screen) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.screen_share_rounded, size: 14, color: P.text)),
                      if (micOff && !screen) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.mic_off_rounded, size: 14, color: P.red)),
                      Flexible(
                        child: Text(
                          screen ? 'Tela de ${user?.displayName ?? p.name}' : name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: widget.compact ? 11 : 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ]),
                  ),
                ),
                if (!local && !screen) ...[const SizedBox(width: 6), _Quality(p.connectionQuality)],
              ]),
            ),
            if (showButtons)
              Positioned(
                right: 8,
                top: 8,
                child: Row(children: [
                  if (hover && !local)
                    _TileButton(icon: Icons.volume_up_rounded, tip: 'Volume', onTap: () => _menu(Offset.zero)),
                  if (hover)
                    _TileButton(
                      icon: call.focusedKey == widget.tile.key ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
                      tip: call.focusedKey == widget.tile.key ? 'Voltar à grade' : 'Destacar',
                      onTap: () => call.focus(widget.tile.key),
                    ),
                  if (canFullscreen)
                    _TileButton(
                      icon: Icons.fullscreen_rounded,
                      tip: 'Tela cheia',
                      big: touch,
                      onTap: () => openScreenFullscreen(context, p.identity),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

class _TileButton extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final bool big; // maior no celular, para acertar com o dedo
  const _TileButton({required this.icon, required this.tip, required this.onTap, this.big = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Tooltip(
          message: tip,
          child: Material(
            color: Colors.black.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Padding(padding: EdgeInsets.all(big ? 9 : 6), child: Icon(icon, size: big ? 24 : 18)),
            ),
          ),
        ),
      );
}

class _Quality extends StatelessWidget {
  final ConnectionQuality q;
  const _Quality(this.q);
  @override
  Widget build(BuildContext context) {
    final (color, bars, label) = switch (q) {
      ConnectionQuality.excellent => (P.green, 3, 'Conexão excelente'),
      ConnectionQuality.good => (P.green, 2, 'Conexão boa'),
      ConnectionQuality.poor => (P.yellow, 1, 'Conexão fraca'),
      ConnectionQuality.lost => (P.red, 0, 'Conexão perdida'),
      _ => (P.textFaint, 0, ''),
    };
    if (label.isEmpty) return const SizedBox.shrink();
    return Tooltip(
      message: label,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(6)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 3,
              height: 5.0 + i * 3,
              margin: const EdgeInsets.only(right: 1.5),
              color: i < bars ? color : P.textFaint.withValues(alpha: 0.5),
            ),
        ]),
      ),
    );
  }
}

class _VolumeDialog extends StatefulWidget {
  final String userId;
  final String name;
  const _VolumeDialog({required this.userId, required this.name});
  @override
  State<_VolumeDialog> createState() => _VolumeDialogState();
}

class _VolumeDialogState extends State<_VolumeDialog> {
  late double v = context.read<CallController>().volumeOf(widget.userId);
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Volume de ${widget.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const Icon(Icons.volume_down_rounded, color: P.textMuted),
            Expanded(
              child: Slider(
                value: v,
                min: 0,
                max: 2,
                divisions: 20,
                label: '${(v * 100).round()}%',
                onChanged: (x) {
                  setState(() => v = x);
                  context.read<CallController>().setVolume(widget.userId, x);
                },
              ),
            ),
            const Icon(Icons.volume_up_rounded, color: P.textMuted),
          ]),
          Text('${(v * 100).round()}%', style: const TextStyle(color: P.textMuted)),
          if (kIsWeb) const Text('(ajuste de volume não disponível na versão web)', style: TextStyle(color: P.textFaint, fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => context.read<CallController>().setVolume(widget.userId, 1), child: const Text('Restaurar')),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Pronto')),
        ],
      );
}

// ---------------------------------------------------------------------------
// Controles
// ---------------------------------------------------------------------------
class CallControls extends StatelessWidget {
  const CallControls({super.key});

  @override
  Widget build(BuildContext context) {
    final call = context.watch<CallController>();
    final mobile = !kIsWeb && lkPlatformIsMobile();
    final connected = call.status == CallStatus.connected || call.status == CallStatus.reconnecting;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          CircleControl(
            icon: call.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
            label: call.muted ? 'Ativar microfone' : 'Silenciar',
            active: !call.muted,
            danger: call.muted,
            onTap: connected ? call.toggleMute : null,
          ),
          CircleControl(
            icon: call.camera ? Icons.videocam_rounded : Icons.videocam_off_rounded,
            label: call.camera ? 'Desligar câmera' : 'Ligar câmera',
            active: call.camera,
            onTap: connected ? call.toggleCamera : null,
          ),
          CircleControl(
            icon: call.screen ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded,
            label: call.screen ? 'Parar de compartilhar' : 'Compartilhar tela',
            active: call.screen,
            highlight: call.screen,
            onTap: connected ? () => call.toggleScreen(context, () => pickScreenSource(context)) : null,
          ),
          if (mobile && call.camera)
            CircleControl(icon: Icons.cameraswitch_rounded, label: 'Virar câmera', onTap: call.flipCamera),
          if (mobile)
            CircleControl(
              icon: call.speakerOn ? Icons.volume_up_rounded : Icons.phone_in_talk_rounded,
              label: call.speakerOn ? 'Alto-falante' : 'Fone/ouvido',
              active: call.speakerOn,
              onTap: call.toggleSpeaker,
            ),
          CircleControl(
            icon: call.deafened ? Icons.headset_off_rounded : Icons.headset_rounded,
            label: call.deafened ? 'Voltar a ouvir' : 'Ensurdecer',
            danger: call.deafened,
            active: !call.deafened,
            onTap: connected ? call.toggleDeafen : null,
          ),
          if (!mobile)
            CircleControl(
              icon: Icons.settings_rounded,
              label: 'Áudio e vídeo',
              onTap: () => showDialog(context: context, builder: (_) => const Dialog(child: SizedBox(width: 560, height: 640, child: VoiceVideoSettings(inDialog: true)))),
            ),
          CircleControl(
            icon: Icons.call_end_rounded,
            label: 'Sair da chamada',
            filled: P.red,
            onTap: () => call.leave(),
          ),
        ],
      ),
    );
  }
}

class CircleControl extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool danger;
  final bool highlight;
  final Color? filled;
  final VoidCallback? onTap;
  final double size;
  const CircleControl({
    super.key,
    required this.icon,
    required this.label,
    this.active = false,
    this.danger = false,
    this.highlight = false,
    this.filled,
    this.onTap,
    this.size = 52,
  });
  @override
  Widget build(BuildContext context) {
    final bg = filled ?? (highlight ? P.primary : (danger ? const Color(0xFF3A1D24) : (active ? P.bg4 : P.bg3)));
    final fg = filled != null || highlight ? Colors.white : (danger ? P.red : P.text);
    return Tooltip(
      message: label,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: Material(
          color: bg,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: Icon(icon, color: fg, size: size * 0.46)),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Escolha de tela/janela (PC)
// ---------------------------------------------------------------------------
Future<rtc.DesktopCapturerSource?> pickScreenSource(BuildContext context) {
  return showDialog<rtc.DesktopCapturerSource>(context: context, builder: (_) => const _ScreenPicker());
}

class _ScreenPicker extends StatefulWidget {
  const _ScreenPicker();
  @override
  State<_ScreenPicker> createState() => _ScreenPickerState();
}

class _ScreenPickerState extends State<_ScreenPicker> {
  List<rtc.DesktopCapturerSource> sources = [];
  rtc.SourceType type = rtc.SourceType.Screen;
  rtc.DesktopCapturerSource? selected;
  bool loading = true;
  String? error;
  final subs = <StreamSubscription>[];
  Timer? refresh;

  @override
  void initState() {
    super.initState();
    _load();
    subs.add(rtc.desktopCapturer.onAdded.stream.listen((_) => _reload()));
    subs.add(rtc.desktopCapturer.onRemoved.stream.listen((_) => _reload()));
    subs.add(rtc.desktopCapturer.onThumbnailChanged.stream.listen((_) => mounted ? setState(() {}) : null));
    refresh = Timer.periodic(const Duration(seconds: 3), (_) => rtc.desktopCapturer.updateSources(types: [type]).catchError((_) => false));
  }

  @override
  void dispose() {
    for (final s in subs) {
      s.cancel();
    }
    refresh?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    await _load(keepSelection: true);
  }

  Future<void> _load({bool keepSelection = false}) async {
    try {
      final list = await rtc.desktopCapturer.getSources(types: [type], thumbnailSize: rtc.ThumbnailSize(320, 180));
      if (!mounted) return;
      setState(() {
        sources = list;
        loading = false;
        if (!keepSelection || !list.any((s) => s.id == selected?.id)) selected = list.firstOrNull;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'Não foi possível listar as telas: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preset = context.read<CallController>().screenPreset;
    return Dialog(
      child: SizedBox(
        width: 720,
        height: 560,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
            child: Row(children: [
              const Expanded(child: Text('Compartilhar tela', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
              IconButton(tooltip: 'Fechar', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SegmentedButton<rtc.SourceType>(
              segments: const [
                ButtonSegment(value: rtc.SourceType.Screen, icon: Icon(Icons.monitor_rounded), label: Text('Telas')),
                ButtonSegment(value: rtc.SourceType.Window, icon: Icon(Icons.web_asset_rounded), label: Text('Janelas')),
              ],
              selected: {type},
              onSelectionChanged: (s) {
                setState(() {
                  type = s.first;
                  loading = true;
                });
                _load();
              },
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : error != null
                    ? Center(child: Text(error!, style: const TextStyle(color: P.red)))
                    : GridView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 220, childAspectRatio: 1.25, crossAxisSpacing: 12, mainAxisSpacing: 12),
                        itemCount: sources.length,
                        itemBuilder: (_, i) {
                          final s = sources[i];
                          final sel = s.id == selected?.id;
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setState(() => selected = s),
                            onDoubleTap: () => Navigator.pop(context, s),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: sel ? P.primary : P.border, width: sel ? 2.5 : 1),
                                color: sel ? P.primary.withValues(alpha: 0.12) : P.bg3,
                              ),
                              child: Column(children: [
                                Expanded(
                                  child: s.thumbnail != null
                                      ? Image.memory(s.thumbnail!, fit: BoxFit.contain, gaplessPlayback: true)
                                      : const Icon(Icons.desktop_windows_rounded, size: 48, color: P.textFaint),
                                ),
                                const SizedBox(height: 6),
                                Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                              ]),
                            ),
                          );
                        },
                      ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
            child: Row(children: [
              const Icon(Icons.hd_rounded, color: P.textMuted, size: 20),
              const SizedBox(width: 6),
              Expanded(child: Text('Qualidade: ${preset.label}', style: const TextStyle(color: P.textMuted, fontSize: 13))),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar', style: TextStyle(color: P.textMuted))),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: selected == null ? null : () => Navigator.pop(context, selected),
                icon: const Icon(Icons.screen_share_rounded),
                label: const Text('Compartilhar'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Barra compacta "em chamada" usada no celular quando você sai da tela da chamada.
class OngoingCallBar extends StatelessWidget {
  final VoidCallback onOpen;
  const OngoingCallBar({super.key, required this.onOpen});
  @override
  Widget build(BuildContext context) {
    final call = context.watch<CallController>();
    if (!call.inCall) return const SizedBox.shrink();
    final c = call.channel;
    return Material(
      color: P.green.withValues(alpha: 0.95),
      child: InkWell(
        onTap: onOpen,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              const Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  c == null ? 'Em chamada' : 'Em chamada • ${channelTitle(c)}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
              const Text('Voltar', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              const Icon(Icons.chevron_right_rounded, color: Colors.white),
            ]),
          ),
        ),
      ),
    );
  }
}
