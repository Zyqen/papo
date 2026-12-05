import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'common.dart';
import 'dialogs.dart';

/// Lista de membros da sala, separada entre online e offline.
class MembersPanel extends StatelessWidget {
  final String serverId;
  const MembersPanel({super.key, required this.serverId});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.serverById(serverId);
    if (s == null) return const SizedBox.shrink();
    final members = [...s.members]..sort((a, b) => a.user.displayName.toLowerCase().compareTo(b.user.displayName.toLowerCase()));
    final online = members.where((m) => app.presenceOf(m.user.id) != 'offline').toList();
    final offline = members.where((m) => app.presenceOf(m.user.id) == 'offline').toList();
    return Container(
      color: P.bg1,
      child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
        SectionLabel('Online — ${online.length}'),
        for (final m in online) _MemberTile(server: s, member: m),
        if (offline.isNotEmpty) ...[
          SectionLabel('Offline — ${offline.length}'),
          for (final m in offline) Opacity(opacity: 0.45, child: _MemberTile(server: s, member: m)),
        ],
      ]),
    );
  }
}

class _MemberTile extends StatelessWidget {
  final Server server;
  final Member member;
  const _MemberTile({required this.server, required this.member});

  Future<void> _menu(BuildContext context, Offset pos) async {
    final app = context.read<AppState>();
    final me = app.me?.id;
    final canKick = server.ownerId == me && member.user.id != me;
    final v = await showContextMenu<String>(context, pos, [
      menuItem('profile', Icons.person_rounded, 'Ver perfil'),
      if (canKick) menuItem('kick', Icons.person_remove_rounded, 'Remover da sala', danger: true),
    ]);
    if (!context.mounted) return;
    if (v == 'profile') await showUserProfile(context, member.user);
    if (v == 'kick' && context.mounted) {
      if (!await confirm(context, title: 'Remover ${member.user.displayName}?', message: 'A pessoa sai da sala (pode voltar com um convite).', ok: 'Remover', danger: true)) {
        return;
      }
      if (context.mounted) await runWithToast(context, () => app.kickMember(server.id, member.user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final presence = app.presenceOf(member.user.id);
    final owner = server.ownerId == member.user.id;
    final inVoice = app.voiceStates[member.user.id];
    String? sub;
    if (inVoice != null) {
      final ch = app.channelById(inVoice.channelId);
      sub = ch != null && ch.serverId == server.id ? '🔊 ${ch.name}' : null;
    }
    sub ??= member.user.about.isEmpty ? null : member.user.about;
    return NavTile(
      leading: Avatar(user: member.user, size: 34, presence: presence),
      title: member.user.displayName,
      subtitle: sub,
      trailing: owner ? const Tooltip(message: 'Dono da sala', child: Icon(Icons.workspace_premium_rounded, size: 16, color: P.yellow)) : null,
      onTap: () => showUserProfile(context, member.user),
      onLongPress: () => _menu(context, Offset(MediaQuery.sizeOf(context).width / 2, MediaQuery.sizeOf(context).height / 2)),
      onSecondaryTap: (pos) => _menu(context, pos),
    );
  }
}
