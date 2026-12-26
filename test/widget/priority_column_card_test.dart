import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timeflow/core/theme/app_theme.dart';
import 'package:timeflow/domain/entities/recurrence_rule.dart';
import 'package:timeflow/domain/entities/task.dart';
import 'package:timeflow/presentation/providers/task_provider.dart';
import 'package:timeflow/presentation/screens/timeline_screen.dart';
import 'package:timeflow/presentation/widgets/category_widgets.dart';
import 'package:timeflow/presentation/widgets/merged_task_card.dart';
import 'package:timeflow/presentation/widgets/priority_column_card.dart';
import 'package:timeflow/presentation/widgets/task_card.dart';
import 'package:timeflow/presentation/widgets/timeline_task_creation_preview.dart';

import '../helpers/pump_app.dart';

const _cardWidth = 340.0;
const _slack = 0.01;

Task _task({
  String id = 'x',
  String title = 'Morning swim',
  String? description,
}) {
  final start = DateTime(2026, 6, 1, 10);
  return Task(
    id: id,
    title: title,
    startTime: start,
    endTime: start.add(const Duration(hours: 1)),
    categoryId: 'health',
    recurrence: RecurrenceRule.daily,
    attachmentPath: 'photo.jpg',
    description: description,
    createdAt: start,
    updatedAt: start,
  );
}

Widget _sized(Widget child, double height) => Scaffold(
  body: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: _cardWidth, height: height, child: child),
  ),
);

/// The only PriorityColumnCard on screen.
PriorityColumnCard _card(WidgetTester tester) =>
    tester.widget(find.byType(PriorityColumnCard));

/// The lines handed to it, in priority order.
List<Widget> _lines(WidgetTester tester) => _card(tester).children;

/// Whether every ancestor paints the path down to [finder]'s render object.
bool _painted(WidgetTester tester, Finder finder) {
  var node = tester.renderObject(finder);
  while (node.parent != null) {
    final parent = node.parent!;
    if (!parent.paintsChild(node)) return false;
    node = parent;
  }
  return true;
}

List<bool> _paintedLines(WidgetTester tester) => [
  for (final line in _lines(tester)) _painted(tester, find.byWidget(line)),
];

/// The card's rect minus margin, border, indicator bar and padding.
Rect _contentArea(
  WidgetTester tester,
  Type card, {
  required double margin,
  required double border,
  double bar = 0,
}) {
  final outer = tester.getRect(find.byType(card));
  final inner = Rect.fromLTRB(
    outer.left + border + bar,
    outer.top + margin + border,
    outer.right - border,
    outer.bottom - margin - border,
  );
  final padding = _card(tester).padding;
  return padding.deflateRect(inner);
}

Rect _taskArea(WidgetTester tester) =>
    _contentArea(tester, TaskCard, margin: 2, border: 2, bar: 4);

void _expectInside(WidgetTester tester, Widget line, Rect area) {
  final rect = tester.getRect(find.byWidget(line));
  expect(rect.top, greaterThanOrEqualTo(area.top - _slack), reason: '$line');
  expect(rect.bottom, lessThanOrEqualTo(area.bottom + _slack), reason: '$line');
  expect(rect.left, greaterThanOrEqualTo(area.left - _slack), reason: '$line');
  expect(rect.right, lessThanOrEqualTo(area.right + _slack), reason: '$line');
}

/// Painted lines are a prefix, and those from [from] on lie inside [area].
void _expectWholeLines(WidgetTester tester, Rect area, {int from = 1}) {
  final lines = _lines(tester);
  final painted = _paintedLines(tester);
  expect(painted.first, isTrue, reason: 'the title is always painted');
  final count = painted.takeWhile((p) => p).length;
  expect(painted.skip(count), everyElement(isFalse), reason: '$painted');
  for (var i = from; i < count; i++) {
    _expectInside(tester, lines[i], area);
  }
}

/// A fixed-size line that can be found by [name].
Widget _box(String name, double height, {double width = 100}) =>
    SizedBox(key: Key(name), width: width, height: height);

bool _shown(WidgetTester tester, String name) =>
    _painted(tester, find.byKey(Key(name)));

const _pad = EdgeInsets.all(8);

