import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/app/app.dart';
import 'package:vitarca/app/app_dependencies.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final overrides = await createAppOverrides();
  runApp(ProviderScope(overrides: overrides, child: const VitArcaApp()));
}
