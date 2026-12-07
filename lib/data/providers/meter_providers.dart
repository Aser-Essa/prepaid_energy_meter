import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/meter_repository.dart';

/// Selected app theme mode watched by [MaterialApp.router].
final appThemeModeProvider = Provider<ThemeMode>((ref) {
  return ref.watch(
    meterControllerProvider.select((s) => s.preferences.themeMode),
  );
});
