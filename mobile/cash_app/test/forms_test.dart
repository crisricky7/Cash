import 'package:cash_app/common_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a touch outside a form closes the keyboard and keeps the text', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showAdaptiveSheetOrDialog(
                        context: context,
                        child: const Column(children: [TextField(), FormButtons(save: SizedBox())])),
                    child: const Text('open'))))));
    Future<void> writeAndTouchOutside() async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Luz');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(195, 20));
      await tester.pumpAndSettle();
      expect(find.text('Luz'), findsOneWidget);
      expect(tester.testTextInput.hasAnyClients, isFalse);
    }

    await writeAndTouchOutside();
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);

    // The buttons of the form work with the keyboard open.
    await writeAndTouchOutside();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });
}
