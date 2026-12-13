import 'dart:async';
import 'dart:io';

import 'package:clean_gallery/platform/android/github_release_checker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  late List<HttpRequest> seen;
  late List<Map<String, List<String>>> headers;

  /// Starts a server answering every request with [handler].
  Future<GithubReleaseChecker> serve(
    FutureOr<void> Function(HttpRequest request) handler, {
    Duration timeout = const Duration(seconds: 5),
    int maxBytes = 256 * 1024,
  }) async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      seen.add(request);
      final copy = <String, List<String>>{};
      request.headers.forEach((name, values) => copy[name] = values);
      headers.add(copy);
      await handler(request);
    });
    return GithubReleaseChecker(
      baseUrl: Uri.parse('http://127.0.0.1:${server.port}'),
      timeout: timeout,
      maxBytes: maxBytes,
    );
  }

  Future<void> reply(HttpRequest request, int status, String body) async {
    request.response
      ..statusCode = status
      ..write(body);
    await request.response.close();
  }

  setUp(() {
    seen = [];
    headers = [];
  });

  group('GithubReleaseChecker', () {
    test('asks the real GitHub API over https by default', () {
      expect(
        GithubReleaseChecker().baseUrl,
        Uri.parse('https://api.github.com'),
      );
    });

    test('returns the tag of the latest release', () async {
      final checker = await serve(
        (request) => reply(request, 200, '{"tag_name":"v1.2.0","id":7}'),
      );
      expect(await checker.latestReleaseTag(), 'v1.2.0');
    });

    test('sends only the generic headers, no query and no body', () async {
      final checker = await serve(
        (request) => reply(request, 200, '{"tag_name":"v1.2.0"}'),
      );
      await checker.latestReleaseTag();
      final request = seen.single;
      expect(request.method, 'GET');
      expect(
        request.uri.path,
        '/repos/Bichoumac/Clean-Gallery/releases/latest',
      );
      expect(request.uri.hasQuery, isFalse);
      final sent = headers.single;
      expect(sent['user-agent'], ['clean-gallery-release-check']);
      expect(sent['accept'], ['application/vnd.github+json']);
      expect(sent.keys.toSet(), {
        'user-agent',
        'accept',
        'accept-encoding',
        'host',
      });
    });

    test('a repository without release (404) gives null', () async {
      final checker = await serve((request) => reply(request, 404, '{}'));
      expect(await checker.latestReleaseTag(), isNull);
    });

    for (final status in [403, 500]) {
      test('status $status is skipped', () async {
        final checker = await serve(
          (request) => reply(request, status, '{"tag_name":"v9.9.9"}'),
        );
        await expectLater(checker.latestReleaseTag(), throwsException);
      });
    }

    test('a redirect is not followed and is skipped', () async {
      // The target would answer with a valid release if it were reached.
      final checker = await serve((request) async {
        if (request.uri.path == '/elsewhere') {
          await reply(request, 200, '{"tag_name":"v9.9.9"}');
          return;
        }
        request.response
          ..statusCode = HttpStatus.movedPermanently
          ..headers.set(
            HttpHeaders.locationHeader,
            'http://127.0.0.1:${server.port}/elsewhere',
          );
        await request.response.close();
      });
      await expectLater(checker.latestReleaseTag(), throwsException);
      expect(seen, hasLength(1));
    });

    for (final (name, body) in [
      ('malformed JSON', '{"tag_name":'),
      ('a JSON array', '["v1.0.0"]'),
      ('a missing tag_name', '{"name":"x"}'),
      ('an empty tag_name', '{"tag_name":""}'),
      ('a tag_name that is not text', '{"tag_name":12}'),
      ('an empty body', ''),
    ]) {
      test('$name is skipped', () async {
        final checker = await serve((request) => reply(request, 200, body));
        await expectLater(checker.latestReleaseTag(), throwsException);
      });
    }

    test('a declared length over the cap is skipped at once', () async {
      // Declares a huge body, sends a valid start and stalls: only the
      // Content-Length check can reject it before the timeout.
      final release = Completer<void>();
      final checker = await serve((request) async {
        request.response
          ..contentLength = 1000000
          ..write('{"tag_name":"v1.0.0"}');
        await request.response.flush();
        await release.future;
      }, maxBytes: 1024);
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      final watch = Stopwatch()..start();
      await expectLater(checker.latestReleaseTag(), throwsException);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('a body over the cap without a declared length is skipped', () async {
      final checker = await serve((request) async {
        request.response.headers.chunkedTransferEncoding = true;
        request.response.write('{"tag_name":"v1.0.0","pad":"');
        for (var i = 0; i < 10; i++) {
          request.response.write('x' * 500);
          await request.response.flush();
        }
        request.response.write('"}');
        await request.response.close();
      }, maxBytes: 1024);
      await expectLater(checker.latestReleaseTag(), throwsException);
    });

    /// A server that accepts connections, sends [reply] (maybe nothing)
    /// and then stalls; completes [closed] when the client hangs up.
    Future<(GithubReleaseChecker, Future<void>)> stalling(String reply) async {
      final socketServer = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(socketServer.close);
      final closed = Completer<void>();
      socketServer.listen((socket) {
        socket.listen(
          (data) {
            if (reply.isNotEmpty) socket.write(reply);
          },
          onDone: () {
            if (!closed.isCompleted) closed.complete();
          },
          onError: (Object _) {
            if (!closed.isCompleted) closed.complete();
          },
        );
        addTearDown(socket.destroy);
      });
      return (
        GithubReleaseChecker(
          baseUrl: Uri.parse('http://127.0.0.1:${socketServer.port}'),
          timeout: const Duration(milliseconds: 300),
        ),
        closed.future,
      );
    }

    test('a server that never answers is cut by the timeout', () async {
      final (checker, closed) = await stalling('');
      final watch = Stopwatch()..start();
      await expectLater(checker.latestReleaseTag(), throwsException);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
      await closed.timeout(const Duration(seconds: 3));
    });

    test('a body that stalls is cut by the timeout and the socket '
        'is closed', () async {
      final (checker, closed) = await stalling(
        'HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\n{"tag',
      );
      final watch = Stopwatch()..start();
      await expectLater(checker.latestReleaseTag(), throwsException);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
      await closed.timeout(const Duration(seconds: 3));
    });

    test('a server that is not reachable is skipped', () async {
      final socketServer = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final port = socketServer.port;
      await socketServer.close();
      final checker = GithubReleaseChecker(
        baseUrl: Uri.parse('http://127.0.0.1:$port'),
        timeout: const Duration(seconds: 2),
      );
      await expectLater(checker.latestReleaseTag(), throwsException);
    });
  });
}
