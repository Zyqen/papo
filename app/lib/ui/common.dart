import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/api.dart';
import '../state/app_state.dart';
import '../theme.dart';

/// Layout "largo" (PC/tablet) vs "estreito" (celular).
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 760;

String fileUrl(BuildContext context, String path) => context.read<AppState>().api!.fileUrl(path);

class Avatar extends StatelessWidget {
  final User? user;
  final double size;
  final String? presence; // mostra bolinha de status
  final bool speaking;
  final Color ringColor;

  const Avatar({super.key, required this.user, this.size = 40, this.presence, this.speaking = false, this.ringColor = P.bg1});

  @override
  Widget build(BuildContext context) {
    final u = user;
    final color = P.accent(u?.accent ?? 0);
    Widget circle;
    if (u?.avatarUrl != null) {
      circle = ClipOval(
        child: Image.network(
          fileUrl(context, u!.avatarUrl!),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _initials(u, color),
        ),
      );
    } else {
      circle = _initials(u, color);
    }
    if (speaking) {
      circle = Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.green, width: 2.5)),
        child: circle,
      );
    }
    if (presence == null) return circle;
    final dot = size * 0.32;
    return SizedBox(
      width: size + (speaking ? 9 : 0),
      height: size + (speaking ? 9 : 0),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          circle,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                color: P.presence(presence!),
                shape: BoxShape.circle,
                border: Border.all(color: ringColor, width: size * 0.07 + 1),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _initials(User? u, Color color) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(colors: [color, Color.lerp(color, Colors.black, 0.35)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Text(
          u?.initials ?? '?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.36),
        ),
      );
}

class ServerIcon extends StatelessWidget {
  final Server server;
  final double size;
  final bool selected;
  const ServerIcon({super.key, required this.server, this.size = 48, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(selected ? size * 0.32 : size / 2);
    if (server.iconUrl != null) {
      return ClipRRect(
        borderRadius: radius,
        child: Image.network(fileUrl(context, server.iconUrl!), width: size, height: size, fit: BoxFit.cover),
      );
    }
    const skip = {'de', 'do', 'da', 'dos', 'das', 'e', 'o', 'a', 'os', 'as', 'the', 'of'};
    final all = server.name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final words = all.where((w) => !skip.contains(w.toLowerCase())).toList();
    if (words.isEmpty) words.addAll(all);
    final label = words.take(2).map((w) => String.fromCharCode(w.runes.first)).join().toUpperCase();
    final color = P.accent(server.id.hashCode);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: radius,
        color: selected ? color : P.bg3,
      ),
      child: Text(label.isEmpty ? '?' : label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * 0.34, color: selected ? Colors.white : P.text)),
    );
  }
}

class Logo extends StatelessWidget {
  final double size;
  const Logo({super.key, this.size = 48});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(gradient: P.brandGradient, borderRadius: BorderRadius.circular(size * 0.3)),
        child: Icon(Icons.forum_rounded, color: Colors.white, size: size * 0.55),
      );
}

class CountBadge extends StatelessWidget {
  final int count;
  const CountBadge(this.count, {super.key});
  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      constraints: const BoxConstraints(minWidth: 18),
      decoration: BoxDecoration(color: P.red, borderRadius: BorderRadius.circular(10)),
      child: Text(count > 99 ? '99+' : '$count', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
    );
  }
}

class SectionLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionLabel(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(text.toUpperCase(), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: P.textFaint)),
            ),
            ?trailing,
          ],
        ),
      );
}

/// Item clicável de lista com hover, no estilo das barras laterais.
class NavTile extends StatefulWidget {
  final Widget leading;
  final String title;
  final String? subtitle;
  final bool selected;
  final bool bold;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final void Function(Offset pos)? onSecondaryTap;

  const NavTile({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.selected = false,
    this.bold = false,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
  });

  @override
  State<NavTile> createState() => _NavTileState();
}

class _NavTileState extends State<NavTile> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    final bg = widget.selected ? P.bg4 : (hover ? P.bg3 : Colors.transparent);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: MouseRegion(
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: GestureDetector(
          onSecondaryTapUp: widget.onSecondaryTap == null ? null : (d) => widget.onSecondaryTap!(d.globalPosition),
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    widget.leading,
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: widget.bold || widget.selected ? FontWeight.w700 : FontWeight.w500,
                              color: widget.selected || widget.bold || hover ? P.text : P.textMuted,
                            ),
                          ),
                          if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                            Text(widget.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: P.textFaint)),
                        ],
                      ),
                    ),
                    if (widget.trailing != null) widget.trailing!,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Diálogos e avisos
// ---------------------------------------------------------------------------
void toast(BuildContext context, String msg, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(
    content: Row(children: [
      Icon(error ? Icons.error_outline : Icons.check_circle_outline, color: error ? P.red : P.green, size: 20),
      const SizedBox(width: 10),
      Expanded(child: Text(msg)),
    ]),
    duration: Duration(seconds: error ? 5 : 3),
  ));
}

String errorText(Object e) => e is ApiException ? e.message : 'Algo deu errado. Tente de novo.';

Future<T?> runWithToast<T>(BuildContext context, Future<T> Function() fn, {String? success}) async {
  try {
    final r = await fn();
    if (success != null && context.mounted) toast(context, success);
    return r;
  } catch (e) {
    if (context.mounted) toast(context, errorText(e), error: true);
    return null;
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String ok = 'Confirmar',
  String cancel = 'Cancelar',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message, style: const TextStyle(color: P.textMuted)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancel, style: const TextStyle(color: P.textMuted))),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: P.red) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r == true;
}

Future<String?> prompt(
  BuildContext context, {
  required String title,
  String? message,
  String? initial,
  String hint = '',
  String ok = 'Salvar',
  int maxLength = 60,
}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (message != null) ...[Text(message, style: const TextStyle(color: P.textMuted)), const SizedBox(height: 12)],
          TextField(
            controller: ctrl,
            autofocus: true,
            maxLength: maxLength,
            decoration: InputDecoration(hintText: hint, counterText: ''),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: P.textMuted))),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(ok)),
      ],
    ),
  );
}

String formatTime(DateTime t) {
  final now = DateTime.now();
  final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Hoje às $hm';
  if (diff == 1) return 'Ontem às $hm';
  return '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year} $hm';
}

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

String formatBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
}

/// Mostra um menu de contexto (clique direito no PC / toque longo no celular).
Future<T?> showContextMenu<T>(BuildContext context, Offset position, List<PopupMenuEntry<T>> items) {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  return showMenu<T>(
    context: context,
    position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & overlay.size),
    items: items,
  );
}

PopupMenuItem<String> menuItem(String value, IconData icon, String label, {bool danger = false}) => PopupMenuItem<String>(
      value: value,
      height: 40,
      child: Row(children: [
        Icon(icon, size: 18, color: danger ? P.red : P.textMuted),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: danger ? P.red : P.text, fontWeight: FontWeight.w500)),
      ]),
    );
