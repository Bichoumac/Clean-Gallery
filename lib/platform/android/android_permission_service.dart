import 'package:clean_gallery/platform/permission_service.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

/// Android implementation of [PermissionService] built on `permission_handler`.
///
/// Android 13+ has a permission for photos and one for videos. Android 11 and
/// 12 have a single one for the shared storage, which `permission_handler`
/// only asks for as [ph.Permission.storage]: there, [ph.Permission.photos]
/// and [ph.Permission.videos] are always denied, with no prompt.
final class AndroidPermissionService implements PermissionService {
  /// Creates the service.
  AndroidPermissionService({required this.sdkVersion});

  /// Reads the Android version of the phone.
  final Future<int> Function() sdkVersion;

  /// First version with a permission for each kind of media (Android 13).
  static const _splitMedia = 33;

  late final Future<List<ph.Permission>> _media = sdkVersion().then(
    (version) => version < _splitMedia
        ? const [ph.Permission.storage]
        : const [ph.Permission.photos, ph.Permission.videos],
  );

  @override
  Future<MediaAccess> mediaAccess() async => _combine([
    for (final permission in await _media) await permission.status,
  ]);

  @override
  Future<MediaAccess> requestMediaAccess() async {
    final permissions = await _media;
    final asked = await _mayPrompt(permissions);
    final statuses = await permissions.request();
    final access = _combine(statuses.values);
    if (access == MediaAccess.denied) {
      await _openSettingsIfBlocked(permissions, couldPrompt: asked);
    }
    return access;
  }

  @override
  Future<bool> hasLocationAccess() =>
      ph.Permission.accessMediaLocation.isGranted;

  @override
  Future<bool> requestLocationAccess() async {
    const permissions = [ph.Permission.accessMediaLocation];
    final asked = await _mayPrompt(permissions);
    final status = await ph.Permission.accessMediaLocation.request();
    if (!status.isGranted) {
      await _openSettingsIfBlocked(permissions, couldPrompt: asked);
    }
    return status.isGranted;
  }

  /// Whether Android would explain the request first: it was denied once, so
  /// its prompt can still show.
  Future<bool> _mayPrompt(List<ph.Permission> permissions) async {
    for (final permission in permissions) {
      if (await permission.shouldShowRequestRationale) return true;
    }
    return false;
  }

  /// After two refusals Android shows no prompt any more, and a button that
  /// asks again would do nothing: opens the app's settings instead, unless
  /// the user just refused in a prompt ([couldPrompt]).
  Future<void> _openSettingsIfBlocked(
    List<ph.Permission> permissions, {
    required bool couldPrompt,
  }) async {
    if (couldPrompt) return;
    for (final permission in permissions) {
      if (await permission.isPermanentlyDenied) {
        await openAppSettings();
        return;
      }
    }
  }

  @override
  Future<void> openAppSettings() => ph.openAppSettings();

  /// Reduces the statuses of the media permissions to one [MediaAccess].
  ///
  /// All must be granted for [MediaAccess.granted]. A limited photo grant
  /// (Android 14+ partial access) is reported as [MediaAccess.limited].
  MediaAccess _combine(Iterable<ph.PermissionStatus> statuses) {
    if (statuses.every((status) => status.isGranted)) {
      return MediaAccess.granted;
    }
    if (statuses.any((status) => status.isLimited)) return MediaAccess.limited;
    return MediaAccess.denied;
  }
}
