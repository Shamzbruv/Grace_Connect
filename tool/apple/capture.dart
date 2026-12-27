// Isolated Simulator entry point. No access to church records or push services.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:grace_connect/screens/settings/bible_settings_screen.dart';
import 'package:grace_connect/screens/settings/widget_studio.dart';
import 'package:grace_connect/theme/app_theme.dart';

Future<void> main() async {
  if (!kDebugMode || !Platform.isIOS) {
    throw StateError('This target is restricted to the iOS simulator.');
  }
  WidgetsFlutterBinding.ensureInitialized();
  const bridge = MethodChannel('love.graceconnect/simulator');
  String? scene;
  try {
    scene = await bridge.invokeMethod<String>('scene');
  } on MissingPluginException {
    // A native XCTest session does not request a screenshot.
    return;
  }
  if (scene != 'studio' && scene != 'reading') {
    throw StateError('A simulator review scene is required.');
  }
  FlutterError.onError = (details) {
    unawaited(bridge.invokeMethod<void>('error'));
    FlutterError.presentError(details);
  };
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(bridge.invokeMethod<void>('ready'));
  });
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    home: scene == 'reading'
        ? const BibleSettingsScreen()
        : const WidgetStudioScreen(),
  ));
}
