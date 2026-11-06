import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

import '../support/fixture_pages.dart';
import '../support/fixture_server.dart';
import '../support/integration_host.dart';
import '../support/recording_logger.dart';

const String _detailPath = '/public/v1/desktop_sdks/code/detail';
const String _triggerPath = '/public/v1/desktop_sdks/code/trigger';
const String _surveyPath = '/web_feedback';
const String _applicationId = 'fixture-application-id';
const String _accessKey = 'fixture-access-key';
const String _code = 'fixture-channel-code';
const String _windowsBundleId = 'Fixture.Desktop';
const String _macosBundleId =
    'com.example.pisanoFeedbackDesktopFlutterSdkExample';
const String _encodedResponses = 'eyJxMSI6ImEifQ==+/%';

const PisanoSurveyRequest _request = PisanoSurveyRequest(
  customer: PisanoCustomer(
    externalId: 'crm-7',
    name: 'Fixture Person',
    email: 'person@example.com',
    customAttrs: {'plan': 'pro', 'seats': 3},
  ),
  payload: {'nps': '9'},
  language: 'tr',
);

Map<String, Object?> _detail({String status = 'active'}) {
  return {
    'id': 1,
    'node_id': 'node-api',
    'channel': {'status': status, 'name': 'Fixture channel'},
  };
}

Map<String, Object?> _trigger({
  bool hideWidget = false,
  List<String> hideWidgetTypes = const [],
}) {
  return {
    'flow_id': 'flow-api',
    'customer_id': 'customer-api',
    'payload': _encodedResponses,
    'hide_widget': hideWidget,
    'hide_widget_type': hideWidgetTypes,
  };
}

