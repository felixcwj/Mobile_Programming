import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'planit_server_config.dart';

/// All application data is authoritative on FastAPI/Firebase.
class PlanitApi {
  PlanitApi({http.Client? client, String? baseUrlOverride, Future<String?> Function()? authToken})
      : _baseUrlOverride = baseUrlOverride,
        _client = client ?? http.Client(),
        _managesSession = authToken == null,
        _authToken = authToken ?? _firebaseToken;

  static const baseUrl = String.fromEnvironment('PLANIT_API_BASE_URL');
  final http.Client _client;
  final Future<String?> Function() _authToken;
  final bool _managesSession;
  static final sessionExpired = ValueNotifier<int>(0);
  static String languageCode = 'en';

  static String newRequestId() {
    final random = Random.secure();
    return List.generate(20, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
  String? get currentUserId => FirebaseAuth.instance.currentUser?.uid;

  static Future<String?> _firebaseToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw const PlanitApiException('로그인이 필요합니다.', statusCode: 401);
    return user.getIdToken();
  }

  final String? _baseUrlOverride;
  String get _baseUrl => _baseUrlOverride ?? PlanitServerConfig.url;

  Uri _url(String path, [Map<String, String>? query]) {
    if (_baseUrl.trim().isEmpty) {
      throw const PlanitApiException('서버 주소가 설정되지 않았습니다. PLANIT_API_BASE_URL을 확인하세요.');
    }
    final origin = Uri.tryParse(_baseUrl.trim());
    if (origin == null || !{'http', 'https'}.contains(origin.scheme) ||
        origin.host.isEmpty || origin.userInfo.isNotEmpty ||
        origin.hasQuery || origin.hasFragment) {
      throw const PlanitApiException('서버 주소 형식이 올바르지 않습니다.');
    }
    final normalized = _baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$normalized$path').replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authenticated = true,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final endpoint = path == '/rooms'
        ? '/rooms'
        : path.startsWith('/rooms/') && path.endsWith('/schedule')
        ? '/rooms/:id/schedule'
        : null;
    final watch = Stopwatch()..start();
    if (endpoint != null) logRoomCreation('$method $endpoint started');
    var sent = false;
    int? statusCode;
    late final http.Response response;
    try {
      final url = _url(path, query);
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Accept-Language': languageCode,
      };
      if (authenticated) {
        final token = await _authToken().timeout(timeout);
        if (token == null) {
          throw const PlanitApiException('인증 토큰을 가져오지 못했습니다.');
        }
        headers['Authorization'] = 'Bearer $token';
      }
      final payload = body == null ? null : utf8.encode(jsonEncode(body));
      final remaining = timeout - watch.elapsed;
      if (remaining <= Duration.zero) throw TimeoutException('Request deadline');
      sent = true;
      response = await (switch (method) {
        'GET' => _client.get(url, headers: headers),
        'POST' => _client.post(url, headers: headers, body: payload),
        'PUT' => _client.put(url, headers: headers, body: payload),
        'PATCH' => _client.patch(url, headers: headers, body: payload),
        'DELETE' => _client.delete(url, headers: headers),
        _ => throw ArgumentError.value(method),
      }).timeout(remaining);
      statusCode = response.statusCode;
    } on TimeoutException {
      throw PlanitApiException(
        '서버 응답이 지연되고 있습니다. 다시 시도해 주세요.',
        mayHaveReachedServer: sent,
      );
    } on PlanitApiException catch (error) {
      if (authenticated && _managesSession && error.statusCode == 401) {
        sessionExpired.value++;
      }
      rethrow;
    } on FirebaseAuthException catch (error) {
      if (authenticated && _managesSession &&
          const {'user-token-expired', 'invalid-user-token', 'user-disabled', 'user-not-found'}.contains(error.code)) {
        sessionExpired.value++;
        throw const PlanitApiException('로그인 세션이 만료되었습니다.', statusCode: 401);
      }
      throw const PlanitApiException('로그인 상태를 확인할 수 없습니다. 연결을 확인해 주세요.');
    } catch (_) {
      throw PlanitApiException(
        '서버에 연결할 수 없습니다. 인터넷과 서버 주소를 확인하세요.',
        mayHaveReachedServer: sent,
      );
    } finally {
      if (endpoint != null) {
        logRoomCreation(
          '$method $endpoint finished status=${statusCode ?? 'none'} '
          'sent=$sent elapsedMs=${watch.elapsedMilliseconds}',
        );
      }
    }
    if (authenticated && _managesSession && response.statusCode == 401) {
      sessionExpired.value++;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw PlanitApiException(
        '서버 응답이 올바르지 않습니다. (HTTP ${response.statusCode})',
        statusCode: response.statusCode,
        mayHaveReachedServer: response.statusCode < 400 ||
            response.statusCode == 408 || response.statusCode >= 500,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final data = decoded is Map ? decoded : const {};
      final detail = data['detail'];
      final message = detail is String
          ? detail
          : detail is Map ? detail['message']?.toString() : null;
      throw PlanitApiException(
        message ?? '요청을 처리하지 못했습니다.',
        statusCode: response.statusCode,
        code: detail is Map ? detail['code']?.toString() : null,
        isServerMessage: message != null,
        mayHaveReachedServer: response.statusCode == 408 || response.statusCode >= 500,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const PlanitApiException(
        '서버 데이터 형식이 올바르지 않습니다.',
        mayHaveReachedServer: true,
      );
    }
    return decoded;
  }

  Future<Map<String, dynamic>> validateRegion(String text) =>
      request('GET', '/places/validate-region', query: {'query': text});

  Future<List<Map<String, dynamic>>> searchPlaces(String text) async {
    final result = await request('GET', '/places/search', query: {'query': text});
    return (result['places'] as List? ?? [])
        .whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>> createRoom(String title, int maxMembers,
          {required Duration timeout, String? requestId, DateTime? startsAt}) =>
      request('POST', '/rooms', timeout: timeout, body: {
        'title': title,
        'max_members': maxMembers,
        if (requestId != null) 'request_id': requestId,
        if (startsAt != null) 'starts_at': startsAt.toUtc().toIso8601String(),
      });

  Future<Map<String, dynamic>> joinRoom(String code) =>
      request('POST', '/rooms/join', body: {'invite_code': code});

  Future<List<Map<String, dynamic>>> listRooms() async {
    final result = await request('GET', '/rooms');
    return (result['rooms'] as List? ?? [])
        .whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>> getRoom(String roomId) =>
      request('GET', '/rooms/${Uri.encodeComponent(roomId)}');

  Future<Map<String, dynamic>> myRoomPreferences(String roomId) =>
      request('GET', '/rooms/${Uri.encodeComponent(roomId)}/preferences/me');
}

class PlanitApiException implements Exception {
  const PlanitApiException(this.message, {this.statusCode, this.code, this.isServerMessage = false, this.mayHaveReachedServer = false});
  final String? code;
  bool get recommendationInProgress => code == 'recommendation_in_progress' ||
      (statusCode == 429 && (message == '이 방의 추천을 생성 중입니다. 잠시 후 다시 시도해 주세요.' ||
          message == 'An itinerary is already being generated for this room. Please wait.'));
  final bool mayHaveReachedServer;
  final bool isServerMessage;
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

void logRoomCreation(String message) {
  if (kDebugMode) debugPrint('[PlanIt rooms] $message');
}
