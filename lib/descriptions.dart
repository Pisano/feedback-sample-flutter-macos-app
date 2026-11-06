import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

String describeEvent(PisanoEvent event) {
  return switch (event) {
    PisanoOpenedEvent(:final channelName) => 'opened ${channelName ?? '-'}',
    PisanoSendFeedbackEvent(:final submission) =>
      'sendFeedback ${describeSubmission(submission)}',
    PisanoClosedEvent(:final reason) => 'closed ${reason.name}',
    PisanoOutsideEvent() => 'outside',
    PisanoRedirectToStoreEvent(:final submission) =>
      'redirectToStore ${describeSubmission(submission)}',
    PisanoExternalNavigationEvent(:final uri) =>
      'externalNavigation ${uri.scheme}://${uri.host}',
    PisanoQueuedFeedbackSentEvent(:final submissionId, :final feedbackId) =>
      'queuedFeedbackSent submission $submissionId feedback $feedbackId',
    PisanoQueuedFeedbackFailedEvent(:final submissionId, :final outcome) =>
      'queuedFeedbackFailed submission $submissionId ${outcome?.name ?? '-'}',
    PisanoQueuedFeedbackBlockedEvent(:final submissionId, :final reason) =>
      'queuedFeedbackBlocked submission $submissionId ${reason?.name ?? '-'}',
    PisanoFeedbackQueueStatusEvent(
      :final pendingCount,
      :final blockedCount,
      :final inProgress,
    ) =>
      'queueStatus pending $pendingCount blocked $blockedCount '
          'inProgress $inProgress',
    PisanoCustomEvent(:final type) => 'custom $type',
  };
}

String describeSubmission(PisanoSubmission submission) {
  return switch (submission) {
    PisanoSentSubmission(:final feedbackId) => 'sent feedback $feedbackId',
    PisanoQueuedSubmission(:final submissionId) =>
      'queued submission $submissionId',
  };
}

String describeResult(PisanoShowResult result) {
  return switch (result) {
    PisanoShowCompleted(:final submission) =>
      'completed ${describeSubmission(submission)}',
    PisanoShowDismissed() => 'dismissed',
    PisanoShowAlreadyOpen() => 'alreadyOpen',
    PisanoShowNotShown(:final reason) =>
      'notShown ${describeNotShownReason(reason)}',
    PisanoShowFailed(:final error) => 'failed ${describeError(error)}',
  };
}

String describeError(PisanoError error) {
  return switch (error) {
    PisanoInvalidConfigurationError(:final message) =>
      'invalidConfiguration: $message',
    PisanoUnsupportedPlatformError(:final platform) =>
      'unsupportedPlatform $platform',
    PisanoWebViewCreationFailedError() => 'webViewCreationFailed',
    PisanoLoadFailedError(:final errorCode, :final description) =>
      'loadFailed $errorCode ${description ?? ''}',
    PisanoTimeoutError(:final timeout) =>
      'timeout after ${timeout.inSeconds} s',
    PisanoNetworkError(:final endpoint, :final timedOut) =>
      '${endpoint.name} ${timedOut ? 'timed out' : 'network error'}',
    PisanoApiError(
      :final endpoint,
      :final httpStatus,
      :final apiCode,
      :final message,
    ) =>
      '${endpoint.name} http $httpStatus code ${apiCode ?? '-'}'
          '${message == null ? '' : ': $message'}',
    PisanoInvalidResponseError(:final endpoint, :final description) =>
      '${endpoint.name} invalid response: $description',
  };
}

String describeNotShownReason(PisanoNotShownReason reason) {
  return switch (reason) {
    PisanoChannelPassive() => 'channel passive',
    PisanoChannelQuotaExceeded() => 'channel quota exceeded',
    PisanoPreventMultipleFeedback() => 'prevent multiple feedback',
    PisanoWidgetHiddenOther(:final types) =>
      types.isEmpty ? 'widget hidden' : 'widget hidden ${types.join(', ')}',
  };
}