/// A card under loose height constraints, at most [maxHeight] tall.
Widget _loose(List<Widget> children, double maxHeight, {double spacing = 4}) =>
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 200, maxHeight: maxHeight),
          child: PriorityColumnCard(
            padding: _pad,
            spacing: spacing,
            children: children,
          ),
        ),
      ),
    );

double _cardHeight(WidgetTester tester) =>
    tester.getSize(find.byType(PriorityColumnCard)).height;

/// The render object that stacks the lines: the parent of a line's.
RenderObject _column(WidgetTester tester, String name) =>
    tester.renderObject(find.byKey(Key(name))).parent!;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Real line heights: the test font's differ.
    final font = File('assets/fonts/Nunito.ttf').readAsBytes();
    await (FontLoader(
      'Nunito',
    )..addFont(font.then((b) => ByteData.sublistView(b)))).load();
  });

  group('TaskCard', () {
    testWidgets('AC1: at 80 px paints title and time, not the chip row', (
      tester,
    ) async {
      await pumpApp(tester, _sized(TaskCard(task: _task()), 80));
      expect(tester.takeException(), isNull);
      expect(_paintedLines(tester), [true, true, false]);
      final area = _taskArea(tester);
      _expectWholeLines(tester, area, from: 0);
      expect(_painted(tester, find.byType(CategoryBadge)), isFalse);
      expect(_painted(tester, find.byIcon(Icons.repeat)), isFalse);
      expect(_painted(tester, find.byIcon(Icons.photo_outlined)), isFalse);
      expect(_painted(tester, find.text('Morning swim')), isTrue);
    });

    testWidgets('AC2, AC3: whole lines only, and growing removes none', (
      tester,
    ) async {
      var before = 0;
      final current = ValueNotifier(48.0);
      addTearDown(current.dispose);
      final card = TaskCard(task: _task(description: 'Bring goggles'));
      await pumpApp(
        tester,
        ValueListenableBuilder(
          valueListenable: current,
          builder: (_, value, _) => _sized(card, value),
        ),
      );
      for (final height in <double>[48, 60, 80, 90, 100, 120, 160, 240]) {
        current.value = height;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'height $height');
        expect(_lines(tester), hasLength(4));
        _expectWholeLines(tester, _taskArea(tester));
        final count = _paintedLines(tester).where((p) => p).length;
        expect(count, greaterThanOrEqualTo(before), reason: 'height $height');
        before = count;
      }
      expect(before, 4);
    });

    testWidgets('AC4: at 240 px paints all four lines, description too', (
      tester,
    ) async {
      final description = List.filled(9, 'Bring goggles and a towel').join(' ');
      await pumpApp(
        tester,
        _sized(TaskCard(task: _task(description: description)), 240),
      );
      expect(tester.takeException(), isNull);
      expect(_paintedLines(tester), [true, true, true, true]);
      _expectWholeLines(tester, _taskArea(tester), from: 0);
      expect(_painted(tester, find.byType(CategoryBadge)), isTrue);
      expect(_painted(tester, find.text(description)), isTrue);
    });

    testWidgets('AC5: at 30 px paints the title but not the time', (
      tester,
    ) async {
      await pumpApp(tester, _sized(TaskCard(task: _task()), 30));
      expect(tester.takeException(), isNull);
      expect(_paintedLines(tester), [true, false, false]);
    });

    testWidgets('AC6: in a ListView every line is painted', (tester) async {
      await pumpApp(
        tester,
        Scaffold(
          body: ListView(
            children: [TaskCard(task: _task(description: 'Bring goggles'))],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_paintedLines(tester), [true, true, true, true]);
      _expectWholeLines(tester, _taskArea(tester), from: 0);
    });

    testWidgets('AC11: one pump after a resize shows the right lines', (
      tester,
    ) async {
      final height = ValueNotifier(80.0);
      addTearDown(height.dispose);
      final card = TaskCard(task: _task(description: 'Bring goggles'));
      await pumpApp(
        tester,
        ValueListenableBuilder(
          valueListenable: height,
          builder: (_, value, _) => _sized(card, value),
        ),
      );
      await tester.pumpAndSettle();
      expect(_paintedLines(tester), [true, true, false, false]);
      height.value = 240;
      await tester.pump();
      expect(_paintedLines(tester), [true, true, true, true]);
      height.value = 30;
      await tester.pump();
      expect(_paintedLines(tester), [true, false, false, false]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rule 11: larger text leaves lines out, never cuts them', (
      tester,
    ) async {
      final scale = ValueNotifier(1.0);
      addTearDown(scale.dispose);
      final card = TaskCard(task: _task(description: 'Bring goggles'));
      await pumpApp(
        tester,
        ValueListenableBuilder(
          valueListenable: scale,
          builder: (context, value, _) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(value)),
            child: _sized(card, 160),
          ),
        ),
      );
      expect(_paintedLines(tester), [true, true, true, true]);
      scale.value = 3;
      await tester.pump();
      // The badge row may overflow sideways at this scale; only the lines
      // left in or out are of interest here.
      tester.takeException();
      expect(_paintedLines(tester).last, isFalse);
      _expectWholeLines(tester, _taskArea(tester));
    });

    testWidgets('AC13: the semantics label does not depend on the height', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final labels = <String>[];
      final height = ValueNotifier(80.0);
      addTearDown(height.dispose);
      final card = TaskCard(task: _task(description: 'Bring goggles'));
      await pumpApp(
        tester,
        ValueListenableBuilder(
          valueListenable: height,
          builder: (_, value, _) => _sized(card, value),
        ),
      );
      for (final value in <double>[80, 240]) {
        height.value = value;
        await tester.pumpAndSettle();
        labels.add(tester.getSemantics(find.byType(TaskCard)).label);
      }
      expect(labels[0], labels[1]);
      for (final part in [
        'Health',
        'repeats',
        'has a photo',
        'Bring goggles',
      ]) {
        expect(labels[0].toLowerCase(), contains(part.toLowerCase()));
      }
      semantics.dispose();
    });
  });

  group('MergedTaskCard', () {
    for (final height in [30.0, 80.0, 120.0, 200.0]) {
      testWidgets('AC7: whole lines only at $height px', (tester) async {
        await pumpApp(
          tester,
          _sized(
            MergedTaskCard(
              tasks: [
                _task(id: 'a', title: 'Swim'),
                _task(id: 'b', title: 'Call'),
              ],
            ),
            height,
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        expect(_lines(tester), hasLength(3));
        _expectWholeLines(
          tester,
          _contentArea(tester, MergedTaskCard, margin: 4, border: 2),
        );
        expect(_painted(tester, find.text('Swim')), isTrue);
        expect(_painted(tester, find.text('Call')), isTrue);
        if (height == 30) {
          expect(_paintedLines(tester), [true, false, false]);
        }
        if (height == 200) {
          expect(_paintedLines(tester), [true, true, true]);
        }
      });
    }
  });

  group('TaskCreationPreview', () {
    for (final height in [40.0, 80.0, 160.0]) {
      testWidgets('AC8: whole lines only at $height px', (tester) async {
        final start = DateTime(2026, 6, 1, 10);
        await pumpApp(
          tester,
          _sized(
            TaskCreationPreview(
              startTime: start,
              endTime: start.add(const Duration(minutes: 90)),
              duration: const Duration(minutes: 90),
              use24HourFormat: true,
            ),
            height,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(_lines(tester), hasLength(3));
        _expectWholeLines(
          tester,
          _contentArea(tester, TaskCreationPreview, margin: 0, border: 2),
        );
        expect(_painted(tester, find.text('New Task')), isTrue);
        if (height == 160) {
          expect(_painted(tester, find.text('10:00 - 11:30')), isTrue);
          expect(_painted(tester, find.text('1h 30m')), isTrue);
        }
      });
    }
  });

  group('PriorityColumnCard', () {
    testWidgets('AC9: an exact fit is painted, 1 px less is not', (
      tester,
    ) async {
      final lines = [_box('a', 20), _box('b', 20)];
      // 8 + 20 + 4 + 20 + 8
      await tester.pumpWidget(_loose(lines, 60));
      expect(_shown(tester, 'a'), isTrue);
      expect(_shown(tester, 'b'), isTrue);
      await tester.pumpWidget(_loose(lines, 59));
      expect(_shown(tester, 'a'), isTrue);
      expect(_shown(tester, 'b'), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AC9: nothing is shown after a line that does not fit', (
      tester,
    ) async {
      await tester.pumpWidget(
        _loose([_box('a', 20), _box('tall', 100), _box('short', 5)], 80),
      );
      expect(_shown(tester, 'a'), isTrue);
      expect(_shown(tester, 'tall'), isFalse);
      expect(_shown(tester, 'short'), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AC10: height is padding, lines and the gaps between', (
      tester,
    ) async {
      final lines = [_box('a', 20), _box('b', 30), _box('c', 10)];
      await tester.pumpWidget(_loose(lines, 200));
      expect(_cardHeight(tester), 84);
      expect(tester.getTopLeft(find.byKey(const Key('a'))), const Offset(8, 8));
      expect(
        tester.getTopLeft(find.byKey(const Key('b'))),
        const Offset(8, 32),
      );
      expect(
        tester.getTopLeft(find.byKey(const Key('c'))),
        const Offset(8, 66),
      );
      // The third line needs 84; no gap trails the second.
      await tester.pumpWidget(_loose(lines, 75));
      expect(_shown(tester, 'c'), isFalse);
      expect(_cardHeight(tester), 70);
      // The gap after the last line that fits never costs it its place.
      await tester.pumpWidget(_loose(lines, 70));
      expect(_shown(tester, 'b'), isTrue);
      expect(_cardHeight(tester), 70);
    });

    testWidgets('the width is that of the widest line, lines start-aligned', (
      tester,
    ) async {
      await tester.pumpWidget(
        _loose([_box('a', 20, width: 50), _box('b', 20, width: 120)], 200),
      );
      expect(tester.getSize(find.byType(PriorityColumnCard)).width, 136);
      expect(tester.getTopLeft(find.byKey(const Key('a'))).dx, 8);
      expect(tester.getTopLeft(find.byKey(const Key('b'))).dx, 8);
    });

    testWidgets('a changed spacing lays the lines out again', (tester) async {
      final lines = [_box('a', 20), _box('b', 20)];
      await tester.pumpWidget(_loose(lines, 60));
      expect(_shown(tester, 'b'), isTrue);
      await tester.pumpWidget(_loose(lines, 60, spacing: 10));
      expect(_shown(tester, 'b'), isFalse);
      await tester.pumpWidget(_loose(lines, 60, spacing: 0));
      expect(_shown(tester, 'b'), isTrue);
      expect(_cardHeight(tester), 56);
    });

    testWidgets('AC6: unbounded height shows every line', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ListView(
            children: [
              PriorityColumnCard(
                padding: _pad,
                children: [_box('a', 500), _box('b', 500)],
              ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_shown(tester, 'b'), isTrue);
      expect(_cardHeight(tester), 1020);
    });

    testWidgets('rule 8: a title too tall is clipped without errors', (
      tester,
    ) async {
      for (final height in [30.0, 16.0, 0.0]) {
        await tester.pumpWidget(_loose([_box('a', 40), _box('b', 1)], height));
        expect(tester.takeException(), isNull, reason: 'height $height');
        expect(_shown(tester, 'a'), isTrue);
        expect(_shown(tester, 'b'), isFalse);
        final column = _column(tester, 'a');
        final title = tester.renderObject(find.byKey(const Key('a')));
        expect(column.describeApproximatePaintClip(title), isNotNull);
        expect(column, paints..clipRect());
      }
      // With room for the title there is no clip.
      await tester.pumpWidget(_loose([_box('a', 40)], 100));
      final column = _column(tester, 'a');
      final title = tester.renderObject(find.byKey(const Key('a')));
      expect(column.describeApproximatePaintClip(title), isNull);
      expect(column, isNot(paints..clipRect()));
    });

    testWidgets('rule 9: no children gives the smallest size', (tester) async {
      await tester.pumpWidget(_loose(const [], 100));
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(PriorityColumnCard)),
        const Size(16, 16),
      );
    });

    testWidgets('AC11: a resize is complete in one frame', (tester) async {
      final height = ValueNotifier(100.0);
      final line = ValueNotifier(20.0);
      addTearDown(height.dispose);
      addTearDown(line.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: ValueListenableBuilder(
              valueListenable: height,
              builder: (_, value, child) =>
                  SizedBox(width: 200, height: value, child: child),
              child: PriorityColumnCard(
                padding: _pad,
                children: [
                  _box('a', 20),
                  // Only this line's own size changes.
                  ValueListenableBuilder(
                    valueListenable: line,
                    builder: (_, value, _) => _box('b', value),
                  ),
                  _box('c', 20),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      List<bool> shown() => [
        for (final name in ['a', 'b', 'c']) _shown(tester, name),
      ];
      expect(shown(), [true, true, true]);

      Future<void> step(void Function() change, List<bool> expected) async {
        change();
        await tester.pump();
        expect(shown(), expected);
        expect(tester.binding.hasScheduledFrame, isFalse);
      }

      await step(() => height.value = 60, [true, true, false]);
      await step(() => height.value = 40, [true, false, false]);
      await step(() => height.value = 100, [true, true, true]);
      await step(() => line.value = 80, [true, false, false]);
      await step(() => line.value = 20, [true, true, true]);
    });

    testWidgets('AC12: a left-out line takes no taps and has no semantics', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      final height = ValueNotifier(59.0);
      addTearDown(height.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: ValueListenableBuilder(
              valueListenable: height,
              builder: (_, value, child) =>
                  SizedBox(width: 200, height: value, child: child),
              child: PriorityColumnCard(
                padding: _pad,
                children: [
                  const SizedBox(height: 20, child: Text('title line')),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps++,
                    child: const SizedBox(
                      width: 100,
                      height: 20,
                      child: Text('second line'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      // Where the line would be if shown, and over the title.
      await tester.tapAt(const Offset(20, 40));
      await tester.tapAt(const Offset(20, 15));
      expect(taps, 0);
      // Patterns, since the two texts may share one semantics node.
      final title = find.semantics.byLabel(RegExp('title line'));
      final second = find.semantics.byLabel(RegExp('second line'));
      expect(title, findsOne);
      expect(second, findsNothing);

      height.value = 60;
      await tester.pump();
      await tester.tapAt(const Offset(20, 40));
      expect(taps, 1);
      expect(second, findsOne);

      height.value = 59;
      await tester.pump();
      expect(second, findsNothing);
      semantics.dispose();
    });
  });

  group('AC14: a 60-minute event on the timeline', () {
    for (final size in const [Size(1280, 720), Size(375, 640)]) {
      testWidgets('at ${size.width.toInt()}x${size.height.toInt()}', (
        tester,
      ) async {
        final container = await pumpApp(tester, const TimelineScreen());
        await tester.binding.setSurfaceSize(size);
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
                // Not repeating: tomorrow's occurrence could be built too.
                _task().copyWith(
                  recurrence: null,
                  startTime: start,
                  endTime: start.add(const Duration(hours: 1)),
                ),
              ),
        );
        await settle(tester);
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        expect(find.byType(TaskCard), findsOneWidget);
        expect(tester.getSize(find.byType(TaskCard)).height, closeTo(80, 0.5));
        expect(_paintedLines(tester), [true, true, false]);
        _expectWholeLines(tester, _taskArea(tester), from: 0);
      });
    }
  });

  group('AC15: the Roboto family', () {
    test('pubspec declares Nunito and Roboto on the same file', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final family in ['Nunito', 'Roboto']) {
        expect(
          pubspec,
          matches(
            RegExp(
              '- family: $family\\s+fonts:\\s+'
              r'- asset: assets/fonts/Nunito\.ttf',
            ),
          ),
        );
      }
    });

    test('no font file is added and the app does not name Roboto', () {
      final fonts = [
        for (final f in Directory('assets/fonts').listSync())
          f.uri.pathSegments.last,
      ]..sort();
      expect(fonts, ['Nunito.ttf', 'OFL.txt']);
      expect(AppTheme.fontFamily, 'Nunito');
      final naming = [
        for (final f in Directory('lib').listSync(recursive: true))
          if (f is File && f.path.endsWith('.dart'))
            if (f.readAsStringSync().contains('Roboto')) f.path,
      ];
      expect(naming, isEmpty);
    });
  });
}
