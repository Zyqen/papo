import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../services/api.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'auth_screens.dart' show looksLikeEmail;
import 'common.dart';
import 'security_widgets.dart';
import 'settings_widgets.dart';

/// Configurações → Segurança: e-mail, senha, verificação em 2 etapas, avisos e aparelhos.
class SecuritySettings extends StatefulWidget {
  const SecuritySettings({super.key});
  @override
  State<SecuritySettings> createState() => _SecuritySettingsState();
}

class _SecuritySettingsState extends State<SecuritySettings> {
  late final AppState app = context.read<AppState>();
  SecurityInfo? info;
  List<DeviceSession>? devices;
  String? loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([app.securityInfo(), app.deviceSessions()]);
      if (!mounted) return;
      setState(() {
        info = results[0] as SecurityInfo;
        devices = results[1] as List<DeviceSession>;
        loadError = null;
      });
    } catch (e) {
      if (mounted) setState(() => loadError = errorText(e));
    }
  }

  // ---------------- ações ----------------

  Future<void> _verifyEmail() async {
    if (await verifyEmailDialog(context)) _load();
  }

  Future<void> _changeEmail() async {
    if (await editEmailDialog(context)) _load();
  }

  Future<void> _changePassword() async {
    if (await changePasswordDialog(context)) _load();
  }

  Future<void> _setupTotp() async {
    final password = await askPassword(context, title: 'Ligar o app autenticador', message: 'Para sua segurança, digite a sua senha.');
    if (password == null || !mounted) return;
    final setup = await runWithToast(context, () => app.startTotpSetup(password));
    if (setup == null || !mounted) return;
    final codes = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => TotpSetupPage(secret: setup.$1, uri: setup.$2),
      ),
    );
    if (codes != null && mounted) await showBackupCodes(context, codes);
    _load();
  }

  Future<void> _setupEmail2fa() async {
    final password = await askPassword(
      context,
      title: 'Código por e-mail',
      message: 'Toda vez que alguém entrar na sua conta num aparelho, vamos mandar um código para ${info?.email}. Digite a sua senha para ligar.',
    );
    if (password == null || !mounted) return;
    final codes = await runWithToast(context, () => app.enableEmailTwoFactor(password));
    if (codes != null && mounted) await showBackupCodes(context, codes);
    _load();
  }

  Future<void> _disable2fa() async {
    final password = await askPassword(
      context,
      title: 'Desligar a verificação em 2 etapas?',
      message: 'Sua conta fica protegida só pela senha. Digite a sua senha para desligar.',
      ok: 'Desligar',
      danger: true,
    );
    if (password == null || !mounted) return;
    await runWithToast(context, () => app.disableTwoFactor(password), success: 'Verificação em 2 etapas desligada.');
    _load();
  }

  Future<void> _newBackupCodes() async {
    final password = await askPassword(
      context,
      title: 'Gerar códigos novos?',
      message: 'Os códigos de recuperação antigos param de funcionar. Digite a sua senha para continuar.',
      ok: 'Gerar',
    );
    if (password == null || !mounted) return;
    final codes = await runWithToast(context, () => app.newBackupCodes(password));
    if (codes != null && mounted) await showBackupCodes(context, codes, fresh: false);
    _load();
  }

  Future<void> _setLoginAlerts(bool on) async {
    setState(() => info = _copyInfo(loginAlerts: on));
    final ok = await runWithToast(context, () async {
      await app.updateProfile({'loginAlerts': on});
      return true;
    });
    if (ok != true && mounted) setState(() => info = _copyInfo(loginAlerts: !on));
  }

  SecurityInfo _copyInfo({bool? loginAlerts}) {
    final i = info!;
    return SecurityInfo(
      email: i.email,
      emailVerified: i.emailVerified,
      twoFactor: i.twoFactor,
      backupCodesLeft: i.backupCodesLeft,
      loginAlerts: loginAlerts ?? i.loginAlerts,
      emailConfigured: i.emailConfigured,
    );
  }

  Future<void> _disconnect(DeviceSession d) async {
    final ok = await confirm(
      context,
      title: 'Desconectar este aparelho?',
      message: '"${deviceTitle(d.device)}" vai sair da sua conta na hora. Para voltar, vai precisar da senha.',
      ok: 'Desconectar',
      danger: true,
    );
    if (!ok || !mounted) return;
    await runWithToast(context, () => app.disconnectDevice(d.id), success: 'Aparelho desconectado.');
    _load();
  }

  Future<void> _disconnectOthers() async {
    final ok = await confirm(
      context,
      title: 'Desconectar todos os outros?',
      message: 'Todos os aparelhos, menos este, saem da sua conta na hora. Use isso se acha que alguém entrou nela.',
      ok: 'Desconectar todos',
      danger: true,
    );
    if (!ok || !mounted) return;
    await runWithToast(context, app.disconnectOtherDevices, success: 'Pronto! Só este aparelho ficou conectado.');
    _load();
  }

  // ---------------- tela ----------------

  @override
  Widget build(BuildContext context) {
    final me = context.watch<AppState>().me;
    if (me == null) return const SizedBox.shrink();
    final title = isWide(context)
        ? const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text('Segurança', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          )
        : null;
    if (info == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
        children: [
          ?title,
          const SizedBox(height: 60),
          if (loadError == null)
            const Center(child: CircularProgressIndicator())
          else ...[
            Text(
              loadError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: P.textMuted),
            ),
            const SizedBox(height: 12),
            Center(
              child: OutlinedButton(onPressed: _load, child: const Text('Tentar de novo')),
            ),
          ],
        ],
      );
    }
    final i = info!;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
        children: [
          ?title,
          _Overview(info: i),
          _emailCard(i),
          SettingsCard(
            title: 'Senha',
            icon: Icons.lock_rounded,
            subtitle: 'Use uma senha que você não usa em outros lugares.',
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(onPressed: _changePassword, icon: const Icon(Icons.edit_rounded, size: 18), label: const Text('Trocar senha')),
              ),
            ],
          ),
          _twoFactorCard(i),
          SettingsCard(
            title: 'Avisos',
            icon: Icons.notifications_active_rounded,
            children: [
              SettingsSwitch(
                title: 'Me avisar por e-mail quando entrarem na minha conta',
                subtitle: i.emailVerified ? 'Você recebe um e-mail sempre que alguém entrar num aparelho.' : 'Confirme o seu e-mail para receber esses avisos.',
                value: i.loginAlerts && i.emailVerified,
                onChanged: i.emailVerified ? _setLoginAlerts : null,
              ),
            ],
          ),
          _devicesCard(),
        ],
      ),
    );
  }

  Widget _emailCard(SecurityInfo i) {
    return SettingsCard(
      title: 'E-mail',
      icon: Icons.mail_rounded,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                i.email ?? 'Nenhum e-mail cadastrado.',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w600, color: i.email == null ? P.yellow : P.text),
              ),
            ),
            if (i.email != null) _Chip(ok: i.emailVerified, okText: 'Confirmado', badText: 'Não confirmado'),
          ],
        ),
        if (!i.emailConfigured && i.email != null && !i.emailVerified)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'O envio de e-mails do Papo ainda está sendo configurado. Assim que ficar pronto, você poderá confirmar.',
              style: TextStyle(color: P.textFaint, fontSize: 12.5),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (i.email != null && !i.emailVerified)
              FilledButton.icon(
                onPressed: i.emailConfigured ? _verifyEmail : null,
                icon: const Icon(Icons.mark_email_read_rounded, size: 18),
                label: const Text('Confirmar e-mail'),
              ),
            OutlinedButton(onPressed: _changeEmail, child: Text(i.email == null ? 'Cadastrar e-mail' : 'Trocar e-mail')),
          ],
        ),
      ],
    );
  }

  Widget _twoFactorCard(SecurityInfo i) {
    final on = i.twoFactor != null;
    if (on) {
      return SettingsCard(
        title: 'Verificação em 2 etapas',
        icon: Icons.verified_user_rounded,
        iconColor: P.green,
        children: [
          Row(
            children: [
              const _Chip(ok: true, okText: 'Ligada', badText: ''),
              const SizedBox(width: 8),
              Expanded(
                child: Text(i.twoFactor == 'totp' ? 'Código do app autenticador' : 'Código por e-mail', style: const TextStyle(color: P.textMuted)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Códigos de recuperação: ${i.backupCodesLeft} sobrando.${i.backupCodesLeft <= 3 ? ' Gere novos para não ficar sem.' : ''}',
            style: TextStyle(color: i.backupCodesLeft <= 3 ? P.yellow : P.textFaint, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(onPressed: _newBackupCodes, icon: const Icon(Icons.key_rounded, size: 18), label: const Text('Novos códigos de recuperação')),
              TextButton(
                onPressed: _disable2fa,
                child: const Text('Desligar', style: TextStyle(color: P.red)),
              ),
            ],
          ),
        ],
      );
    }
    final canEmail = i.emailVerified && i.emailConfigured;
    return SettingsCard(
      title: 'Verificação em 2 etapas',
      icon: Icons.verified_user_outlined,
      subtitle: 'Além da senha, o Papo pede um código para entrar num aparelho novo. Mesmo que alguém descubra a sua senha, não entra.',
      children: [
        _OptionTile(
          icon: Icons.phonelink_lock_rounded,
          title: 'App autenticador',
          badge: 'Mais seguro',
          subtitle: 'Google Authenticator, Microsoft Authenticator ou outro. Funciona até sem internet.',
          onTap: _setupTotp,
        ),
        const SizedBox(height: 10),
        _OptionTile(
          icon: Icons.forward_to_inbox_rounded,
          title: 'Código por e-mail',
          subtitle: canEmail
              ? 'Mandamos um código para ${i.email} quando você entrar.'
              : (i.emailConfigured ? 'Confirme o seu e-mail primeiro.' : 'Disponível quando o envio de e-mails do Papo estiver pronto.'),
          onTap: canEmail ? _setupEmail2fa : null,
        ),
      ],
    );
  }

  Widget _devicesCard() {
    final list = devices ?? const <DeviceSession>[];
    final others = list.where((d) => !d.current).length;
    return SettingsCard(
      title: 'Aparelhos conectados',
      icon: Icons.devices_rounded,
      subtitle: 'Onde a sua conta está aberta. Não reconhece algum? Desconecte e troque a senha.',
      children: [
        for (final d in list) _DeviceRow(device: d, onDisconnect: d.current ? null : () => _disconnect(d)),
        if (others > 0) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: P.red,
                side: BorderSide(color: P.red.withValues(alpha: 0.5)),
              ),
              onPressed: _disconnectOthers,
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: Text(others == 1 ? 'Desconectar o outro aparelho' : 'Desconectar os outros $others aparelhos'),
            ),
          ),
        ],
      ],
    );
  }
}

