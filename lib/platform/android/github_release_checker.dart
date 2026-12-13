import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clean_gallery/platform/release_checker.dart';

/// [ReleaseChecker] reading the latest release of the project's GitHub
/// repository from the GitHub API.
///
/// One `GET` of the "latest release" document, with a generic client name
/// and a short timeout. Nothing else is sent: no cookie, no identifier, no
/// information about the device or the library.
final class GithubReleaseChecker implements ReleaseChecker {
  /// Creates a checker for the repository [repository] (`owner/name`).
  const GithubReleaseChecker({
    this.repository = 'Bichoumac/Clean-Gallery',
    this.timeout = const Duration(seconds: 10),
  });

  /// Repository whose releases are read, as `owner/name`.
  final String repository;

  /// Longest time the whole request may take.
  final Duration timeout;

  @override
  Future<String?> latestReleaseTag() => _fetch().timeout(timeout);

  Future<String?> _fetch() async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      // A generic name: GitHub's API requires one, it says nothing about
      // the user or the phone.
      ..userAgent = 'clean-gallery-release-check';
    try {
      final request = await client.getUrl(
        Uri.https('api.github.com', '/repos/$repository/releases/latest'),
      );
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      final response = await request.close();
      if (response.statusCode == HttpStatus.notFound) {
        await response.drain<void>();
        return null;
      }
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('Unexpected status ${response.statusCode}');
      }
      final body = await response.transform(utf8.decoder).join();
      final json = jsonDecode(body);
      final tag = json is Map<String, dynamic> ? json['tag_name'] : null;
      if (tag is! String || tag.isEmpty) {
        throw const FormatException('No tag_name in the release');
      }
      return tag;
    } finally {
      client.close(force: true);
    }
  }
}
