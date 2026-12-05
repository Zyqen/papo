import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../models.dart';
import '../services/api.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'common.dart';
import 'security_widgets.dart';
import 'username_input.dart';

/// Fundo com gradiente suave usado nas telas de entrada.
class _AuthBackground extends StatelessWidget {
  final Widget child;
  const _AuthBackground({required this.child});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.8, -1),
              radius: 1.6,
              colors: [Color(0xFF2A1F55), P.bg0],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(28, 32, 28, 28),
                    decoration: BoxDecoration(
                      color: P.bg2,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: P.border),
                      boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40, offset: Offset(0, 20))],
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});
  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final ctrl = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final saved = context.read<AppState>().settings.serverUrl;
    ctrl.text = saved != null && saved.isNotEmpty ? saved : defaultServerUrl;
  }

  Future<void> _go() async {
    if (ctrl.text.trim().isEmpty) {
      setState(() => error = 'Digite o endereço do servidor.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await context.read<AppState>().checkServer(ctrl.text);
    } catch (e) {
      setState(() => error = errorText(e) == 'Algo deu errado. Tente de novo.' ? 'Não foi possível conectar nesse endereço.' : errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _AuthBackground(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: Logo(size: 64)),
          const SizedBox(height: 18),
          const Text('Bem-vindo ao Papo', textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text(
            'Chamadas, vídeo, tela compartilhada e chat com seus amigos.',
            textAlign: TextAlign.center,
            style: TextStyle(color: P.textMuted),
          ),
          const SizedBox(height: 28),
          const Text('ENDEREÇO DO SERVIDOR', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: P.textMuted, letterSpacing: 0.5)),
          const SizedBox(height: 8),
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(hintText: 'ex.: papo.meusite.com ou 192.168.0.10:8080', prefixIcon: Icon(Icons.dns_rounded, color: P.textFaint)),
            onSubmitted: (_) => _go(),
          ),
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(error!, style: const TextStyle(color: P.red, fontSize: 13)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: busy ? null : _go,
            child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : const Text('Conectar'),
          ),
          const SizedBox(height: 14),
          const Text(
            'Quem criou o servidor do Papo do seu grupo te passa esse endereço.',
            textAlign: TextAlign.center,
            style: TextStyle(color: P.textFaint, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

/// E-mail com cara de válido (o servidor confere de novo).
bool looksLikeEmail(String s) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(s.trim());

Widget _authLabel(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 14),
      child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: P.textMuted, letterSpacing: 0.5)),
    );

class _AuthScreenState extends State<AuthScreen> {
  bool registering = false;
  bool busy = false;
  bool showPass = false;
  String? error;
  final user = TextEditingController();
  final name = TextEditingController();
  final email = TextEditingController();
  final pass = TextEditingController();

  @override
  void initState() {
    super.initState();
    user.text = context.read<AppState>().loginPrefill ?? '';
    pass.addListener(() {
      if (registering) setState(() {});
    });
  }

  /// Toque numa conta salva: entra direto, ou (se a sessão acabou) preenche o usuário.
  Future<void> _useSaved(SavedAccount acc) async {
    final app = context.read<AppState>();
    if (acc.token == null) {
      setState(() {
        registering = false;
        user.text = acc.username;
        error = null;
      });
      return;
    }
    setState(() => busy = true);
    await app.switchAccount(acc);
    if (mounted) setState(() => busy = false);
  }

  Future<void> _removeSaved(SavedAccount acc) async {
    final ok = await confirm(
      context,
      title: 'Tirar @${acc.username} deste aparelho?',
      message: 'A conta continua existindo. Para usar de novo aqui, vai precisar da senha.',
      ok: 'Tirar',
      danger: true,
    );
    if (ok && mounted) context.read<AppState>().removeAccount(acc);
  }

  Future<void> _submit() async {
    final app = context.read<AppState>();
    if (registering && !looksLikeEmail(email.text)) {
      setState(() => error = 'Digite um e-mail válido. Ele protege a sua conta e serve para recuperar a senha.');
      return;
    }
    if (registering && newPasswordProblem(pass.text) != null) {
      setState(() => error = newPasswordProblem(pass.text));
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (registering) {
        await app.register(user.text.trim().toLowerCase(), name.text.trim(), pass.text, email: email.text.trim());
      } else {
        final nav = Navigator.of(context);
        final challenge = await app.login(user.text.trim(), pass.text);
        if (challenge != null) {
          pass.clear();
          nav.push(MaterialPageRoute(builder: (_) => TwoFactorScreen(challenge: challenge)));
        }
      }
    } catch (e) {
      setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final adding = app.addingAccount;
    final saved = adding ? const <SavedAccount>[] : app.savedAccounts;
    final back = adding ? app.savedAccounts.where((a) => a.token != null).firstOrNull : null;
    return _AuthBackground(
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (back != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: busy ? null : app.cancelAddingAccount,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text('Voltar para ${back.displayName}'),
                ),
              ),
            const Center(child: Logo(size: 56)),
            const SizedBox(height: 16),
            Text(
              registering ? 'Criar sua conta' : (adding ? 'Adicionar conta' : 'Que bom te ver!'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              registering
                  ? 'Leva 10 segundos. Seus amigos vão te achar pelo nome de usuário.'
                  : (adding ? 'Entre com outra conta. A sua conta atual continua salva neste aparelho.' : 'Entre uma vez e o Papo lembra de você.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: P.textMuted),
            ),
            if (!registering && saved.isNotEmpty) ...[
              _authLabel('CONTAS NESTE APARELHO'),
              for (final acc in saved)
                _SavedAccountTile(
                  account: acc,
                  onTap: busy ? null : () => _useSaved(acc),
                  onRemove: busy ? null : () => _removeSaved(acc),
                ),
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(child: Divider()),
                  Padding(padding: EdgeInsets.symmetric(horizontal: 10), child: Text('ou entre com outra', style: TextStyle(color: P.textFaint, fontSize: 12))),
                  Expanded(child: Divider()),
                ]),
              ),
            ],
            if (app.signedOutReason != null && !registering) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: P.yellow.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: P.yellow.withValues(alpha: 0.4)),
                ),
                child: Row(children: [
                  const Icon(Icons.info_outline_rounded, color: P.yellow, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(app.signedOutReason!, style: const TextStyle(fontSize: 13))),
                ]),
              ),
            ],
            const SizedBox(height: 10),
            _authLabel(registering ? 'NOME DE USUÁRIO' : 'NOME DE USUÁRIO OU E-MAIL'),
            TextField(
              controller: user,
              autocorrect: false,
              autofillHints: const [AutofillHints.username],
              // No cadastro, "João Silva" já vira "joao.silva" enquanto digita.
              inputFormatters: registering ? [UsernameFormatter()] : null,
              decoration: const InputDecoration(hintText: 'ex.: joao.silva', prefixIcon: Icon(Icons.alternate_email, color: P.textFaint)),
              textInputAction: TextInputAction.next,
            ),
            if (registering) ...[
              _authLabel('COMO QUER SER CHAMADO'),
              TextField(
                controller: name,
                maxLength: 32,
                decoration: const InputDecoration(
                  hintText: 'Qualquer nome, até com emoji ✨',
                  counterText: '',
                  prefixIcon: Icon(Icons.badge_outlined, color: P.textFaint),
                ),
                textInputAction: TextInputAction.next,
              ),
              _authLabel('E-MAIL'),
              TextField(
                controller: email,
                autocorrect: false,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(hintText: 'ex.: joao@gmail.com', prefixIcon: Icon(Icons.mail_outline_rounded, color: P.textFaint)),
                textInputAction: TextInputAction.next,
              ),
            ],
            _authLabel('SENHA'),
            TextField(
              controller: pass,
              obscureText: !showPass,
              autofillHints: [registering ? AutofillHints.newPassword : AutofillHints.password],
              decoration: InputDecoration(
                hintText: registering ? 'mínimo 8 caracteres' : '',
                prefixIcon: const Icon(Icons.lock_outline, color: P.textFaint),
                suffixIcon: IconButton(
                  tooltip: showPass ? 'Esconder senha' : 'Mostrar senha',
                  icon: Icon(showPass ? Icons.visibility_off : Icons.visibility, color: P.textFaint),
                  onPressed: () => setState(() => showPass = !showPass),
                ),
              ),
              onSubmitted: (_) => _submit(),
            ),
            if (registering) PasswordStrengthBar(pass.text),
            if (!registering)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ForgotPasswordScreen(initialLogin: user.text.trim()),
                  )),
                  child: const Text('Esqueci minha senha', style: TextStyle(fontSize: 13)),
                ),
              ),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!, style: const TextStyle(color: P.red, fontSize: 13)),
            ],
            SizedBox(height: registering ? 22 : 10),
            FilledButton(
              onPressed: busy ? null : _submit,
              child: busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Text(registering ? 'Criar conta' : 'Entrar'),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => setState(() {
                registering = !registering;
                error = null;
              }),
              child: Text(registering ? 'Já tenho conta — entrar' : 'Não tem conta? Criar agora'),
            ),
            // Só aparece em versões do app sem servidor embutido.
            if (defaultServerUrl.isEmpty) ...[
              const Divider(height: 24),
              Row(
                children: [
                  const Icon(Icons.dns_rounded, size: 16, color: P.textFaint),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(app.serverUrl ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: P.textFaint, fontSize: 12)),
                  ),
                  TextButton(onPressed: app.forgetServer, child: const Text('Trocar servidor', style: TextStyle(fontSize: 12))),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Esqueci minha senha": manda um código para o e-mail e troca a senha.
class ForgotPasswordScreen extends StatefulWidget {
  final String initialLogin;
  const ForgotPasswordScreen({super.key, this.initialLogin = ''});
  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final login = TextEditingController(text: widget.initialLogin);
  final code = TextEditingController();
  final pass = TextEditingController();
  String? sentTo; // e-mail (escondido) para onde o código foi
  bool busy = false;
  bool showPass = false;
  String? error;

  Future<void> _run(Future<void> Function() fn) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _sendCode() => _run(() async {
        if (login.text.trim().isEmpty) throw ApiException(0, 'Digite seu nome de usuário ou e-mail.');
        final to = await context.read<AppState>().requestPasswordCode(login.text);
        if (mounted) setState(() => sentTo = to);
      });

  Future<void> _reset() => _run(() async {
        if (code.text.trim().length < 6) throw ApiException(0, 'Digite o código de 6 números que chegou no e-mail.');
        final problem = newPasswordProblem(pass.text);
        if (problem != null) throw ApiException(0, problem);
        final nav = Navigator.of(context);
        final challenge = await context.read<AppState>().resetPassword(login.text, code.text, pass.text);
        if (challenge != null) {
          // Senha trocada; a conta tem verificação em 2 etapas: falta o código.
          nav.pushReplacement(MaterialPageRoute(builder: (_) => TwoFactorScreen(challenge: challenge)));
        } else {
          nav.popUntil((r) => r.isFirst); // já entrou na conta
        }
      });

  @override
  void initState() {
    super.initState();
    pass.addListener(() => setState(() {}));
  }

  @override
  Widget build(BuildContext context) {
    final step2 = sentTo != null;
    return _AuthBackground(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(tooltip: 'Voltar', onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded)),
          ),
          const Icon(Icons.lock_reset_rounded, size: 52, color: P.primary),
          const SizedBox(height: 12),
          Text(step2 ? 'Confira seu e-mail' : 'Esqueceu a senha?', textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            step2
                ? 'Mandamos um código de 6 números para $sentTo. Ele vale por 15 minutos. (Olhe também no spam.)'
                : 'Sem problema! Vamos mandar um código para o e-mail da sua conta.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: P.textMuted),
          ),
          const SizedBox(height: 10),
          if (!step2) ...[
            _authLabel('NOME DE USUÁRIO OU E-MAIL'),
            TextField(
              controller: login,
              autocorrect: false,
              autofocus: login.text.isEmpty,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.alternate_email, color: P.textFaint)),
              onSubmitted: (_) => _sendCode(),
            ),
          ] else ...[
            _authLabel('CÓDIGO DO E-MAIL'),
            TextField(
              controller: code,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              style: const TextStyle(fontSize: 22, letterSpacing: 8, fontWeight: FontWeight.w700),
              decoration: const InputDecoration(counterText: '', hintText: '000000', prefixIcon: Icon(Icons.pin_outlined, color: P.textFaint)),
              textInputAction: TextInputAction.next,
            ),
            _authLabel('NOVA SENHA'),
            TextField(
              controller: pass,
              obscureText: !showPass,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                hintText: 'mínimo 8 caracteres',
                prefixIcon: const Icon(Icons.lock_outline, color: P.textFaint),
                suffixIcon: IconButton(
                  tooltip: showPass ? 'Esconder senha' : 'Mostrar senha',
                  icon: Icon(showPass ? Icons.visibility_off : Icons.visibility, color: P.textFaint),
                  onPressed: () => setState(() => showPass = !showPass),
                ),
              ),
              onSubmitted: (_) => _reset(),
            ),
            PasswordStrengthBar(pass.text),
          ],
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(error!, style: const TextStyle(color: P.red, fontSize: 13)),
          ],
          const SizedBox(height: 22),
          FilledButton(
            onPressed: busy ? null : (step2 ? _reset : _sendCode),
            child: busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : Text(step2 ? 'Trocar senha e entrar' : 'Mandar código'),
          ),
          if (step2) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: busy ? null : _sendCode, child: const Text('Não chegou? Mandar de novo')),
          ],
        ],
      ),
    );
  }
}


