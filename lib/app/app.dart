import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vitarca/app/router.dart';
import 'package:vitarca/app/theme.dart';
import 'package:vitarca/features/backup/presentation/auto_backup_controller.dart';
import 'package:vitarca/features/parsing/data/parsing_providers.dart';
import 'package:vitarca/features/parsing/domain/local_llm_extractor.dart';
import 'package:vitarca/features/security/presentation/app_lock_controller.dart';
import 'package:vitarca/features/security/presentation/app_lock_screen.dart';

class VitArcaApp extends ConsumerStatefulWidget {
  const VitArcaApp({super.key});

  @override
  ConsumerState<VitArcaApp> createState() => _VitArcaAppState();
}

class _VitArcaAppState extends ConsumerState<VitArcaApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(localLlmRuntimeProvider);
    ref.read(modelDownloadReconcilerProvider);
    ref.read(autoBackupServiceProvider)?.start();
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
        unawaited(
          ref.read(localLlmRuntimeProvider).unload(LlmUnloadReason.background),
        );
      case AppLifecycleState.resumed:
        notifier.onAppResumed();
        ref.read(localLlmRuntimeProvider).enterForeground();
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
      title: 'VitArca',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      scrollBehavior: const _VitArcaScrollBehavior(),
      routerConfig: router,
      builder: (context, child) {
        final lockService = ref.watch(appLockServicePortProvider);
        final lockAsync = ref.watch(appLockControllerProvider);
        if (lockService != null && lockAsync.isLoading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final locked = lockAsync.value?.isLocked == true;
        return Stack(
          children: [
            TickerMode(
              enabled: !locked,
              child: Offstage(
                offstage: locked,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
            if (locked)
              Navigator(
                pages: const [MaterialPage<void>(child: AppLockScreen())],
                onDidRemovePage: (_) {},
              ),
          ],
        );
      },
    );
  }
}

class _VitArcaScrollBehavior extends MaterialScrollBehavior {
  const _VitArcaScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}
