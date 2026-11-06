import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

import '../support/fixture_pages.dart';
import '../support/fixture_server.dart';
import '../support/integration_host.dart';

const String _surveyPath = '/web_feedback';
const PisanoSurveyRequest _request = PisanoSurveyRequest.node(
  nodeId: 'fixture',
);

void runNavigationTests() {
  late FixtureServer server;
  late FixtureServer elsewhere;

  setUp(() async {
    server = await FixtureServer.start();
    elsewhere = await FixtureServer.start();
    elsewhere.page(
      '/landing',
      fixturePage(script: onBridgeReady(post(custom('PSN_FIXTURE_LANDED')))),
    );
  });

  tearDown(() async {
    await server.close();
    await elsewhere.close();
  });

  Future<(IntegrationHost, FeedbackUnderTest, RunningSurvey)> open(
    WidgetTester tester,
    String page, {
    Duration loadingTimeout = const Duration(seconds: 30),
    Set<String> additionalAllowedOrigins = const {},
  }) async {
    server.page(_surveyPath, page);
    final IntegrationHost host = await IntegrationHost.pump(tester);
    final FeedbackUnderTest feedback = host.feedback(
      PisanoConfig(
        feedbackUrl: server.uri(_surveyPath),
        additionalAllowedOrigins: additionalAllowedOrigins,
        loadingTimeout: loadingTimeout,
      ),
    );
    return (host, feedback, feedback.show(_request));
  }

  Future<Uri> blocked(FeedbackUnderTest feedback) async {
    final PisanoExternalNavigationEvent event = await feedback
        .waitForEvent<PisanoExternalNavigationEvent>();
    return event.uri;
  }

  void expectNothingLoadedFrom(FixtureServer origin, Uri blockedTarget) {
    if (defaultTargetPlatform != TargetPlatform.windows) {
      expect(origin.requests, isEmpty);
      return;
    }
    expect(origin.requests, hasLength(lessThanOrEqualTo(1)));
    for (final RecordedRequest request in origin.requests) {
      expect(request.method, 'GET');
      expect(request.path, blockedTarget.path);
      expect(request.query, blockedTarget.queryParameters);
    }
  }

  testWidgets(
    'a main-frame navigation to another origin is blocked and reported, and '
    'the survey stays',
    (WidgetTester tester) async {
      final Uri target = elsewhere.uri('/landing', {'from': 'survey'});
      final (_, feedback, survey) = await open(
        tester,
        fixturePage(
          script: onBridgeReady(
            '${post(appLoaded())}\n'
            '${after(200, 'location.href = ${js('$target')};')}\n'
            '${after(1200, post(custom('PSN_FIXTURE_STILL_HERE')))}',
          ),
        ),
      );

      expect(await blocked(feedback), target);
      await feedback.waitForCustom('PSN_FIXTURE_STILL_HERE');

      expectNothingLoadedFrom(elsewhere, target);
      expect(
        feedback.eventsOf<PisanoOpenedEvent>().single.channelId,
        'channel-fixture',
      );
      await feedback.closeByHost(survey);
    },
  );

  testWidgets('an additional allowed origin may replace the survey page', (
    WidgetTester tester,
  ) async {
    final Uri target = elsewhere.uri('/landing');
    final (_, feedback, survey) = await open(
      tester,
      fixturePage(
        script: onBridgeReady(
          '${post(appLoaded())}\n'
          '${after(200, 'location.href = ${js('$target')};')}',
        ),
      ),
      additionalAllowedOrigins: {elsewhere.origin},
    );

    await feedback.waitForCustom('PSN_FIXTURE_LANDED');

    expect(elsewhere.requestsTo('/landing'), hasLength(1));
    expect(feedback.eventsOf<PisanoExternalNavigationEvent>(), isEmpty);
    await feedback.closeByHost(survey);
  });

  testWidgets(
    'window.open to another origin is blocked, reported and returns null',
    (WidgetTester tester) async {
      final Uri target = elsewhere.uri('/landing', {'via': 'window.open'});
      final (_, feedback, survey) = await open(
        tester,
        fixturePage(
          script: onBridgeReady('''
${post(appLoaded())}
var opened = window.open(${js('$target')});
pisanoPost({ type: 'PSN_FIXTURE_OPENED_WINDOW', is_null: opened === null });
'''),
        ),
      );

      expect(await blocked(feedback), target);
      final PisanoCustomEvent report = await feedback.waitForCustom(
        'PSN_FIXTURE_OPENED_WINDOW',
      );

      expect(report.payload['is_null'], isTrue);
      expect(elsewhere.requests, isEmpty);
      await feedback.closeByHost(survey);
    },
  );

  testWidgets(
    'a target=_blank link to another origin is blocked and reported',
    (WidgetTester tester) async {
      final Uri target = elsewhere.uri('/landing', {'via': 'blank'});
      final (_, feedback, survey) = await open(
        tester,
        fixturePage(
          body: '<a id="link" target="_blank" href="$target">Open</a>',
          script: onBridgeReady(
            '${post(appLoaded())}\n'
            "document.getElementById('link').click();",
          ),
        ),
      );

      expect(await blocked(feedback), target);

      expect(elsewhere.requests, isEmpty);
      await feedback.closeByHost(survey);
    },
  );

  testWidgets(
    'a server redirect to another origin is blocked and the survey ends in '
    'the loading timeout',
    (WidgetTester tester) async {
      final Uri target = elsewhere.uri('/landing', {'via': 'redirect'});
      final IntegrationHost host = await IntegrationHost.pump(tester);
      server.route(
        _surveyPath,
        (HttpRequest request, RecordedRequest recorded) =>
            redirect(request, target),
      );
      final FeedbackUnderTest feedback = host.feedback(
        PisanoConfig(
          feedbackUrl: server.uri(_surveyPath),
          loadingTimeout: const Duration(seconds: 3),
        ),
      );

      final RunningSurvey survey = feedback.show(_request);
      expect(await blocked(feedback), target);
      await host.waitForWidget(
        find.text('The survey is taking too long to load. Please try again.'),
      );
      await tester.tap(find.text('Close'));
      final PisanoShowResult result = await feedback.finish(survey);

      expectNothingLoadedFrom(elsewhere, target);
      expect((result as PisanoShowFailed).error, isA<PisanoTimeoutError>());
    },
  );

  testWidgets('an external URL scheme is blocked and reported', (
    WidgetTester tester,
  ) async {
    final Uri target = Uri.parse('mailto:fixture@example.com?subject=Pisano');
    final (_, feedback, survey) = await open(
      tester,
      fixturePage(
        script: onBridgeReady(
          '${post(appLoaded())}\n'
          '${after(200, 'location.href = ${js('$target')};')}\n'
          '${after(1000, post(custom('PSN_FIXTURE_STILL_HERE')))}',
        ),
      ),
    );

    expect(await blocked(feedback), target);
    await feedback.waitForCustom('PSN_FIXTURE_STILL_HERE');

    await feedback.closeByHost(survey);
  });

  testWidgets('an iframe from another origin loads without being reported', (
    WidgetTester tester,
  ) async {
    elsewhere.page(
      '/frame',
      fixturePage(
        script: "window.parent.postMessage('fixture-frame-loaded', '*');",
      ),
    );
    final (host, feedback, survey) = await open(
      tester,
      fixturePage(
        body: '<iframe src="${elsewhere.uri('/frame')}"></iframe>',
        script: forwardFrameMessages(
          'fixture-frame-loaded',
          onBridgeReady(post(custom('PSN_FIXTURE_FRAME_LOADED'))),
        ),
      ),
    );

    await feedback.waitForCustom('PSN_FIXTURE_FRAME_LOADED');
    await host.waitWhile(const Duration(milliseconds: 300));

    expect(elsewhere.requestsTo('/frame'), hasLength(1));
    expect(feedback.eventsOf<PisanoExternalNavigationEvent>(), isEmpty);
    await feedback.closeByHost(survey);
  });
}
