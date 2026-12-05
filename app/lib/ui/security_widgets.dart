import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Problema da senha nova (o servidor confere de novo, inclusive senhas óbvias), ou null.
String? newPasswordProblem(String password) => password.length < 8 ? 'A senha precisa ter pelo menos 8 caracteres.' : null;

/// Força da senha: 0 = curta demais, 1 = fraca, 2 = boa, 3 = forte.
int passwordStrength(String p) {
  if (p.length < 8) return 0;
  var score = 0;
  final letters = RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(p);
  final digits = RegExp(r'\d').hasMatch(p);
  final upper = RegExp(r'[A-ZÀ-Þ]').hasMatch(p);
  final symbol = RegExp(r'[^A-Za-zÀ-ÿ0-9]').hasMatch(p);
  if (p.length >= 10) score++;
  if (letters && digits) score++;
  if (upper || symbol) score++;
  if (p.length >= 14) score++;
  return score <= 1 ? 1 : (score == 2 ? 2 : 3);
}

/// Barrinha colorida embaixo do campo de senha nova.
class PasswordStrengthBar extends StatelessWidget {
  final String password;
  const PasswordStrengthBar(this.password, {super.key});

  @override
  Widget build(BuildContext context) {
    if (password.isEmpty) return const SizedBox(height: 4);
    final s = passwordStrength(password);
    final (color, label) = switch (s) {
      0 => (P.red, 'Curta demais (mínimo 8)'),
      1 => (P.yellow, 'Fraca: junte letras, números e símbolos'),
      2 => (P.cyan, 'Boa'),
      _ => (P.green, 'Forte'),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          for (var i = 0; i < 3; i++) ...[
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 4,
                decoration: BoxDecoration(color: i < (s == 0 ? 1 : s) ? color : P.bg4, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            if (i < 2) const SizedBox(width: 4),
          ],
          const SizedBox(width: 10),
          Text(
            label,
            style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Campo grande para códigos de 6 números.
class CodeField extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback? onComplete;
  final bool autofocus;
  const CodeField({super.key, required this.controller, this.onComplete, this.autofocus = true});

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    keyboardType: TextInputType.number,
    textAlign: TextAlign.center,
    maxLength: 6,
    autofillHints: const [AutofillHints.oneTimeCode],
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    style: const TextStyle(fontSize: 26, letterSpacing: 10, fontWeight: FontWeight.w800),
    decoration: const InputDecoration(counterText: '', hintText: '000000'),
    onChanged: (v) {
      if (v.length == 6) onComplete?.call();
    },
    onSubmitted: (_) => onComplete?.call(),
  );
}

/// Mostra os códigos de recuperação (uma vez só) com botão de copiar.
Future<void> showBackupCodes(BuildContext context, List<String> codes, {bool fresh = true}) async {
  var copied = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        scrollable: true,
        icon: const Icon(Icons.key_rounded, color: P.yellow, size: 36),
        title: const Text('Guarde seus códigos de recuperação'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${fresh ? 'Pronto, a verificação em 2 etapas está ligada! ' : ''}'
                'Se você perder o celular ou não conseguir receber o código, use um destes para entrar. '
                'Cada um funciona uma vez só. Tire um print ou anote num lugar seguro: eles não aparecem de novo.',
                style: const TextStyle(color: P.textMuted, fontSize: 13.5),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: P.bg0,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: P.border),
                ),
                child: Wrap(
                  spacing: 18,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final c in codes)
                      SelectableText(
                        c,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 1),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: 'Códigos de recuperação do Papo:\n${codes.join('\n')}'));
                  setState(() => copied = true);
                },
                icon: Icon(copied ? Icons.check_rounded : Icons.copy_rounded, size: 18),
                label: Text(copied ? 'Copiados!' : 'Copiar todos'),
              ),
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Já guardei'))],
      ),
    ),
  );
}
