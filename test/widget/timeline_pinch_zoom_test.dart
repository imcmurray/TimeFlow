import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timeflow/domain/entities/task.dart';
import 'package:timeflow/presentation/providers/settings_provider.dart';
import 'package:timeflow/presentation/providers/task_provider.dart';
import 'package:timeflow/presentation/screens/timeline_screen.dart';
import 'package:timeflow/presentation/timeline/timeline_view.dart';
import 'package:timeflow/presentation/widgets/calendar_overview.dart';
import 'package:timeflow/presentation/widgets/task_card.dart';

import '../helpers/pump_app.dart';

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

double _hourHeight(WidgetTester tester) =>
    tester.state<TimelineViewState>(find.byType(TimelineView)).hourHeight;

Offset _center(WidgetTester tester) =>
    tester.getCenter(find.byType(Scrollable).first);

Future<ProviderContainer> _open(WidgetTester tester) async {
  final container = await pumpApp(tester, const TimelineScreen());
  await settle(tester);
  return container;
}

Future<TestGesture> _down(
  WidgetTester tester,
  int pointer,
  Offset at, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.createGesture(pointer: pointer, kind: kind);
  await gesture.down(at);
  await tester.pump();
  return gesture;
}

/// Moves two fingers, placed symmetrically around [c] on the vertical axis,
/// from [from] apart to [to] apart.
Future<void> _spread(
  WidgetTester tester,
  TestGesture a,
  TestGesture b,
  Offset c, {
  required double from,
  required double to,
  int steps = 10,
}) async {
  for (var i = 1; i <= steps; i++) {
    final half = (from + (to - from) * i / steps) / 2;
    await a.moveTo(c - Offset(0, half));
    await tester.pump();
    await b.moveTo(c + Offset(0, half));
    await tester.pump();
  }
}

Future<void> _drag(
  WidgetTester tester,
  TestGesture gesture,
  Offset step, {
  int steps = 10,
}) async {
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(step);
    await tester.pump();
  }
}

