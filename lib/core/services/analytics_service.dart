import 'dart:async';
import 'dart:developer' as developer;

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 최소 분석 이벤트. 개인정보·종목명·메모 등 민감 파라미터는 보내지 않는다.
///
/// Firebase 초기화에 실패하면(google-services.json 없음 등) 모든 이벤트는
/// 조용히 무시된다. 디버그 빌드에서는 수집을 끈다.
/// 빌드 시 `--dart-define=ENABLE_ANALYTICS=false`로 끌 수 있다.
const bool analyticsEnabled =
    bool.fromEnvironment('ENABLE_ANALYTICS', defaultValue: true);

const _firstLaunchDayKey = 'analytics_first_launch_day_v1';
const _firstSliderLoggedKey = 'analytics_first_slider_logged_v1';

class AnalyticsService {
  static bool _ready = false;

  /// CrashReporting.install()에서 Firebase 초기화 후 호출한다.
  static Future<void> init() async {
    if (!analyticsEnabled) {
      developer.log('Analytics disabled by dart-define',
          name: 'AnalyticsService');
      return;
    }
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      await FirebaseAnalytics.instance
          .setAnalyticsCollectionEnabled(!kDebugMode);
      _ready = true;
      developer.log('Analytics initialized', name: 'AnalyticsService');
    } catch (error, stackTrace) {
      developer.log(
        'Analytics init failed. Add android/app/google-services.json '
        'from the Firebase console to enable it. $error',
        name: 'AnalyticsService',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static void _log(String name, [Map<String, Object>? parameters]) {
    if (!_ready) {
      return;
    }
    unawaited(
      FirebaseAnalytics.instance
          .logEvent(name: name, parameters: parameters)
          .catchError((Object error) {
        developer.log('Analytics event failed: $name $error',
            name: 'AnalyticsService');
      }),
    );
  }

  /// 앱 세션 시작. 첫 실행일로부터 지난 일수 구간만 보낸다(D1/D7 재방문 확인용).
  static Future<void> logSessionStart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final today = DateTime.now();
      String two(int value) => value.toString().padLeft(2, '0');
      final todayKey = '${today.year}-${two(today.month)}-${two(today.day)}';
      final first = prefs.getString(_firstLaunchDayKey);
      var daysSinceFirst = 0;
      if (first == null) {
        await prefs.setString(_firstLaunchDayKey, todayKey);
      } else {
        // 구버전의 0을 채우지 않은 형식(2026-1-5)도 읽을 수 있게 직접 파싱한다.
        final parts = first.split('-');
        final parsed = parts.length == 3
            ? DateTime.tryParse(
                '${parts[0]}-${parts[1].padLeft(2, '0')}-${parts[2].padLeft(2, '0')}')
            : DateTime.tryParse(first);
        if (parsed != null) {
          daysSinceFirst = DateTime(today.year, today.month, today.day)
              .difference(DateTime(parsed.year, parsed.month, parsed.day))
              .inDays;
        }
      }
      _log('app_session_start', {
        'days_since_first_launch': daysSinceFirst,
        'is_returning': daysSinceFirst > 0 ? 1 : 0,
      });
    } catch (_) {
      _log('app_session_start');
    }
  }

  static void logOnboardingComplete() {
    _log('onboarding_complete');
  }

  /// 가중치 슬라이더 첫 조작만 1회 기록한다.
  static Future<void> logFirstSliderInteraction({required String source}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_firstSliderLoggedKey) ?? false) {
        return;
      }
      await prefs.setBool(_firstSliderLoggedKey, true);
    } catch (_) {
      // 저장 실패 시에도 이벤트는 한 번 보낸다.
    }
    _log('first_slider_interaction', {'source': source});
  }

  static void logDailyQuestionComplete({
    required bool correct,
    required int streak,
  }) {
    _log('daily_question_complete', {
      'correct': correct ? 1 : 0,
      'streak': streak,
    });
  }

  static void logWatchlistAdded() {
    _log('watchlist_added');
  }

  static void logReminderEnabled({required String source}) {
    _log('reminder_enabled', {'source': source});
  }

  static void logReviewRequested({required int streak}) {
    _log('review_requested', {'streak': streak});
  }
}