/// Resumo no topo: o que já está protegendo a conta.
class _Overview extends StatelessWidget {
  final SecurityInfo info;
  const _Overview({required this.info});

  @override
  Widget build(BuildContext context) {
    final checks = <(bool, String)>[
      (info.email != null && info.emailVerified, 'E-mail confirmado'),
      (info.twoFactor != null, 'Verificação em 2 etapas'),
      (info.loginAlerts && info.emailVerified, 'Aviso de novo acesso'),
    ];
    final done = checks.where((c) => c.$1).length;
    final (color, title) = switch (done) {
      3 => (P.green, 'Sua conta está muito bem protegida'),
      2 => (P.cyan, 'Sua conta está bem protegida'),
      _ => (P.yellow, 'Dá para proteger mais a sua conta'),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        gradient: LinearGradient(colors: [color.withValues(alpha: 0.16), P.bg1], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            height: 58,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(value: done / 3, strokeWidth: 5, color: color, backgroundColor: P.bg4),
                ),
                Icon(done == 3 ? Icons.shield_rounded : Icons.shield_outlined, color: color, size: 26),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                for (final c in checks)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      children: [
                        Icon(c.$1 ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 16, color: c.$1 ? P.green : P.textFaint),
                        const SizedBox(width: 6),
                        Text(c.$2, style: TextStyle(fontSize: 13, color: c.$1 ? P.text : P.textMuted)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final bool ok;
  final String okText;
  final String badText;
  const _Chip({required this.ok, required this.okText, required this.badText});
  @override
  Widget build(BuildContext context) {
    final color = ok ? P.green : P.yellow;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ok ? Icons.check_rounded : Icons.error_outline_rounded, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            ok ? okText : badText,
            style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback? onTap;
  const _OptionTile({required this.icon, required this.title, required this.subtitle, this.badge, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: P.bg3,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: P.primary.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: P.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                          if (badge != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: P.green.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(6)),
                              child: Text(
                                badge!,
                                style: const TextStyle(color: P.green, fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, style: const TextStyle(color: P.textMuted, fontSize: 12.5)),
                    ],
                  ),
                ),
                if (enabled) const Icon(Icons.chevron_right_rounded, color: P.textFaint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Nome do aparelho para mostrar ("Android · Galaxy A51"; vazio = aparelho antigo, sem nome).
String deviceTitle(String device) => device.trim().isEmpty ? 'Aparelho (versão antiga do Papo)' : device;

IconData deviceIcon(String device) {
  final d = device.toLowerCase();
  if (d.startsWith('android') || d.startsWith('iphone') || d.startsWith('ipad')) return Icons.smartphone_rounded;
  if (d.startsWith('windows') || d.startsWith('linux')) return Icons.desktop_windows_rounded;
  if (d.startsWith('mac')) return Icons.laptop_mac_rounded;
  if (d.startsWith('navegador')) return Icons.language_rounded;
  return Icons.devices_other_rounded;
}

/// "agora mesmo", "há 5 min", "há 3 h", "ontem", "há 4 dias", "12/03/2026".
String lastSeenText(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final diff = n.difference(t);
  if (diff.inMinutes < 2) return 'agora mesmo';
  if (diff.inMinutes < 60) return 'há ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'há ${diff.inHours} h';
  if (diff.inDays < 2) return 'ontem';
  if (diff.inDays < 30) return 'há ${diff.inDays} dias';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year}';
}

class _DeviceRow extends StatelessWidget {
  final DeviceSession device;
  final VoidCallback? onDisconnect;
  const _DeviceRow({required this.device, this.onDisconnect});

  @override
  Widget build(BuildContext context) {
    final d = device;
    final active = d.current || d.online;
    final when = d.current ? 'Este aparelho' : (d.online ? 'Online agora' : 'Visto ${lastSeenText(d.lastSeenAt)}');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: P.bg3, borderRadius: BorderRadius.circular(12)),
                child: Icon(deviceIcon(d.device), color: d.current ? P.primary : P.textMuted),
              ),
              if (active)
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(
                      color: P.green,
                      shape: BoxShape.circle,
                      border: Border.all(color: P.bg1, width: 2.5),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  deviceTitle(d.device),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  [when, if (d.place.isNotEmpty) d.place].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: d.current ? P.primary : P.textFaint, fontSize: 12.5, fontWeight: d.current ? FontWeight.w600 : FontWeight.normal),
                ),
              ],
            ),
          ),
          if (onDisconnect != null)
            IconButton(
              tooltip: 'Desconectar',
              onPressed: onDisconnect,
              icon: const Icon(Icons.logout_rounded, color: P.textMuted, size: 20),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Janelas
// ---------------------------------------------------------------------------

/// Pede a senha atual. Devolve a senha ou null (cancelou).
Future<String?> askPassword(BuildContext context, {required String title, required String message, String ok = 'Continuar', bool danger = false}) {
  final ctrl = TextEditingController();
  var show = false;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        void submit() {
          if (ctrl.text.isEmpty) return;
          Navigator.pop(ctx, ctrl.text);
        }

        return AlertDialog(
          scrollable: true,
          title: Text(title),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(message, style: const TextStyle(color: P.textMuted)),
                const SizedBox(height: 14),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  obscureText: !show,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    hintText: 'Sua senha',
                    prefixIcon: const Icon(Icons.lock_outline, color: P.textFaint),
                    suffixIcon: IconButton(
                      tooltip: show ? 'Esconder senha' : 'Mostrar senha',
                      icon: Icon(show ? Icons.visibility_off : Icons.visibility, color: P.textFaint),
                      onPressed: () => setState(() => show = !show),
                    ),
                  ),
                  onSubmitted: (_) => submit(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar', style: TextStyle(color: P.textMuted)),
            ),
            FilledButton(
              style: danger ? FilledButton.styleFrom(backgroundColor: P.red) : null,
              onPressed: submit,
              child: Text(ok),
            ),
          ],
        );
      },
    ),
  );
}

