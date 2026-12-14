import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/app/app.dart';

void main() {
  testWidgets(
    'OpenHealthApp renders initial shell route inside ProviderScope',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: OpenHealthApp()));
      await tester.pumpAndSettle();

      expect(find.byType(MaterialApp), findsOneWidget);
      expect(find.text('OpenHealth'), findsWidgets);
      expect(
        find.text('Local-first encrypted medical records'),
        findsOneWidget,
      );
    },
  );
}
