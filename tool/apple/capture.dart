// Isolated Simulator entry point. No access to church records or push services.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:grace_connect/screens/settings/bible_settings_screen.dart';
import 'package:grace_connect/screens/settings/widget_studio.dart';
import 'package:grace_connect/theme/app_theme.dart';

void main() {
  if (!kDebugMode ||
      !Platform.isIOS ||
      !(Platform.environment.containsKey('SIMULATOR_UDID') ||
          Platform.environment.containsKey('SIMULATOR_DEVICE_NAME'))) {
    throw StateError('This target is restricted to the iOS simulator.');
  }
  WidgetsFlutterBinding.ensureInitialized();
  final scene =
      Platform.environment['GC_SCENE'] == 'reading' ? 'reading' : 'studio';
  final folder = Directory('${Platform.environment['HOME']}/Documents')
    ..createSync(recursive: true);
  debugPrint('GraceScene starting $scene');
  final marker = File('${folder.path}/grace-review-ready');
  final failure = File('${folder.path}/grace-review-error');
  FlutterError.onError = (details) {
    debugPrint('GraceScene exception ${details.exception.runtimeType}');
    failure.writeAsStringSync(details.exception.runtimeType.toString());
    FlutterError.presentError(details);
  };
  WidgetsBinding.instance.addPostFrameCallback((_) {
    debugPrint('GraceScene ready $scene');
    marker.writeAsStringSync(scene);
  });
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    home: Platform.environment['GC_SCENE'] == 'reading'
        ? const BibleSettingsScreen()
        : const WidgetStudioScreen(),
  ));
}
