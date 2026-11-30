import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timeflow/domain/entities/task.dart';
import 'package:timeflow/presentation/helpers/task_actions.dart';
import 'package:timeflow/presentation/providers/task_provider.dart';
import 'package:timeflow/presentation/screens/task_detail_screen.dart';

import '../helpers/pump_app.dart';

Task _gym() {
  final start = DateTime(2026, 6, 1, 10);
  return Task(
    id: 'x',
    title: 'Gym',
    startTime: start,
    endTime: start.add(const Duration(hours: 1)),
    createdAt: start,
    updatedAt: start,
  );
}

const _message = 'Deleted "Gym"';
final _bar = find.byKey(const Key('undo-progress'));
final _countdown = find.byKey(const Key('undo-countdown'));

void _reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// A page with a Scaffold, and what is needed to act from it.
Future<(ProviderContainer, BuildContext, WidgetRef)> _page(
  WidgetTester tester,
) async {
  late BuildContext context;
  late WidgetRef ref;
  final container = await pumpApp(
    tester,
    Scaffold(
      body: Consumer(
        builder: (c, r, _) {
          context = c;
          ref = r;
          return const SizedBox();
        },
      ),
    ),
  );
  return (container, context, ref);
}

/// Deletes a task and waits for its snackbar to slide in.
Future<(ProviderContainer, BuildContext)> _delete(WidgetTester tester) async {
  final (container, context, ref) = await _page(tester);
  final task = await tester.runAsync(
    () => container.read(taskServiceProvider).create(_gym()),
  );
  await tester.runAsync(() => TaskActions(ref).delete(context, task!));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return (container, context);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Real glyph widths: the test font draws every character as a square.
    final font = File('assets/fonts/Nunito.ttf').readAsBytes();
    await (FontLoader(
      'Nunito',
    )..addFont(font.then((b) => ByteData.sublistView(b)))).load();
  });

  for (final reduced in [false, true]) {
    final mode = reduced ? 'reduced motion' : 'animated';

    testWidgets('$mode: the snackbar lasts six seconds', (tester) async {
      if (reduced) _reduceMotion(tester);
      await _delete(tester);
      expect(TaskActions.undoDuration, const Duration(seconds: 6));
      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snackBar.duration, TaskActions.undoDuration);
      expect(snackBar.behavior, SnackBarBehavior.floating);
      expect(snackBar.persist, isFalse);
      expect(snackBar.showCloseIcon, isTrue);
      // Half a second has passed already.
      await tester.pump(const Duration(seconds: 5));
      expect(find.text(_message), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(_message), findsNothing);
    });

    testWidgets('$mode: closing early leaves nothing running', (tester) async {
      if (reduced) _reduceMotion(tester);
      final (container, _) = await _delete(tester);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text(_message), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      final count = await tester.runAsync(
        () => container.read(taskRepositoryProvider).count(),
      );
      expect(count, 0);
    });

    testWidgets('$mode: a replacing snackbar disposes cleanly', (tester) async {
      if (reduced) _reduceMotion(tester);
      final (_, context) = await _delete(tester);
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(const SnackBar(content: Text('Something else')));
      await tester.pumpAndSettle();
      expect(find.text(_message), findsNothing);
      expect(find.text('Something else'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      messenger.removeCurrentSnackBar();
      await tester.pumpAndSettle();
    });

    for (final size in const [Size(1280, 720), Size(375, 640)]) {
      final at = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets('$mode: the snackbar fits at $at', (tester) async {
        if (reduced) _reduceMotion(tester);
        await _delete(tester);
        await tester.binding.setSurfaceSize(size);
        // No more time passes, so the countdown still reads 6s.
        await tester.pump();
        expect(tester.takeException(), isNull);

        final snackBar = tester.getRect(
          find
              .descendant(
                of: find.byType(SnackBar),
                matching: find.byType(Material),
              )
              .first,
        );
        void inside(Finder finder) {
          expect(finder, findsOneWidget);
          final r = tester.getRect(finder);
          expect(r.left, greaterThanOrEqualTo(snackBar.left));
          expect(r.top, greaterThanOrEqualTo(snackBar.top));
          expect(r.right, lessThanOrEqualTo(snackBar.right));
          expect(r.bottom, lessThanOrEqualTo(snackBar.bottom));
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(size.width));
          expect(r.bottom, lessThanOrEqualTo(size.height));
        }

        final undo = find.text(reduced ? 'Undo (6s)' : 'Undo');
        inside(find.text(_message));
        inside(undo);
        inside(find.byIcon(Icons.close));
        for (final text in [find.text(_message), undo]) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: text, matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
          // On one line: neither is long enough to need two.
          expect(
            paragraph.size.width,
            greaterThanOrEqualTo(
              paragraph.getMaxIntrinsicWidth(double.infinity),
            ),
          );
        }
        if (reduced) {
          expect(_bar, findsNothing);
        } else {
          inside(_bar);
          final bar = tester.getRect(_bar);
          expect(bar.height, greaterThan(0));
          expect(bar.top, greaterThanOrEqualTo(tester.getRect(undo).bottom));
          expect(
            bar.top,
            greaterThanOrEqualTo(tester.getRect(find.text(_message)).bottom),
          );
          expect(bar.width, greaterThan(snackBar.width / 2));
        }
      });
    }
  }

  for (final size in const [Size(1280, 720), Size(375, 640)]) {
    final at = '${size.width.toInt()}x${size.height.toInt()}';

    testWidgets('the editor wording fits on one line at $at', (tester) async {
      final (container, context, _) = await _page(tester);
      await tester.binding.setSurfaceSize(size);
      final task = (await tester.runAsync(
        () => container.read(taskServiceProvider).create(_gym()),
      ))!;
      for (final (screen, title) in [
        (const TaskDetailScreen(), 'New event'),
        (TaskDetailScreen(task: task), 'Edit event'),
      ]) {
        final route = MaterialPageRoute<void>(builder: (_) => screen);
        Navigator.of(context).push(route);
        await tester.pumpAndSettle();
        await settle(tester);
        for (final text in [title, 'Event title']) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(text),
              matching: find.byType(RichText),
            ),
          );
          expect(paragraph.didExceedMaxLines, isFalse, reason: text);
          expect(
            paragraph.size.width,
            greaterThanOrEqualTo(
              paragraph.getMaxIntrinsicWidth(double.infinity),
            ),
            reason: text,
          );
        }
        Navigator.of(context).removeRoute(route);
        await tester.pumpAndSettle();
      }
    });
  }

  testWidgets('the bar shrinks linearly from full to empty', (tester) async {
    await _delete(tester);
    double left() => tester.widget<LinearProgressIndicator>(_bar).value!;
    // 500 ms in.
    expect(left(), closeTo(5.5 / 6, 0.02));
    await tester.pump(const Duration(milliseconds: 2500));
    expect(left(), closeTo(0.5, 0.02));
    await tester.pump(const Duration(milliseconds: 2400));
    expect(left(), closeTo(0.1, 0.02));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(_message), findsNothing);
  });

  testWidgets('reduced motion runs no animation while counting', (
    tester,
  ) async {
    _reduceMotion(tester);
    await _delete(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(_bar, findsNothing);
    expect(find.byType(SnackBarAction), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
  });

  testWidgets('another page does not restart the countdown', (tester) async {
    _reduceMotion(tester);
    final (_, context) = await _delete(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Undo (3s)'), findsOneWidget);
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_countdown, findsOneWidget);
    expect(find.text('Undo (6s)'), findsNothing);
    expect(find.text('Undo (5s)'), findsNothing);
    expect(find.text('Undo (4s)'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(_message), findsNothing);
  });

  testWidgets('deleting from the editor shows the countdown bar', (
    tester,
  ) async {
    final (container, context, _) = await _page(tester);
    final task = (await tester.runAsync(
      () => container.read(taskServiceProvider).create(_gym()),
    ))!;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => TaskDetailScreen(task: task)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete event'));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TaskDetailScreen), findsNothing);
    expect(find.text(_message), findsOneWidget);
    expect(_bar, findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text(_message), findsNothing);
  });

  testWidgets('Undo after deleting from the editor restores the event', (
    tester,
  ) async {
    final (container, context, _) = await _page(tester);
    final task = (await tester.runAsync(
      () => container.read(taskServiceProvider).create(_gym()),
    ))!;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => TaskDetailScreen(task: task)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete event'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TaskDetailScreen), findsNothing);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    await tester.pumpAndSettle();
    final count = await tester.runAsync(
      () => container.read(taskRepositoryProvider).count(),
    );
    expect(count, 1);
    expect(find.text(_message), findsNothing);
  });

  testWidgets('reduced motion: Undo works after deleting from the editor', (
    tester,
  ) async {
    _reduceMotion(tester);
    final (container, context, _) = await _page(tester);
    final task = (await tester.runAsync(
      () => container.read(taskServiceProvider).create(_gym()),
    ))!;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => TaskDetailScreen(task: task)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete event'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TaskDetailScreen), findsNothing);
    await tester.tap(_countdown);
    await settle(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final count = await tester.runAsync(
      () => container.read(taskRepositoryProvider).count(),
    );
    expect(count, 1);
    expect(find.text(_message), findsNothing);
  });
}
