import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config.dart';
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

class _AuthScreenState extends State<AuthScreen> {
  bool registering = false;
  bool busy = false;
  bool showPass = false;
  String? error;
  final user = TextEditingController();
  final name = TextEditingController();
  final pass = TextEditingController();

  Future<void> _submit() async {
    final app = context.read<AppState>();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (registering) {
        await app.register(user.text.trim().toLowerCase(), name.text.trim(), pass.text);
      } else {
        await app.login(user.text.trim(), pass.text);
      }
    } catch (e) {
      setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 14),
        child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: P.textMuted, letterSpacing: 0.5)),
      );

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
              registering ? 'Leva 10 segundos. Seus amigos vão te achar pelo nome de usuário.' : 'Entre para falar com a galera.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: P.textMuted),
            ),
            const SizedBox(height: 10),
            _label('NOME DE USUÁRIO'),
            TextField(
              controller: user,
              autocorrect: false,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(hintText: 'ex.: joao.silva', prefixIcon: Icon(Icons.alternate_email, color: P.textFaint)),
              textInputAction: TextInputAction.next,
            ),
            if (registering) ...[
              _label('COMO QUER SER CHAMADO'),
              TextField(
                controller: name,
                decoration: const InputDecoration(hintText: 'ex.: João', prefixIcon: Icon(Icons.badge_outlined, color: P.textFaint)),
                textInputAction: TextInputAction.next,
              ),
            ],
            _label('SENHA'),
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
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!, style: const TextStyle(color: P.red, fontSize: 13)),
            ],
            const SizedBox(height: 22),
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
        ),
      ),
    );
  }
}