/// Segunda etapa para entrar: o código do app autenticador, do e-mail ou um código
/// de recuperação.
class TwoFactorScreen extends StatefulWidget {
  final TwoFactorChallenge challenge;
  const TwoFactorScreen({super.key, required this.challenge});
  @override
  State<TwoFactorScreen> createState() => _TwoFactorScreenState();
}

class _TwoFactorScreenState extends State<TwoFactorScreen> {
  final code = TextEditingController();
  final backup = TextEditingController();
  bool useBackup = false;
  bool busy = false;
  String? error;
  String? info;

  TwoFactorChallenge get c => widget.challenge;
  bool get byEmail => c.method == 'email';

  @override
  void initState() {
    super.initState();
    if (c.emailError != null) {
      error = '${c.emailError} Você também pode usar um código de recuperação.';
    }
  }

  Future<void> _submit() async {
    final value = useBackup ? backup.text.trim() : code.text.trim();
    if (useBackup ? value.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').length != 8 : value.length != 6) {
      setState(() => error = useBackup ? 'O código de recuperação tem 8 letras e números (ex.: abcd-2345).' : 'Digite os 6 números.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      info = null;
    });
    final nav = Navigator.of(context);
    try {
      await context.read<AppState>().completeTwoFactor(c.ticket, value);
      nav.popUntil((r) => r.isFirst); // entrou!
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => error = e.message);
      if (e.code == 'ticket_expired') {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (mounted) nav.maybePop();
      }
      if (!useBackup) code.clear();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _resend() async {
    setState(() {
      busy = true;
      error = null;
      info = null;
    });
    try {
      final to = await context.read<AppState>().resendTwoFactorCode(c.ticket);
      if (mounted) setState(() => info = 'Código novo enviado para $to.');
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String title;
    final String subtitle;
    if (useBackup) {
      title = 'Código de recuperação';
      subtitle = 'Digite um dos códigos que você guardou quando ligou a verificação em 2 etapas. Cada um vale uma vez só.';
    } else if (byEmail) {
      title = 'Confira seu e-mail';
      subtitle = 'Mandamos um código de 6 números para ${c.email ?? 'o seu e-mail'}. (Olhe também no spam.)';
    } else {
      title = 'Verificação em 2 etapas';
      subtitle = 'Abra o seu app autenticador (Google Authenticator, Microsoft Authenticator...) e digite o código do Papo.';
    }
    return _AuthBackground(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(tooltip: 'Voltar', onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded)),
          ),
          Center(
            child: Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: P.brandGradient, boxShadow: [
                BoxShadow(color: P.primary.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 8)),
              ]),
              child: Icon(
                useBackup ? Icons.key_rounded : (byEmail ? Icons.mark_email_read_rounded : Icons.verified_user_rounded),
                size: 38,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: P.textMuted)),
          const SizedBox(height: 22),
          if (useBackup)
            TextField(
              controller: backup,
              autofocus: true,
              autocorrect: false,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, letterSpacing: 3, fontWeight: FontWeight.w700),
              decoration: const InputDecoration(hintText: 'abcd-2345'),
              onSubmitted: (_) => _submit(),
            )
          else
            CodeField(controller: code, onComplete: busy ? null : _submit),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: P.red, fontSize: 13)),
          ],
          if (info != null) ...[
            const SizedBox(height: 12),
            Text(info!, textAlign: TextAlign.center, style: const TextStyle(color: P.green, fontSize: 13)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: busy ? null : _submit,
            child: busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : const Text('Entrar'),
          ),
          const SizedBox(height: 8),
          if (byEmail && !useBackup) TextButton(onPressed: busy ? null : _resend, child: const Text('Não chegou? Mandar de novo')),
          TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                      useBackup = !useBackup;
                      error = null;
                      info = null;
                    }),
            child: Text(useBackup
                ? (byEmail ? 'Voltar para o código do e-mail' : 'Voltar para o código do app')
                : 'Perdeu o acesso? Usar um código de recuperação'),
          ),
        ],
      ),
    );
  }
}


/// Conta salva na tela de entrar: um toque e já entra.
class _SavedAccountTile extends StatelessWidget {
  final SavedAccount account;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  const _SavedAccountTile({required this.account, this.onTap, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final expired = account.token == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: P.bg3,
        borderRadius: BorderRadius.circular(12),
        child: Semantics(
          button: onTap != null,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
              child: Row(children: [
                Avatar(user: account.user, size: 38, ringColor: P.bg3),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(account.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      expired ? '@${account.username} · digite a senha' : '@${account.username}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: expired ? P.yellow : P.textFaint, fontSize: 12.5),
                    ),
                  ]),
                ),
                IconButton(
                  tooltip: 'Tirar deste aparelho',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close_rounded, size: 18, color: P.textFaint),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
