import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'suites/api_flow_tests.dart';
import 'suites/bridge_tests.dart';
import 'suites/dialog_tests.dart';
import 'suites/navigation_tests.dart';
import 'suites/persistence_tests.dart';
import 'suites/retry_tests.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('bridge', runBridgeTests);
  group('persistence', runPersistenceTests);
  group('retry', runRetryTests);
  group('navigation', runNavigationTests);
  group('dialog', runDialogTests);
  group('api flow', runApiFlowTests);
}
