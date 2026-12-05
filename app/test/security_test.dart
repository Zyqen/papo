import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:papo/models.dart';
import 'package:papo/ui/security_settings.dart';
import 'package:papo/ui/security_widgets.dart';

void main() {
  test('força da senha', () {
    expect(passwordStrength('abc123'), 0); // curta demais
    expect(newPasswordProblem('abc123'), isNotNull);
    expect(newPasswordProblem('abc12345'), isNull);
    expect(passwordStrength('abcdefgh'), 1);
    expect(passwordStrength('girassol42'), 2);
    expect(passwordStrength('Girassol#2026'), 3);
  });

  test('visto por último', () {
    final now = DateTime(2026, 12, 5, 12);
    expect(lastSeenText(now.subtract(const Duration(seconds: 30)), now: now), 'agora mesmo');
    expect(lastSeenText(now.subtract(const Duration(minutes: 5)), now: now), 'há 5 min');
    expect(lastSeenText(now.subtract(const Duration(hours: 3)), now: now), 'há 3 h');
    expect(lastSeenText(now.subtract(const Duration(hours: 30)), now: now), 'ontem');
    expect(lastSeenText(now.subtract(const Duration(days: 4)), now: now), 'há 4 dias');
    expect(lastSeenText(DateTime(2026, 3, 12), now: now), '12/03/2026');
  });

  test('ícone e nome do aparelho', () {
    expect(deviceIcon('Android · Samsung SM-A515F'), Icons.smartphone_rounded);
    expect(deviceIcon('Windows · PC-DA-SALA'), Icons.desktop_windows_rounded);
    expect(deviceTitle(''), contains('versão antiga'));
  });

  test('resposta do login com 2ª etapa', () {
    final c = TwoFactorChallenge.fromResponse({
      'twoFactor': {'method': 'email', 'ticket': 't', 'email': 'da***@x.com', 'emailError': null},
    });
    expect(c!.method, 'email');
    expect(c.email, 'da***@x.com');
    expect(TwoFactorChallenge.fromResponse({'token': 'x', 'user': {}}), isNull);
  });

  testWidgets('códigos de recuperação cabem num celular pequeno', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => showBackupCodes(context, List.generate(10, (i) => 'abcd-23${i}5')),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Guarde seus códigos de recuperação'), findsOneWidget);
    expect(find.text('abcd-2305'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Já guardei'));
    await tester.pumpAndSettle();
    expect(find.text('Guarde seus códigos de recuperação'), findsNothing);
  });
}
