import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timeflow/services/background_breadcrumb.dart';

/// Gives every test in the calling file (or group) its own breadcrumb directory.
/// Call it first in main().
void useTemporaryBreadcrumbDirectory() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('timeflow_breadcrumb');
    BackgroundBreadcrumb.directoryForTesting = dir.path;
  });

  tearDown(() {
    BackgroundBreadcrumb.directoryForTesting = null;
    dir.deleteSync(recursive: true);
  });
}
