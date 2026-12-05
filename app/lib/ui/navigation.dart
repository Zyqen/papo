import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../state/call_controller.dart';
import 'call_view.dart';
import 'chat_view.dart';
import 'common.dart';
import 'members_panel.dart';

final navigatorKey = GlobalKey<NavigatorState>();

/// Abre um canal (texto, voz ou conversa privada).
/// No PC muda o painel central; no celular abre uma nova tela.
void openChannel(BuildContext context, String channelId) {
  final app = context.read<AppState>();
  final ch = app.channelById(channelId);
  if (ch == null) return;
  if (ch.isDm) {
    app.selectDm(ch.id);
  } else {
    app.selectServerChannel(ch.serverId!, ch.id);
  }
  final nav = navigatorKey.currentState;
  if (nav == null) return;
  nav.popUntil((r) => r.isFirst);
  if (!isWide(context)) {
    nav.push(MaterialPageRoute(
      builder: (_) => ch.isVoice ? CallPage(channelId: ch.id) : ChannelPage(channelId: ch.id),
    ));
  }
}

/// Abre a tela da chamada em tela cheia (celular).
void openCallPage(BuildContext context, String channelId) {
  final nav = navigatorKey.currentState;
  if (nav == null) return;
  nav.push(MaterialPageRoute(builder: (_) => CallPage(channelId: channelId)));
}

/// Volta para a chamada atual de onde estiver.
void openCurrentCall(BuildContext context) {
  final call = context.read<CallController>();
  final id = call.channelId;
  if (id == null) return;
  if (isWide(context)) {
    openChannel(context, id);
  } else {
    openCallPage(context, id);
  }
}

/// Tela de chat no celular.
class ChannelPage extends StatelessWidget {
  final String channelId;
  const ChannelPage({super.key, required this.channelId});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final ch = app.channelById(channelId);
    if (ch == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => Navigator.maybePop(context));
      return const Scaffold();
    }
    return Scaffold(
      body: Column(children: [
        OngoingCallBar(onOpen: () => openCurrentCall(context)),
        Expanded(
          child: ChatView(
            channelId: channelId,
            showBack: true,
            onToggleMembers: ch.serverId == null
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => Scaffold(appBar: AppBar(title: const Text('Membros')), body: MembersPanel(serverId: ch.serverId!)),
                    )),
          ),
        ),
      ]),
    );
  }
}

/// Chamada em tela cheia (celular). Fecha sozinha quando a chamada termina.
class CallPage extends StatefulWidget {
  final String channelId;
  const CallPage({super.key, required this.channelId});
  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  bool wasIn = false;
  bool closing = false;

  @override
  Widget build(BuildContext context) {
    final call = context.watch<CallController>();
    if (call.channelId == widget.channelId) {
      wasIn = true;
    } else if (wasIn && !closing && call.error == null) {
      closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.maybePop(context);
      });
    }
    return Scaffold(backgroundColor: const Color(0xFF0D0F14), body: CallView(channelId: widget.channelId, showBack: true));
  }
}
