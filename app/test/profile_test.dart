import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:papo/models.dart';
import 'package:papo/theme.dart';
import 'package:papo/ui/image_crop.dart';
import 'package:papo/ui/profile_card.dart';
import 'package:papo/ui/username_input.dart';

void main() {
  test('nome de usuário a partir do que a pessoa digita', () {
    expect(toUsername('João Silva'), 'joao.silva');
    expect(toUsername('ANA_123'), 'ana_123');
    expect(toUsername('Maria-Clara!!'), 'maria.clara');
    expect(toUsername('çãé'), 'cae');
    expect(toUsername('a' * 40).length, 32);
    expect(isValidUsername('joao.silva'), isTrue);
    expect(isValidUsername('jo'), isFalse);
    expect(isValidUsername('João'), isFalse);
  });

  test('o campo corrige enquanto digita e o cursor não pula', () {
    final f = UsernameFormatter();
    final r = f.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(text: 'Ze Ca', selection: TextSelection.collapsed(offset: 2)),
    );
    expect(r.text, 'ze.ca');
    expect(r.selection.baseOffset, 2);
  });

  test('iniciais ignoram emoji', () {
    User u(String n) => User(id: 'x', username: 'x', displayName: n);
    expect(u('Dani Prado 🌻').initials, 'DP');
    expect(u('Cami ✨').initials, 'C');
    expect(u('ana souza').initials, 'AS');
    expect(u('🌻').initials, '🌻');
    expect(u('Élio 2').initials, 'É2');
  });

  test('qualquer cor no perfil', () {
    expect(P.accent(0), P.accents[0]);
    expect(P.accent(15), P.accents[15]);
    final c = P.customAccent(const Color(0xFF12AB34));
    expect(c, 0x1000000 + 0x12AB34);
    expect(P.accent(c).toARGB32(), 0xFF12AB34);
    expect(P.banner(2, null).colors.length, 2);
    expect(P.banner(2, 5).colors.last, P.accents[5]);
  });

  test('perfil novo: capa, segunda cor e data', () {
    final u = User.fromJson({
      'id': 'u1',
      'username': 'ana',
      'displayName': 'Ana ✨',
      'accent': 0x1000000 + 0xff00aa,
      'accent2': 3,
      'bannerUrl': '/uploads/capa.jpg',
      'createdAt': DateTime(2026, 12, 5).millisecondsSinceEpoch,
    });
    expect(u.accent2, 3);
    expect(u.bannerUrl, '/uploads/capa.jpg');
    expect(longDate(u.createdAt!), '5 de dez. de 2026');
    // autor de mensagem (sem capa nem data) não apaga o que já se sabia
    final fromMessage = User.fromJson({'id': 'u1', 'username': 'ana', 'displayName': 'Ana nova', 'accent': 1});
    final merged = fromMessage.mergedWith(u);
    expect(merged.displayName, 'Ana nova');
    expect(merged.bannerUrl, '/uploads/capa.jpg');
    expect(merged.createdAt, u.createdAt);
    // atualização completa vale mais: capa tirada fica tirada
    final full = User.fromJson({'id': 'u1', 'username': 'ana', 'displayName': 'Ana', 'createdAt': 1});
    expect(full.mergedWith(u).bannerUrl, isNull);
  });

  test('enquadrar: cobre sempre a janela, zoom e girar', () {
    final f = CropFrame(view: const Size(300, 100), image: const Size(1200, 800))..reset();
    expect(f.scale, closeTo(0.25, 1e-9)); // largura manda: 300 / 1200
    expect(f.offset.dx, 0);
    // arrastar demais não deixa buraco
    f.offset = const Offset(500, 500);
    f.clamp();
    expect(f.offset, Offset.zero);
    f.offset = const Offset(-5000, -5000);
    f.clamp();
    expect(f.offset.dx, 300 - 1200 * f.scale);
    expect(f.offset.dy, 100 - 800 * f.scale);
    // zoom mantém o ponto sob o dedo
    f.reset();
    const focus = Offset(150, 50);
    final before = (focus - f.offset) / f.scale;
    f.zoomTo(f.scale * 2, focus);
    final after = (focus - f.offset) / f.scale;
    expect((after - before).distance, lessThan(1e-6));
    // girar troca largura e altura e continua cobrindo
    f.rotate();
    expect(f.turned, const Size(800, 1200));
    expect(f.scale, greaterThanOrEqualTo(f.minScale));
    expect(f.offset.dx, lessThanOrEqualTo(0));
    expect(f.offset.dx + f.turned.width * f.scale, greaterThanOrEqualTo(300 - 1e-6));
  });

  testWidgets('cartão de perfil cabe num celular pequeno', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final u = User(
      id: 'u1',
      username: 'um.nome.de.usuario.bem.comprido',
      displayName: 'Nome de exibição bem comprido ✨',
      about: 'Sobre mim ' * 15,
      accent: 0x1000000 + 0x22aaff,
      createdAt: DateTime(2026, 1, 2),
    );
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(10),
          child: ProfileCard(user: u, presence: 'online', actions: [FilledButton(onPressed: () {}, child: const Text('Mensagem'))]),
        ),
      ),
    ));
    expect(find.text('NO PAPO DESDE'), findsOneWidget);
    expect(find.text('2 de jan. de 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
