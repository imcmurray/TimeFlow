import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timeflow/services/background_breadcrumb.dart';
import 'package:timeflow/services/background_breadcrumb_stub.dart' as stub;

import '../helpers/breadcrumb_dir.dart';

void main() {
  useTemporaryBreadcrumbDirectory();

  test('says nothing before the background isolate has ever run', () async {
    expect(await BackgroundBreadcrumb.read(), isNull);
  });

  test('keeps the steps in the order they happened, with times', () async {
    final at = DateTime(2026, 10, 17, 11, 49, 3);
    await BackgroundBreadcrumb.note(
      '${BackgroundBreadcrumb.received} completed',
      at: at,
    );
    await BackgroundBreadcrumb.note(BackgroundBreadcrumb.database, at: at);
    await BackgroundBreadcrumb.note(BackgroundBreadcrumb.written, at: at);

    final lines = (await BackgroundBreadcrumb.read())!.split('\n');
    expect(lines, hasLength(3));
    expect(lines.first, contains('received completed'));
    expect(lines.last, contains('written'));
    // The time matters as much as the step: a breadcrumb from yesterday's tap
    // would otherwise read like today's.
    expect(lines.first, contains('11:49'));
  });

  test('carries the exception in its own words', () async {
    await BackgroundBreadcrumb.failed(StateError('database is locked'));
    expect(await BackgroundBreadcrumb.read(), contains('database is locked'));
  });

  test('keeps the last dozen lines, not a log', () async {
    for (var i = 1; i <= 20; i++) {
      await BackgroundBreadcrumb.note('step $i');
    }
    final lines = (await BackgroundBreadcrumb.read())!.split('\n');
    expect(lines, hasLength(12));
    expect(lines.last, contains('step 20'));
    expect(lines.first, contains('step 9'));
  });

  test('Clear empties it, so the next tap stands alone', () async {
    await BackgroundBreadcrumb.note('step');
    await BackgroundBreadcrumb.clear();
    expect(await BackgroundBreadcrumb.read(), isNull);
  });

  Directory ownDirectory() {
    final dir = Directory.systemTemp.createTempSync('timeflow_breadcrumb_own');
    addTearDown(() => dir.deleteSync(recursive: true));
    return dir;
  }

  File breadcrumbIn(Directory dir) =>
      File('${dir.path}/timeflow-background.log');

  List<String> namesIn(Directory dir) => [
    for (final entry in dir.listSync()) entry.uri.pathSegments.last,
  ];

  test('the file is kept in the directory the test names', () async {
    final a = ownDirectory();
    BackgroundBreadcrumb.directoryForTesting = a.path;

    await BackgroundBreadcrumb.note('x');

    expect(namesIn(a), ['timeflow-background.log']);
    expect(breadcrumbIn(a).readAsStringSync(), contains('x'));
    expect(await BackgroundBreadcrumb.read(), contains('x'));
  });

  test('a failure is written to that directory too', () async {
    final a = ownDirectory();
    BackgroundBreadcrumb.directoryForTesting = a.path;

    await BackgroundBreadcrumb.failed(StateError('boom'));

    expect(breadcrumbIn(a).readAsStringSync(), contains('boom'));
  });

  test('another directory neither reads nor clears the first one', () async {
    final a = ownDirectory();
    final b = ownDirectory();
    BackgroundBreadcrumb.directoryForTesting = a.path;
    await BackgroundBreadcrumb.note('x');

    BackgroundBreadcrumb.directoryForTesting = b.path;
    expect(await BackgroundBreadcrumb.read(), isNull);
    await BackgroundBreadcrumb.clear();

    expect(breadcrumbIn(a).readAsStringSync(), contains('x'));
  });

  test('null goes back to the system temp directory', () async {
    // A stand-in for the system temp directory, so that the file every other
    // process shares is never touched.
    final system = ownDirectory();
    final other = ownDirectory();

    await IOOverrides.runZoned(() async {
      BackgroundBreadcrumb.directoryForTesting = other.path;
      BackgroundBreadcrumb.directoryForTesting = null;

      await BackgroundBreadcrumb.note('by default');

      expect(breadcrumbIn(system).readAsStringSync(), contains('by default'));
      expect(namesIn(other), isEmpty);
      expect(await BackgroundBreadcrumb.read(), contains('by default'));
      await BackgroundBreadcrumb.clear();
      expect(breadcrumbIn(system).existsSync(), isFalse);
    }, getSystemTempDirectory: () => system);
  });

  test('a missing directory is not an error, and is not created', () async {
    final missing = Directory('${ownDirectory().path}/missing');
    BackgroundBreadcrumb.directoryForTesting = missing.path;

    await expectLater(BackgroundBreadcrumb.note('x'), completes);
    await expectLater(BackgroundBreadcrumb.clear(), completes);
    expect(await BackgroundBreadcrumb.read(), isNull);
    expect(missing.existsSync(), isFalse);
  });

  test('the web stub takes the directory and still keeps nothing', () async {
    final dir = ownDirectory();
    addTearDown(() => stub.directoryOverride = null);
    stub.directoryOverride = dir.path;

    expect(stub.directoryOverride, dir.path);
    await expectLater(stub.write('x'), completes);
    expect(await stub.read(), isNull);
    await expectLater(stub.clear(), completes);
    expect(namesIn(dir), isEmpty);
  });
}
