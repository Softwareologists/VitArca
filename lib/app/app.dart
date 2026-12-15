import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_health/app/router.dart';
import 'package:open_health/app/theme.dart';
import 'package:open_health/features/security/presentation/app_lock_controller.dart';
import 'package:open_health/features/security/presentation/app_lock_screen.dart';

class OpenHealthApp extends ConsumerStatefulWidget {
  const OpenHealthApp({super.key});

  @override
  ConsumerState<OpenHealthApp> createState() => _OpenHealthAppState();
}

class _OpenHealthAppState extends ConsumerState<OpenHealthApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final notifier = ref.read(appLockControllerProvider.notifier);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        notifier.onAppBackgrounded();
      case AppLifecycleState.resumed:
        notifier.onAppResumed();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        // Ignore inactive so OS biometric prompts do not trigger background locking.
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'OpenHealth',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      scrollBehavior: const _OpenHealthScrollBehavior(),
      routerConfig: router,
      builder: (context, child) {
        final lockService = ref.watch(appLockServicePortProvider);
        final lockAsync = ref.watch(appLockControllerProvider);
        if (lockService != null && lockAsync.isLoading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (lockAsync.valueOrNull?.isLocked == true) {
          return Navigator(
            pages: const [MaterialPage<void>(child: AppLockScreen())],
            onDidRemovePage: (_) {},
          );
        }
        return child ?? const SizedBox.shrink();
      },
    );
  }
}

class _OpenHealthScrollBehavior extends MaterialScrollBehavior {
  const _OpenHealthScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}
