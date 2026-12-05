import 'package:material_ui/material_ui.dart';

import '../theme.dart';

// ---------------------------------------------------------------------------
// Blocos das telas de configurações
// ---------------------------------------------------------------------------
class SettingsCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;

  /// Ícone opcional ao lado do título.
  final IconData? icon;
  final Color? iconColor;
  const SettingsCard({super.key, required this.title, this.subtitle, required this.children, this.icon, this.iconColor});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: P.bg1, borderRadius: BorderRadius.circular(14), border: Border.all(color: P.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: iconColor ?? P.textMuted),
              const SizedBox(width: 8),
            ],
            Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          ]),
          if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(subtitle!, style: const TextStyle(color: P.textMuted, fontSize: 13))),
          const SizedBox(height: 12),
          ...children,
        ]),
      );
}

class SettingsLabel extends StatelessWidget {
  final String text;
  const SettingsLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Text(text.toUpperCase(), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: P.textMuted, letterSpacing: 0.5)),
      );
}

class SettingsSwitch extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const SettingsSwitch({super.key, required this.title, this.subtitle, required this.value, this.onChanged});
  @override
  Widget build(BuildContext context) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
        subtitle: subtitle == null ? null : Text(subtitle!, style: const TextStyle(color: P.textFaint, fontSize: 12.5)),
        value: value,
        onChanged: onChanged,
      );
}
