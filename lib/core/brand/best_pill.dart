import 'package:clean_gallery/core/brand/petal_mark.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The *Best* pill of a duplicate group, with a small petal: the mark of the
/// app stands for the photo worth keeping.
class BestPill extends StatelessWidget {
  /// Creates the pill.
  const BestPill({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = Text(
      AppLocalizations.of(context).duplicatesBest,
      maxLines: 1,
      overflow: TextOverflow.fade,
      softWrap: false,
      style: theme.textTheme.labelMedium?.copyWith(
        color: colors.onPrimaryContainer,
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SinglePetal(size: 16, color: colors.onPrimaryContainer),
            const SizedBox(width: 4),
            Flexible(child: label),
          ],
        ),
      ),
    );
  }
}
