import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../state/call_controller.dart';
import '../theme.dart';
import 'common.dart';
import 'navigation.dart';

/// Abre a lista de contas deste aparelho (trocar, adicionar, tirar).
Future<void> showAccountSwitcher(BuildContext context) {
  if (isWide(context)) {
    return showDialog<void>(
      context: context,
      builder: (_) => const Dialog(
        child: SizedBox(width: 420, child: Padding(padding: EdgeInsets.symmetric(vertical: 8), child: AccountSwitcher())),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: P.bg2,
    builder: (_) => const SafeArea(child: AccountSwitcher()),
  );
}

/// Se estiver numa chamada, pergunta antes (trocar de conta sai da chamada).
Future<bool> _okToLeaveCall(BuildContext context) async {
  final call = context.read<CallController>();
  if (!call.inCall) return true;
  return confirm(
    context,
    title: 'Você está numa chamada',
    message: 'Trocar de conta vai tirar você da chamada. Quer continuar?',
    ok: 'Sair da chamada e trocar',
  );
}

/// Troca para [acc] (fecha as telas abertas antes).
Future<void> switchToAccount(BuildContext context, SavedAccount acc) async {
  if (!await _okToLeaveCall(context) || !context.mounted) return;
  final app = context.read<AppState>();
  Navigator.of(context).popUntil((r) => r.isFirst);
  await app.switchAccount(acc);
  final ctx = navigatorKey.currentContext;
  if (app.me?.id == acc.id && ctx != null && ctx.mounted) toast(ctx, 'Agora você está como ${acc.displayName}.');
}

/// Vai para a tela de entrar com outra conta.
Future<void> addAnotherAccount(BuildContext context) async {
  final app = context.read<AppState>();
  if (app.savedAccounts.length >= AppState.maxAccounts) {
    toast(context, 'Dá para ter até ${AppState.maxAccounts} contas neste aparelho. Tire uma para adicionar outra.', error: true);
    return;
  }
  if (!await _okToLeaveCall(context) || !context.mounted) return;
  Navigator.of(context).popUntil((r) => r.isFirst);
  app.startAddingAccount();
}

/// Lista de contas: a aberta em cima, as outras para trocar com um toque.
class AccountSwitcher extends StatelessWidget {
  const AccountSwitcher({super.key});

  Future<void> _remove(BuildContext context, SavedAccount acc) async {
    final ok = await confirm(
      context,
      title: 'Tirar @${acc.username} deste aparelho?',
      message: 'A conta continua existindo. Para usar de novo aqui, vai precisar da senha.',
      ok: 'Tirar',
      danger: true,
    );
    if (ok && context.mounted) context.read<AppState>().removeAccount(acc);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final me = app.me;
    final current = me == null ? null : SavedAccount.of(me, app.api?.token);
    final others = app.otherAccounts;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
        child: Text('Contas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      ),
      if (current != null) _AccountTile(account: current, current: true),
      for (final acc in others)
        _AccountTile(
          account: acc,
          onTap: () => switchToAccount(context, acc),
          onRemove: () => _remove(context, acc),
        ),
      if (app.savedAccounts.length < AppState.maxAccounts)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: P.border, width: 1.5)),
            child: const Icon(Icons.add_rounded, color: P.textMuted),
          ),
          title: const Text('Adicionar conta', style: TextStyle(fontWeight: FontWeight.w600)),
          onTap: () => addAnotherAccount(context),
        ),
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Text(
          'Mensagens e chamadas chegam só na conta que está aberta.',
          style: TextStyle(color: P.textFaint, fontSize: 12),
        ),
      ),
    ]);
  }
}

class _AccountTile extends StatelessWidget {
  final SavedAccount account;
  final bool current;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  const _AccountTile({required this.account, this.current = false, this.onTap, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final expired = !current && account.token == null;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 20, right: 8),
      onTap: current ? null : onTap,
      leading: Avatar(user: account.user, size: 40),
      title: Text(account.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
        expired ? '@${account.username} · entre de novo' : '@${account.username}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: expired ? P.yellow : P.textFaint, fontSize: 12.5),
      ),
      trailing: current
          ? const Padding(padding: EdgeInsets.only(right: 12), child: Icon(Icons.check_circle_rounded, color: P.primary))
          : IconButton(
              tooltip: 'Tirar deste aparelho',
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded, size: 20, color: P.textFaint),
            ),
    );
  }
}
