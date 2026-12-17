import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:strategy_workbench/core/config/admob_release_guard.dart';
import 'package:strategy_workbench/core/constants/api_keys.dart';
import 'package:strategy_workbench/core/network/hive_service.dart';
import 'package:strategy_workbench/core/router/app_router.dart';
import 'package:strategy_workbench/core/services/crash_reporting.dart';
import 'package:strategy_workbench/features/onboarding/onboarding_controller.dart';
import 'package:strategy_workbench/main.dart' show MyApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await CrashReporting.install();
  try { await dotenv.load(fileName: '.env'); } catch (_) {}
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    ensureReleaseAdmobIds(
      isReleaseBuild: kReleaseMode,
      appId: ApiKeys.admobAndroidAppId,
      bannerId: ApiKeys.admobAndroidBannerId,
      interstitialId: ApiKeys.admobAndroidInterstitialId,
      forceTestIds: const bool.fromEnvironment('FORCE_ADMOB_TEST_IDS'),
    );
  }
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(onboardingCompleteKey, true);
  await onboardingController.load();
  final hiveService = HiveService();
  try { await hiveService.init(); } catch (_) {}
  runApp(const ProviderScope(child: MyApp()));
  WidgetsBinding.instance.addPostFrameCallback((_) { unawaited(_run()); });
}

Future<void> _run() async {
  await Future<void>.delayed(const Duration(seconds: 10));
  appRouter.go('/market/005930');
  print('STORE_SHOT_NAV:02_stock_detail');
  await Future<void>.delayed(const Duration(seconds: 14));
  print('STORE_SHOT_READY:02_stock_detail');
  await Future<void>.delayed(const Duration(seconds: 6));
  print('STORE_SHOT_DONE');
}