void runApiFlowTests() {
  late FixtureServer api;
  late FixtureServer web;
  late RecordingLogger logger;

  setUp(() async {
    api = await FixtureServer.start();
    web = await FixtureServer.start();
    web.page(_surveyPath, appLoadedPage(channelId: 'api-channel'));
    logger = RecordingLogger();
  });

  tearDown(() async {
    await api.close();
    await web.close();
  });

  PisanoConfig config() {
    return PisanoConfig(
      feedbackUrl: web.uri(_surveyPath),
      api: PisanoApiConfig(
        apiUrl: Uri.parse(api.origin),
        applicationId: _applicationId,
        accessKey: _accessKey,
        code: _code,
        windowsBundleId: _windowsBundleId,
      ),
      requestTimeout: const Duration(seconds: 5),
      logger: logger,
    );
  }

  Map<String, String> channelAccess() {
    final bool macos = defaultTargetPlatform == TargetPlatform.macOS;
    return {
      'app_id': _applicationId,
      'access_key': _accessKey,
      'code': _code,
      'platform_id': macos ? 'macos' : 'windows',
      'bundle_id': macos ? _macosBundleId : _windowsBundleId,
    };
  }

  void expectNoSecretsLogged() {
    for (final String secret in [
      _applicationId,
      _accessKey,
      _code,
      'crm-7',
      'Fixture Person',
      'person@example.com',
      'customer-api',
      _encodedResponses,
      'nps',
      api.origin,
      web.origin,
    ]) {
      expect(logger.mentions(secret), isFalse, reason: secret);
    }
  }

  Future<PisanoShowResult> showWithoutDialog(
    IntegrationHost host,
    FeedbackUnderTest feedback,
  ) async {
    final PisanoShowResult result = await host.settle(
      feedback.pisano.show(host.context, request: _request),
      'show',
    );
    expect(find.text('Loading survey'), findsNothing);
    expect(find.byTooltip('Close'), findsNothing);
    expect(web.requests, isEmpty);
    expect(feedback.events, isEmpty);
    return result;
  }

  testWidgets(
    'detail and trigger resolve the survey, which opens with the URL they '
    'build',
    (WidgetTester tester) async {
      api.json(_detailPath, _detail());
      api.json(_triggerPath, _trigger());
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(config());

      final RunningSurvey survey = feedback.show(_request);
      final PisanoOpenedEvent opened = await feedback
          .waitForEvent<PisanoOpenedEvent>();

      expect(opened.channelId, 'api-channel');
      final RecordedRequest detail = api.requestsTo(_detailPath).single;
      expect(detail.method, 'GET');
      expect(detail.query, channelAccess());
      expect(detail.body, isEmpty);
      final RecordedRequest trigger = api.requestsTo(_triggerPath).single;
      expect(trigger.method, 'POST');
      expect(trigger.query, isEmpty);
      expect(jsonDecode(trigger.body), {
        ...channelAccess(),
        'customer': {
          'external_id': 'crm-7',
          'name': 'Fixture Person',
          'email': 'person@example.com',
          'custom_attrs': {'plan': 'pro', 'seats': 3},
        },
        'payload': {'nps': '9'},
      });
      expect(web.requestsTo(_surveyPath).single.query, {
        'node_id': 'node-api',
        'flow_id': 'flow-api',
        'creator_id': 'customer-api',
        'responses': _encodedResponses,
        'lang': 'tr',
      });
      expect(
        logger.messages,
        containsAllInOrder([
          'detail request',
          'detail ok',
          'trigger request',
          'trigger ok',
          'state loading',
          'state content',
        ]),
      );
      final PisanoShowResult result = await feedback.closeByHost(survey);
      expect(result, isA<PisanoShowDismissed>());
      expectNoSecretsLogged();
    },
  );

  testWidgets(
    'a passive channel is not shown, sends no trigger and opens no dialog',
    (WidgetTester tester) async {
      api.json(_detailPath, _detail(status: 'passive'));
      api.json(_triggerPath, _trigger());
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(config());

      final PisanoShowResult result = await showWithoutDialog(host, feedback);

      expect(
        (result as PisanoShowNotShown).reason,
        isA<PisanoChannelPassive>(),
      );
      expect(api.requestsTo(_triggerPath), isEmpty);
    },
  );

  testWidgets('a hidden widget is not shown and reports the typed reason', (
    WidgetTester tester,
  ) async {
    api.json(_detailPath, _detail());
    api.json(
      _triggerPath,
      _trigger(
        hideWidget: true,
        hideWidgetTypes: [
          'PREVENT_MULTIPLE_FEEDBACK',
          'channel_quota_exceeded',
        ],
      ),
    );
    final IntegrationHost host = await IntegrationHost.pump(tester);
    final FeedbackUnderTest feedback = host.feedback(config());

    final PisanoShowResult result = await showWithoutDialog(host, feedback);

    final PisanoNotShownReason reason = (result as PisanoShowNotShown).reason;
    expect(reason, isA<PisanoPreventMultipleFeedback>());
    expect((reason as PisanoWidgetHidden).types, [
      'PREVENT_MULTIPLE_FEEDBACK',
      'channel_quota_exceeded',
    ]);
  });

  testWidgets(
    'an API error ends show with the status, code and server text and opens '
    'no dialog',
    (WidgetTester tester) async {
      api.json(_detailPath, {
        'error_message': 'Requested resource not found!',
        'code': 13002,
        'errors': {
          'message': 'Desktop application not found',
          'access_key': _accessKey,
        },
      }, status: HttpStatus.notFound);
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(config());

      final PisanoShowResult result = await showWithoutDialog(host, feedback);

      final PisanoApiError error =
          (result as PisanoShowFailed).error as PisanoApiError;
      expect(error.endpoint, PisanoApiEndpoint.detail);
      expect(error.httpStatus, HttpStatus.notFound);
      expect(error.apiCode, 13002);
      expect(error.message, 'Desktop application not found');
      expect(api.requestsTo(_triggerPath), isEmpty);
      expect(logger.messages, contains('detail failed http 404 code 13002'));
      expect(logger.mentions('Desktop application not found'), isFalse);
      expectNoSecretsLogged();
    },
  );

  testWidgets(
    'a host close during a slow detail request returns dismissed at once',
    (WidgetTester tester) async {
      api.route(_detailPath, (
        HttpRequest request,
        RecordedRequest recorded,
      ) async {
        await Future<void>.delayed(const Duration(seconds: 4));
        await sendJson(request, _detail());
      });
      final IntegrationHost host = await IntegrationHost.pump(tester);
      final FeedbackUnderTest feedback = host.feedback(config());

      final RunningSurvey survey = feedback.show(_request);
      await host.waitFor(
        () => api.requestsTo(_detailPath).isNotEmpty,
        'the detail request',
      );
      final Stopwatch stopwatch = Stopwatch()..start();
      final PisanoShowResult result = await feedback.closeByHost(survey);

      expect(result, isA<PisanoShowDismissed>());
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(api.requestsTo(_triggerPath), isEmpty);
      expect(web.requests, isEmpty);
      expect(feedback.events, isEmpty);
    },
  );

  testWidgets('an unreachable API ends show with a network error', (
    WidgetTester tester,
  ) async {
    final int port = await FixtureServer.unusedPort();
    final IntegrationHost host = await IntegrationHost.pump(tester);
    final FeedbackUnderTest feedback = host.feedback(
      PisanoConfig(
        feedbackUrl: web.uri(_surveyPath),
        api: PisanoApiConfig(
          apiUrl: Uri.parse('http://${FixtureServer.host}:$port'),
          applicationId: _applicationId,
          accessKey: _accessKey,
          code: _code,
          windowsBundleId: _windowsBundleId,
        ),
        requestTimeout: const Duration(seconds: 10),
        logger: logger,
      ),
    );

    final PisanoShowResult result = await showWithoutDialog(host, feedback);

    final PisanoNetworkError error =
        (result as PisanoShowFailed).error as PisanoNetworkError;
    expect(error.endpoint, PisanoApiEndpoint.detail);
    expect(error.timedOut, isFalse);
  });
}
