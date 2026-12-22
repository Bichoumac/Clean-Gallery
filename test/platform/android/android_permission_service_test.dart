import 'package:clean_gallery/platform/android/android_permission_service.dart';
import 'package:clean_gallery/platform/permission_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';

/// The permissions asked on each Android version. The channel below answers
/// as `permission_handler_android` does: photos and videos are always denied,
/// with no prompt, before Android 13.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late int sdk;
  late Map<int, PermissionStatus> answers;
  late bool rationale;
  late List<int> requested;
  late int settingsOpened;

  PermissionStatus statusOf(int permission) {
    final split =
        permission == Permission.photos.value ||
        permission == Permission.videos.value;
    if (split && sdk < 33) return PermissionStatus.denied;
    return answers[permission] ?? PermissionStatus.denied;
  }

  setUp(() {
    sdk = 34;
    answers = {};
    rationale = false;
    requested = [];
    settingsOpened = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'checkPermissionStatus':
          return statusOf(call.arguments as int).index;
        case 'requestPermissions':
          final asked = (call.arguments as List).cast<int>();
          requested.addAll(asked);
          return {for (final p in asked) p: statusOf(p).index};
        case 'shouldShowRequestPermissionRationale':
          return rationale;
        case 'openAppSettings':
          settingsOpened++;
          return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  AndroidPermissionService service() =>
      AndroidPermissionService(sdkVersion: () async => sdk);

  for (final version in [30, 31, 32]) {
    test('Android API $version uses the storage permission', () async {
      sdk = version;
      answers[Permission.storage.value] = PermissionStatus.granted;
      expect(await service().requestMediaAccess(), MediaAccess.granted);
      expect(requested, [Permission.storage.value]);
      expect(await service().mediaAccess(), MediaAccess.granted);
    });
  }

  test('Android 13 and later ask for photos and videos', () async {
    answers = {
      Permission.photos.value: PermissionStatus.granted,
      Permission.videos.value: PermissionStatus.granted,
    };
    expect(await service().requestMediaAccess(), MediaAccess.granted);
    expect(requested, [Permission.photos.value, Permission.videos.value]);
    answers[Permission.photos.value] = PermissionStatus.limited;
    expect(await service().mediaAccess(), MediaAccess.limited);
  });

  test('blocked for good: the settings open instead of nothing', () async {
    answers = {
      Permission.photos.value: PermissionStatus.permanentlyDenied,
      Permission.videos.value: PermissionStatus.permanentlyDenied,
    };
    expect(await service().requestMediaAccess(), MediaAccess.denied);
    expect(settingsOpened, 1);
    answers = {
      Permission.accessMediaLocation.value: PermissionStatus.permanentlyDenied,
    };
    expect(await service().requestLocationAccess(), isFalse);
    expect(settingsOpened, 2);
  });

  test('a refusal in the prompt does not open the settings', () async {
    expect(await service().requestMediaAccess(), MediaAccess.denied);
    // The second refusal: Android could still explain, so it prompted.
    rationale = true;
    answers = {
      Permission.photos.value: PermissionStatus.permanentlyDenied,
      Permission.videos.value: PermissionStatus.permanentlyDenied,
    };
    expect(await service().requestMediaAccess(), MediaAccess.denied);
    expect(settingsOpened, 0);
  });
}
