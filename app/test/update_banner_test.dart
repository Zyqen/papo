import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:papo/services/updater.dart';
import 'package:papo/ui/update_prompt.dart';

void main() {
  testWidgets('faixa de versão nova aparece só quando tem atualização', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 640 * 3); // celular pequeno
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    availableUpdate.value = null;
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Column(children: [UpdateBanner()]))));
    expect(find.text('Atualizar'), findsNothing);

    availableUpdate.value = const AppUpdate('1.3.0', 'https://exemplo/Papo-Android.apk', 10);
    await tester.pump();
    expect(find.text('Versão nova do Papo (1.3.0) disponível!'), findsOneWidget);
    expect(find.text('Atualizar'), findsOneWidget);
    expect(tester.takeException(), isNull); // cabe na tela sem estourar

    availableUpdate.value = null;
    await tester.pump();
    expect(find.text('Atualizar'), findsNothing);
  });
}
