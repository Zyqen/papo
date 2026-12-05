import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../services/api.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'common.dart';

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

  Future<void> _submit() async {
    final app = context.read<AppState>();
    if (registering && !looksLikeEmail(email.text)) {
      setState(() => error = 'Digite um e-mail válido. Ele serve para recuperar a senha se você esquecer.');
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
        await app.login(user.text.trim(), pass.text);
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
    return _AuthBackground(
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: Logo(size: 56)),
            const SizedBox(height: 16),
            Text(registering ? 'Criar sua conta' : 'Que bom te ver!', textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
              registering ? 'Leva 10 segundos. Seus amigos vão te achar pelo nome de usuário.' : 'Entre uma vez e o Papo lembra de você.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: P.textMuted),
            ),
            const SizedBox(height: 10),
            _authLabel(registering ? 'NOME DE USUÁRIO' : 'NOME DE USUÁRIO OU E-MAIL'),
            TextField(
              controller: user,
              autocorrect: false,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(hintText: 'ex.: joao.silva', prefixIcon: Icon(Icons.alternate_email, color: P.textFaint)),
              textInputAction: TextInputAction.next,
            ),
            if (registering) ...[
              _authLabel('COMO QUER SER CHAMADO'),
              TextField(
                controller: name,
                decoration: const InputDecoration(hintText: 'ex.: João', prefixIcon: Icon(Icons.badge_outlined, color: P.textFaint)),
                textInputAction: TextInputAction.next,
              ),
              _authLabel('E-MAIL (PARA RECUPERAR A SENHA)'),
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
                hintText: registering ? 'mínimo 6 caracteres' : '',
                prefixIcon: const Icon(Icons.lock_outline, color: P.textFaint),
                suffixIcon: IconButton(
                  tooltip: showPass ? 'Esconder senha' : 'Mostrar senha',
                  icon: Icon(showPass ? Icons.visibility_off : Icons.visibility, color: P.textFaint),
                  onPressed: () => setState(() => showPass = !showPass),
                ),
              ),
              onSubmitted: (_) => _submit(),
            ),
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
        if (pass.text.length < 6) throw ApiException(0, 'A nova senha precisa ter pelo menos 6 caracteres.');
        final nav = Navigator.of(context);
        await context.read<AppState>().resetPassword(login.text, code.text, pass.text);
        nav.popUntil((r) => r.isFirst); // já entrou na conta
      });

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
                hintText: 'mínimo 6 caracteres',
                prefixIcon: const Icon(Icons.lock_outline, color: P.textFaint),
                suffixIcon: IconButton(
                  tooltip: showPass ? 'Esconder senha' : 'Mostrar senha',
                  icon: Icon(showPass ? Icons.visibility_off : Icons.visibility, color: P.textFaint),
                  onPressed: () => setState(() => showPass = !showPass),
                ),
              ),
              onSubmitted: (_) => _reset(),
            ),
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
