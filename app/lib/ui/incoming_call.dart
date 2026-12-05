import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'common.dart';
import 'navigation.dart';

/// Aviso de chamada recebida, por cima de tudo.
class IncomingCallOverlay extends StatelessWidget {
  const IncomingCallOverlay({super.key});

  Future<void> _accept(BuildContext context, IncomingCall c, {required bool video}) async {
    final app = context.read<AppState>();
    final call = context.read<CallController>();
    app.dismissIncoming(c.channelId);
    final navCtx = navigatorKey.currentContext;
    if (navCtx != null) {
      openChannel(navCtx, c.channelId);
      if (!isWide(navCtx)) openCallPage(navCtx, c.channelId);
    }
    await call.join(c.channelId, video: video);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (!app.loggedIn || app.incomingCalls.isEmpty) return const SizedBox.shrink();
    final c = app.incomingCalls.last;
    return Positioned.fill(
      child: Material(
        color: Colors.black.withValues(alpha: 0.6),
        child: Center(
          child: Container(
            width: 330,
            margin: const EdgeInsets.all(20),
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 26),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF231C3F), P.bg2], begin: Alignment.topCenter, end: Alignment.bottomCenter),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: P.border),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _Pulse(child: Avatar(user: c.from, size: 100)),
              const SizedBox(height: 20),
              Text(c.from.displayName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(c.video ? 'Chamada de vídeo...' : 'Chamada de voz...', style: const TextStyle(color: P.textMuted, fontSize: 15)),
              const SizedBox(height: 28),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                _Btn(icon: Icons.call_end_rounded, label: 'Recusar', color: P.red, onTap: () => app.dismissIncoming(c.channelId, decline: true)),
                _Btn(icon: Icons.call_rounded, label: 'Atender', color: P.green, onTap: () => _accept(context, c, video: false)),
                if (c.video) _Btn(icon: Icons.videocam_rounded, label: 'Com vídeo', color: P.green, onTap: () => _accept(context, c, video: true)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Btn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _Btn({required this.icon, required this.label, required this.color, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Material(
            color: color,
            shape: const CircleBorder(),
            child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 62, height: 62, child: Icon(icon, color: Colors.white, size: 28))),
          ),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: P.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      );
}

class _Pulse extends StatefulWidget {
  final Widget child;
  const _Pulse({required this.child});
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (_, child) => Container(
          padding: EdgeInsets.all(8 + 10 * sin(c.value * pi)),
          decoration: BoxDecoration(shape: BoxShape.circle, color: P.green.withValues(alpha: 0.10 + 0.12 * sin(c.value * pi))),
          child: child,
        ),
        child: widget.child,
      );
}
