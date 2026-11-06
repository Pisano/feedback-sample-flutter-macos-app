import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef FixtureHandler =
    Future<void> Function(HttpRequest request, RecordedRequest recorded);

final class RecordedRequest {
  const RecordedRequest({
    required this.method,
    required this.uri,
    required this.body,
    required this.cookies,
  });

  final String method;
  final Uri uri;
  final String body;
  final Map<String, String> cookies;

  String get path => uri.path;

  Map<String, String> get query => uri.queryParameters;
}

final class FixtureServer {
  FixtureServer._(this._server) {
    _server.listen((HttpRequest request) => unawaited(_handle(request)));
  }

  static const String host = '127.0.0.1';
  static const String _frameOptionsHeader = 'x-frame-options';

  final HttpServer _server;
  final Map<String, FixtureHandler> _routes = {};
  final List<RecordedRequest> requests = [];

  static Future<FixtureServer> start({int port = 0}) async {
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      port,
    );
    server.defaultResponseHeaders.removeAll(_frameOptionsHeader);
    return FixtureServer._(server);
  }

  static Future<int> unusedPort() async {
    final ServerSocket socket = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final int port = socket.port;
    await socket.close();
    return port;
  }

  int get port => _server.port;

  String get origin => 'http://$host:$port';

  Uri uri(String path, [Map<String, String>? query]) {
    return Uri(
      scheme: 'http',
      host: host,
      port: port,
      path: path,
      queryParameters: query,
    );
  }

  List<RecordedRequest> requestsTo(String path) => [
    for (final RecordedRequest request in requests)
      if (request.path == path) request,
  ];

  void route(String path, FixtureHandler handler) {
    _routes[path] = handler;
  }

  void page(String path, String html) {
    route(
      path,
      (HttpRequest request, RecordedRequest recorded) =>
          sendHtml(request, html),
    );
  }

  void pages(String path, String Function(RecordedRequest recorded) html) {
    route(
      path,
      (HttpRequest request, RecordedRequest recorded) =>
          sendHtml(request, html(recorded)),
    );
  }

  void nodePages(String path, Map<String, String> pagesByNode) {
    route(path, (HttpRequest request, RecordedRequest recorded) async {
      final String? html = pagesByNode[recorded.query['node_id']];
      if (html == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      } else {
        await sendHtml(request, html);
      }
    });
  }

  void json(String path, Object? body, {int status = HttpStatus.ok}) {
    route(
      path,
      (HttpRequest request, RecordedRequest recorded) =>
          sendJson(request, body, status: status),
    );
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final String body = await utf8.decoder.bind(request).join();
    final RecordedRequest recorded = RecordedRequest(
      method: request.method,
      uri: request.uri,
      body: body,
      cookies: {
        for (final Cookie cookie in request.cookies) cookie.name: cookie.value,
      },
    );
    requests.add(recorded);
    final FixtureHandler? handler = _routes[request.uri.path];
    try {
      if (handler == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      } else {
        await handler(request, recorded);
      }
    } on Object {
      await request.response.close().catchError((Object _) {});
    }
  }
}

Future<void> sendHtml(
  HttpRequest request,
  String html, {
  int status = HttpStatus.ok,
  List<Cookie> cookies = const [],
}) async {
  request.response
    ..statusCode = status
    ..headers.contentType = ContentType.html
    ..headers.set(HttpHeaders.cacheControlHeader, 'no-store');
  request.response.cookies.addAll(cookies);
  request.response.write(html);
  await request.response.close();
}

Future<void> sendJson(
  HttpRequest request,
  Object? body, {
  int status = HttpStatus.ok,
}) async {
  request.response
    ..statusCode = status
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));
  await request.response.close();
}

Future<void> redirect(HttpRequest request, Uri location) async {
  request.response
    ..statusCode = HttpStatus.found
    ..headers.set(HttpHeaders.locationHeader, location.toString());
  await request.response.close();
}

Future<void> dropConnection(HttpRequest request) async {
  final Socket socket = await request.response.detachSocket(
    writeHeaders: false,
  );
  socket.destroy();
}
