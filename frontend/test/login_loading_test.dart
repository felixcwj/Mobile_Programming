import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetsync/main.dart';
import 'package:meetsync/models/user_profile.dart';
import 'package:meetsync/screens/home_screen.dart';
import 'package:meetsync/screens/login_screen.dart';
import 'package:meetsync/services/firebase_accounts.dart';
import 'package:meetsync/services/planit_api.dart';
import 'package:meetsync/services/profile_repository.dart';
import 'package:meetsync/widgets/planit_loading.dart';

class _DelayedAccounts extends FirebaseAccounts {
  Completer<ProfileRepository> response = Completer<ProfileRepository>();
  int attempts = 0;
  int signOuts = 0;
  bool failSignOut = false;

  @override
  Future<ProfileRepository?> restoreSession() async => null;

  @override
  Future<ProfileRepository> signIn(String id, String password) {
    attempts++;
    return response.future;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    if (failSignOut) throw StateError('Sign-out failed');
  }
}

class _DelayedProfile implements ProfileRepository {
  final response = Completer<UserProfile>();

  @override
  Future<UserProfile> load() => response.future;

  @override
  Future<void> save(UserProfile profile) async {}
}

class _DelayedHomeApi extends PlanitApi {
  final rooms = Completer<Map<String, dynamic>>();
  final calendar = Completer<Map<String, dynamic>>();
  int calendarRequests = 0;

  @override
  String? get currentUserId => 'test-user';

  @override
  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authenticated = true,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    if (path == '/rooms') return rooms.future;
    if (path == '/calendar/events') {
      calendarRequests++;
      return calendar.future;
    }
    return {'events': []};
  }
}

Future<void> _submit(WidgetTester tester) async {
  await tester.enterText(find.byKey(const ValueKey('login-id')), 'planner');
  await tester.enterText(
    find.byKey(const ValueKey('login-password')),
    'test-password',
  );
  await tester.ensureVisible(find.byKey(const ValueKey('login-submit')));
  await tester.tap(find.byKey(const ValueKey('login-submit')));
  await tester.pump();
}

void _expectFramedLoading(WidgetTester tester) {
  final frame = tester.getRect(
    find.byKey(const ValueKey('planit-frame-surface')),
  );
  final overlay = tester.getRect(
    find.ancestor(
      of: find.byType(PlanitLoading),
      matching: find.byType(PlanitLoadingOverlay),
    ),
  );
  final loading = tester.getRect(find.byType(PlanitLoading));
  expect(overlay.left, greaterThan(frame.left));
  expect(overlay.right, lessThan(frame.right));
  expect(overlay.top, greaterThan(frame.top));
  expect(overlay.bottom, lessThan(frame.bottom));
  expect(loading.left, greaterThanOrEqualTo(overlay.left));
  expect(loading.right, lessThanOrEqualTo(overlay.right));
  expect(loading.top, greaterThanOrEqualTo(overlay.top));
  expect(loading.bottom, lessThanOrEqualTo(overlay.bottom));
  expect(loading.center.dx, closeTo(frame.center.dx, .1));
  expect(loading.center.dy, closeTo(frame.center.dy, .1));
}

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(800, 1280),
    const Size(1280, 800),
  ]) {
    testWidgets('loading covers authentication and delayed profile at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final accounts = _DelayedAccounts();
      final repository = _DelayedProfile();
      await tester.pumpWidget(
        MeetSyncApp(accounts: accounts, initialLocale: const Locale('ko')),
      );
      await tester.pumpAndSettle();
      final initialFrame = tester.getRect(
        find.byKey(const ValueKey('planit-frame-surface')),
      );
      final serverButtonPosition = tester.getCenter(
        find.byType(FloatingActionButton),
      );
      await _submit(tester);
      expect(find.text('계정 정보를 불러오고 있어요…'), findsOneWidget);
      expect(find.byType(PlanitLoading), findsOneWidget);
      _expectFramedLoading(tester);
      expect(
        tester.getRect(find.byKey(const ValueKey('planit-frame-surface'))),
        initialFrame,
      );
      expect(
        DefaultTextStyle.of(
          tester.element(find.text('계정 정보를 불러오고 있어요…')),
        ).style.decoration,
        anyOf(isNull, TextDecoration.none),
      );

      // Server settings outside the frame are hidden during login.
      expect(find.byType(FloatingActionButton), findsNothing);
      await tester.tapAt(serverButtonPosition);
      await tester.pump();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey('login-submit'))),
      );
      await tester.pump();
      expect(accounts.attempts, 1);

      accounts.response.complete(repository);
      await tester.pump();
      await tester.pump(const Duration(seconds: 15));
      expect(find.byType(PlanitLoading), findsOneWidget);
      _expectFramedLoading(tester);
      expect(find.byType(HomeScreen), findsNothing);
      expect(tester.takeException(), isNull);

      repository.response.complete(
        UserProfile(
          userId: 'test-user',
          loginId: 'planner',
          email: 'planner@example.com',
          nickname: '플래너',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(PlanitLoading), findsNothing);
      expect(
        tester.getRect(find.byKey(const ValueKey('planit-frame-surface'))),
        initialFrame,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final fails in [false, true]) {
    testWidgets('home loading waits for initial rooms and calendar ($fails)', (
      tester,
    ) async {
      tester.view.physicalSize = fails
          ? const Size(800, 1280)
          : const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _DelayedHomeApi();
      await tester.pumpWidget(
        MeetSyncApp(
          initialLocale: const Locale('ko'),
          home: HomeScreen(loginId: 'planner', api: api),
        ),
      );
      expect(find.byType(PlanitLoading), findsOneWidget);
      _expectFramedLoading(tester);
      expect(api.calendarRequests, 2);
      api.rooms.complete({'rooms': []});
      await tester.pump();
      await tester.pump(const Duration(seconds: 15));
      expect(find.byType(PlanitLoading), findsOneWidget);
      _expectFramedLoading(tester);

      if (fails) {
        api.calendar.completeError(const PlanitApiException('Try again'));
      } else {
        api.calendar.complete({'events': []});
      }
      await tester.pumpAndSettle();
      expect(find.byType(PlanitLoading), findsNothing);
      if (fails) expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.byTooltip('약속방 추가'));
      await tester.pumpAndSettle();
      expect(find.text('새 방'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final failProfile in [false, true]) {
    testWidgets('failed login clears loading and allows retry ($failProfile)', (
      tester,
    ) async {
      final accounts = _DelayedAccounts()..failSignOut = failProfile;
      await tester.pumpWidget(
        MeetSyncApp(accounts: accounts, initialLocale: const Locale('en')),
      );
      await tester.pumpAndSettle();
      await _submit(tester);
      expect(find.text('Loading your account…'), findsOneWidget);
      if (failProfile) {
        final repository = _DelayedProfile();
        accounts.response.complete(repository);
        await tester.pump();
        repository.response.completeError(const AccountException('Try again'));
      } else {
        accounts.response.completeError(const AccountException('Try again'));
      }
      await tester.pumpAndSettle();
      expect(find.byType(PlanitLoading), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(accounts.signOuts, 1);
      expect(
        tester
            .widget<ElevatedButton>(find.byKey(const ValueKey('login-submit')))
            .onPressed,
        isNotNull,
      );

      accounts.response = Completer<ProfileRepository>();
      await tester.tap(find.byKey(const ValueKey('login-submit')));
      await tester.pump();
      expect(accounts.attempts, 2);
      expect(find.byType(PlanitLoading), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }
}
