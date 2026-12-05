import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Bolinhas com as cores prontas e um botão "qualquer cor". [value] está no formato
/// do perfil (0 a 15 ou cor personalizada). [onChanged] recebe o mesmo formato.
class ColorSwatches extends StatelessWidget {
  final int? value;
  final ValueChanged<int> onChanged;
  final String customTitle;
  const ColorSwatches({super.key, required this.value, required this.onChanged, this.customTitle = 'Escolha uma cor'});

  @override
  Widget build(BuildContext context) {
    final custom = value != null && value! >= 0x1000000;
    return Wrap(spacing: 10, runSpacing: 10, children: [
      for (var i = 0; i < P.accents.length; i++) _Dot(color: P.accents[i], selected: value == i, onTap: () => onChanged(i), label: 'Cor ${i + 1}'),
      // qualquer cor: arco-íris (ou a cor escolhida, se já for personalizada)
      Tooltip(
        message: 'Qualquer cor',
        child: Semantics(
          button: true,
          child: GestureDetector(
            onTap: () async {
              final c = await showColorPicker(context, initial: P.accent(value ?? 0), title: customTitle);
              if (c != null) onChanged(P.customAccent(c));
            },
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: custom ? P.accent(value!) : null,
                gradient: custom
                    ? null
                    : const SweepGradient(colors: [
                        Color(0xFFFF4D4D),
                        Color(0xFFFFC94D),
                        Color(0xFF7CFF4D),
                        Color(0xFF4DFFE1),
                        Color(0xFF4D7CFF),
                        Color(0xFFC94DFF),
                        Color(0xFFFF4D4D),
                      ]),
                border: Border.all(color: custom ? Colors.white : Colors.transparent, width: 3),
              ),
              child: Icon(custom ? Icons.colorize_rounded : Icons.add_rounded, size: 18, color: Colors.white),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final String label;
  const _Dot({required this.color, required this.selected, required this.onTap, required this.label});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: selected ? Colors.white : Colors.transparent, width: 3),
              boxShadow: selected ? [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 10)] : null,
            ),
            child: selected ? Icon(Icons.check_rounded, size: 18, color: P.onColor(color)) : null,
          ),
        ),
      );
}

/// Janela para escolher qualquer cor (quadro de tons + barra de cores + código).
Future<Color?> showColorPicker(BuildContext context, {required Color initial, String title = 'Escolha uma cor'}) {
  return showDialog<Color>(context: context, builder: (_) => _ColorDialog(initial: initial, title: title));
}

class _ColorDialog extends StatefulWidget {
  final Color initial;
  final String title;
  const _ColorDialog({required this.initial, required this.title});
  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late HSVColor hsv = HSVColor.fromColor(widget.initial);
  late final hex = TextEditingController(text: _hex(widget.initial));

  static String _hex(Color c) => (c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  void _set(HSVColor v) {
    setState(() => hsv = v);
    hex.text = _hex(v.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final color = hsv.toColor();
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: SizedBox(
        width: 300,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // quadro: da esquerda para a direita mais forte, de cima para baixo mais escuro
          AspectRatio(
            aspectRatio: 1.5,
            child: LayoutBuilder(builder: (context, c) {
              void pick(Offset p) => _set(hsv
                  .withSaturation((p.dx / c.maxWidth).clamp(0.0, 1.0))
                  .withValue(1 - (p.dy / c.maxHeight).clamp(0.0, 1.0)));
              return GestureDetector(
                onPanDown: (d) => pick(d.localPosition),
                onPanUpdate: (d) => pick(d.localPosition),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [Colors.white, HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor()]),
                        ),
                      ),
                    ),
                    const Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black]),
                        ),
                      ),
                    ),
                    Positioned(
                      left: hsv.saturation * c.maxWidth - 11,
                      top: (1 - hsv.value) * c.maxHeight - 11,
                      child: _Thumb(color: color),
                    ),
                  ]),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),
          // barra do arco-íris
          SizedBox(
            height: 26,
            child: LayoutBuilder(builder: (context, c) {
              void pick(Offset p) => _set(hsv.withHue((p.dx / c.maxWidth).clamp(0.0, 1.0) * 359.9));
              return GestureDetector(
                onPanDown: (d) => pick(d.localPosition),
                onPanUpdate: (d) => pick(d.localPosition),
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
                  Container(
                    height: 14,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      gradient: LinearGradient(colors: [for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h % 360, 1, 1).toColor()]),
                    ),
                  ),
                  Positioned(left: hsv.hue / 360 * c.maxWidth - 11, child: _Thumb(color: HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor())),
                ]),
              );
            }),
          ),
          const SizedBox(height: 16),
          Row(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: P.border, width: 2)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: hex,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]'))],
                decoration: const InputDecoration(prefixText: '#', counterText: '', hintText: 'FF8800'),
                onChanged: (v) {
                  if (v.length == 6) setState(() => hsv = HSVColor.fromColor(Color(0xFF000000 | int.parse(v, radix: 16))));
                },
              ),
            ),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar', style: TextStyle(color: P.textMuted))),
        FilledButton(onPressed: () => Navigator.pop(context, color), child: const Text('Usar esta cor')),
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  final Color color;
  const _Thumb({required this.color});
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
          ),
        ),
      );
}
