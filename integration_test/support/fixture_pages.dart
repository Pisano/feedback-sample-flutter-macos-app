import 'dart:convert';

const String bridgeFlag = '__pisanoBridgeInstalled';

const String _prelude =
    '''
function pisanoPost(message) {
  window.parent.postMessage(
    typeof message === 'string' ? message : JSON.stringify(message),
    '*'
  );
}
function whenReady(target, callback) {
  var startedAt = Date.now();
  (function check() {
    if (target.$bridgeFlag) {
      callback();
    } else if (Date.now() - startedAt < 20000) {
      setTimeout(check, 20);
    }
  })();
}
function whenBridgeReady(callback) {
  whenReady(window, callback);
}
function later(milliseconds, callback) {
  setTimeout(callback, milliseconds);
}
''';

String fixturePage({
  required String script,
  String body = '',
  String head = '',
}) {
  return '''
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<title>Pisano fixture</title>
<script>$_prelude</script>
$head
</head>
<body>
$body
<script>
$script
</script>
</body>
</html>
''';
}

String js(Object? value) => jsonEncode(value);

String post(Map<String, Object?> message) => 'pisanoPost(${js(message)});';

String onBridgeReady(String statements) {
  return 'whenBridgeReady(function () {\n$statements\n});';
}

String after(int milliseconds, String statements) {
  return 'later($milliseconds, function () {\n$statements\n});';
}

Map<String, Object?> appLoaded({
  String channelId = 'channel-fixture',
  String channelName = 'Fixture channel',
}) {
  return {
    'type': 'PSN_APP_LOADED',
    'channel_id': channelId,
    'channel_name': channelName,
  };
}

Map<String, Object?> custom(
  String type, [
  Map<String, Object?> fields = const {},
]) {
  return {'type': type, ...fields};
}

String appLoadedPage({String channelId = 'channel-fixture'}) {
  return fixturePage(
    script: onBridgeReady(post(appLoaded(channelId: channelId))),
  );
}

const String silentPage = '<!doctype html><html><body>Silent</body></html>';

String forwardFrameMessages(String marker, String statements) {
  return '''
window.addEventListener('message', function (event) {
  if (event.data === ${js(marker)}) {
$statements
  }
});
''';
}
