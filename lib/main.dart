import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/meter_constants.dart';
import 'core/routing/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/providers/meter_providers.dart';
import 'data/repositories/meter_repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: SmartEnergyApp()));
}

class SmartEnergyApp extends ConsumerStatefulWidget {
  const SmartEnergyApp({super.key});

  @override
  ConsumerState<SmartEnergyApp> createState() => _SmartEnergyAppState();
}

class _SmartEnergyAppState extends ConsumerState<SmartEnergyApp> {
  late final AppLifecycleListener _lifecycleListener;
  late final _router = createAppRouter();

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onStateChange: (lifecycleState) {
        ref
            .read(meterControllerProvider.notifier)
            .handleAppLifecycle(lifecycleState);
      },
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(appThemeModeProvider);

    return MaterialApp.router(
      title: MeterConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: _router,
    );
  }
}