/// Trocar a senha. Devolve true se trocou.
Future<bool> changePasswordDialog(BuildContext context) async {
  final app = context.read<AppState>();
  final cur = TextEditingController();
  final next = TextEditingController();
  var show = false;
  var busy = false;
  String? error;
  final done = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        Future<void> save() async {
          final problem = newPasswordProblem(next.text);
          if (cur.text.isEmpty) {
            setState(() => error = 'Digite a sua senha atual.');
            return;
          }
          if (problem != null) {
            setState(() => error = problem);
            return;
          }
          setState(() {
            busy = true;
            error = null;
          });
          try {
            await app.updateProfile({'currentPassword': cur.text, 'newPassword': next.text});
            if (ctx.mounted) Navigator.pop(ctx, true);
          } catch (e) {
            setState(() {
              busy = false;
              error = errorText(e);
            });
          }
        }

        return AlertDialog(
          scrollable: true,
          title: const Text('Trocar senha'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: cur,
                  obscureText: !show,
                  autofocus: true,
                  autofillHints: const [AutofillHints.password],
                  decoration: const InputDecoration(labelText: 'Senha atual'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: next,
                  obscureText: !show,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: InputDecoration(
                    labelText: 'Nova senha (mínimo 8)',
                    suffixIcon: IconButton(
                      tooltip: show ? 'Esconder senhas' : 'Mostrar senhas',
                      icon: Icon(show ? Icons.visibility_off : Icons.visibility, color: P.textFaint),
                      onPressed: () => setState(() => show = !show),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => save(),
                ),
                PasswordStrengthBar(next.text),
                const SizedBox(height: 12),
                const Text(
                  'Os outros aparelhos com a sua conta aberta vão sair e precisar da senha nova.',
                  style: TextStyle(color: P.textFaint, fontSize: 12.5),
                ),
                if (error != null) ...[const SizedBox(height: 10), Text(error!, style: const TextStyle(color: P.red, fontSize: 13))],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancelar', style: TextStyle(color: P.textMuted)),
            ),
            FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Trocando...' : 'Trocar senha')),
          ],
        );
      },
    ),
  );
  if (done == true && context.mounted) toast(context, 'Senha trocada!');
  return done == true;
}

