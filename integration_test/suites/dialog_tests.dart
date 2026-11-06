import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

import '../support/fixture_pages.dart';
import '../support/fixture_server.dart';
import '../support/integration_host.dart';

const String _surveyPath = '/web_feedback';
const PisanoSurveyRequest _request = PisanoSurveyRequest.node(
  nodeId: 'fixture',
);
const Size _dialogSize = Size(440, 400);

final String _viewportPage = fixturePage(
  script: onBridgeReady('''
function reportSize() {
  pisanoPost({
    type: 'PSN_FIXTURE_VIEWPORT',
    width: window.innerWidth,
    height: window.innerHeight
  });
}
window.addEventListener('resize', reportSize);
${post(appLoaded())}
reportSize();
'''),
);

final String _tickingPage = fixturePage(
  script: onBridgeReady('''
${post(appLoaded())}
var tick = 0;
setInterval(function () {
  tick += 1;
  fetch('/tick?n=' + tick, { cache: 'no-store' }).catch(function () {});
}, 100);
'''),
);

final String _focusPage = fixturePage(
  body: '<input id="first"><input id="second">',
  script: onBridgeReady('''
${post(appLoaded())}
var reported = null;
setInterval(function () {
  var active = document.activeElement;
  var id = active && active.id ? active.id : 'none';
  if (id !== reported) {
    reported = id;
    pisanoPost({ type: 'PSN_FIXTURE_FOCUS', active: id });
  }
}, 50);
'''),
);

