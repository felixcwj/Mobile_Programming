import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetsync/main.dart';
import 'package:meetsync/models/user_profile.dart';
import 'package:meetsync/screens/home_screen.dart';
import 'package:meetsync/screens/signup_screen.dart';
import 'package:meetsync/screens/profile/profile_widgets.dart';
import 'package:meetsync/services/firebase_accounts.dart';
import 'package:meetsync/services/profile_repository.dart';

class _TestAccounts extends FirebaseAccounts {
  @override
  Future<bool> isIdAvailable(String id) async => id != 'Taken123';

  int attempts = 0;
  String? password;
  UserProfile? saved;

  @override
  Future<ProfileRepository> register({
    required String id,
    required String email,
    required String password,
    required String nickname,
    Uint8List? photo,
  }) async {
    attempts++;
    this.password = password;
    final profile = UserProfile(
      userId: 'test-uid',
      loginId: id,
      email: email,
      nickname: nickname,
      photoBytes: photo,
    );
    saved = profile;
    return MemoryProfileRepository(initialProfile: profile);
  }
}

void main() {
  testWidgets('Signup validates credentials before saving the profile', (
    tester,
  ) async {
    final accounts = _TestAccounts();
    await tester.pumpWidget(
      MeetSyncApp(
        initialLocale: const Locale('ko'),
        home: SignupScreen(accounts: accounts),
      ),
    );

    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(4));
    final theme = Theme.of(tester.element(fields.first));
    expect(theme.colorScheme.primary, profileBlue);
    expect(find.byKey(const ValueKey('planit-frame-surface')), findsOneWidget);
    expect(find.text('닉네임'), findsNothing);
    await tester.enterText(fields.at(0), 'Planner24');
    await tester.enterText(fields.at(1), 'planner@example.com');
    await tester.enterText(fields.at(2), 'test-password');
    await tester.enterText(fields.at(3), 'different-password');
    await tester.ensureVisible(find.text('다음'));
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(find.text('비밀번호가 일치하지 않습니다.'), findsOneWidget);
    expect(accounts.attempts, 0);

    await tester.enterText(fields.at(3), 'test-password');
    await tester.ensureVisible(find.text('다음'));
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(find.text('프로필 설정'), findsOneWidget);
    expect(find.text('프로필 사진 선택'), findsOneWidget);
    expect(fields, findsOneWidget);
    expect(accounts.attempts, 0);

    await tester.ensureVisible(find.text('회원가입 완료'));
    await tester.tap(find.text('회원가입 완료'));
    await tester.pumpAndSettle();
    expect(find.text('닉네임은 2~12자로 입력해 주세요.'), findsOneWidget);
    expect(accounts.attempts, 0);

    await tester.enterText(fields, '테스트 플래너');
    await tester.ensureVisible(find.text('회원가입 완료'));
    await tester.tap(find.text('회원가입 완료'));
    await tester.pumpAndSettle();
    expect(accounts.attempts, 1);
    expect(accounts.saved?.loginId, 'Planner24');
    expect(accounts.saved?.email, 'planner@example.com');
    expect(accounts.saved?.nickname, '테스트 플래너');
    expect(accounts.password, 'test-password');
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(SignupScreen, skipOffstage: false), findsNothing);
  });

  for (final language in ['ko', 'en']) {
    testWidgets('taken ID appears inline before Next in $language', (tester) async {
      await tester.pumpWidget(MeetSyncApp(
        initialLocale: Locale(language),
        home: SignupScreen(accounts: _TestAccounts()),
      ));
      final field = find.byType(TextFormField).first;
      final message = find.text(language == 'ko'
          ? '이미 사용 중인 아이디입니다.' : 'This ID is already taken.');
      await tester.enterText(field, 'Taken123');
      await tester.pump(const Duration(milliseconds: 401));
      await tester.pump();
      expect(message, findsOneWidget);
      await tester.enterText(field, 'Planner24');
      await tester.pump(const Duration(milliseconds: 401));
      await tester.pump();
      expect(message, findsNothing);
    });

    testWidgets('short email suffix is rejected on the first step in $language', (
      tester,
    ) async {
      final accounts = _TestAccounts();
      final korean = language == 'ko';
      await tester.pumpWidget(MeetSyncApp(
        initialLocale: Locale(language),
        home: SignupScreen(accounts: accounts),
      ));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Planner24');
      await tester.enterText(fields.at(1), 'a@b.c');
      await tester.enterText(fields.at(2), 'test-password');
      await tester.enterText(fields.at(3), 'test-password');
      await tester.pumpAndSettle();
      final next = find.widgetWithText(FilledButton, korean ? '다음' : 'Next');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text(korean
          ? '올바른 이메일을 입력해 주세요.'
          : 'Enter a valid email address.'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(accounts.attempts, 0);
    });
  }

  for (final size in [
    const Size(320, 568),
    const Size(800, 1280),
    const Size(1280, 800),
  ]) {
    for (final locale in [const Locale('ko'), const Locale('en')]) {
      testWidgets('signup frame and keyboard fit $size in $locale', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewInsets);
        final accounts = _TestAccounts();
        await tester.pumpWidget(
          MeetSyncApp(
            initialLocale: locale,
            home: SignupScreen(accounts: accounts),
          ),
        );
        await tester.pumpAndSettle();
        final frameFinder = find.byKey(const ValueKey('planit-frame-surface'));
        final initialFrame = tester.getRect(frameFinder);
        expect(initialFrame.left, greaterThanOrEqualTo(16));
        expect(initialFrame.right, lessThanOrEqualTo(size.width - 16));
        expect(initialFrame.top, greaterThanOrEqualTo(44));
        expect(initialFrame.bottom, lessThanOrEqualTo(size.height - 44));
        expect(
          initialFrame.width,
          lessThanOrEqualTo(size.width < 600 ? 440 : 600),
        );
        expect(initialFrame.height, lessThanOrEqualTo(960));
        expect(find.text('1 / 2'), findsOneWidget);

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Planner24');
        await tester.enterText(fields.at(1), 'planner@example.com');
        await tester.enterText(fields.at(2), 'test-password');
        await tester.enterText(fields.at(3), 'test-password');
        final next = find.widgetWithText(
          FilledButton,
          locale.languageCode == 'ko' ? '다음' : 'Next',
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        await tester.pumpAndSettle();
        await tester.ensureVisible(next);
        await tester.tap(next);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(find.text('2 / 2'), findsOneWidget);
        expect(tester.getRect(frameFinder), initialFrame);

        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        await tester.pumpAndSettle();
        final create = find.widgetWithText(
          FilledButton,
          locale.languageCode == 'ko' ? '회원가입 완료' : 'Create account',
        );
        await tester.ensureVisible(create);
        await tester.tap(create);
        await tester.pumpAndSettle();
        expect(accounts.attempts, 0);
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.tap(
          find.byTooltip(locale.languageCode == 'ko' ? '뒤로' : 'Back'),
        );
        await tester.pumpAndSettle();
        expect(find.text('1 / 2'), findsOneWidget);
        expect(
          tester.widget<TextFormField>(fields.first).controller!.text,
          'Planner24',
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
