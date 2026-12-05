import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../services/updater.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'common.dart';

bool _checking = false;

/// Procura versão nova e, se tiver, pergunta se quer atualizar agora.
/// [manual]: a pessoa tocou em "Procurar atualização" (mostra o resultado mesmo sem novidade).
Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  if (!Updater.supported) {
    if (manual) toast(context, 'Neste aparelho, baixe a versão nova na página de downloads do Papo.');
    return;
  }
  if (_checking) return;
  _checking = true;
  try {
    final update = await Updater.check();
    if (!context.mounted) return;
    if (update == null) {
      if (manual) toast(context, 'Você já está com a versão mais nova ($appVersion).');
      return;
    }
    // Não interrompe ninguém no meio de uma chamada: pergunta na próxima vez.
    if (!manual && context.read<CallController>().inCall) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.system_update_rounded, size: 40, color: P.primary),
        title: const Text('Versão nova do Papo!'),
        content: Text(
          'A versão ${update.version} chegou. Quer atualizar agora? Leva menos de um minuto.',
          style: const TextStyle(color: P.textMuted),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Depois', style: TextStyle(color: P.textMuted))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Atualizar agora')),
        ],
      ),
    );
    if (go == true && context.mounted) await _runUpdate(context, update);
  } finally {
    _checking = false;
  }
}

Future<void> _runUpdate(BuildContext context, AppUpdate update) async {
  final progress = ValueNotifier<double>(0);
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Baixando a versão nova...'),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (_, p, _) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: p > 0 ? p : null),
            const SizedBox(height: 10),
            Text(p > 0 ? '${(p * 100).round()}%' : 'Começando...', style: const TextStyle(color: P.textMuted)),
          ]),
        ),
      ),
    ),
  );
  try {
    await Updater.downloadAndInstall(update, onProgress: (p) => progress.value = p);
    nav.pop();
  } catch (e) {
    nav.pop();
    if (context.mounted) toast(context, 'Não deu para atualizar agora. Tente de novo mais tarde.', error: true);
  } finally {
    progress.dispose();
  }
}
