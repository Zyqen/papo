import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../services/updater.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'common.dart';

bool _checking = false;
DateTime? _lastCheck;
String? _askedVersion;

/// Versão nova encontrada (mostra a faixa "Versão nova do Papo" no app até atualizar).
final availableUpdate = ValueNotifier<AppUpdate?>(null);

/// Procura versão nova e, se tiver, pergunta se quer atualizar agora.
/// [manual]: a pessoa tocou em "Procurar atualização" (mostra o resultado mesmo sem novidade).
Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  if (!Updater.supported) {
    if (manual) toast(context, 'Neste aparelho, baixe a versão nova na página de downloads do Papo.');
    return;
  }
  if (_checking) return;
  // Procurando sozinho: no máximo uma vez a cada meia hora.
  final now = DateTime.now();
  if (!manual && _lastCheck != null && now.difference(_lastCheck!) < const Duration(minutes: 30)) return;
  _checking = true;
  _lastCheck = now;
  try {
    final update = await Updater.check();
    if (!context.mounted) return;
    availableUpdate.value = update;
    if (update == null) {
      if (manual) toast(context, 'Você já está com a versão mais nova ($appVersion).');
      return;
    }
    // Já perguntou desta versão (a pessoa disse "Depois"): fica só a faixa no app.
    if (!manual && _askedVersion == update.version) return;
    // Não interrompe ninguém no meio de uma chamada: a faixa aparece e pergunta depois.
    if (!manual && context.read<CallController>().inCall) return;
    _askedVersion = update.version;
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

/// Atualiza para a versão que a faixa está mostrando.
Future<void> startUpdate(BuildContext context) async {
  final update = availableUpdate.value;
  if (update == null) return;
  if (context.read<CallController>().inCall) {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Atualizar agora?'),
        content: const Text('Você vai sair da chamada enquanto o Papo atualiza.', style: TextStyle(color: P.textMuted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Depois', style: TextStyle(color: P.textMuted))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Atualizar')),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
  }
  await _runUpdate(context, update);
}

/// Faixa no topo do app: "Versão nova do Papo" + botão "Atualizar".
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppUpdate?>(
      valueListenable: availableUpdate,
      builder: (context, update, _) {
        if (update == null) return const SizedBox.shrink();
        return Material(
          color: P.primary,
          child: InkWell(
            onTap: () => startUpdate(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.system_update_rounded, size: 18, color: Colors.white),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Versão nova do Papo (${update.version}) disponível!',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: P.primary,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: () => startUpdate(context),
                  child: const Text('Atualizar', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
          ),
        );
      },
    );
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