/// Confirmar o e-mail: manda o código e pede para digitar. Devolve true se confirmou.
Future<bool> verifyEmailDialog(BuildContext context) async {
  final app = context.read<AppState>();
  String? sentTo;
  try {
    sentTo = await app.sendEmailCode();
  } catch (e) {
    if (context.mounted) toast(context, errorText(e), error: true);
    return false;
  }
  if (sentTo == null) {
    if (context.mounted) toast(context, 'Seu e-mail já estava confirmado!');
    return true;
  }
  if (!context.mounted) return false;
  final code = TextEditingController();
  var busy = false;
  String? error;
  String? info;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        Future<void> submit() async {
          if (busy) return;
          if (code.text.length != 6) {
            setState(() => error = 'Digite os 6 números.');
            return;
          }
          setState(() {
            busy = true;
            error = null;
            info = null;
          });
          try {
            await app.verifyEmail(code.text);
            if (ctx.mounted) Navigator.pop(ctx, true);
          } catch (e) {
            code.clear();
            setState(() {
              busy = false;
              error = errorText(e);
            });
          }
        }

        Future<void> resend() async {
          setState(() {
            busy = true;
            error = null;
            info = null;
          });
          try {
            final to = await app.sendEmailCode();
            setState(() => info = to == null ? 'Já está confirmado!' : 'Código novo enviado para $to.');
          } catch (e) {
            setState(() => error = errorText(e));
          } finally {
            setState(() => busy = false);
          }
        }

        return AlertDialog(
          scrollable: true,
          icon: const Icon(Icons.mark_email_unread_rounded, color: P.primary, size: 36),
          title: const Text('Confirme seu e-mail'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Mandamos um código de 6 números para $sentTo. Ele vale por 30 minutos. (Olhe também no spam.)',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: P.textMuted),
                ),
                const SizedBox(height: 16),
                CodeField(controller: code, onComplete: submit),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: P.red, fontSize: 13),
                  ),
                ],
                if (info != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    info!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: P.green, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 6),
                TextButton(onPressed: busy ? null : resend, child: const Text('Não chegou? Mandar de novo')),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Depois', style: TextStyle(color: P.textMuted)),
            ),
            FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'Conferindo...' : 'Confirmar')),
          ],
        );
      },
    ),
  );
  if (ok == true && context.mounted) toast(context, 'E-mail confirmado!');
  return ok == true;
}

