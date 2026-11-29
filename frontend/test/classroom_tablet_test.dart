import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:meetsync/main.dart';
import 'package:meetsync/screens/home_screen.dart';
import 'package:meetsync/screens/login_screen.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final size in [const Size(800, 1280), const Size(1280, 800)]) {
    testWidgets('16:10 tablet keeps the page boundary visible at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      tester.view.padding = const FakeViewPadding(top: 48, bottom: 48);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);

      void expectVisibleFrame() {
        final frame = tester.getRect(
          find.byKey(const ValueKey('planit-frame-surface')),
        );
        expect(frame.left, greaterThanOrEqualTo(24));
        expect(frame.right, lessThanOrEqualTo(size.width - 24));
        expect(frame.top, greaterThanOrEqualTo(48));
        expect(frame.bottom, lessThanOrEqualTo(size.height - 48));
        expect(frame.width, greaterThanOrEqualTo(500));
        expect(frame.height, lessThanOrEqualTo(960));
        expect(tester.takeException(), isNull);
      }

      await tester.pumpWidget(const MeetSyncApp(initialLocale: Locale('ko')));
      await tester.pumpAndSettle();
      expectVisibleFrame();

      await tester.enterText(find.byKey(const ValueKey('login-id')), 'tablet');
      await tester.enterText(
        find.byKey(const ValueKey('login-password')),
        'preview-password',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('login-submit')));
      await tester.tap(find.byKey(const ValueKey('login-submit')));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expectVisibleFrame();

      await tester.tap(find.byTooltip('캘린더'));
      await tester.pumpAndSettle();
      expectVisibleFrame();
      await tester.tap(find.byTooltip('홈으로 돌아가기'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('프로필'));
      await tester.pumpAndSettle();
      expectVisibleFrame();
    });
  }

  testWidgets('Android 13 Lenovo 800x1280 login and fast gestures', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MeetSyncApp(initialLocale: Locale('ko')));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('팀 서버 연결'), findsOneWidget);

    await tester.tap(find.text('팀 서버 연결'));
    await tester.pumpAndSettle();
    expect(find.text('팀 서버 연결'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('planit-server-url')),
      'http://public.example.com',
    );
    await tester.tap(find.text('연결 확인 및 저장'));
    await tester.pumpAndSettle();
    expect(find.text('HTTPS 주소 또는 내부망 IP 주소를 확인해 주세요.'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();

    final scroll = find.byKey(const ValueKey('login-scroll'));
    for (var i = 0; i < 20; i++) {
      await tester.fling(scroll, const Offset(0, -300), 2600);
      await tester.pump(const Duration(milliseconds: 25));
      await tester.fling(scroll, const Offset(0, 300), 2600);
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const ValueKey('login-id')));
    await tester.enterText(find.byKey(const ValueKey('login-id')), 'lenovo');
    await tester.enterText(
      find.byKey(const ValueKey('login-password')),
      'preview-password',
    );
    final submit = find.byKey(const ValueKey('login-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('캘린더'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('홈으로 돌아가기'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
