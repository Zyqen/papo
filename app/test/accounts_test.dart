import 'package:flutter_test/flutter_test.dart';
import 'package:papo/models.dart';
import 'package:papo/services/api.dart';
import 'package:papo/services/settings.dart';
import 'package:papo/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

SavedAccount acc(String id, {String? token}) =>
    SavedAccount(id: id, username: 'user_$id', displayName: 'Pessoa $id', accent: 3, token: token);

Future<AppSettings> freshSettings([Map<String, Object> initial = const {}]) async {
  SharedPreferences.setMockInitialValues(initial);
  final s = AppSettings();
  await s.load();
  return s;
}

void main() {
  test('conta salva vai e volta do armazenamento igual', () {
    const a = SavedAccount(id: 'u1', username: 'ana', displayName: 'Ana', avatarUrl: '/uploads/a.png', accent: 5, token: 'tok');
    final b = SavedAccount.fromJson(a.toJson());
    expect(b.id, 'u1');
    expect(b.username, 'ana');
    expect(b.displayName, 'Ana');
    expect(b.avatarUrl, '/uploads/a.png');
    expect(b.accent, 5);
    expect(b.token, 'tok');
    expect(b.withToken(null).token, isNull);
    expect(b.user.displayName, 'Ana');
  });

  test('lista de contas no aparelho (e não quebra com dado estragado)', () async {
    final s = await freshSettings();
    expect(s.accounts, isEmpty);
    s.accounts = [acc('1', token: 'a'), acc('2')];
    expect(s.accounts.map((a) => a.id), ['1', '2']);
    expect(s.accounts.last.token, isNull);
    s.accounts = const [];
    expect(s.accounts, isEmpty);

    final broken = await freshSettings({'accounts': '{isso não é uma lista'});
    expect(broken.accounts, isEmpty);
  });

  test('adicionar conta guarda a atual e abre a tela de entrar', () async {
    final s = await freshSettings({'serverUrl': 'http://127.0.0.1:1'});
    final app = AppState(s);
    app.me = const SelfUser(id: 'ana', username: 'ana', displayName: 'Ana');
    app.api = Api('http://127.0.0.1:1', token: 'tok-ana');

    expect(app.startAddingAccount(), isTrue);
    expect(app.addingAccount, isTrue);
    expect(app.me, isNull);
    expect(app.savedAccounts.single.id, 'ana');
    expect(app.savedAccounts.single.token, 'tok-ana');
    expect(app.otherAccounts.single.id, 'ana'); // ninguém aberto agora
  });

  test('não passa de ${AppState.maxAccounts} contas', () async {
    final s = await freshSettings({'serverUrl': 'http://127.0.0.1:1'});
    s.accounts = [for (var i = 0; i < AppState.maxAccounts; i++) acc('$i', token: 't$i')];
    final app = AppState(s);
    app.me = const SelfUser(id: '0', username: 'user_0', displayName: 'Pessoa 0');
    app.api = Api('http://127.0.0.1:1', token: 't0');
    expect(app.startAddingAccount(), isFalse);
    expect(app.me, isNotNull); // continua na conta
    expect(app.otherAccounts.length, AppState.maxAccounts - 1);
  });

  test('tirar uma conta que não está aberta', () async {
    final s = await freshSettings({'serverUrl': 'http://127.0.0.1:1'});
    s.accounts = [acc('1', token: 't1'), acc('2')];
    final app = AppState(s);
    app.me = const SelfUser(id: '1', username: 'user_1', displayName: 'Pessoa 1');
    app.removeAccount(acc('2'));
    expect(app.savedAccounts.map((a) => a.id), ['1']);
    expect(app.me, isNotNull);
  });
}
