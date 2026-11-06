import 'package:flutter_test/flutter_test.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

import '../support/fixture_pages.dart';
import '../support/fixture_server.dart';
import '../support/integration_host.dart';
import '../support/recording_logger.dart';

const String _surveyPath = '/web_feedback';
const String _forgedToken = '00000000000000000000000000000000';

void runBridgeTests() {
  late FixtureServer server;
  late RecordingLogger logger;

  setUp(() async {
    server = await FixtureServer.start();
    logger = RecordingLogger();
  });

  tearDown(() => server.close());

  PisanoConfig config({
    Map<String, String>? query,
    Duration? successCloseDelay = const Duration(seconds: 3),
  }) {
    return PisanoConfig(
      feedbackUrl: server.uri(_surveyPath, query),
      successCloseDelay: successCloseDelay,
      logger: logger,
    );
  }

  Future<(IntegrationHost, FeedbackUnderTest, RunningSurvey)> open(
    WidgetTester tester,
    String page, {
    PisanoConfig? withConfig,
  }) async {
    server.nodePages(_surveyPath, {'fixture': page});
    final IntegrationHost host = await IntegrationHost.pump(tester);
    final FeedbackUnderTest feedback = host.feedback(withConfig ?? config());
    final RunningSurvey survey = feedback.show(
      const PisanoSurveyRequest.node(nodeId: 'fixture'),
    );
    return (host, feedback, survey);
  }

  group('page to host messages', () {
    testWidgets('PSN_APP_LOADED opens the survey with its channel fields', (
      WidgetTester tester,
    ) async {
      final (host, feedback, survey) = await open(
        tester,
        fixturePage(
          script: onBridgeReady(
            post(appLoaded(channelId: 'channel-7', channelName: 'Fixture')),
          ),
        ),
      );
      await host.waitForWidget(find.text('Loading survey'));

      final PisanoOpenedEvent opened = await feedback
          .waitForEvent<PisanoOpenedEvent>();
      await host.waitFor(
        () => find.text('Loading survey').evaluate().isEmpty,
        'the loading view to go',
      );

      expect(opened.channelId, 'channel-7');
      expect(opened.channelName, 'Fixture');
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(
        logger.messages,
        containsAllInOrder(['state loading', 'state content']),
      );
      final PisanoShowResult result = await feedback.closeByHost(survey);
      expect(result, isA<PisanoShowDismissed>());
      expect(
        feedback.eventsOf<PisanoClosedEvent>().single.reason,
        PisanoCloseReason.closedByHost,
      );
    });

    testWidgets(
      'the page is requested with the node, flow and language and keeps '
      'the feedback URL query',
      (WidgetTester tester) async {
        server.nodePages(_surveyPath, {'node-7': appLoadedPage()});
        final IntegrationHost host = await IntegrationHost.pump(tester);
        final FeedbackUnderTest feedback = host.feedback(
          config(query: {'tenant': 'fixture', 'lang': 'tr'}),
        );

        final RunningSurvey survey = feedback.show(
          const PisanoSurveyRequest.node(
            nodeId: ' node-7 ',
            flowId: 'flow-7',
            language: 'en',
          ),
        );
        await feedback.waitForEvent<PisanoOpenedEvent>();

        expect(server.requestsTo(_surveyPath).single.query, {
          'tenant': 'fixture',
          'node_id': 'node-7',
          'flow_id': 'flow-7',
          'lang': 'en',
        });
        await feedback.closeByHost(survey);
      },
    );

    testWidgets(
      'a completed flow emits sendFeedback, closes after the success delay '
      'and completes show',
      (WidgetTester tester) async {
        final (_, feedback, survey) = await open(
          tester,
          fixturePage(
            script: onBridgeReady(
              '${post(appLoaded())}\n'
              '${after(200, post(custom('PSN_END_OF_FLOW', {'channel_id': 'channel-fixture', 'channel_name': 'Fixture channel', 'flow_id': 'flow-9', 'flow_name': 'Fixture flow', 'feedback_id': 'feedback-42', 'has_chat': false})))}',
            ),
          ),
          withConfig: config(
            successCloseDelay: const Duration(milliseconds: 800),
          ),
        );

        final PisanoShowResult result = await feedback.finish(survey);

        final PisanoSendFeedbackEvent sent = feedback
            .eventsOf<PisanoSendFeedbackEvent>()
            .single;
        final PisanoClosedEvent closed = feedback
            .eventsOf<PisanoClosedEvent>()
            .single;
        expect(closed.reason, PisanoCloseReason.completed);
        expect(
          feedback.timeOf(closed) - feedback.timeOf(sent),
          greaterThanOrEqualTo(const Duration(milliseconds: 700)),
        );
        final PisanoSentSubmission submission =
            sent.submission as PisanoSentSubmission;
        expect(submission.feedbackId, 'feedback-42');
        expect(submission.flowId, 'flow-9');
        expect(submission.flowName, 'Fixture flow');
        expect(submission.hasChat, isFalse);
        expect(result, isA<PisanoShowCompleted>());
        expect((result as PisanoShowCompleted).submission, same(submission));
      },
    );

    testWidgets('PSN_REDIRECT_TO_STORE arrives before sendFeedback', (
      WidgetTester tester,
    ) async {
      final Map<String, Object?> completion = {
        'channel_id': 'channel-fixture',
        'flow_id': 'flow-store',
        'feedback_id': 'feedback-store',
      };
      final (host, feedback, survey) = await open(
        tester,
        fixturePage(
          script: onBridgeReady(
            '${post(appLoaded())}\n'
            '${post(custom('PSN_REDIRECT_TO_STORE', completion))}\n'
            '${post(custom('PSN_END_OF_FLOW', completion))}\n'
            '${post(custom('PSN_FEEDBACK_SUBMITTED', completion))}',
          ),
        ),
        withConfig: config(successCloseDelay: null),
      );

      await feedback.waitForEvent<PisanoSendFeedbackEvent>();
      await host.waitWhile(const Duration(milliseconds: 500));

      expect(feedback.events.map((PisanoEvent event) => event.runtimeType), [
        PisanoOpenedEvent,
        PisanoRedirectToStoreEvent,
        PisanoSendFeedbackEvent,
      ]);
      expect(
        feedback
            .eventsOf<PisanoRedirectToStoreEvent>()
            .single
            .submission
            .feedbackId,
        'feedback-store',
      );
      expect(survey.isDone, isFalse);
      final PisanoShowResult result = await feedback.closeByHost(survey);
      expect(result, isA<PisanoShowCompleted>());
    });

    testWidgets('PSN_WEB_WIDGET_CLOSED closes the dialog as closedInPage', (
      WidgetTester tester,
    ) async {
      final (_, feedback, survey) = await open(
        tester,
        fixturePage(
          script: onBridgeReady(
            '${post(appLoaded())}\n'
            '${after(300, post(custom('PSN_WEB_WIDGET_CLOSED', {'channel_id': 'channel-fixture'})))}',
          ),
        ),
      );

      final PisanoShowResult result = await feedback.finish(survey);

      expect(result, isA<PisanoShowDismissed>());
      expect(
        feedback.eventsOf<PisanoClosedEvent>().single.reason,
        PisanoCloseReason.closedInPage,
      );
      expect(find.byTooltip('Close'), findsNothing);
    });

    testWidgets('unknown PSN_ messages are forwarded as custom events', (
      WidgetTester tester,
    ) async {
      final (_, feedback, survey) = await open(
        tester,
        fixturePage(
          script: onBridgeReady(
            '${post(custom('PSN_FIXTURE_PROBE', {
              'count': 3,
              'label': 'fixture',
              'nested': {'flag': true},
            }))}\n'
            '${post(appLoaded())}',
          ),
        ),
      );

      final PisanoCustomEvent probe = await feedback.waitForCustom(
        'PSN_FIXTURE_PROBE',
      );
      await feedback.waitForEvent<PisanoOpenedEvent>();

      expect(probe.payload, {
        'count': 3,
        'label': 'fixture',
        'nested': {'flag': true},
      });
      await feedback.closeByHost(survey);
    });

    testWidgets(
      'non-JSON, non-Pisano, untyped and web-widget-only messages are ignored',
      (WidgetTester tester) async {
        final (host, feedback, survey) = await open(
          tester,
          fixturePage(
            script: onBridgeReady(
              'pisanoPost("not json");\n'
              '${post(custom('OTHER_EVENT'))}\n'
              '${post({'channel_id': 'untyped'})}\n'
              '${post(custom('PSN_WIDGET_OPENED'))}\n'
              '${after(200, post(appLoaded()))}',
            ),
          ),
        );

        await feedback.waitForEvent<PisanoOpenedEvent>();
        await host.waitWhile(const Duration(milliseconds: 300));

        expect(feedback.events, hasLength(1));
        expect(
          logger.messages,
          containsAll([
            'message dropped notJson',
            'message dropped notPisano OTHER_EVENT',
            'message dropped noType',
            'message dropped widgetOnly PSN_WIDGET_OPENED',
          ]),
        );
        await feedback.closeByHost(survey);
      },
    );

    testWidgets('offline queue messages arrive as typed events', (
      WidgetTester tester,
    ) async {
      final (host, feedback, survey) = await open(
        tester,
        fixturePage(
          script: onBridgeReady(
            [
              post(appLoaded()),
              post(
                custom('PSN_FEEDBACK_QUEUED', {
                  'channel_id': 'channel-fixture',
                  'channel_name': 'Fixture channel',
                  'flow_id': 'flow-q',
                  'flow_name': 'Queued flow',
                  'submission_id': 'submission-1',
                  'status': 'queued',
                }),
              ),
              post(
                custom('PSN_FEEDBACK_QUEUE_STATUS', {
                  'pending_count': 1,
                  'blocked_count': 0,
                  'in_progress': true,
                }),
              ),
              post(
                custom('PSN_QUEUED_FEEDBACK_SENT', {
                  'channel_id': 'channel-fixture',
                  'flow_id': 'flow-q',
                  'submission_id': 'submission-1',
                  'feedback_id': 'feedback-q',
                  'status': 'submitted',
                }),
              ),
              post(
                custom('PSN_QUEUED_FEEDBACK_FAILED', {
                  'channel_id': 'channel-fixture',
                  'flow_id': 'flow-q',
                  'submission_id': 'submission-2',
                  'stage': 'send',
                  'outcome': 'unknown',
                  'http_status': null,
                  'api_code': null,
                }),
              ),
              post(
                custom('PSN_QUEUED_FEEDBACK_BLOCKED', {
                  'channel_id': 'channel-fixture',
                  'flow_id': 'flow-q',
                  'submission_id': 'submission-3',
                  'stage': 'prepare',
                  'reason': 'captcha',
                  'retries_exhausted': true,
                  'http_status': 403,
                  'api_code': 13038,
                }),
              ),
              post(
                custom('PSN_FEEDBACK_QUEUE_STATUS', {
                  'pending_count': 0,
                  'blocked_count': 1,
                  'in_progress': false,
                }),
              ),
            ].join('\n'),
          ),
        ),
        withConfig: config(successCloseDelay: null),
      );

      await host.waitFor(
        () => feedback.eventsOf<PisanoFeedbackQueueStatusEvent>().length == 2,
        'two queue status events',
      );

      expect(feedback.events.map((PisanoEvent event) => event.runtimeType), [
        PisanoOpenedEvent,
        PisanoSendFeedbackEvent,
        PisanoFeedbackQueueStatusEvent,
        PisanoQueuedFeedbackSentEvent,
        PisanoQueuedFeedbackFailedEvent,
        PisanoQueuedFeedbackBlockedEvent,
        PisanoFeedbackQueueStatusEvent,
      ]);
      final PisanoQueuedSubmission queued =
          feedback.eventsOf<PisanoSendFeedbackEvent>().single.submission
              as PisanoQueuedSubmission;
      expect(queued.submissionId, 'submission-1');
      expect(queued.flowName, 'Queued flow');
      final PisanoQueuedFeedbackSentEvent sent = feedback
          .eventsOf<PisanoQueuedFeedbackSentEvent>()
          .single;
      expect(sent.feedbackId, 'feedback-q');
      final PisanoQueuedFeedbackFailedEvent failed = feedback
          .eventsOf<PisanoQueuedFeedbackFailedEvent>()
          .single;
      expect(failed.outcome, PisanoQueueFailureOutcome.unknown);
      expect(failed.httpStatus, isNull);
      final PisanoQueuedFeedbackBlockedEvent blocked = feedback
          .eventsOf<PisanoQueuedFeedbackBlockedEvent>()
          .single;
      expect(blocked.reason, PisanoQueueBlockReason.captcha);
      expect(blocked.retriesExhausted, isTrue);
      expect(blocked.httpStatus, 403);
      expect(blocked.apiCode, '13038');
      final List<PisanoFeedbackQueueStatusEvent> statuses = feedback
          .eventsOf<PisanoFeedbackQueueStatusEvent>();
      expect(statuses.first.inProgress, isTrue);
      expect(statuses.last.blockedCount, 1);
      expect(statuses.last.inProgress, isFalse);
      final PisanoShowResult result = await feedback.closeByHost(survey);
      expect(
        (result as PisanoShowCompleted).submission,
        isA<PisanoQueuedSubmission>(),
      );
    });
  });

  group('trust', () {
    testWidgets(
      'envelopes without the session token are dropped, even when posted '
      'straight to the native bridge',
      (WidgetTester tester) async {
        final String forged = js(
          js({
            'token': _forgedToken,
            'data': js(appLoaded(channelId: 'forged-token')),
          }),
        );
        final String bare = js(js(appLoaded(channelId: 'forged-bare')));
        final (host, feedback, survey) = await open(
          tester,
          fixturePage(
            script: onBridgeReady('''
if (window.PisanoBridge) {
  PisanoBridge.postMessage($forged);
  PisanoBridge.postMessage($bare);
}
if (window.chrome && window.chrome.webview) {
  window.chrome.webview.postMessage($forged);
  window.chrome.webview.postMessage($bare);
}
${after(300, post(appLoaded(channelId: 'genuine')))}
'''),
          ),
        );

        await feedback.waitForEvent<PisanoOpenedEvent>();
        await host.waitWhile(const Duration(milliseconds: 300));

        expect(
          feedback.eventsOf<PisanoOpenedEvent>().single.channelId,
          'genuine',
        );
        expect(
          logger.count('message dropped untrusted'),
          greaterThanOrEqualTo(2),
        );
        await feedback.closeByHost(survey);
      },
    );

    testWidgets('messages from a same-origin iframe never reach the host', (
      WidgetTester tester,
    ) async {
      final String forged = js(
        js({
          'token': _forgedToken,
          'data': js(appLoaded(channelId: 'frame-bridge')),
        }),
      );
      server.page(
        '/frame',
        fixturePage(
          script:
              '''
whenReady(window.parent, function () {
  window.parent.postMessage(${js(js(appLoaded(channelId: 'frame-to-parent')))}, '*');
  window.postMessage(${js(js(appLoaded(channelId: 'frame-to-self')))}, '*');
  if (window.PisanoBridge) {
    PisanoBridge.postMessage($forged);
  }
  if (window.chrome && window.chrome.webview) {
    window.chrome.webview.postMessage($forged);
  }
  ${after(300, "window.parent.postMessage('fixture-frame-done', '*');")}
});
''',
        ),
      );
      final (host, feedback, survey) = await open(
        tester,
        fixturePage(
          body: '<iframe src="/frame"></iframe>',
          script: forwardFrameMessages(
            'fixture-frame-done',
            after(200, post(appLoaded(channelId: 'genuine'))),
          ),
        ),
      );

      await feedback.waitForEvent<PisanoOpenedEvent>();
      await host.waitWhile(const Duration(milliseconds: 300));

      expect(server.requestsTo('/frame'), hasLength(1));
      expect(
        feedback.eventsOf<PisanoOpenedEvent>().single.channelId,
        'genuine',
      );
      expect(feedback.events, hasLength(1));
      await feedback.closeByHost(survey);
    });
  });

  group('installation', () {
    testWidgets('a message posted a second after load, without waiting for the '
        'bridge, is received', (WidgetTester tester) async {
      final (_, feedback, survey) = await open(
        tester,
        fixturePage(
          script:
              "window.addEventListener('load', function () {\n"
              '${after(1000, post(appLoaded(channelId: 'timed')))}\n'
              '});',
        ),
      );

      final PisanoOpenedEvent opened = await feedback
          .waitForEvent<PisanoOpenedEvent>();

      expect(opened.channelId, 'timed');
      await feedback.closeByHost(survey);
    });

    testWidgets('a message posted from an inline head script is received', (
      WidgetTester tester,
    ) async {
      final (_, feedback, survey) = await open(
        tester,
        fixturePage(
          head: '<script>${post(appLoaded(channelId: 'early'))}</script>',
          script: '',
        ),
      );

      final PisanoOpenedEvent opened = await feedback
          .waitForEvent<PisanoOpenedEvent>();

      expect(opened.channelId, 'early');
      await feedback.closeByHost(survey);
    });

    testWidgets('the bridge is installed again after an allowlisted navigation '
        'replaces the page', (WidgetTester tester) async {
      server.page(
        '/web_feedback/next',
        fixturePage(script: onBridgeReady(post(custom('PSN_FIXTURE_NEXT')))),
      );
      final (_, feedback, survey) = await open(
        tester,
        fixturePage(
          script: onBridgeReady(
            '${post(appLoaded())}\n'
            '${after(200, "location.href = '/web_feedback/next';")}',
          ),
        ),
      );

      await feedback.waitForCustom('PSN_FIXTURE_NEXT');

      expect(server.requestsTo('/web_feedback/next'), hasLength(1));
      expect(feedback.eventsOf<PisanoExternalNavigationEvent>(), isEmpty);
      expect(feedback.eventsOf<PisanoOpenedEvent>(), hasLength(1));
      await feedback.closeByHost(survey);
    });
  });
}
