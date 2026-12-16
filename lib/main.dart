import 'package:flutter/widgets.dart';
import 'package:vitarca/app/app.dart';
import 'package:vitarca/app/app_dependencies.dart';
import 'package:vitarca/app/vitarca_provider_scope.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final overrides = await createAppOverrides();
  runApp(VitArcaProviderScope(overrides: overrides, child: const VitArcaApp()));
}