/// Cadastrar ou trocar o e-mail da conta (trocar pede a senha). Devolve true se salvou.
Future<bool> editEmailDialog(BuildContext context, {bool firstTime = false}) async {
  final app = context.read<AppState>();
  final hadEmail = app.me?.email != null;
  final ctrl = TextEditingController(text: app.me?.email ?? '');
  final pass = TextEditingController();
  String? error;
  var busy = false;
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: !firstTime,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        Future<void> save() async {
          if (!looksLikeEmail(ctrl.text)) {
            setState(() => error = 'Digite um e-mail válido.');
            return;
          }
          if (hadEmail && ctrl.text.trim().toLowerCase() == app.me?.email?.toLowerCase()) {
            Navigator.pop(ctx, false);
            return;
          }
          if (hadEmail && pass.text.isEmpty) {
            setState(() => error = 'Digite a sua senha para trocar o e-mail.');
            return;
          }
          setState(() {
            busy = true;
            error = null;
          });
          try {
            await app.updateProfile({'email': ctrl.text.trim(), if (hadEmail) 'currentPassword': pass.text});
            if (ctx.mounted) Navigator.pop(ctx, true);
          } catch (e) {
            setState(() {
              busy = false;
              error = errorText(e);
            });
          }
        }

        return AlertDialog(
          scrollable: true,
          title: Text(firstTime ? 'Cadastre seu e-mail' : (hadEmail ? 'Trocar e-mail' : 'Seu e-mail')),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Ele protege a sua conta: serve para recuperar a senha e para os avisos de segurança. Ninguém mais vê ele.',
                  style: TextStyle(color: P.textMuted),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  autocorrect: false,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    hintText: 'ex.: joao@gmail.com',
                    prefixIcon: Icon(Icons.mail_outline_rounded, color: P.textFaint),
                  ),
                  onSubmitted: (_) => hadEmail ? null : save(),
                ),
                if (hadEmail) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: pass,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: const InputDecoration(
                      hintText: 'Sua senha',
                      prefixIcon: Icon(Icons.lock_outline, color: P.textFaint),
                    ),
                    onSubmitted: (_) => save(),
                  ),
                ],
                if (error != null) ...[const SizedBox(height: 10), Text(error!, style: const TextStyle(color: P.red, fontSize: 13))],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx, false),
              child: Text(firstTime ? 'Agora não' : 'Cancelar', style: const TextStyle(color: P.textMuted)),
            ),
            FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Salvando...' : 'Salvar')),
          ],
        );
      },
    ),
  );
  if (saved == true && context.mounted) toast(context, 'E-mail salvo!');
  return saved == true;
}

