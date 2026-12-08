import 'package:flutter_test/flutter_test.dart';
import 'package:meetsync/models/user_profile.dart';
import 'package:meetsync/services/firebase_accounts.dart';
import 'package:meetsync/services/planit_api.dart';
import 'package:meetsync/services/profile_repository.dart';

class _SignupApi extends PlanitApi {
  _SignupApi(this.error);
  final PlanitApiException error;
  int attempts = 0;

  @override
  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authenticated = true,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    expect(path, '/auth/signup');
    attempts++;
    throw error;
  }
}

class _Accounts extends FirebaseAccounts {
  _Accounts(_SignupApi api, {required this.profileEmail}) : super(api: api);
  final String? profileEmail;
  int signIns = 0;
  int signOuts = 0;

  @override
  Future<ProfileRepository> signIn(String id, String password) async {
    signIns++;
    if (profileEmail == null) throw const AccountException('No account');
    return MemoryProfileRepository(
      initialProfile: UserProfile(
        userId: id,
        loginId: id,
        nickname: 'Planner',
        email: profileEmail!,
      ),
    );
  }

  @override
  Future<void> signOut() async {
    signOuts++;
  }

  Future<ProfileRepository> submit() => register(
    id: 'planner',
    email: 'planner@example.com',
    password: 'test-password',
    nickname: 'Planner',
  );
}

void main() {
  test('a lost signup response recovers without another signup POST', () async {
    final api = _SignupApi(const PlanitApiException(
      'Timed out', mayHaveReachedServer: true,
    ));
    final accounts = _Accounts(api, profileEmail: 'planner@example.com');
    expect((await accounts.submit().then((repo) => repo.load())).loginId, 'planner');
    expect(api.attempts, 1);
    expect(accounts.signIns, 1);
  });

  test('a failed recovery keeps the server error', () async {
    final api = _SignupApi(const PlanitApiException(
      'Try again later', statusCode: 503, mayHaveReachedServer: true,
      isServerMessage: true,
    ));
    final accounts = _Accounts(api, profileEmail: null);
    await expectLater(accounts.submit(), throwsA(isA<AccountException>()
        .having((e) => e.message, 'message', 'Try again later')
        .having((e) => e.signupStage, 'signupStage', isNull)));
    expect(api.attempts, 1);
  });

  test('a mismatched email does not recover into another profile', () async {
    final api = _SignupApi(const PlanitApiException(
      'Timed out', mayHaveReachedServer: true,
    ));
    final accounts = _Accounts(api, profileEmail: 'other@example.com');
    await expectLater(accounts.submit(), throwsA(isA<AccountException>()
        .having((e) => e.signupStage, 'signupStage', SignupStage.request)));
    expect(accounts.signOuts, 1);
  });
}
