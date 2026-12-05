import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'config.dart';

import 'services/fullscreen.dart';
import 'services/settings.dart';
import 'state/app_state.dart';
import 'state/call_controller.dart';
import 'theme.dart';
import 'ui/auth_screens.dart';
import 'ui/common.dart';
import 'ui/home.dart';
import 'ui/incoming_call.dart';
import 'ui/navigation.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Fullscreen.init();
  final settings = AppSettings();
  await settings.load();
  final app = AppState(settings);
  final call = CallController(app, settings);
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: app),
      ChangeNotifierProvider.value(value: call),
    ],
    child: const PapoApp(),
  ));
  app.init();
}

class PapoApp extends StatelessWidget {
  const PapoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Papo',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      navigatorKey: navigatorKey,
      builder: (context, child) => Stack(children: [child!, const IncomingCallOverlay()]),
      home: const Root(),
    );
  }
}

/// Decide a tela: servidor → conta → app.
class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    lifecycle = AppLifecycleListener(
      onResume: () {
        app.appInForeground = true;
        app.reconnectRealtimeIfNeeded();
        final id = app.activeChannelId;
        if (id != null) app.markRead(id);
      },
      onInactive: () => app.appInForeground = false,
      onHide: () => app.appInForeground = false,
      onShow: () => app.appInForeground = true,
    );
  }

  @override
  void dispose() {
    lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    Widget screen;
    if (app.booting) {
      screen = const _Splash();
    } else if (app.serverUrl == null) {
      screen = const ConnectScreen();
    } else if (app.loggedIn) {
      screen = const HomeShell();
    } else if (app.bootError != null && app.settings.token != null) {
      screen = const _Offline();
    } else {
      screen = const AuthScreen();
    }
    return AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: KeyedSubtree(key: ValueKey(screen.runtimeType), child: screen));
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: P.bg0,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Logo(size: 72),
            SizedBox(height: 24),
            SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          ]),
        ),
      );
}

class _Offline extends StatefulWidget {
  const _Offline();
  @override
  State<_Offline> createState() => _OfflineState();
}

class _OfflineState extends State<_Offline> {
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      backgroundColor: P.bg0,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_rounded, size: 64, color: P.textFaint),
            const SizedBox(height: 18),
            const Text('Não deu para falar com o servidor', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              defaultServerUrl.isNotEmpty
                  ? 'Verifique se a internet está funcionando e tente de novo.'
                  : '${app.bootError}\n\nVerifique sua internet e se o servidor (${app.serverUrl}) está ligado.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: P.textMuted),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      await app.retryBoot();
                      if (mounted) setState(() => busy = false);
                    },
              icon: const Icon(Icons.refresh_rounded),
              label: Text(busy ? 'Tentando...' : 'Tentar de novo'),
            ),
            if (defaultServerUrl.isEmpty) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: app.forgetServer, child: const Text('Usar outro servidor')),
            ],
          ]),
        ),
      ),
    );
  }
}
