import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/app/vitarca_provider_scope.dart';
import 'package:vitarca/app/theme.dart';
import 'package:vitarca/core/normalization/unit_preferences.dart';
import 'package:vitarca/core/widgets/brand_graphics.dart';
import 'package:vitarca/features/profiles/presentation/onboarding_profile_screen.dart';
import 'package:vitarca/features/settings/presentation/settings_screen.dart';

void main() {
  testWidgets(
    'VitArca brand marks and all SVG illustrations render in light and dark themes',
    (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    const VitArcaLogo(size: 56),
                    const VitArcaMark(size: 32),
                    const VitArcaWordmark(),
                    for (final kind in VitArcaIllustrationKind.values)
                      VitArcaIllustration(
                        kind: kind,
                        height: 96,
                        semanticsLabel: kind.name,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byType(SvgPicture),
          findsNWidgets(3 + VitArcaIllustrationKind.values.length),
        );
        expect(find.text('VitArca', findRichText: true), findsOneWidget);
      }
    },
  );

  testWidgets('VitArca ColorMapper adapts SVG colors between light and dark', (
    tester,
  ) async {
    Future<Color> resolveMappedStroke(ThemeData theme) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(body: VitArcaMark(size: 32)),
        ),
      );
      await tester.pumpAndSettle();

      final svgPicture = tester.widget<SvgPicture>(find.byType(SvgPicture));
      final loader = svgPicture.bytesLoader as SvgAssetLoader;
      return loader.colorMapper!.substitute(
        null,
        'path',
        'stroke',
        const Color(0xFF1B4D89),
      );
    }

    final lightStroke = await resolveMappedStroke(AppTheme.light());
    final darkStroke = await resolveMappedStroke(AppTheme.dark());

    expect(lightStroke, const Color(0xFF1B4D89));
    expect(darkStroke, const Color(0xFF8EAED6));
    expect(darkStroke, isNot(lightStroke));
  });

  testWidgets(
    'OnboardingProfileScreen renders VitArca hero SVG and welcome copy',
    (tester) async {
      await tester.pumpWidget(
        VitArcaProviderScope(
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const OnboardingProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('WELCOME TO VITARCA'), findsOneWidget);
      expect(find.byType(VitArcaIllustration), findsOneWidget);
      expect(
        find.bySemanticsLabel('VitArca private health vault'),
        findsOneWidget,
      );
      expect(find.textContaining('Priya'), findsNothing);
    },
  );

  testWidgets('SettingsScreen renders VitArca wordmark footer', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: SettingsScreen(
          profileCount: 1,
          retentionModeAsync: const AsyncValue.data(null),
          unitPreferences: const UnitPreferences(
            defaultSystem: UnitSystem.conventional,
          ),
          onUnitSystemChanged: (_) {},
          onClearUnitOverrides: () {},
          onManageProfiles: () {},
          onOpenCloudBackup: () {},
          onOpenLearnedTemplates: () {},
          onToggleKeepPdfs: (_) {},
          onOpenExport: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Private, local-first health vault'),
      200,
    );

    expect(find.byType(VitArcaWordmark), findsOneWidget);
    expect(find.text('Private, local-first health vault'), findsOneWidget);
  });
}
