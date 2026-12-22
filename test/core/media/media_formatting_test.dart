import 'package:clean_gallery/core/media/media_formatting.dart';
import 'package:clean_gallery/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<BuildContext> contextIn(WidgetTester tester, String language) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(language),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SizedBox(),
      ),
    );
    await tester.pumpAndSettle();
    return tester.element(find.byType(SizedBox).last);
  }

  testWidgets('decimals follow the language', (tester) async {
    final english = await contextIn(tester, 'en');
    expect(formatAngle(english, -1.5), '-1.5°');
    expect(formatCompactCount(english, 1234), '1.2k');
    final french = await contextIn(tester, 'fr');
    expect(formatAngle(french, 1.5), '1,5°');
    expect(formatCompactCount(french, 1234), '1,2k');
  });

  testWidgets('a compact count has at most four characters', (tester) async {
    final context = await contextIn(tester, 'en');
    expect(formatCompactCount(context, 999), '999');
    expect(formatCompactCount(context, 1000), '1.0k');
    expect(formatCompactCount(context, 9999), '9.9k');
    expect(formatCompactCount(context, 12345), '12k');
  });
}
