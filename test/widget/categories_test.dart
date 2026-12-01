import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timeflow/domain/entities/recurrence_rule.dart';
import 'package:timeflow/domain/entities/task.dart';
import 'package:timeflow/presentation/providers/category_provider.dart';
import 'package:timeflow/presentation/providers/task_provider.dart';
import 'package:timeflow/presentation/screens/categories_screen.dart';
import 'package:timeflow/presentation/screens/task_detail_screen.dart';

import '../helpers/pump_app.dart';

Task _task(String title, DateTime start, String category) => Task(
  id: 'x',
  title: title,
  startTime: start,
  endTime: start.add(const Duration(hours: 1)),
  categoryId: category,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  final tomorrow = DateTime.now().add(const Duration(days: 1));
  final lastWeek = DateTime.now().subtract(const Duration(days: 7));

  testWidgets('the Categories page shows how many events use each one', (
    tester,
  ) async {
    final container = await pumpApp(tester, const CategoriesScreen());
    await tester.runAsync(() async {
      final service = container.read(taskServiceProvider);
      await service.create(_task('Run', lastWeek, 'health'));
      await service.create(_task('Gym', tomorrow, 'health'));
    });
    await settle(tester);
    expect(find.text('Health'), findsOneWidget);
    expect(find.text('1 past · 1 upcoming'), findsOneWidget);
    expect(find.text('Not used'), findsWidgets);
  });

  testWidgets('adding a category from the Categories page', (tester) async {
    final container = await pumpApp(tester, const CategoriesScreen());
    await settle(tester);
    await tester.tap(find.byKey(const Key('add-category')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('category-name')), 'Errands');
    await tester.tap(find.byKey(const Key('category-save')));
    await settle(tester);
    await tester.pumpAndSettle();
    final all = await tester.runAsync(
      () => container.read(categoryRepositoryProvider).getAll(),
    );
    expect(all!.last.name, 'Errands');
    expect(find.text('Errands'), findsOneWidget);
  });

  testWidgets('names must be unique', (tester) async {
    await pumpApp(tester, const CategoriesScreen());
    await settle(tester);
    await tester.tap(find.byKey(const Key('add-category')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('category-name')), 'health');
    await tester.tap(find.byKey(const Key('category-save')));
    await tester.pump();
    expect(
      find.text('There is already a category called "health"'),
      findsOneWidget,
    );
  });

  Future<void> renameHealth(WidgetTester tester, String key) async {
    await tester.longPress(find.text('Health'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rename-field')), 'Fitness');
    await tester.tap(find.text('Rename'));
    await settle(tester);
    expect(find.text('"Health" is in use'), findsOneWidget);
    expect(find.textContaining('1 upcoming event'), findsOneWidget);
    await tester.tap(find.byKey(Key(key)));
    await settle(tester);
  }

  testWidgets('renaming an in-use category can update all events', (
    tester,
  ) async {
    final container = await pumpApp(tester, const CategoriesScreen());
    await tester.runAsync(
      () => container
          .read(taskServiceProvider)
          .create(_task('Gym', tomorrow, 'health')),
    );
    await settle(tester);
    await renameHealth(tester, 'update-all');
    final lookup = container.read(categoryLookupProvider);
    expect(lookup['health'].name, 'Fitness');
    expect(lookup.all.where((c) => c.name == 'Health'), isEmpty);
  });

  testWidgets('or save the change as a new category', (tester) async {
    final container = await pumpApp(tester, const CategoriesScreen());
    await tester.runAsync(
      () => container
          .read(taskServiceProvider)
          .create(_task('Gym', tomorrow, 'health')),
    );
    await settle(tester);
    await renameHealth(tester, 'save-as-new');
    final lookup = container.read(categoryLookupProvider);
    expect(lookup['health'].name, 'Health');
    final fitness = lookup.all.singleWhere((c) => c.name == 'Fitness');
    final ids = lookup.all.map((c) => c.id).toList();
    expect(ids.indexOf(fitness.id), ids.indexOf('health') + 1);
    // The existing event stays on Health.
    final usage = await tester.runAsync(
      () => container.read(categoryRepositoryProvider).usage(DateTime.now()),
    );
    expect(usage!['health']!.upcoming, 1);
    expect(usage[fitness.id], isNull);
  });

  testWidgets('removing an in-use category moves its events', (tester) async {
    final container = await pumpApp(tester, const CategoriesScreen());
    await tester.runAsync(
      () => container
          .read(taskServiceProvider)
          .create(_task('Gym', tomorrow, 'health')),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('remove-health')));
    await settle(tester);
    expect(find.textContaining('Move them to'), findsOneWidget);
    await tester.tap(find.byKey(const Key('move-to')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Personal').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-remove')));
    await settle(tester);
    final usage = await tester.runAsync(
      () => container.read(categoryRepositoryProvider).usage(DateTime.now()),
    );
    expect(usage!['personal']!.upcoming, 1);
    expect(usage['health'], isNull);
    expect(find.text('Health'), findsNothing);
  });

  final field = find.byKey(const Key('category-field'));
  Finder shown(String name) =>
      find.descendant(of: field, matching: find.text(name));

  /// Opens the editor for a stored event in [category].
  Future<(ProviderContainer, Task)> openEditor(
    WidgetTester tester,
    String category,
  ) async {
    late BuildContext context;
    final container = await pumpApp(
      tester,
      Builder(
        builder: (c) {
          context = c;
          return const Scaffold();
        },
      ),
    );
    final task = (await tester.runAsync(
      () => container
          .read(taskServiceProvider)
          .create(_task('Gym', tomorrow, category)),
    ))!;
    await settle(tester);
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => TaskDetailScreen(task: task)),
    );
    await tester.pumpAndSettle();
    await settle(tester);
    await tester.ensureVisible(field);
    return (container, task);
  }

  Future<void> moveHealth(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.runAsync(
      () => container
          .read(categoryRepositoryProvider)
          .remove('health', moveTo: 'personal'),
    );
    await settle(tester);
  }

  Future<String?> savedCategory(
    WidgetTester tester,
    ProviderContainer container,
    String id,
  ) async {
    await tester.tap(find.text('Save'));
    await settle(tester);
    await tester.pumpAndSettle();
    final stored = await tester.runAsync(
      () => container.read(taskRepositoryProvider).getStored(id),
    );
    return stored?.categoryId;
  }

  testWidgets('an open editor follows its event to another category', (
    tester,
  ) async {
    final (container, task) = await openEditor(tester, 'health');
    expect(shown('Health'), findsOneWidget);
    await moveHealth(tester, container);
    expect(shown('Personal'), findsOneWidget);
    expect(await savedCategory(tester, container, task.id), 'personal');
  });

  testWidgets('the move alone does not ask to discard changes', (tester) async {
    final (container, _) = await openEditor(tester, 'health');
    await moveHealth(tester, container);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.byType(TaskDetailScreen), findsNothing);
  });

  testWidgets('a category picked in the editor is not overwritten', (
    tester,
  ) async {
    final (container, task) = await openEditor(tester, 'health');
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-family')));
    await tester.pumpAndSettle();
    await moveHealth(tester, container);
    expect(shown('Family'), findsOneWidget);
    expect(await savedCategory(tester, container, task.id), 'family');
  });

  testWidgets('a category that was never known shows as None', (tester) async {
    await openEditor(tester, 'from-a-link');
    expect(shown('None'), findsOneWidget);
  });

  Future<void> pick(WidgetTester tester, String id) async {
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('pick-$id')));
    await tester.pumpAndSettle();
  }

  Future<void> removeCategory(
    WidgetTester tester,
    ProviderContainer container,
    String id, {
    String moveTo = 'none',
  }) async {
    final repo = container.read(categoryRepositoryProvider);
    await tester.runAsync(() => repo.remove(id, moveTo: moveTo));
    await settle(tester);
  }

  testWidgets('removing without a move shows None and is not a change', (
    tester,
  ) async {
    final (container, _) = await openEditor(tester, 'health');
    await removeCategory(tester, container, 'health');
    expect(shown('None'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.byType(TaskDetailScreen), findsNothing);
  });

  testWidgets('other unsaved edits still ask to discard after a move', (
    tester,
  ) async {
    final (container, _) = await openEditor(tester, 'health');
    await tester.enterText(find.byType(TextField).first, 'Swim');
    await moveHealth(tester, container);
    expect(shown('Personal'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
  });

  testWidgets('removing some other category changes nothing', (tester) async {
    final (container, task) = await openEditor(tester, 'health');
    await removeCategory(tester, container, 'family', moveTo: 'personal');
    expect(shown('Health'), findsOneWidget);
    expect(await savedCategory(tester, container, task.id), 'health');
  });

  testWidgets('a removed pick falls back to what is stored', (tester) async {
    final (container, task) = await openEditor(tester, 'health');
    await pick(tester, 'family');
    await removeCategory(tester, container, 'family', moveTo: 'personal');
    expect(shown('Health'), findsOneWidget);
    expect(await savedCategory(tester, container, task.id), 'health');
  });

  testWidgets('a new event whose category is removed shows None', (
    tester,
  ) async {
    final container = await pumpApp(tester, const TaskDetailScreen());
    await settle(tester);
    await pick(tester, 'health');
    expect(shown('Health'), findsOneWidget);
    await moveHealth(tester, container);
    expect(shown('None'), findsOneWidget);
  });

  testWidgets('a generated occurrence follows its series', (tester) async {
    late BuildContext context;
    final container = await pumpApp(
      tester,
      Builder(
        builder: (c) {
          context = c;
          return const Scaffold();
        },
      ),
    );
    final occurrence = await tester.runAsync(() async {
      final draft = _task('Meds', tomorrow, 'health');
      await container
          .read(taskServiceProvider)
          .create(draft.copyWith(recurrence: RecurrenceRule.daily));
      final day = DateTime(tomorrow.year, tomorrow.month, tomorrow.day + 3);
      final repo = container.read(taskRepositoryProvider);
      final next = DateTime(day.year, day.month, day.day + 1);
      final tasks = await repo.getRange(day, next);
      final found = tasks.single;
      expect(await repo.getStored(found.id), isNull);
      return found;
    });
    await settle(tester);
    final route = MaterialPageRoute<void>(
      builder: (_) => TaskDetailScreen(task: occurrence),
    );
    Navigator.of(context).push(route);
    await tester.pumpAndSettle();
    await settle(tester);
    await tester.ensureVisible(field);
    expect(shown('Health'), findsOneWidget);
    await moveHealth(tester, container);
    expect(shown('Personal'), findsOneWidget);
  });

  testWidgets('the task editor picks, adds and renames categories', (
    tester,
  ) async {
    final container = await pumpApp(tester, const TaskDetailScreen());
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Groceries');
    final field = find.byKey(const Key('category-field'));
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();

    // Long-press renames in place (nothing uses it yet, so no question).
    await tester.longPress(find.byKey(const Key('pick-meeting')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rename-field')), 'Calls');
    await tester.tap(find.text('Rename'));
    await settle(tester);
    expect(find.text('Calls'), findsOneWidget);

    // A new category is created and picked.
    await tester.tap(find.byKey(const Key('new-category')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('category-name')), 'Errands');
    await tester.tap(find.byKey(const Key('category-save')));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: field, matching: find.text('Errands')),
      findsOneWidget,
    );

    await tester.tap(find.text('Save'));
    await settle(tester);
    final saved = await tester.runAsync(() async {
      final now = DateTime.now();
      return container
          .read(taskRepositoryProvider)
          .getRange(
            now.subtract(const Duration(days: 1)),
            now.add(const Duration(days: 2)),
          );
    });
    final errands = container
        .read(categoryLookupProvider)
        .all
        .singleWhere((c) => c.name == 'Errands');
    expect(saved!.single.categoryId, errands.id);
  });
}
