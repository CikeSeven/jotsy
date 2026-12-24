import 'package:flutter/material.dart';
import 'package:node_diary/app/app_memory_coordinator.dart';
import 'package:node_diary/app/app_root_shell.dart';
import 'package:node_diary/app/launch_brand_mark.dart';
import 'package:node_diary/app/launch_splash_theme.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/core/services/text_input_diagnostics.dart';
import 'package:node_diary/core/services/third_party_licenses.dart';

Future<void> main(List<String> args) async {
  DiagnosticWidgetsFlutterBinding.ensureInitialized();
  AppMemoryCoordinator.initialize();
  registerThirdPartyLicenses();
  if (AppPlatform.isIOS) await IosLiquidGlassPlatform.initialize();
  runApp(
    AppRootShell(
      launchBrandMark: args.contains(launchBrandMarkEntrypointArg),
      launchSeedColor: LaunchSplashTheme.seedFromEntrypointArgs(args),
    ),
  );
}
