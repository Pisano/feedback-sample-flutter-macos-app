import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

import '../support/fixture_pages.dart';
import '../support/fixture_server.dart';
import '../support/integration_host.dart';
import '../support/recording_logger.dart';

const String _surveyPath = '/web_feedback';
const String _errorTitle = 'Survey unavailable';
const String _generalMessage =
    'The survey could not be loaded. Please try again.';
const String _timeoutMessage =
    'The survey is taking too long to load. Please try again.';
const PisanoSurveyRequest _request = PisanoSurveyRequest.node(
  nodeId: 'retry-node',
  flowId: 'retry-flow',
  language: 'en',
);

void runRetryTests() {
  late RecordingLogger logger;

  setUp(() {
    logger = RecordingLogger();
  });

  PisanoConfig configFor(
    Uri feedbackUrl, {
    Duration loadingTimeout = const Duration(seconds: 30),
  }) {
    return PisanoConfig(
      feedbackUrl: feedbackUrl,
      loadingTimeout: loadingTimeout,
      logger: logger,
    );
  }

  Uri surveyUrlOn(int port) {
    return Uri(
      scheme: 'http',
      host: FixtureServer.host,
      port: port,
      path: _surveyPath,
    );
  }

  int loadFailures() {
    return logger.messages
        .where((m) => m.startsWith('state failed loadFailed'))
        .length;
  }

  Future<void> tapRetry(IntegrationHost host) async {
    final int retries = logger.count('retry');
    await host.tester.tap(find.text('Try again'));
    await host.waitFor(() => logger.count('retry') > retries, 'the retry');
  }

  testWidgets(
    'a survey whose server is down shows the error view and loads after '
    'Try again once the server is up',
    (WidgetTester tester) async {
      final int port = await FixtureServer.unusedPort();
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(
        configFor(surveyUrlOn(port)),
      );

      final RunningSurvey survey = feedback.show(_request);
      await host.waitForWidget(find.text(_errorTitle));
      expect(find.text(_generalMessage), findsOneWidget);
      await tapRetry(host);
      await host.waitFor(() => loadFailures() == 2, 'the second failure');
      await host.waitForWidget(find.text(_errorTitle));

      final FixtureServer server = await FixtureServer.start(port: port);
      addTearDown(server.close);
      server.page(_surveyPath, appLoadedPage(channelId: 'recovered'));
      await tapRetry(host);
      final PisanoOpenedEvent opened = await feedback
          .waitForEvent<PisanoOpenedEvent>();

      expect(opened.channelId, 'recovered');
      expect(find.text(_errorTitle), findsNothing);
      expect(logger.count('retry'), 2);
      expect(loadFailures(), 2);
      expect(
        logger.messages,
        containsAllInOrder([
          'state loading',
          'state loading',
          'retry',
          'state loading',
          'retry',
          'state content',
        ]),
      );
      final List<RecordedRequest> loads = server.requestsTo(_surveyPath);
      expect(loads, isNotEmpty);
      for (final RecordedRequest load in loads) {
        expect(load.query, {
          'node_id': 'retry-node',
          'flow_id': 'retry-flow',
          'lang': 'en',
        });
      }
      final PisanoShowResult result = await feedback.closeByHost(survey);
      expect(result, isA<PisanoShowDismissed>());
      expect(
        feedback.eventsOf<PisanoClosedEvent>().single.reason,
        PisanoCloseReason.closedByHost,
      );
    },
  );

  testWidgets(
    'a page that never sends PSN_APP_LOADED times out and Try again loads '
    'it again',
    (WidgetTester tester) async {
      final FixtureServer server = await FixtureServer.start();
      addTearDown(server.close);
      server.pages(
        _surveyPath,
        (RecordedRequest recorded) => server.requestsTo(_surveyPath).length == 1
            ? silentPage
            : appLoadedPage(),
      );
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(
        configFor(
          server.uri(_surveyPath),
          loadingTimeout: const Duration(seconds: 2),
        ),
      );

      final Stopwatch stopwatch = Stopwatch()..start();
      final RunningSurvey survey = feedback.show(_request);
      await host.waitForWidget(find.text(_timeoutMessage));
      final Duration timedOutAfter = stopwatch.elapsed;
      await tapRetry(host);
      await feedback.waitForEvent<PisanoOpenedEvent>();

      expect(timedOutAfter, greaterThanOrEqualTo(const Duration(seconds: 2)));
      expect(logger.messages, contains('state failed timeout timeout'));
      final List<RecordedRequest> loads = server.requestsTo(_surveyPath);
      expect(loads, hasLength(2));
      expect(loads.last.uri, loads.first.uri);
      await feedback.closeByHost(survey);
    },
  );

  testWidgets(
    'an HTTP 500 page ends in the loading timeout and Try again loads the '
    'fixed page',
    (WidgetTester tester) async {
      final FixtureServer server = await FixtureServer.start();
      addTearDown(server.close);
      bool broken = true;
      server.route(_surveyPath, (
        HttpRequest request,
        RecordedRequest recorded,
      ) async {
        if (broken) {
          await sendHtml(
            request,
            '<!doctype html><html><body>Server error</body></html>',
            status: HttpStatus.internalServerError,
          );
        } else {
          await sendHtml(request, appLoadedPage());
        }
      });
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(
        configFor(
          server.uri(_surveyPath),
          loadingTimeout: const Duration(seconds: 2),
        ),
      );

      final RunningSurvey survey = feedback.show(_request);
      await host.waitForWidget(find.text(_timeoutMessage));
      broken = false;
      await tapRetry(host);
      await feedback.waitForEvent<PisanoOpenedEvent>();

      expect(
        logger.messages.where((m) => m.startsWith('page failed')),
        isEmpty,
      );
      await feedback.closeByHost(survey);
    },
  );

  testWidgets(
    'a dropped connection shows the error view and Try again recovers once '
    'the server answers',
    (WidgetTester tester) async {
      final FixtureServer server = await FixtureServer.start();
      addTearDown(server.close);
      bool dropping = true;
      server.route(_surveyPath, (
        HttpRequest request,
        RecordedRequest recorded,
      ) async {
        if (dropping) {
          await dropConnection(request);
        } else {
          await sendHtml(request, appLoadedPage());
        }
      });
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(
        configFor(
          server.uri(_surveyPath),
          loadingTimeout: const Duration(seconds: 4),
        ),
      );

      final RunningSurvey survey = feedback.show(_request);
      await host.waitForWidget(find.text(_errorTitle));
      dropping = false;
      await tapRetry(host);
      await feedback.waitForEvent<PisanoOpenedEvent>();

      expect(server.requestsTo(_surveyPath).length, greaterThanOrEqualTo(2));
      await feedback.closeByHost(survey);
    },
  );

  testWidgets(
    'closing the error view ends show with the load failure and reason '
    'failed',
    (WidgetTester tester) async {
      final int port = await FixtureServer.unusedPort();
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(
        configFor(surveyUrlOn(port)),
      );

      final RunningSurvey survey = feedback.show(_request);
      await host.waitForWidget(find.text(_errorTitle));
      await tester.tap(find.text('Close'));
      final PisanoShowResult result = await feedback.finish(survey);

      final PisanoError error = (result as PisanoShowFailed).error;
      expect(error, isA<PisanoLoadFailedError>());
      expect((error as PisanoLoadFailedError).errorCode, isNotNull);
      expect(
        feedback.eventsOf<PisanoClosedEvent>().single.reason,
        PisanoCloseReason.failed,
      );
      expect(feedback.eventsOf<PisanoOpenedEvent>(), isEmpty);
    },
  );

  testWidgets('a host close from the error view reports closedByHost', (
    WidgetTester tester,
  ) async {
    final int port = await FixtureServer.unusedPort();
    final IntegrationHost host = await IntegrationHost.pump(tester);
    final FeedbackUnderTest feedback = host.feedback(
      configFor(surveyUrlOn(port)),
    );

    final RunningSurvey survey = feedback.show(_request);
    await host.waitForWidget(find.text(_errorTitle));
    final PisanoShowResult result = await feedback.closeByHost(survey);

    expect(result, isA<PisanoShowFailed>());
    expect(
      feedback.eventsOf<PisanoClosedEvent>().single.reason,
      PisanoCloseReason.closedByHost,
    );
  });
}