/// Lets the 600 ms zoom-save timer and any cross-fade finish.
Future<void> _finish(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

/// A full two-finger gesture around the centre, both fingers lifted after.
Future<void> _pinch(
  WidgetTester tester, {
  required double from,
  required double to,
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final c = _center(tester);
  final a = await _down(tester, 11, c - Offset(0, from / 2), kind: kind);
  final b = await _down(tester, 12, c + Offset(0, from / 2), kind: kind);
  await _spread(tester, a, b, c, from: from, to: to);
  await a.up();
  await b.up();
  await tester.pump();
}

Future<void> _openCalendar(WidgetTester tester) async {
  // The title names the day at the middle of the screen, which late in the
  // evening is already tomorrow, so find it by its arrow.
  await tester.tap(
    find.descendant(
      of: find.byType(AppBar),
      matching: find.byIcon(Icons.expand_more),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await settle(tester);
  expect(find.byType(CalendarOverview), findsOneWidget);
  expect(find.byType(TimelineView), findsNothing);
}

/// Opens the timeline with one task shortly after NOW.
Future<ProviderContainer> _openWithTask(WidgetTester tester) async {
  final container = await pumpApp(tester, const TimelineScreen());
  final now = DateTime.now();
  final start = DateTime(
    now.year,
    now.month,
    now.day,
    now.hour,
    now.minute,
  ).add(const Duration(minutes: 30));
  await tester.runAsync(
    () => container
        .read(taskServiceProvider)
        .create(
          Task(
            id: 'x',
            title: 'Walk',
            startTime: start,
            endTime: start.add(const Duration(hours: 1)),
            createdAt: now,
            updatedAt: now,
          ),
        ),
  );
  await settle(tester);
  expect(find.byType(TaskCard), findsOneWidget);
  return container;
}

Future<List<Task>> _storedTasks(
  WidgetTester tester,
  ProviderContainer container,
) async {
  final now = DateTime.now();
  final tasks = await tester.runAsync(
    () => container
        .read(taskRepositoryProvider)
        .getRange(
          DateTime(now.year, now.month, now.day - 1),
          DateTime(now.year, now.month, now.day + 3),
        ),
  );
  return tasks!;
}

Future<void> _swipeCard(WidgetTester tester, double dx) async {
  final finger = await _down(
    tester,
    31,
    tester.getCenter(find.byType(TaskCard)),
  );
  await _drag(tester, finger, Offset(dx / 10, 0));
  await finger.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await settle(tester);
}

void main() {
  testWidgets('rule 5: swiping a task card right still completes it', (
    tester,
  ) async {
    final container = await _openWithTask(tester);
    await _swipeCard(tester, 300);
    expect((await _storedTasks(tester, container)).single.isCompleted, isTrue);
    await _finish(tester);
  });

  testWidgets('rule 5: swiping a task card left still deletes it', (
    tester,
  ) async {
    final container = await _openWithTask(tester);
    await _swipeCard(tester, -300);
    expect(await _storedTasks(tester, container), isEmpty);
    // Let the undo snackbar time out.
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a vertical pinch starting on a task card zooms and keeps it', (
    tester,
  ) async {
    final container = await _openWithTask(tester);
    final before = _hourHeight(tester);
    final a = await _down(tester, 41, tester.getCenter(find.byType(TaskCard)));
    final b = await _down(
      tester,
      42,
      tester.getCenter(find.byType(TaskCard)) + const Offset(0, 100),
    );
    await _drag(tester, b, const Offset(0, 10));
    expect(_hourHeight(tester), greaterThan(before));
    await a.up();
    await b.up();
    await _finish(tester);
    await settle(tester);
    final task = (await _storedTasks(tester, container)).single;
    expect(task.isCompleted, isFalse);
  });

  testWidgets('AC1: two fingers down together then spreading zooms in', (
    tester,
  ) async {
    await _open(tester);
    final before = _hourHeight(tester);
    await _pinch(tester, from: 100, to: 200);
    // The zoom follows the ratio of the finger distances.
    expect(_hourHeight(tester), closeTo(before * 2, 0.5));
    await _finish(tester);
  });

  testWidgets('AC2: a second finger after scrolling starts a pinch', (
    tester,
  ) async {
    await _open(tester);
    final c = _center(tester);
    final startScroll = _position(tester).pixels;
    final a = await _down(tester, 1, c);
    await _drag(tester, a, const Offset(0, -10));
    expect(_position(tester).pixels, isNot(closeTo(startScroll, 1)));

    final base = _hourHeight(tester);
    final first = c - const Offset(0, 100);
    final second = first + const Offset(0, 100);
    final b = await _down(tester, 2, second);
    await _drag(tester, b, const Offset(0, 10));
    expect(_hourHeight(tester), greaterThan(base));
    // Base is the height when finger 2 arrived, scale is 200 / 100.
    expect(_hourHeight(tester), closeTo(base * 2, 0.5));

    await a.up();
    await b.up();
    await _finish(tester);
  });

  testWidgets('AC3: a one-finger drag scrolls and does not zoom', (
    tester,
  ) async {
    await _open(tester);
    final height = _hourHeight(tester);
    final scroll = _position(tester).pixels;
    final a = await _down(tester, 1, _center(tester));
    await _drag(tester, a, const Offset(0, -30));
    expect((_position(tester).pixels - scroll).abs(), greaterThan(100));
    expect(_hourHeight(tester), height);
    await a.up();
    await _finish(tester);
    expect(_hourHeight(tester), height);
  });

  testWidgets('AC4: an aggressive pinch-in opens the calendar', (tester) async {
    await _open(tester);
    await _pinch(tester, from: 300, to: 100);
    await _finish(tester);
    await settle(tester);
    expect(find.byType(CalendarOverview), findsOneWidget);
    expect(find.byType(TimelineView), findsNothing);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Calendar')),
      findsOneWidget,
    );
  });

  testWidgets('AC5: a moderate pinch-in zooms out and stays on the day', (
    tester,
  ) async {
    await _open(tester);
    final before = _hourHeight(tester);
    await _pinch(tester, from: 300, to: 210);
    expect(_hourHeight(tester), closeTo(before * 0.7, 0.5));
    await _finish(tester);
    expect(find.byType(TimelineView), findsOneWidget);
    expect(find.byType(CalendarOverview), findsNothing);
  });

  testWidgets('AC6: a very large pinch-out stops at the maximum', (
    tester,
  ) async {
    await _open(tester);
    await _pinch(tester, from: 40, to: 600);
    expect(_hourHeight(tester), TimelineViewState.maxHourHeight);
    await _finish(tester);
  });

  testWidgets('AC7: the pinched zoom is saved', (tester) async {
    final container = await _open(tester);
    await _pinch(tester, from: 100, to: 180);
    final height = _hourHeight(tester);
    expect(height, greaterThan(TimelineViewState.defaultHourHeight));
    await _finish(tester);
    expect(
      container.read(settingsProvider).timelineZoom,
      closeTo(height / 80, 0.01),
    );
  });

  testWidgets('AC8: lifting one finger ends the pinch with no jump', (
    tester,
  ) async {
    await _open(tester);
    final c = _center(tester);
    final a = await _down(tester, 1, c - const Offset(0, 50));
    final b = await _down(tester, 2, c + const Offset(0, 50));
    await _spread(tester, a, b, c, from: 100, to: 180);
    final before = _hourHeight(tester);
    await b.up();
    await tester.pump();
    expect(_hourHeight(tester), before);
    await _drag(tester, a, const Offset(0, -10));
    expect(_hourHeight(tester), before);
    expect(tester.takeException(), isNull);
    await a.up();
    await _finish(tester);
    expect(_hourHeight(tester), before);
  });

  testWidgets('AC9: one-finger scrolling works after a pinch', (tester) async {
    await _open(tester);
    await _pinch(tester, from: 100, to: 180);
    await _finish(tester);
    final height = _hourHeight(tester);
    final scroll = _position(tester).pixels;
    final a = await _down(tester, 21, _center(tester));
    await _drag(tester, a, const Offset(0, -20));
    expect((_position(tester).pixels - scroll).abs(), greaterThan(50));
    expect(_hourHeight(tester), height);
    await a.up();
    await _finish(tester);
  });

  testWidgets('AC10: pinch-out in the calendar returns to the day', (
    tester,
  ) async {
    await _open(tester);
    await _openCalendar(tester);
    await _pinch(tester, from: 100, to: 200);
    await _finish(tester);
    await settle(tester);
    expect(find.byType(TimelineView), findsOneWidget);
    expect(find.byType(CalendarOverview), findsNothing);
  });

  testWidgets('AC10: a spread under 1.3x stays in the calendar', (
    tester,
  ) async {
    await _open(tester);
    await _openCalendar(tester);
    await _pinch(tester, from: 100, to: 120);
    await _finish(tester);
    expect(find.byType(CalendarOverview), findsOneWidget);
    expect(find.byType(TimelineView), findsNothing);
  });

  testWidgets('AC11: Ctrl+scroll still zooms', (tester) async {
    await _open(tester);
    final before = _hourHeight(tester);
    await simulateKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    mouse.hover(_center(tester));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -200)));
    await tester.pump();
    expect(_hourHeight(tester), greaterThan(before));
    await simulateKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await _finish(tester);
  });

  testWidgets('rule 1: mouse pointers never pinch', (tester) async {
    await _open(tester);
    final before = _hourHeight(tester);
    await _pinch(tester, from: 100, to: 250, kind: PointerDeviceKind.mouse);
    expect(_hourHeight(tester), before);
    await _finish(tester);
  });

  testWidgets('rule 1: stylus pointers pinch', (tester) async {
    await _open(tester);
    final before = _hourHeight(tester);
    await _pinch(tester, from: 100, to: 200, kind: PointerDeviceKind.stylus);
    expect(_hourHeight(tester), greaterThan(before));
    await _finish(tester);
  });

  testWidgets('rule 3: fingers starting on one spot cause no huge jump', (
    tester,
  ) async {
    await _open(tester);
    final before = _hourHeight(tester);
    final c = _center(tester);
    final a = await _down(tester, 1, c);
    final b = await _down(tester, 2, c + const Offset(0, 1));
    await b.moveTo(c + const Offset(0, 30));
    await tester.pump();
    // Whether the start uses a threshold or is deferred, 30 px of travel
    // must not multiply the zoom by the 30x that a 1 px baseline would give.
    expect(_hourHeight(tester), lessThan(before * 2));
    expect(tester.takeException(), isNull);
    await a.up();
    await b.up();
    await _finish(tester);
  });

  testWidgets('rules 4 and 6: a third finger does not change the scale', (
    tester,
  ) async {
    await _open(tester);
    final c = _center(tester);
    final a = await _down(tester, 1, c - const Offset(0, 50));
    final b = await _down(tester, 2, c + const Offset(0, 50));
    await _spread(tester, a, b, c, from: 100, to: 160);
    final height = _hourHeight(tester);
    final third = await _down(tester, 3, c + const Offset(100, 0));
    await _drag(tester, third, const Offset(0, 10));
    expect(_hourHeight(tester), height);
    await third.up();
    await tester.pump();
    // The pinch pair is still down, so it keeps zooming.
    await _spread(tester, a, b, c, from: 160, to: 200);
    expect(_hourHeight(tester), greaterThan(height));
    await a.up();
    await b.up();
    await _finish(tester);
  });

  testWidgets('rule 6: putting a finger back starts from the current zoom', (
    tester,
  ) async {
    await _open(tester);
    final c = _center(tester);
    final a = await _down(tester, 1, c - const Offset(0, 50));
    var b = await _down(tester, 2, c + const Offset(0, 50));
    await _spread(tester, a, b, c, from: 100, to: 160);
    await b.up();
    await tester.pump();
    final height = _hourHeight(tester);

    await a.moveTo(c - const Offset(0, 50));
    await tester.pump();
    b = await _down(tester, 3, c + const Offset(0, 50));
    expect(_hourHeight(tester), height);
    await _spread(tester, a, b, c, from: 100, to: 150);
    expect(_hourHeight(tester), closeTo(height * 1.5, 0.5));
    await a.up();
    await b.up();
    await _finish(tester);
  });

  testWidgets('rule 8: one gesture does not flip day to calendar and back', (
    tester,
  ) async {
    await _open(tester);
    final c = _center(tester);
    final a = await _down(tester, 1, c - const Offset(0, 150));
    final b = await _down(tester, 2, c + const Offset(0, 150));
    await _spread(tester, a, b, c, from: 300, to: 100);
    await tester.pump(const Duration(milliseconds: 500));
    await _spread(tester, a, b, c, from: 100, to: 500);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CalendarOverview), findsOneWidget);
    expect(find.byType(TimelineView), findsNothing);
    await a.up();
    await b.up();
    await _finish(tester);
    await settle(tester);
  });

  testWidgets('rule 9: a trackpad pinch zooms the day view', (tester) async {
    await _open(tester);
    final before = _hourHeight(tester);
    final c = _center(tester);
    final pad = await tester.createGesture(
      pointer: 5,
      kind: PointerDeviceKind.trackpad,
    );
    await pad.panZoomStart(c);
    await tester.pump();
    await pad.panZoomUpdate(c, scale: 1.5);
    await tester.pump();
    expect(_hourHeight(tester), closeTo(before * 1.5, 0.5));
    await pad.panZoomEnd();
    await tester.pump();
    await _finish(tester);
  });

  testWidgets('rule 12: a cancelled finger ends the pinch', (tester) async {
    await _open(tester);
    final c = _center(tester);
    final a = await _down(tester, 1, c - const Offset(0, 50));
    final b = await _down(tester, 2, c + const Offset(0, 50));
    await _spread(tester, a, b, c, from: 100, to: 160);
    final height = _hourHeight(tester);
    await b.cancel();
    await tester.pump();
    await _drag(tester, a, const Offset(0, -10));
    expect(_hourHeight(tester), height);
    await a.up();
    await tester.pump();
    // No stale pointers: a later single finger must not pinch.
    final d = await _down(tester, 3, c);
    await _drag(tester, d, const Offset(0, 10));
    expect(_hourHeight(tester), height);
    await d.up();
    await _finish(tester);
  });
}
