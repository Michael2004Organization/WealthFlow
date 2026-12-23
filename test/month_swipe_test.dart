import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wealthflow/core/widgets/common_widgets.dart';

void main() {
  testWidgets('Wischen wechselt den Monat, ohne späteren Monat nur zurück', (
    tester,
  ) async {
    var previous = 0;
    var next = 0;
    Future<void> pump({required bool hasNext}) => tester.pumpWidget(
      MaterialApp(
        home: MonthSwipe(
          onPrevious: () => previous++,
          onNext: hasNext ? () => next++ : null,
          child: const SizedBox.expand(child: Text('Monat')),
        ),
      ),
    );

    await pump(hasNext: true);
    await tester.fling(find.text('Monat'), const Offset(300, 0), 1000);
    await tester.fling(find.text('Monat'), const Offset(-300, 0), 1000);
    expect((previous, next), (1, 1));

    await pump(hasNext: false);
    await tester.fling(find.text('Monat'), const Offset(-300, 0), 1000);
    expect((previous, next), (1, 1));
  });
}
