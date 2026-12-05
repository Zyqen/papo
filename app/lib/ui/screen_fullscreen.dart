import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/fullscreen.dart';
import '../state/app_state.dart';
import '../state/call_controller.dart';
import '../theme.dart';

/// Abre a tela que [userId] está compartilhando ocupando a tela toda.
Future<void> openScreenFullscreen(BuildContext context, String userId) {
  return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder(
    pageBuilder: (_, _, _) => ScreenFullscreenPage(userId: userId),
    transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 150),
  ));
}

/// Tela compartilhada em tela cheia.
/// - PC: a janela vira tela cheia; Esc ou dois cliques saem.
/// - Celular: as barras do sistema somem, gira para deitado se a tela for "larga",
///   e dá para dar zoom com dois dedos.
/// Um toque mostra/esconde os botões.
class ScreenFullscreenPage extends StatefulWidget {
  final String userId;
  const ScreenFullscreenPage({super.key, required this.userId});

  @override
  State<ScreenFullscreenPage> createState() => _ScreenFullscreenPageState();
}

class _ScreenFullscreenPageState extends State<ScreenFullscreenPage> {
  final zoom = TransformationController();
  bool controls = true;
  bool closing = false;
  bool? landscape; // celular: null = gira sozinho
  Timer? hideTimer;

  bool get touch => !kIsWeb && lkPlatformIsMobile();

  @override
  void initState() {
    super.initState();
    final pub = _screenPub(context.read<CallController>());
    final dims = pub?.dimensions;
    final wide = dims == null || dims.width >= dims.height;
    if (touch && wide) landscape = true;
    Fullscreen.enter(landscape: touch && wide);
    _scheduleHide();
  }

  @override
  void dispose() {
    hideTimer?.cancel();
    zoom.dispose();
    Fullscreen.exit();
    super.dispose();
  }

  RemoteTrackPublication? _screenPub(CallController call) => call.room?.remoteParticipants[widget.userId]?.videoTrackPublications
      .where((p) => p.source == TrackSource.screenShareVideo)
      .firstOrNull;

  void _scheduleHide() {
    hideTimer?.cancel();
    hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => controls = false);
    });
  }

  void _showControls() {
    if (!controls) setState(() => controls = true);
    _scheduleHide();
  }

  void _toggleControls() {
    setState(() => controls = !controls);
    if (controls) _scheduleHide();
  }

  void _close() {
    if (closing) return;
    closing = true;
    Navigator.of(context).maybePop();
  }

  void _onDoubleTap() {
    if (zoom.value.getMaxScaleOnAxis() > 1.01) {
      zoom.value = Matrix4.identity(); // estava com zoom: volta ao normal
    } else {
      _close();
    }
  }

  void _rotate() {
    final now = MediaQuery.orientationOf(context) == Orientation.landscape;
    landscape = !now;
    Fullscreen.setLandscape(landscape);
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    final call = context.watch<CallController>();
    final app = context.read<AppState>();
    final participant = call.room?.remoteParticipants[widget.userId];
    final track = participant == null ? null : CallTile(participant, true).videoTrack;
    final sharing = _screenPub(call) != null;

    // A pessoa parou de compartilhar ou a chamada acabou: fecha sozinho.
    if (!call.inCall || participant == null || !sharing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _close();
      });
    }

    final name = app.userById(widget.userId)?.displayName ?? participant?.name ?? '';
    final hasSound = call.hasScreenSound(widget.userId);
    final soundMuted = call.screenSoundMuted(widget.userId);

    return Focus(
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
          _close();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: controls ? MouseCursor.defer : SystemMouseCursors.none,
        onHover: (_) => _showControls(),
        child: Material(
          color: Colors.black,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggleControls,
            onDoubleTap: _onDoubleTap,
            child: Stack(children: [
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: zoom,
                  minScale: 1,
                  maxScale: 6,
                  child: SizedBox.expand(
                    child: track == null
                        ? const Center(child: CircularProgressIndicator())
                        : VideoTrackRenderer(track, fit: VideoViewFit.contain),
                  ),
                ),
              ),
              // Botões por cima (somem depois de 3 segundos).
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: IgnorePointer(
                  ignoring: !controls,
                  child: AnimatedOpacity(
                    opacity: controls ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xCC000000), Color(0x00000000)],
                        ),
                      ),
                      padding: EdgeInsets.fromLTRB(8, MediaQuery.paddingOf(context).top + 8, 8, 28),
                      child: Row(children: [
                        _Btn(icon: Icons.arrow_back_rounded, tip: 'Sair da tela cheia', onTap: _close),
                        const SizedBox(width: 8),
                        const Icon(Icons.screen_share_rounded, size: 18, color: P.text),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Tela de $name',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                        ),
                        if (hasSound)
                          _Btn(
                            icon: soundMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                            tip: soundMuted ? 'Ligar o som da tela' : 'Silenciar o som da tela',
                            danger: soundMuted,
                            onTap: () {
                              call.toggleScreenSound(widget.userId);
                              _scheduleHide();
                            },
                          ),
                        _Btn(
                          icon: call.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                          tip: call.muted ? 'Ativar microfone' : 'Silenciar microfone',
                          danger: call.muted,
                          onTap: () {
                            call.toggleMute();
                            _scheduleHide();
                          },
                        ),
                        if (touch) _Btn(icon: Icons.screen_rotation_rounded, tip: 'Girar', onTap: _rotate),
                        _Btn(icon: Icons.fullscreen_exit_rounded, tip: 'Sair da tela cheia', onTap: _close),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Btn extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final bool danger;
  const _Btn({required this.icon, required this.tip, required this.onTap, this.danger = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Tooltip(
          message: tip,
          child: Material(
            color: danger ? P.red.withValues(alpha: 0.85) : Colors.white.withValues(alpha: 0.14),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, size: 22, color: Colors.white)),
            ),
          ),
        ),
      );
}
