import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:material_ui/material_ui.dart';

/// Root scope with Riverpod 3's automatic provider retry disabled: failures
/// come from local storage and parsing, so retrying only hides the error
/// behind a spinner instead of showing it with its Retry action.
class VitArcaProviderScope extends StatelessWidget {
  const VitArcaProviderScope({
    super.key,
    this.overrides = const [],
    required this.child,
  });

  final List<Override> overrides;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(overrides: overrides, retry: _noRetry, child: child);
  }

  static Duration? _noRetry(int retryCount, Object error) => null;
}
