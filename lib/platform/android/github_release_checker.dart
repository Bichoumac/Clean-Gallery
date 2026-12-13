import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clean_gallery/platform/release_checker.dart';

/// [ReleaseChecker] reading the latest release of the project's GitHub
/// repository from the GitHub API.
///
/// One `GET` of the "latest release" document, with a generic client name,
/// a short timeout that really aborts the request, a cap on the size of
/// the answer, and no redirect followed (a 3xx counts as skipped, so the
/// request can never be sent on to another address, `http://` included).
/// Nothing else is sent: no cookie, no identifier, no information about
/// the device or the library.
final class GithubReleaseChecker implements ReleaseChecker {
  /// Creates a checker for the repository [repository] (`owner/name`),
  /// asking the server at [baseUrl].
  GithubReleaseChecker({
    this.repository = 'Bichoumac/Clean-Gallery',
    Uri? baseUrl,
    this.timeout = const Duration(seconds: 10),
    this.maxBytes = 256 * 1024,
  }) : baseUrl = baseUrl ?? Uri.parse('https://api.github.com');

  /// Repository whose releases are read, as `owner/name`.
  final String repository;

  /// Server of the API; tests point it at a local server.
  final Uri baseUrl;

  /// Longest time the whole request may take, body included.
  final Duration timeout;

  /// Largest answer read, in bytes; a bigger one is skipped.
  final int maxBytes;

  @override
  Future<String?> latestReleaseTag() async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..autoUncompress = true
      // A generic name: GitHub's API requires one, it says nothing about
      // the user or the phone.
      ..userAgent = 'clean-gallery-release-check';
    // Closing the client by force aborts whatever is pending: connection,
    // wait for the answer, or a body that stalls.
    final abort = Timer(timeout, () => client.close(force: true));
    try {
      return await _fetch(client);
    } finally {
      abort.cancel();
      client.close(force: true);
    }
  }

  Future<String?> _fetch(HttpClient client) async {
    final request =
        await client.getUrl(
            baseUrl.replace(path: '/repos/$repository/releases/latest'),
          )
          ..followRedirects = false;
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/vnd.github+json',
    );
    final response = await request.close();
    if (response.statusCode == HttpStatus.notFound) return null;
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Unexpected status ${response.statusCode}');
    }
    if (response.contentLength > maxBytes) {
      throw const HttpException('Answer too large');
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      bytes.addAll(chunk);
      if (bytes.length > maxBytes) {
        throw const HttpException('Answer too large');
      }
    }
    final json = jsonDecode(utf8.decode(bytes));
    final tag = json is Map<String, dynamic> ? json['tag_name'] : null;
    if (tag is! String || tag.isEmpty) {
      throw const FormatException('No tag_name in the release');
    }
    return tag;
  }
}
