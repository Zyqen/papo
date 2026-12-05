import 'package:flutter_test/flutter_test.dart';
import 'package:papo/services/api.dart';

void main() {
  test('normaliza endereço do servidor', () {
    expect(normalizeServerUrl('192.168.0.10:8080'), 'http://192.168.0.10:8080');
    expect(normalizeServerUrl('localhost:8080/'), 'http://localhost:8080');
    expect(normalizeServerUrl('papo.exemplo.com'), 'https://papo.exemplo.com');
    expect(normalizeServerUrl('http://papo.exemplo.com'), 'http://papo.exemplo.com');
  });
}
