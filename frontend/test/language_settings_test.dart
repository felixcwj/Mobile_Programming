import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:meetsync/l10n/language_settings.dart';
import 'package:meetsync/l10n/planit_l10n.dart';
import 'package:meetsync/models/plan_room.dart';
import 'package:meetsync/services/planit_api.dart';
import 'package:meetsync/l10n/generated/app_localizations.dart';
import 'package:meetsync/main.dart';
import 'package:meetsync/screens/profile/profile_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('room status and system errors are localized in English', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(builder: (context) => Column(children: [
        for (final status in RoomStatus.values)
          Text(displayLabel(context, status.label)),
        Text(displayError(context, const PlanitApiException('새로운 서버 오류입니다.'))),
        Text(displayError(context, const PlanitApiException('약속 정보를 불러오지 못했습니다. 다시 열어 주세요.'))),
        Text(displayMemberName(context, const RoomMember(name: '참여자 2', submitted: false, displayNumber: 2))),
      ])),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Collecting preferences'), findsOneWidget);
    expect(find.text('View suggested itinerary'), findsOneWidget);
    expect(find.text('Plan confirmed'), findsOneWidget);
    expect(find.text('Member 2'), findsOneWidget);
    expect(find.textContaining(RegExp(r'[가-힣]')), findsNothing);
  });

  testWidgets('first launch uses English on a Korean device', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.binding.platformDispatcher.localeTestValue = const Locale('ko');
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    final language = await LanguageController.load();
    await tester.pumpWidget(MeetSyncApp(language: language));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(language.locale, const Locale('en'));
  });

  testWidgets('profile changes language immediately and persists it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final language = await LanguageController.load();
    Future<void> openProfile(String signIn, String profile) async {
      await tester.enterText(find.byType(TextField).first, 'planner');
      await tester.enterText(find.byType(TextField).last, 'preview-password');
      final button = find.widgetWithText(ElevatedButton, signIn);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(profile));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MeetSyncApp(language: language));
    await tester.pumpAndSettle();
    await openProfile('Sign in', 'Profile');

    Future<void> choose(String menu, String option) async {
      await tester.scrollUntilVisible(find.text(menu), 180);
      await tester.tap(find.text(menu));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option));
      await tester.pumpAndSettle();
    }

    await choose('Language', '한국어');
    expect(find.text('언어'), findsOneWidget);
    final profileContext = tester.element(find.byType(ProfileScreen));
    expect(Localizations.localeOf(profileContext), const Locale('ko'));

    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    expect(preferences.getString(LanguageController.storageKey), 'ko');
    final reloaded = await LanguageController.load();
    expect(reloaded.locale, const Locale('ko'));

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MeetSyncApp(language: reloaded));
    await tester.pumpAndSettle();
    expect(find.text('로그인'), findsOneWidget);
    await openProfile('로그인', '프로필');
    await choose('언어', 'English');
    expect(find.text('Language'), findsOneWidget);
    await preferences.reload();
    expect((await LanguageController.load()).locale, const Locale('en'));
  });
}
