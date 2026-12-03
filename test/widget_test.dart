
import 'package:flutter/material.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:skulsphere/main.dart';

void main() {
  testWidgets('SkulSphere application launches',
          (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1440, 1000);
        tester.view.devicePixelRatio = 1;

        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const SchoolSphereApp());
        await tester.pumpAndSettle();

        expect(find.text('Welcome to SkulSphere'), findsOneWidget);
        expect(find.text('Platform Owner'), findsOneWidget);
        expect(find.text('Registered Schools'), findsOneWidget);
        expect(find.text('Platform Overview'), findsOneWidget);
      });
}
