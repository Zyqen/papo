import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';
import 'common.dart';

const _months = ['jan.', 'fev.', 'mar.', 'abr.', 'maio', 'jun.', 'jul.', 'ago.', 'set.', 'out.', 'nov.', 'dez.'];

/// "5 de dez. de 2026"
String longDate(DateTime d) => '${d.day} de ${_months[d.month - 1]} de ${d.year}';

/// Cartão de perfil: capa, foto, nome, status, sobre mim e desde quando está no Papo.
/// Usado para ver o perfil de alguém e como prévia em "Minha conta".
class ProfileCard extends StatelessWidget {
  final User user;

  /// Status para mostrar (null = não mostra).
  final String? presence;

  /// Botões embaixo do cartão.
  final List<Widget> actions;

  /// Modo edição: toques na foto e na capa.
  final VoidCallback? onEditAvatar;
  final VoidCallback? onEditBanner;
  final bool busyAvatar;
  final bool busyBanner;

  const ProfileCard({
    super.key,
    required this.user,
    this.presence,
    this.actions = const [],
    this.onEditAvatar,
    this.onEditBanner,
    this.busyAvatar = false,
    this.busyBanner = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = P.accent(user.accent);
    final gradient = P.banner(user.accent, user.accent2);
    // fundo do cartão levemente na cor do perfil
    final bg = Color.alphaBlend(accent.withValues(alpha: 0.10), P.bg1);
    final panel = Color.alphaBlend(Colors.black.withValues(alpha: 0.28), bg);
    return Container(
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(colors: [for (final c in gradient.colors) c.withValues(alpha: 0.75)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.18), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18.5),
        child: ColoredBox(
          color: bg,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Stack(clipBehavior: Clip.none, children: [
              AspectRatio(aspectRatio: 3, child: _Banner(user: user, gradient: gradient)),
              if (onEditBanner != null)
                Positioned(
                  right: 10,
                  top: 10,
                  child: _EditChip(icon: Icons.panorama_rounded, label: 'Trocar capa', busy: busyBanner, onTap: onEditBanner!),
                ),
              Positioned(
                left: 14,
                bottom: -46,
                child: GestureDetector(
                  onTap: onEditAvatar,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                      child: Avatar(user: user, size: 88, presence: presence, ringColor: bg),
                    ),
                    if (busyAvatar)
                      const Positioned.fill(child: Padding(padding: EdgeInsets.all(5), child: CircularProgressIndicator(strokeWidth: 3))),
                    if (onEditAvatar != null)
                      Positioned(
                        right: 2,
                        top: 4,
                        child: Semantics(
                          button: true,
                          label: 'Trocar foto',
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(color: P.primary, shape: BoxShape.circle, border: Border.all(color: bg, width: 3)),
                            child: const Icon(Icons.photo_camera_rounded, size: 15, color: Colors.white),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
            ]),
            const SizedBox(height: 52),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(user.displayName, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.15)),
                const SizedBox(height: 2),
                Text('@${user.username}', style: const TextStyle(color: P.textMuted, fontSize: 14)),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(14)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (presence != null)
                      Row(children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: P.presence(presence!), shape: BoxShape.circle)),
                        const SizedBox(width: 8),
                        Text(P.presenceLabel(presence!), style: TextStyle(color: P.presence(presence!), fontWeight: FontWeight.w700, fontSize: 13)),
                      ]),
                    if (user.about.isNotEmpty) ...[
                      if (presence != null) const SizedBox(height: 12),
                      const _Label('SOBRE MIM'),
                      const SizedBox(height: 4),
                      Text(user.about, style: const TextStyle(height: 1.35)),
                    ],
                    if (user.createdAt != null) ...[
                      if (presence != null || user.about.isNotEmpty) const SizedBox(height: 12),
                      const _Label('NO PAPO DESDE'),
                      const SizedBox(height: 4),
                      Row(children: [
                        Icon(Icons.auto_awesome_rounded, size: 15, color: accent),
                        const SizedBox(width: 6),
                        Text(longDate(user.createdAt!), style: const TextStyle(color: P.textMuted)),
                      ]),
                    ],
                    if (presence == null && user.about.isEmpty && user.createdAt == null)
                      const Text('Ainda não escreveu nada sobre si.', style: TextStyle(color: P.textFaint)),
                  ]),
                ),
                if (actions.isNotEmpty) ...[const SizedBox(height: 14), ...actions],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  final User user;
  final LinearGradient gradient;
  const _Banner({required this.user, required this.gradient});
  @override
  Widget build(BuildContext context) {
    final grad = DecoratedBox(decoration: BoxDecoration(gradient: gradient));
    final url = user.bannerUrl;
    if (url == null) return grad;
    return Stack(fit: StackFit.expand, children: [
      grad, // aparece enquanto a imagem carrega
      Image.network(fileUrl(context, url), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
    ]);
  }
}

class _EditChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool busy;
  final VoidCallback onTap;
  const _EditChip({required this.icon, required this.label, required this.busy, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              busy
                  ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Icon(icon, size: 16, color: Colors.white),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: P.textFaint, letterSpacing: 0.4));
}
