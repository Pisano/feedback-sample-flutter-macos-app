import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

const Duration defaultWait = Duration(seconds: 20);
const Duration _step = Duration(milliseconds: 50);
const Key _hostKey = ValueKey<String>('integration-host');

final class Pending<T> {
  Pending(Future<T> future) {
    unawaited(
      future.then<void>(
        (T value) {
          _value = value;
          _done = true;
        },
        onError: (Object error, StackTrace stackTrace) {
          _error = error;
          _stackTrace = stackTrace;
          _done = true;
        },
      ),
    );
  }

  T? _value;
  Object? _error;
  StackTrace? _stackTrace;
  bool _done = false;

  bool get isDone => _done;

  T get value {
    final Object? error = _error;
    if (error != null) {
      Error.throwWithStackTrace(error, _stackTrace!);
    }
    return _value as T;
  }
}

final class TimedEvent {
  const TimedEvent(this.event, this.at);

  final PisanoEvent event;
  final Duration at;
}

final class IntegrationHost {
  IntegrationHost._(this.tester);

  final WidgetTester tester;
  final Stopwatch clock = Stopwatch()..start();

  static Future<IntegrationHost> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox.expand(key: _hostKey)),
      ),
    );
    return IntegrationHost._(tester);
  }

  BuildContext get context => tester.element(find.byKey(_hostKey));

  Size get windowSize =>
      tester.view.physicalSize / tester.view.devicePixelRatio;

  FeedbackUnderTest feedback(PisanoConfig config) {
    final FeedbackUnderTest feedback = FeedbackUnderTest._(
      this,
      PisanoFeedback(config: config),
    );
    addTearDown(feedback._abandon);
    return feedback;
  }

  Future<void> waitFor(
    bool Function() condition,
    String description, {
    Duration timeout = defaultWait,
  }) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    while (!condition()) {
      if (stopwatch.elapsed > timeout) {
        fail('Timed out after ${timeout.inSeconds} s waiting for $description');
      }
      await tester.pump(_step);
    }
  }

  Future<void> waitForWidget(Finder finder, {Duration timeout = defaultWait}) {
    return waitFor(
      () => finder.evaluate().isNotEmpty,
      finder.describeMatch(Plurality.one),
      timeout: timeout,
    );
  }

  Future<void> waitWhile(Duration duration) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    while (stopwatch.elapsed < duration) {
      await tester.pump(_step);
    }
  }

  Future<T> settle<T>(
    Future<T> future,
    String description, {
    Duration timeout = defaultWait,
  }) async {
    final Pending<T> pending = Pending<T>(future);
    await waitFor(() => pending.isDone, description, timeout: timeout);
    return pending.value;
  }
}

final class RunningSurvey {
  RunningSurvey._(this.future) : _pending = Pending<PisanoShowResult>(future);

  final Future<PisanoShowResult> future;
  final Pending<PisanoShowResult> _pending;

  bool get isDone => _pending.isDone;

  PisanoShowResult get result => _pending.value;
}

final class FeedbackUnderTest {
  FeedbackUnderTest._(this._host, this.pisano) {
    _subscription = pisano.events.listen(
      (PisanoEvent event) =>
          timedEvents.add(TimedEvent(event, _host.clock.elapsed)),
      onDone: () => eventsClosed = true,
    );
  }

  final IntegrationHost _host;
  final PisanoFeedback pisano;
  final List<TimedEvent> timedEvents = [];
  late final StreamSubscription<PisanoEvent> _subscription;
  bool eventsClosed = false;
  bool _disposed = false;

  List<PisanoEvent> get events => [
    for (final TimedEvent timed in timedEvents) timed.event,
  ];

  List<T> eventsOf<T extends PisanoEvent>() => events.whereType<T>().toList();

  RunningSurvey show(PisanoSurveyRequest request) {
    return RunningSurvey._(pisano.show(_host.context, request: request));
  }

  Future<T> waitForEvent<T extends PisanoEvent>({
    bool Function(T event)? where,
    Duration timeout = defaultWait,
  }) async {
    bool matches(T event) => where == null || where(event);
    await _host.waitFor(
      () => eventsOf<T>().any(matches),
      'a $T event',
      timeout: timeout,
    );
    return eventsOf<T>().firstWhere(matches);
  }

  Future<PisanoCustomEvent> waitForCustom(
    String type, {
    Duration timeout = defaultWait,
  }) {
    return waitForEvent<PisanoCustomEvent>(
      where: (PisanoCustomEvent event) => event.type == type,
      timeout: timeout,
    );
  }

  Duration timeOf(PisanoEvent event) {
    return timedEvents
        .firstWhere((TimedEvent timed) => timed.event == event)
        .at;
  }

  Future<PisanoShowResult> finish(
    RunningSurvey survey, {
    Duration timeout = defaultWait,
  }) async {
    await _host.waitFor(
      () => survey.isDone,
      'the survey to close',
      timeout: timeout,
    );
    return survey.result;
  }

  Future<PisanoShowResult> closeByHost(RunningSurvey survey) async {
    await _host.settle(pisano.close(), 'the host close');
    return finish(survey);
  }

  Future<void> dispose() async {
    _disposed = true;
    await _host.settle(pisano.dispose(), 'the dispose');
    await _subscription.cancel();
  }

  void _abandon() {
    if (!_disposed) {
      _disposed = true;
      unawaited(pisano.dispose());
      unawaited(_subscription.cancel());
    }
  }
}
