import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

import '../support/fixture_pages.dart';
import '../support/fixture_server.dart';
import '../support/integration_host.dart';

const String _surveyPath = '/web_feedback';
const String _cookieName = 'pisano_fixture';

String _writePage(String key, String value) {
  return fixturePage(
    script:
        '''
localStorage.setItem(${js(key)}, ${js(value)});
var opening = indexedDB.open(${js(key)}, 1);
opening.onupgradeneeded = function () {
  opening.result.createObjectStore('records');
};
opening.onerror = function () {
  whenBridgeReady(function () {
    ${post(custom('PSN_FIXTURE_ERROR', {'stage': 'open'}))}
  });
};
opening.onsuccess = function () {
  var database = opening.result;
  var transaction = database.transaction('records', 'readwrite');
  transaction.objectStore('records').put(${js(value)}, 'record');
  transaction.oncomplete = function () {
    database.close();
    whenBridgeReady(function () {
      ${post(appLoaded())}
      ${post(custom('PSN_FIXTURE_STORED'))}
    });
  };
};
''',
  );
}

String _readPage(String key) {
  return fixturePage(
    script:
        '''
var local = localStorage.getItem(${js(key)});
var opening = indexedDB.open(${js(key)}, 1);
opening.onupgradeneeded = function () {
  opening.result.createObjectStore('records');
};
opening.onsuccess = function () {
  var database = opening.result;
  var reading = database
    .transaction('records', 'readonly')
    .objectStore('records')
    .get('record');
  reading.onsuccess = function () {
    var indexed = reading.result === undefined ? null : reading.result;
    database.close();
    whenBridgeReady(function () {
      ${post(appLoaded())}
      pisanoPost({ type: 'PSN_FIXTURE_READ', local: local, indexed: indexed });
    });
  };
};
''',
  );
}

String _clearPage(String key) {
  return fixturePage(
    script:
        '''
localStorage.removeItem(${js(key)});
var deleting = indexedDB.deleteDatabase(${js(key)});
deleting.onsuccess = deleting.onerror = deleting.onblocked = function () {
  whenBridgeReady(function () {
    ${post(appLoaded())}
    ${post(custom('PSN_FIXTURE_CLEARED'))}
  });
};
''',
  );
}

void _serveStoragePages(FixtureServer server, String key, String value) {
  server.route(_surveyPath, (
    HttpRequest request,
    RecordedRequest recorded,
  ) async {
    switch (recorded.query['node_id']) {
      case 'write':
        await sendHtml(
          request,
          _writePage(key, value),
          cookies: [
            Cookie(_cookieName, value)
              ..path = '/'
              ..maxAge = 600,
          ],
        );
      case 'read':
        await sendHtml(request, _readPage(key));
      case 'clear':
        await sendHtml(
          request,
          _clearPage(key),
          cookies: [
            Cookie(_cookieName, '')
              ..path = '/'
              ..maxAge = 0,
          ],
        );
      default:
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
    }
  });
}

void runPersistenceTests() {
  late FixtureServer server;
  late String key;
  late String value;

  setUp(() async {
    server = await FixtureServer.start();
    final int stamp = DateTime.now().microsecondsSinceEpoch;
    key = 'pisano-fixture-$stamp';
    value = 'value-$stamp';
    _serveStoragePages(server, key, value);
  });

  tearDown(() => server.close());

  PisanoConfig configFor(FixtureServer origin) {
    return PisanoConfig(feedbackUrl: origin.uri(_surveyPath));
  }

  Future<PisanoCustomEvent> visit(
    FeedbackUnderTest feedback,
    String nodeId,
    String reportType,
  ) async {
    final RunningSurvey survey = feedback.show(
      PisanoSurveyRequest.node(nodeId: nodeId),
    );
    final PisanoCustomEvent report = await feedback.waitForEvent(
      where: (PisanoCustomEvent event) =>
          event.type == reportType || event.type == 'PSN_FIXTURE_ERROR',
    );
    expect(report.type, reportType, reason: '${report.payload}');
    expect(await feedback.closeByHost(survey), isA<PisanoShowDismissed>());
    return report;
  }

  testWidgets(
    'local storage, IndexedDB and cookies written in one survey are read by '
    'the next survey',
    (WidgetTester tester) async {
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(configFor(server));

      await visit(feedback, 'write', 'PSN_FIXTURE_STORED');
      final PisanoCustomEvent read = await visit(
        feedback,
        'read',
        'PSN_FIXTURE_READ',
      );
      await visit(feedback, 'clear', 'PSN_FIXTURE_CLEARED');

      expect(read.payload, {'local': value, 'indexed': value});
      final RecordedRequest readRequest = server.requestsTo(_surveyPath)[1];
      expect(readRequest.query['node_id'], 'read');
      expect(readRequest.cookies[_cookieName], value);
    },
  );

  testWidgets('a second PisanoFeedback instance reads what the first stored', (
    WidgetTester tester,
  ) async {
    final IntegrationHost host = await IntegrationHost.pump(tester);
    final FeedbackUnderTest first = host.feedback(configFor(server));
    await visit(first, 'write', 'PSN_FIXTURE_STORED');
    await first.dispose();

    final FeedbackUnderTest second = host.feedback(configFor(server));
    final PisanoCustomEvent read = await visit(
      second,
      'read',
      'PSN_FIXTURE_READ',
    );
    await visit(second, 'clear', 'PSN_FIXTURE_CLEARED');

    expect(first.eventsClosed, isTrue);
    expect(read.payload, {'local': value, 'indexed': value});
  });

  testWidgets('removals made in one survey are seen by the next survey', (
    WidgetTester tester,
  ) async {
    final IntegrationHost host = await IntegrationHost.pump(tester);
    final FeedbackUnderTest feedback = host.feedback(configFor(server));

    await visit(feedback, 'write', 'PSN_FIXTURE_STORED');
    await visit(feedback, 'clear', 'PSN_FIXTURE_CLEARED');
    final PisanoCustomEvent read = await visit(
      feedback,
      'read',
      'PSN_FIXTURE_READ',
    );

    expect(read.payload, {'local': null, 'indexed': null});
  });

  testWidgets('storage is kept per origin', (WidgetTester tester) async {
    final FixtureServer otherOrigin = await FixtureServer.start();
    addTearDown(otherOrigin.close);
    _serveStoragePages(otherOrigin, key, value);
    final IntegrationHost host = await IntegrationHost.pump(tester);
    final FeedbackUnderTest writer = host.feedback(configFor(server));
    final FeedbackUnderTest reader = host.feedback(configFor(otherOrigin));

    await visit(writer, 'write', 'PSN_FIXTURE_STORED');
    final PisanoCustomEvent elsewhere = await visit(
      reader,
      'read',
      'PSN_FIXTURE_READ',
    );
    final PisanoCustomEvent home = await visit(
      writer,
      'read',
      'PSN_FIXTURE_READ',
    );
    await visit(writer, 'clear', 'PSN_FIXTURE_CLEARED');
    await visit(reader, 'clear', 'PSN_FIXTURE_CLEARED');

    expect(elsewhere.payload, {'local': null, 'indexed': null});
    expect(home.payload, {'local': value, 'indexed': value});
  });
}
