import 'package:flutter/widgets.dart';
import 'package:phr/app/app.dart';
import 'package:phr/app/app_dependencies.dart';
import 'package:phr/app/phr_provider_scope.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final overrides = await createAppOverrides();
  runApp(PhrProviderScope(overrides: overrides, child: const PhrApp()));
}