/// Pergunta uma vez (por conta) se a pessoa quer cadastrar o e-mail, ou confirmar o
/// e-mail que já tem (quando o servidor já manda e-mails).
Future<void> maybeAskForEmail(BuildContext context) async {
  final app = context.read<AppState>();
  final me = app.me;
  if (me == null) return;
  if (me.email == null) {
    if (app.settings.askedEmail(me.id)) return;
    app.settings.setAskedEmail(me.id);
    await editEmailDialog(context, firstTime: true);
    return;
  }
  if (me.emailVerified || app.settings.askedVerify(me.id)) return;
  try {
    final info = await app.securityInfo();
    if (!info.emailConfigured || info.emailVerified || !context.mounted) return;
  } catch (_) {
    return;
  }
  app.settings.setAskedVerify(me.id);
  final go = await confirm(
    context,
    title: 'Confirme seu e-mail',
    message: 'Leva 30 segundos e deixa a sua conta mais segura: assim só você consegue recuperar a senha.',
    ok: 'Confirmar agora',
    cancel: 'Depois',
  );
  if (go && context.mounted) await verifyEmailDialog(context);
}

// ---------------------------------------------------------------------------
// App autenticador
// ---------------------------------------------------------------------------

/// Passo a passo para ligar o app autenticador. Devolve os códigos de recuperação.
class TotpSetupPage extends StatefulWidget {
  final String secret;
  final String uri;
  const TotpSetupPage({super.key, required this.secret, required this.uri});
  @override
  State<TotpSetupPage> createState() => _TotpSetupPageState();
}