void runDialogTests() {
  late FixtureServer server;

  setUp(() async {
    server = await FixtureServer.start();
    server.page(_surveyPath, appLoadedPage());
    server.route('/tick', (request, recorded) => sendHtml(request, ''));
  });

  tearDown(() => server.close());

  PisanoConfig config({
    bool barrierDismissible = false,
    bool escapeDismissible = false,
    bool dialogResizable = false,
    PisanoDialogPosition dialogPosition = PisanoDialogPosition.center,
    PisanoDialogHeader? header,
  }) {
    return PisanoConfig(
      feedbackUrl: server.uri(_surveyPath),
      dialogSize: _dialogSize,
      dialogPosition: dialogPosition,
      dialogResizable: dialogResizable,
      minDialogSize: const Size(400, 360),
      header: header,
      barrierDismissible: barrierDismissible,
      escapeDismissible: escapeDismissible,
    );
  }

  Future<(IntegrationHost, FeedbackUnderTest, RunningSurvey)> openSurvey(
    WidgetTester tester,
    PisanoConfig withConfig,
  ) async {
    final IntegrationHost host = await IntegrationHost.pump(tester);
    final FeedbackUnderTest feedback = host.feedback(withConfig);
    final RunningSurvey survey = feedback.show(_request);
    await feedback.waitForEvent<PisanoOpenedEvent>();
    return (host, feedback, survey);
  }

  Matcher viewport(Size size) {
    return predicate<PisanoCustomEvent>((PisanoCustomEvent event) {
      final Object? width = event.payload['width'];
      final Object? height = event.payload['height'];
      return width is num &&
          height is num &&
          (width - size.width).abs() <= 1 &&
          (height - size.height).abs() <= 1;
    }, 'a viewport of $size');
  }

  Future<void> waitForViewport(FeedbackUnderTest feedback, Size size) async {
    await feedback.waitForEvent<PisanoCustomEvent>(
      where: (PisanoCustomEvent event) =>
          event.type == 'PSN_FIXTURE_VIEWPORT' &&
          viewport(size).matches(event, {}),
    );
  }

  group('closing', () {
    testWidgets('the SDK close button closes the survey as closedByUser', (
      WidgetTester tester,
    ) async {
      final (_, feedback, survey) = await openSurvey(tester, config());

      await tester.tap(find.byTooltip('Close'));
      final PisanoShowResult result = await feedback.finish(survey);

      expect(result, isA<PisanoShowDismissed>());
      expect(
        feedback.eventsOf<PisanoClosedEvent>().single.reason,
        PisanoCloseReason.closedByUser,
      );
    });

    testWidgets('Esc closes the survey only when escapeDismissible is on', (
      WidgetTester tester,
    ) async {
      final (host, quiet, quietSurvey) = await openSurvey(tester, config());
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await host.waitWhile(const Duration(milliseconds: 500));
      expect(quietSurvey.isDone, isFalse);
      await quiet.closeByHost(quietSurvey);

      final FeedbackUnderTest feedback = host.feedback(
        config(escapeDismissible: true),
      );
      final RunningSurvey survey = feedback.show(_request);
      await feedback.waitForEvent<PisanoOpenedEvent>();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await feedback.finish(survey);

      expect(
        feedback.eventsOf<PisanoClosedEvent>().single.reason,
        PisanoCloseReason.closedByUser,
      );
    });

    testWidgets(
      'an outside click closes the survey only when barrierDismissible is on',
      (WidgetTester tester) async {
        final (host, quiet, quietSurvey) = await openSurvey(tester, config());
        await tester.tapAt(const Offset(8, 8));
        await host.waitWhile(const Duration(milliseconds: 500));
        expect(quietSurvey.isDone, isFalse);
        expect(quiet.eventsOf<PisanoOutsideEvent>(), isEmpty);
        await quiet.closeByHost(quietSurvey);

        final FeedbackUnderTest feedback = host.feedback(
          config(barrierDismissible: true),
        );
        final RunningSurvey survey = feedback.show(_request);
        await feedback.waitForEvent<PisanoOpenedEvent>();
        await tester.tapAt(const Offset(8, 8));
        await feedback.finish(survey);

        expect(feedback.eventsOf<PisanoOutsideEvent>(), hasLength(1));
        expect(
          feedback.eventsOf<PisanoClosedEvent>().single.reason,
          PisanoCloseReason.closedByUser,
        );
      },
    );
  });

  group('lifecycle', () {
    testWidgets(
      'a second show while a survey is open returns alreadyOpen and leaves '
      'it open',
      (WidgetTester tester) async {
        final (host, feedback, survey) = await openSurvey(tester, config());

        final PisanoShowResult second = await host.settle(
          feedback.pisano.show(host.context, request: _request),
          'the second show',
        );

        expect(second, isA<PisanoShowAlreadyOpen>());
        expect(survey.isDone, isFalse);
        expect(server.requestsTo(_surveyPath), hasLength(1));
        expect(find.byTooltip('Close'), findsOneWidget);
        await feedback.closeByHost(survey);
      },
    );

    testWidgets(
      'dispose while a survey is open closes it as closedByHost and ends '
      'the events stream',
      (WidgetTester tester) async {
        final (host, feedback, survey) = await openSurvey(tester, config());

        await feedback.dispose();
        final PisanoShowResult result = await feedback.finish(survey);

        expect(result, isA<PisanoShowDismissed>());
        expect(
          feedback.eventsOf<PisanoClosedEvent>().single.reason,
          PisanoCloseReason.closedByHost,
        );
        expect(feedback.eventsClosed, isTrue);
        expect(find.byTooltip('Close'), findsNothing);
        expect(
          () => feedback.pisano.show(host.context, request: _request),
          throwsStateError,
        );
      },
    );

    testWidgets('page scripts stop once the survey has closed', (
      WidgetTester tester,
    ) async {
      server.page(_surveyPath, _tickingPage);
      final (host, feedback, survey) = await openSurvey(tester, config());
      await host.waitFor(
        () => server.requestsTo('/tick').length >= 3,
        'the page to tick',
      );

      await feedback.closeByHost(survey);
      await host.waitWhile(const Duration(milliseconds: 500));
      final int ticksAfterClose = server.requestsTo('/tick').length;
      await host.waitWhile(const Duration(milliseconds: 1500));

      expect(server.requestsTo('/tick'), hasLength(ticksAfterClose));
    });

    testWidgets('surveys open one after another on the same instance', (
      WidgetTester tester,
    ) async {
      final (host, feedback, first) = await openSurvey(tester, config());
      await feedback.closeByHost(first);

      final RunningSurvey second = feedback.show(_request);
      await host.waitFor(
        () => feedback.eventsOf<PisanoOpenedEvent>().length == 2,
        'the second survey to open',
      );
      await feedback.closeByHost(second);

      expect(server.requestsTo(_surveyPath), hasLength(2));
      expect(feedback.eventsOf<PisanoClosedEvent>(), hasLength(2));
    });
  });

  group('keyboard', () {
    testWidgets(
      'Tab enters the survey at its first field, the next Tab leaves it, '
      'and Shift+Tab enters it at its last field',
      (WidgetTester tester) async {
        server.page(_surveyPath, _focusPage);
        final (_, feedback, survey) = await openSurvey(
          tester,
          config(header: const PisanoDialogHeader(title: 'Fixture header')),
        );
        await feedback.waitForCustom('PSN_FIXTURE_FOCUS');
        bool focusedField(PisanoCustomEvent event, String id) =>
            event.type == 'PSN_FIXTURE_FOCUS' && event.payload['active'] == id;

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await feedback.waitForEvent<PisanoCustomEvent>(
          where: (PisanoCustomEvent event) => focusedField(event, 'first'),
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump(const Duration(milliseconds: 200));
        final String? afterLeaving =
            FocusManager.instance.primaryFocus?.debugLabel;
        expect(afterLeaving, isNot(startsWith('Pisano survey')));

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await feedback.waitForEvent<PisanoCustomEvent>(
          where: (PisanoCustomEvent event) => focusedField(event, 'second'),
        );

        await feedback.closeByHost(survey);
      },
      skip: defaultTargetPlatform != TargetPlatform.macOS,
    );
  });

  group('layout', () {
    testWidgets('the page viewport has the dialog size', (
      WidgetTester tester,
    ) async {
      server.page(_surveyPath, _viewportPage);
      final (_, feedback, survey) = await openSurvey(tester, config());

      await waitForViewport(feedback, _dialogSize);

      await feedback.closeByHost(survey);
    });

    testWidgets('the header bar takes its height from the page viewport', (
      WidgetTester tester,
    ) async {
      server.page(_surveyPath, _viewportPage);
      final (_, feedback, survey) = await openSurvey(
        tester,
        config(
          header: const PisanoDialogHeader(title: 'Fixture header', height: 60),
        ),
      );

      await waitForViewport(
        feedback,
        Size(_dialogSize.width, _dialogSize.height - 60),
      );

      expect(find.text('Fixture header'), findsOneWidget);
      await feedback.closeByHost(survey);
    });

    testWidgets('dragging a corner resizes the page viewport', (
      WidgetTester tester,
    ) async {
      server.page(_surveyPath, _viewportPage);
      final (host, feedback, survey) = await openSurvey(
        tester,
        config(dialogResizable: true),
      );
      await waitForViewport(feedback, _dialogSize);
      final Offset center = host.windowSize.center(Offset.zero);
      final Offset corner =
          center +
          Offset(_dialogSize.width / 2 + 5, _dialogSize.height / 2 + 5);

      await tester.dragFrom(
        corner,
        const Offset(20, 15),
        kind: PointerDeviceKind.mouse,
      );
      await waitForViewport(
        feedback,
        Size(_dialogSize.width + 40, _dialogSize.height + 30),
      );

      await tester.dragFrom(
        corner + const Offset(20, 15),
        const Offset(-200, -200),
        kind: PointerDeviceKind.mouse,
      );
      await waitForViewport(feedback, const Size(400, 360));

      await feedback.closeByHost(survey);
    });

    for (final (PisanoDialogPosition position, Offset outward) in [
      (PisanoDialogPosition.topLeft, const Offset(1, 1)),
      (PisanoDialogPosition.topRight, const Offset(-1, 1)),
      (PisanoDialogPosition.bottomLeft, const Offset(1, -1)),
      (PisanoDialogPosition.bottomRight, const Offset(-1, -1)),
    ]) {
      testWidgets(
        'a dialog at ${position.name} resizes from its free corner and the '
        'page follows',
        (WidgetTester tester) async {
          server.page(_surveyPath, _viewportPage);
          final (host, feedback, survey) = await openSurvey(
            tester,
            config(dialogResizable: true, dialogPosition: position),
          );
          await waitForViewport(feedback, _dialogSize);
          const double windowMargin = 16;
          final Size window = host.windowSize;
          final Offset freeCorner = Offset(
            outward.dx > 0
                ? windowMargin + _dialogSize.width
                : window.width - windowMargin - _dialogSize.width,
            outward.dy > 0
                ? windowMargin + _dialogSize.height
                : window.height - windowMargin - _dialogSize.height,
          );

          await tester.dragFrom(
            freeCorner + outward * 5,
            Offset(outward.dx * 20, outward.dy * 15),
            kind: PointerDeviceKind.mouse,
          );
          await waitForViewport(
            feedback,
            Size(_dialogSize.width + 20, _dialogSize.height + 15),
          );

          await feedback.closeByHost(survey);
        },
      );
    }
  });
}
