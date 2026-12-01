import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timeflow/domain/entities/recurrence_rule.dart';
import 'package:timeflow/domain/entities/task.dart';
import 'package:timeflow/presentation/helpers/task_actions.dart';
import 'package:timeflow/presentation/providers/task_provider.dart';
import 'package:timeflow/presentation/screens/onboarding_screen.dart';
import 'package:timeflow/presentation/screens/settings_screen.dart';
import 'package:timeflow/presentation/screens/share_screen.dart';
import 'package:timeflow/presentation/screens/task_detail_screen.dart';
import 'package:timeflow/presentation/screens/timeline_screen.dart';

import '../helpers/pump_app.dart';

Task _draft(String title, DateTime start, {RecurrenceRule? rule}) => Task(
  id: 'x',
  title: title,
  startTime: start,
  endTime: start.add(const Duration(hours: 1)),
  recurrence: rule,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

DateTime _soon() {
  final now = DateTime.now();
  return DateTime(
    now.year,
    now.month,
    now.day,
    now.hour,
    now.minute,
  ).add(const Duration(minutes: 30));
}

void main() {
  testWidgets('the timeline shows today\'s tasks around the NOW line', (
    tester,
  ) async {
    final container = await pumpApp(tester, const TimelineScreen());
    await tester.runAsync(
      () => container
          .read(taskServiceProvider)
          .create(_draft('Walk the dogs', _soon())),
    );
    await settle(tester);
    expect(find.text('Walk the dogs'), findsOneWidget);
    expect(find.text('NOW'), findsOneWidget);
    expect(find.text('Today'), findsWidgets);
  });

  testWidgets('creating a task from the editor saves it', (tester) async {
    final container = await pumpApp(tester, const TaskDetailScreen());
    await tester.enterText(find.byType(TextField).first, 'Dentist');
    await tester.tap(find.text('Save'));
    await settle(tester);
    final count = await tester.runAsync(
      () => container.read(taskRepositoryProvider).count(),
    );
    expect(count, 1);
  });

  testWidgets('the editor shows whole times on a 360 dp wide phone', (
    tester,
  ) async {
    // Real glyph widths: the test font draws every character as a square.
    await tester.runAsync(() async {
      final font = File('assets/fonts/Nunito.ttf').readAsBytes();
      await (FontLoader(
        'Nunito',
      )..addFont(font.then((b) => ByteData.sublistView(b)))).load();
    });
    await pumpApp(tester, const TaskDetailScreen());
    await tester.binding.setSurfaceSize(const Size(360, 640));
    await tester.pumpAndSettle();
    final times = find.textContaining(RegExp(r'^\d{1,2}:\d{2}'));
    expect(times, findsNWidgets(2));
    for (final e in times.evaluate()) {
      final paragraph = e.renderObject! as RenderParagraph;
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity)),
      );
    }
  });

  testWidgets('the editor refuses a task without a title', (tester) async {
    await pumpApp(tester, const TaskDetailScreen());
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Give the task a name'), findsOneWidget);
  });

  testWidgets('editing a repeating task asks which occurrences to change', (
    tester,
  ) async {
    final container = await pumpApp(tester, const SizedBox());
    final occurrence = await tester.runAsync(() async {
      await container
          .read(taskServiceProvider)
          .create(_draft('Meds', _soon(), rule: RecurrenceRule.daily));
      final start = _soon();
      final tasks = await container
          .read(taskRepositoryProvider)
          .getRange(
            DateTime(start.year, start.month, start.day),
            DateTime(start.year, start.month, start.day + 1),
          );
      return tasks.single;
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: TaskDetailScreen(task: occurrence)),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'Morning meds');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('This is a repeating task'), findsOneWidget);
    expect(find.text('Only this one'), findsOneWidget);
    expect(find.text('This and all later ones'), findsOneWidget);
    await tester.tap(find.text('Only this one'));
    await settle(tester);
    final overrides = await tester.runAsync(
      () => container
          .read(taskRepositoryProvider)
          .overridesOf(occurrence!.seriesId!),
    );
    expect(overrides!.single.task.title, 'Morning meds');
  });

  /// Deletes a task and waits for its undo snackbar to slide in.
  Future<ProviderContainer> deleteGym(WidgetTester tester) async {
    late WidgetRef ref;
    late BuildContext context;
    final container = await pumpApp(
      tester,
      Scaffold(
        body: Consumer(
          builder: (c, r, _) {
            ref = r;
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final task = await tester.runAsync(
      () => container.read(taskServiceProvider).create(_draft('Gym', _soon())),
    );
    await tester.runAsync(() => TaskActions(ref).delete(context, task!));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    return container;
  }

  void reduceMotion(WidgetTester tester) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  Future<int?> taskCount(WidgetTester tester, ProviderContainer container) =>
      tester.runAsync(() => container.read(taskRepositoryProvider).count());

  testWidgets('the undo snackbar after deleting a task times out', (
    tester,
  ) async {
    await deleteGym(tester);
    expect(find.text('Deleted "Gym"'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);

    double left() => tester
        .widget<LinearProgressIndicator>(find.byKey(const Key('undo-progress')))
        .value!;
    final atStart = left();
    await tester.pump(const Duration(seconds: 3));
    expect(left(), lessThan(atStart));

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Deleted "Gym"'), findsNothing);
  });

  testWidgets('Undo restores the deleted task', (tester) async {
    final container = await deleteGym(tester);
    expect(await taskCount(tester, container), 0);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(await taskCount(tester, container), 1);
    expect(find.text('Deleted "Gym"'), findsNothing);
  });

  testWidgets('with reduced motion the Undo label counts down', (tester) async {
    reduceMotion(tester);
    await deleteGym(tester);
    expect(find.byKey(const Key('undo-progress')), findsNothing);
    // deleteGym has already let half a second pass.
    expect(find.text('Undo (6s)'), findsOneWidget);
    for (var seconds = 5; seconds >= 1; seconds--) {
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Undo (${seconds}s)'), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Deleted "Gym"'), findsNothing);
  });

  testWidgets('with reduced motion Undo restores the task', (tester) async {
    reduceMotion(tester);
    final container = await deleteGym(tester);
    await tester.tap(find.byKey(const Key('undo-countdown')));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(await taskCount(tester, container), 1);
    expect(find.text('Deleted "Gym"'), findsNothing);
  });

  testWidgets('onboarding can start with a sample day', (tester) async {
    final container = await pumpApp(
      tester,
      const OnboardingScreen(),
      prefs: {'timeflow_first_launch': true},
    );
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Start with a sample day'));
    await settle(tester);
    final count = await tester.runAsync(
      () => container.read(taskRepositoryProvider).count(),
    );
    expect(count, greaterThanOrEqualTo(4));
  });

  testWidgets('the share screen previews the day and offers a link', (
    tester,
  ) async {
    final container = await pumpApp(tester, const SizedBox());
    await tester.runAsync(
      () => container
          .read(taskServiceProvider)
          .create(_draft('Feed Biscuit', _soon())),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: ShareScreen(date: _soon())),
      ),
    );
    await settle(tester);
    expect(find.text('Feed Biscuit'), findsOneWidget);
    expect(find.text('Share link'), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);
  });

  testWidgets('settings opens and shows its sections', (tester) async {
    await pumpApp(tester, const SettingsScreen());
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Reminders'), 300);
    expect(find.text('Task reminders'), findsOneWidget);
  });
}