class _TotpSetupPageState extends State<TotpSetupPage> {
  final code = TextEditingController();
  bool busy = false;
  bool copied = false;
  String? error;

  bool get phone => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Chave em grupos de 4 para ficar fácil de digitar.
  String get groupedSecret => RegExp(r'.{1,4}').allMatches(widget.secret).map((m) => m.group(0)).join(' ');

  Future<void> _openApp() async {
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(widget.uri), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened && mounted) {
      toast(context, 'Não achamos um app autenticador. Instale o Google Authenticator ou o Microsoft Authenticator, ou copie a chave.', error: true);
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.secret));
    setState(() => copied = true);
  }

  Future<void> _confirm() async {
    if (busy) return;
    if (code.text.length != 6) {
      setState(() => error = 'Digite os 6 números que aparecem no app.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final codes = await context.read<AppState>().enableTotp(code.text);
      if (mounted) Navigator.of(context).pop(codes);
    } on ApiException catch (e) {
      code.clear();
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _step(int n, String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: P.brandGradient),
          child: Text(
            '$n',
            style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3, bottom: 8),
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ),
              ...children,
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final qr = Center(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: QrImageView(data: widget.uri, size: 190, backgroundColor: Colors.white, padding: EdgeInsets.zero),
      ),
    );
    final key = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: P.bg0,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: P.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              groupedSecret,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 1),
            ),
          ),
          IconButton(tooltip: 'Copiar chave', onPressed: _copy, icon: Icon(copied ? Icons.check_rounded : Icons.copy_rounded, size: 18)),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('App autenticador')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            children: [
              _step(1, 'Instale um app autenticador', const [
                Text(
                  'Por exemplo: Google Authenticator ou Microsoft Authenticator (grátis na Play Store e na App Store).',
                  style: TextStyle(color: P.textMuted),
                ),
              ]),
              if (phone)
                _step(2, 'Adicione o Papo no app', [
                  const Text(
                    'Toque no botão abaixo. Se não abrir, copie a chave e cole no app ("Inserir chave de configuração").',
                    style: TextStyle(color: P.textMuted),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(onPressed: _openApp, icon: const Icon(Icons.open_in_new_rounded, size: 18), label: const Text('Abrir no app autenticador')),
                  const SizedBox(height: 10),
                  key,
                  const SizedBox(height: 10),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Usar o QR code (em outro celular)', style: TextStyle(fontSize: 13.5, color: P.textMuted)),
                    children: [qr, const SizedBox(height: 8)],
                  ),
                ])
              else
                _step(2, 'Escaneie o QR code com o celular', [
                  const Text('No app autenticador, toque em "+" e depois em "Ler QR code".', style: TextStyle(color: P.textMuted)),
                  const SizedBox(height: 14),
                  qr,
                  const SizedBox(height: 14),
                  const Text('Não consegue escanear? Digite esta chave no app:', style: TextStyle(color: P.textFaint, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  key,
                ]),
              _step(3, 'Digite o código que aparece no app', [
                const Text('São 6 números que mudam a cada 30 segundos.', style: TextStyle(color: P.textMuted)),
                const SizedBox(height: 12),
                CodeField(controller: code, autofocus: false, onComplete: _confirm),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: P.red, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: busy ? null : _confirm,
                  child: busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                      : const Text('Ligar verificação em 2 etapas'),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
