import 'package:clean_gallery/core/app_links.dart';
import 'package:clean_gallery/core/providers.dart';
import 'package:clean_gallery/core/settings/settings_controller.dart';
import 'package:clean_gallery/features/updates/release_version.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How long after a check (done or skipped) the next one may happen.
const releaseCheckInterval = Duration(days: 7);

/// Whether the weekly check of the latest release is due now: turned on,
/// and the last attempt (done or skipped) is a week old or more, or in the
/// future (the clock was set back).
bool releaseCheckDue(WidgetRef ref) {
  final settings = ref.read(appSettingsControllerProvider);
  if (!settings.releaseCheckEnabled) return false;
  final last = settings.lastReleaseCheck;
  if (last == null) return true;
  final elapsed = ref.read(clockProvider)().difference(last);
  return elapsed.isNegative || elapsed >= releaseCheckInterval;
}

/// Checks whether a newer release exists and offers to open its page,
/// at most once a week, only when the user turned it on in Settings.
///
/// Called by the shell at launch and when the app comes back to the
/// foreground, like the trash purge: no background job (ADR 0036). The
/// time of the attempt is saved before the request, so a failed attempt
/// (no network, timeout, bad answer) counts like a successful one: nothing
/// is shown, and the next try is a week later. A version the user already
/// saw is not offered again.
Future<void> checkForNewRelease(BuildContext context, WidgetRef ref) async {
  if (!releaseCheckDue(ref)) return;
  final settings = ref.read(appSettingsControllerProvider.notifier);
  await settings.setLastReleaseCheck(ref.read(clockProvider)());
  if (!context.mounted) return;

  final String? tag;
  final String installed;
  try {
    tag = await ref.read(releaseCheckerProvider).latestReleaseTag();
    if (!context.mounted) return;
    installed = await ref.read(platformBridgeProvider).appVersion();
  } on Object {
    return;
  }
  if (!context.mounted) return;
  if (tag == null || !isNewerRelease(tag, installed)) return;
  final version = releaseVersionOf(tag);
  if (ref.read(appSettingsControllerProvider).dismissedRelease == version) {
    return;
  }

  // Whatever the answer, the user has seen this version.
  await settings.setDismissedRelease(version);
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context);
  final open = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.releaseTitle(version)),
      content: Text(l10n.releaseBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.actionLater),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.releaseOpen),
        ),
      ],
    ),
  );
  if ((open ?? false) && context.mounted) {
    await ref.read(platformBridgeProvider).openLink(AppLinks.release(tag));
  }
}
