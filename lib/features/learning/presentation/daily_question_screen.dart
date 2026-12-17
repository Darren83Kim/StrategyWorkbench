import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:strategy_workbench/core/services/analytics_service.dart';
import 'package:strategy_workbench/core/providers/language_provider.dart';
import 'package:strategy_workbench/core/providers/learning_streak_providers.dart';
import 'package:strategy_workbench/core/providers/study_reminder_providers.dart';
import 'package:strategy_workbench/features/learning/domain/daily_question.dart';
import 'package:strategy_workbench/features/learning/domain/study_reminder.dart';
import 'package:strategy_workbench/shared/widgets/glass_container.dart';

class DailyQuestionScreen extends ConsumerStatefulWidget {
  const DailyQuestionScreen({super.key});

  @override
  ConsumerState<DailyQuestionScreen> createState() =>
      _DailyQuestionScreenState();
}

const _reminderSuggestDayKey = 'daily_reminder_suggest_day_v1';
const _reviewRequestedStreakKey = 'daily_review_requested_streak_v1';

class _DailyQuestionScreenState extends ConsumerState<DailyQuestionScreen> {
  int? _selected;
  bool _justAnswered = false;
  bool _showReminderSuggest = false;
  bool _reminderBusy = false;

  Future<void> _handleAnswer({
    required int index,
    required DailyQuestion question,
    required bool reminderOn,
  }) async {
    setState(() => _selected = index);
    await ref
        .read(learningStreakProvider.notifier)
        .completeToday(questionId: question.id);
    final streak = ref.read(learningStreakProvider).value?.streak ?? 0;
    final correct = index == question.answerIndex;
    AnalyticsService.logDailyQuestionComplete(
      correct: correct,
      streak: streak,
    );

    var showSuggest = false;
    if (!reminderOn) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final last = prefs.getString(_reminderSuggestDayKey);
        final lastDay = last == null ? null : DateTime.tryParse(last);
        final now = DateTime.now();
        // 리마인더 제안은 7일에 한 번까지만 띄운다.
        if (lastDay == null || now.difference(lastDay).inDays >= 7) {
          showSuggest = true;
          await prefs.setString(_reminderSuggestDayKey, now.toIso8601String());
        }
      } catch (_) {
        showSuggest = true;
      }
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _justAnswered = true;
      _showReminderSuggest = showSuggest;
    });

    // 스트릭 3일/7일 달성에만, 마일스톤당 한 번만 리뷰를 요청한다.
    if (streak == 3 || streak == 7) {
      unawaited(_maybeRequestReview(streak));
    }
  }

  Future<void> _maybeRequestReview(int streak) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final requested = prefs.getInt(_reviewRequestedStreakKey) ?? 0;
      if (requested >= streak) {
        return;
      }
      final review = InAppReview.instance;
      if (!await review.isAvailable()) {
        return;
      }
      await prefs.setInt(_reviewRequestedStreakKey, streak);
      AnalyticsService.logReviewRequested(streak: streak);
      await review.requestReview();
    } catch (_) {
      // 리뷰 요청 실패는 조용히 무시한다.
    }
  }

  Future<void> _enableReminder({required bool korean}) async {
    setState(() => _reminderBusy = true);
    final result =
        await ref.read(studyReminderProvider.notifier).setEnabled(true);
    if (!mounted) {
      return;
    }
    final enabled = result == StudyReminderToggleResult.enabled;
    if (enabled) {
      AnalyticsService.logReminderEnabled(source: 'daily_question');
    }
    setState(() {
      _reminderBusy = false;
      if (enabled) {
        _showReminderSuggest = false;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          enabled
              ? (korean
                  ? '학습 리마인더를 켰습니다. 시간은 설정에서 바꿀 수 있어요.'
                  : 'Study reminder is on. You can change the time in settings.')
              : (korean
                  ? '알림 권한이 필요해요. 설정에서 켜 주세요.'
                  : 'Notification permission is needed. Turn it on in settings.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final korean = (ref.watch(languageProvider).value ?? 'en') == 'ko';
    final progress = ref.watch(learningStreakProvider);
    final reminder = ref.watch(studyReminderProvider).value;
    final question = DailyQuestionBank.forDate(DateTime.now(), korean: korean);
    final reminderOn = reminder?.enabled ?? false;
    final reminderLabel = reminderOn
        ? StudyReminderCopy.openSettingsWhenOn(
            korean: korean,
            time: formatStudyReminderTime(reminder!.hour, reminder.minute),
          )
        : StudyReminderCopy.openSettingsWhenOff(korean: korean);

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        title: Text(korean ? '오늘의 한 문제' : 'Daily question'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: progress.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: Color(0xFF10B981)),
        ),
        error: (error, _) => Center(
          child: Text('$error', style: const TextStyle(color: Colors.white70)),
        ),
        data: (snapshot) {
          final done = snapshot.completedOn(DateTime.now());
          final revealed = done || _selected != null;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              GlassContainer(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        korean
                            ? '연속 학습 ${snapshot.streak}일'
                            : 'Learning streak: ${snapshot.streak} day${snapshot.streak == 1 ? '' : 's'}',
                        style: const TextStyle(
                          color: Color(0xFF6EE7B7),
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        korean
                            ? '하루 한 문제를 마치면 연속이 이어집니다. 날짜는 한국 시간(서울)이고, 기록은 이 기기에만 있습니다.'
                            : 'Finishing one question continues the streak. Days follow Korea (Seoul) time, and the record stays on this device.',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const Key('open-learning-settings'),
                          onPressed: () => context.push('/learning-settings'),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF93C5FD),
                            padding: EdgeInsets.zero,
                          ),
                          child: Text(
                            reminderLabel,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                question.prompt,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < question.choices.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ChoiceButton(
                    label: question.choices[i],
                    selected: _selected == i,
                    revealed: revealed,
                    correct: i == question.answerIndex,
                    onPressed: revealed
                        ? null
                        : () => _handleAnswer(
                              index: i,
                              question: question,
                              reminderOn: reminderOn,
                            ),
                  ),
                ),
              if (revealed) ...[
                const SizedBox(height: 8),
                GlassContainer(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          done && _selected == null
                              ? (korean
                                  ? '오늘 문제는 이미 마쳤습니다'
                                  : 'Today’s question is done')
                              : (_selected == question.answerIndex
                                  ? (korean ? '맞았습니다' : 'Correct')
                                  : (korean
                                      ? '다시 읽어 볼 부분'
                                      : 'Read this again')),
                          style: const TextStyle(
                            color: Color(0xFF93C5FD),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          korean ? '정답' : 'Answer',
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          question.answer,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            height: 1.4,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (question.formula.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            question.formula,
                            style: const TextStyle(
                              color: Color(0xFF6EE7B7),
                              fontSize: 13,
                              height: 1.4,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          question.explanation,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                        if (question.studyNote.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            question.studyNote,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_justAnswered) ...[
                  const SizedBox(height: 14),
                  GlassContainer(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            korean
                                ? '오늘 학습 완료 · 연속 ${snapshot.streak}일'
                                : 'Done for today · ${snapshot.streak}-day streak',
                            style: const TextStyle(
                              color: Color(0xFF6EE7B7),
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _selected == question.answerIndex
                                ? (korean
                                    ? '내일 새 문제로 연속을 이어가세요.'
                                    : 'Come back tomorrow to keep the streak going.')
                                : (korean
                                    ? '틀린 개념은 지표 사전에서 짧게 복습해 보세요.'
                                    : 'Review the missed concept in the metric dictionary.'),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              height: 1.45,
                            ),
                          ),
                          if (_selected != question.answerIndex) ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  context.push('/metric-dictionary'),
                              icon: const Icon(Icons.menu_book_outlined,
                                  size: 16),
                              label: Text(
                                  korean ? '지표 사전에서 복습' : 'Review in dictionary'),
                            ),
                          ],
                          if (_showReminderSuggest && !reminderOn) ...[
                            const SizedBox(height: 12),
                            Text(
                              korean
                                  ? '내일도 한 문제, 잊지 않게 알려드릴까요?'
                                  : 'Want a reminder for tomorrow’s question?',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                FilledButton(
                                  onPressed: _reminderBusy
                                      ? null
                                      : () => _enableReminder(korean: korean),
                                  child: Text(
                                      korean ? '리마인더 켜기' : 'Turn on reminder'),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: _reminderBusy
                                      ? null
                                      : () => setState(
                                          () => _showReminderSuggest = false),
                                  child: Text(korean ? '나중에' : 'Later'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  final String label;
  final bool selected;
  final bool revealed;
  final bool correct;
  final VoidCallback? onPressed;

  const _ChoiceButton({
    required this.label,
    required this.selected,
    required this.revealed,
    required this.correct,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final color = !revealed
        ? const Color(0xFF334155)
        : correct
            ? const Color(0xFF10B981)
            : selected
                ? const Color(0xFFF87171)
                : const Color(0xFF334155);
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: BorderSide(color: color),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        alignment: Alignment.centerLeft,
      ),
      child: Text(label, style: const TextStyle(fontSize: 13, height: 1.35)),
    );
  }
}
