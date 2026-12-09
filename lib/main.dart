// Dev channel entrypoint. Twin file: lib/main_prod.dart, the prod channel one.
// The Makefile picks between the two through CHANNEL, so keep them in sync.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' as diagnostic_ui;
import 'package:flutter/services.dart';
import 'package:flutter_driver/driver_extension.dart';
import 'package:hiddify/bootstrap.dart';
import 'package:hiddify/core/model/environment.dart';
import 'package:hiddify/core/widget/native_splash.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  // Debug and profile builds that ask for it: lets an external client tap, type
  // and scroll the app. Profile too, because the iPhone build running on a Mac
  // only starts as a profile build. Behind a flag because the extension installs
  // a TestTextInput that takes over the text input channel — with it on, no field
  // in the app accepts a real keyboard. Run with --dart-define=driver=true to
  // drive it. Never in release.
  // Must come first: it installs the binding that ensureInitialized() reuses.
  if (!kReleaseMode && const bool.fromEnvironment('driver')) {
    enableFlutterDriverExtension();
  }

  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  // final widgetsBinding = SentryWidgetsFlutterBinding.ensureInitialized();
  // debugPaintSizeEnabled = true;

  // The bars stay transparent (MainActivity turns on edge-to-edge); setting their colors
  // calls window APIs Android 15 deprecates and ignores.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // A diagnostic screen replaces a stalled native splash. A slow but successful
  // bootstrap may still replace it with the normal application afterwards.
  final watchdog = Timer(const Duration(seconds: 25), () {
    _showStartupDiagnostic('Timeout', chainVpnStartupStage);
  });
  try {
    await lazyBootstrap(widgetsBinding, Environment.dev);
  } catch (error) {
    _showStartupDiagnostic(error.runtimeType.toString(), chainVpnStartupStage);
  } finally {
    watchdog.cancel();
  }
}

void _showStartupDiagnostic(String reason, String stage) {
  NativeSplash.remove();
  diagnostic_ui.runApp(
    diagnostic_ui.MaterialApp(
      debugShowCheckedModeBanner: false,
      home: diagnostic_ui.Scaffold(
        appBar: diagnostic_ui.AppBar(title: const diagnostic_ui.Text('ChainVPN diagnostics')),
        body: diagnostic_ui.SafeArea(
          child: diagnostic_ui.Padding(
            padding: const diagnostic_ui.EdgeInsets.all(24),
            child: diagnostic_ui.Column(
              crossAxisAlignment: diagnostic_ui.CrossAxisAlignment.start,
              children: [
                const diagnostic_ui.Text('Startup has not completed / Запуск не завершён'),
                const diagnostic_ui.SizedBox(height: 16),
                diagnostic_ui.SelectableText('Stage: $stage\nReason: $reason'),
                const diagnostic_ui.SizedBox(height: 16),
                const diagnostic_ui.Text('Send a screenshot of this screen. VPN is not connected.'),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
