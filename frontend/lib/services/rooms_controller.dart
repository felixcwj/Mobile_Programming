import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/calendar_event.dart';
import '../models/plan_room.dart';
import 'planit_api.dart';

typedef RoomCreationResult = ({PlanRoom room, bool scheduleSaved});

class RoomCreationUncertain implements Exception {
  const RoomCreationUncertain();
}

/// Room state shared by the home, rooms and calendar screens.
class RoomsController extends ChangeNotifier {
  RoomsController({required List<PlanRoom> rooms, this.api}) : _rooms = List.of(rooms);
  final PlanitApi? api;
  bool get online => api != null;
  final Map<String, String> _revisions = {};
  final Map<String, String> _roomOwners = {};
  final Set<String> _confirming = {};
  final Set<String> _recommending = {};
  final Set<String> _remoteRecommending = {};
  bool isSubmittingRecommendation(String id) => _recommending.contains(id);
  bool isRecommending(String id) => _recommending.contains(id) || _remoteRecommending.contains(id);
  bool canConfirm(String id) {
    if (!online) return true;
    final uid = api!.currentUserId;
    return !_disposed && !_failedRoomIds.contains(id) &&
        uid != null && uid.isNotEmpty && _roomOwners[id] == uid;
  }

  Future<void> verifyScheduleOwner(String id) async {
    final service = api;
    if (service == null) return;
    const denied = PlanitApiException('약속 일정 설정은 방장만 할 수 있습니다.', statusCode: 403);
    if (!canConfirm(id)) throw denied;
    final uid = service.currentUserId;
    final detail = await service.getRoom(id);
    if (_disposed || uid != service.currentUserId) throw denied;
    if (detail['room_id'] != id || detail['owner_uid'] != uid ||
        !(detail['member_uids'] is List && (detail['member_uids'] as List).contains(uid))) {
      _roomOwners.remove(id);
      _roomListRevision = null;
      notifyListeners();
      throw denied;
    }
  }
  bool canGenerate(String id) => canConfirm(id);
  bool isConfirming(String id) => _confirming.contains(id);
  int _refreshGeneration = 0;
  bool _disposed = false;
  bool _creating = false;
  static const _createTimeout = Duration(seconds: 12);
  final _creationRequests = <(String, int, DateTime), String>{};
  final _roomCreationChanges = <String, int>{};


  factory RoomsController.demo() {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day, 13);
    return RoomsController(
      rooms: [
        PlanRoom(
          id: 'weekend',
          title: '우리의 느긋한 주말',
          date: day.add(const Duration(days: 4)),
          region: '성수',
          inviteCode: 'PLAN24',
          members: const [
            RoomMember(
              name: '나',
              isSelf: true,
              submitted: true,
              summary: '조용한 카페 · 전시 · 3만 원',
            ),
            RoomMember(name: '지민', submitted: true, summary: '맛집 · 사진 · 4만 원'),
            RoomMember(name: '서연', submitted: false),
            RoomMember(name: '도윤', submitted: false),
          ],
        ),
        PlanRoom(
          id: 'after-work',
          title: '퇴근 후, 리프레시',
          date: day.add(const Duration(days: 7, hours: 5)),
          region: '연남',
          inviteCode: 'PLAN75',
          status: RoomStatus.recommended,
          members: const [
            RoomMember(name: '나', isSelf: true, submitted: true, summary: '맛집 · 산책 · 3만 원'),
            RoomMember(name: '민수', submitted: true, summary: '카페 · 산책 · 3만 원'),
          ],
          course: const [
            CourseStop(
              time: '18:00',
              title: '저녁 식사',
              description: '연남동에서 가볍게 즐기는 저녁',
            ),
            CourseStop(
              time: '19:30',
              title: '동네 산책',
              description: '근처 산책길에서 여유로운 시간',
            ),
            CourseStop(
              time: '20:00',
              title: '카페에서 마무리',
              description: '이야기 나누기 좋은 차분한 공간',
            ),
          ],
        ),
        PlanRoom(
          id: 'friends',
          title: '오랜만이야, 우리!',
          date: day.add(const Duration(days: 12)),
          region: '잠실',
          inviteCode: 'PLAN91',
          status: RoomStatus.confirmed,
          members: const [
            RoomMember(name: '나', isSelf: true, submitted: true, summary: '맛집 · 카페'),
            RoomMember(name: '수빈', submitted: true, summary: '산책 · 카페'),
            RoomMember(name: '하준', submitted: true, summary: '맛집 · 산책'),
          ],
          course: const [
            CourseStop(
              time: '13:00',
              title: '함께 점심',
              description: '잠실에서 식사하며 근황 나누기',
            ),
            CourseStop(
              time: '14:30',
              title: '호수 산책',
              description: '식사 후 가까운 산책길 걷기',
            ),
            CourseStop(
              time: '15:30',
              title: '카페에서 쉬어가기',
              description: '편안한 대화로 하루 마무리',
            ),
          ],
        ),
      ],
    );
  }

  final List<PlanRoom> _rooms;
  List<PlanRoom> get rooms => List.unmodifiable(_rooms);
  PlanRoom room(String id) => _rooms.firstWhere((room) => room.id == id);

  void setDate(String id, DateTime? date) {
    final index = _rooms.indexWhere((room) => room.id == id);
    if (index < 0) return;
    _rooms[index] = _rooms[index].copyWith(date: date, clearDate: date == null);
    notifyListeners();
  }

  void addRoom(PlanRoom room) {
    if (_rooms.any(
      (existing) =>
          existing.id == room.id || existing.inviteCode == room.inviteCode,
    )) {
      throw ArgumentError('A room with this ID or invite code already exists.');
    }
    _rooms.add(room);
    notifyListeners();
  }

  void saveMyPreference(String id, String text) {
    final summary = text.trim();
    if (summary.isEmpty) throw ArgumentError('A preference is required.');
    final index = _rooms.indexWhere((room) => room.id == id);
    if (index < 0) throw ArgumentError('Unknown room.');
    final current = _rooms[index];
    if (current.status == RoomStatus.confirmed) {
      throw StateError('Preferences are read-only after confirmation.');
    }
    // The local login session currently identifies its own member as "나".
    final memberIndex = current.members.indexWhere(
      (member) => member.isSelf || member.name == '나',
    );
    if (memberIndex < 0) {
      throw StateError('The current member is not in this room.');
    }
    final member = current.members[memberIndex];
    if (member.submitted && member.summary == summary) return;
    final members = List<RoomMember>.of(current.members);
    members[memberIndex] = member.copyWith(submitted: true, summary: summary);
    _rooms[index] = current.copyWith(
      members: members,
      status: RoomStatus.collecting,
      // Any previous course was based on the old preferences.
      course: const [],
    );
    notifyListeners();
  }

  /// Returns true only on the first transition, preventing duplicate callbacks.
  bool confirm(String id) {
    final index = _rooms.indexWhere((room) => room.id == id);
    if (index < 0) return false;
    final current = _rooms[index];
    if (current.status != RoomStatus.recommended ||
        current.course.isEmpty ||
        !current.allSubmitted) {
      return false;
    }
    _rooms[index] = current.copyWith(status: RoomStatus.confirmed);
    notifyListeners();
    return true;
  }
  /// Recover authoritative shared rooms and appointments after every login.
  String? _roomListRevision;
  final _recommendationIssues = <String, PlanitApiException>{};
  final _failedRoomIds = <String>{};
  PlanitApiException? recommendationIssue(String id) => _recommendationIssues[id];
  bool hasRoomLoadError(String id) => _failedRoomIds.contains(id);
  String? recommendationRevision(String id) => _revisions[id];

  Future<void> refresh({bool onlyIfChanged = false}) async {
    final service = api;
    if (service == null || _disposed) return;
    final startGeneration = onlyIfChanged ? _refreshGeneration : ++_refreshGeneration;
    final revisions = <String, String>{};
    final owners = <String, String>{};
    final list = await service.listRooms();
    final remoteRecommending = list.where((room) => room['recommendation_generating'] == true)
        .map((room) => room['room_id'].toString()).toSet();
    final revision = '${service.currentUserId}|${PlanitApi.languageCode}|' + list.map((room) =>
        (room['room_id'], room['owner_uid'], room['updated_at'], room['recommendation_generating'])).join('|');
    if (_disposed || startGeneration != _refreshGeneration ||
        (onlyIfChanged && revision == _roomListRevision)) return;
    final generation = onlyIfChanged ? ++_refreshGeneration : startGeneration;
    // Lock immediately when a new active lease is observed; unlock after the
    // refreshed itinerary has been applied below.
    final newlyActive = remoteRecommending.difference(_remoteRecommending);
    if (newlyActive.isNotEmpty) {
      _remoteRecommending.addAll(newlyActive);
      for (final id in newlyActive) { _recommendationIssues.remove(id); }
      notifyListeners();
    }
    Map<String, dynamic> appointments = {};
    try {
      appointments = await service.request('GET', '/calendar/room-appointments');
    } on PlanitApiException {
      // Room details carry schedule data independently of the calendar list.
    }
    final dates = <String, DateTime>{};
    final ends = <String, DateTime>{};
    final locations = <String, String>{};
    final statusByRoom = <String, String>{};
    for (final raw in appointments['events'] as List? ?? []) {
      if (raw is! Map) continue;
      final id = raw['room_id']?.toString();
      final dt = DateTime.tryParse(raw['starts_at']?.toString() ?? '')?.toLocal();
      if (id != null && dt != null) {
        dates[id] = dt;
        final end = DateTime.tryParse(raw['ends_at']?.toString() ?? '')?.toLocal();
        if (end != null && end.isAfter(dt)) ends[id] = end;
        locations[id] = (raw['location'] ?? '').toString();
        statusByRoom[id] = raw['status']?.toString() ?? 'scheduled';
      }
    }
    final uid = service.currentUserId;
    final restored = <PlanRoom>[];
    final failedRooms = <String>{};
    Future<PlanRoom?> loadRoom(Map<String, dynamic> item) async {
      final id = item['room_id']?.toString() ?? '';
      if (id.isEmpty) return null;
      try {
        final detail = await service.getRoom(id);
        owners[id] = (detail['owner_uid'] ?? '').toString();
        final rawAppointment = detail['appointment'];
        final appointment = rawAppointment is Map ? rawAppointment : null;
        final status = appointment != null ? appointment['status'] : statusByRoom[id];
        final start = appointment != null
            ? DateTime.tryParse((appointment['starts_at'] ?? '').toString())?.toLocal()
            : dates[id];
        final end = appointment != null
            ? DateTime.tryParse((appointment['ends_at'] ?? '').toString())?.toLocal()
            : ends[id];
        final location = appointment != null ? appointment['location']?.toString() : locations[id];
        final version = appointment != null ? (appointment['version'] as num?)?.toInt() : null;
        final identity = detail['room_identity'];
        final sharedIdentity = identity is Map ? identity : const {};
        List<String> identityTags(String key) =>
            (sharedIdentity[key] as List? ?? const [])
                .whereType<String>().toList(growable: false);
        final members = <RoomMember>[];
        for (final raw in detail['members'] as List? ?? []) {
          if (raw is! Map) continue;
          final memberId = raw['uid']?.toString() ?? '';
          final nickname = (raw['nickname'] ?? '').toString().trim();
          final photo = raw['profile_photo'];
          Uint8List? photoBytes;
          if (photo is String && photo.isNotEmpty) {
            try {
              photoBytes = base64Decode(photo);
            } on FormatException {
              // Legacy or malformed photo data uses the default avatar.
            }
          }
          members.add(RoomMember(
            uid: memberId,
            photoBytes: photoBytes,
            name: nickname.isNotEmpty ? nickname : memberId == uid ? '나' : '참여자 ${members.length + 1}',
            isSelf: memberId == uid,
            isOwner: memberId == owners[id],
            displayNumber: nickname.isEmpty && memberId != uid ? members.length + 1 : null,
            submitted: raw['submitted'] == true,
          ));
        }
        if (!members.any((m) => m.isSelf)) {
          members.add(const RoomMember(name: '나', isSelf: true, submitted: false));
        }
        final my = await service.myRoomPreferences(id);
        final myPrefs = my['preferences'];
        if (myPrefs is Map && my['submitted'] == true) {
          final index = members.indexWhere((m) => m.isSelf);
          members[index] = members[index].copyWith(
            submitted: true, summary: (myPrefs['additional_notes'] ?? '').toString());
        }
        final stops = <CourseStop>[];
        String? recommendationSource;
        String? recommendedRegion;
        var recommendationStale = false;
        String? availabilityStart;
        String? availabilityEnd;
        var roomStatus = status == 'confirmed'
            ? RoomStatus.confirmed : RoomStatus.collecting;
        try {
          final recommendation = await service.request(
              'GET', '/rooms/${Uri.encodeComponent(id)}/recommendation');
          recommendationStale = roomStatus != RoomStatus.confirmed && recommendation['is_stale'] == true;
          final area = recommendation['meeting_area'];
          if (area is Map) recommendedRegion = area['name']?.toString();
          final plan = recommendation['plan'];
          if (plan is Map) {
            availabilityStart = plan['availability_start']?.toString();
            availabilityEnd = plan['availability_end']?.toString();
          }
          if (plan is Map && plan['recommendation_source'] == 'kakao_verified_rule_based') {
            recommendationSource = 'kakao_verified_rule_based';
          }
          if (plan is Map && plan['stops'] is List) {
            for (final stop in plan['stops'] as List) {
              if (stop is! Map) continue;
              stops.add(CourseStop(
                time: (stop['start_time'] ?? '').toString(),
                endTime: stop['end_time']?.toString(),
                title: (stop['name'] ?? stop['activity'] ?? '').toString(),
                description: '${stop['activity'] ?? ''} · ${stop['address'] ?? ''}',
                placeId: stop['place_id']?.toString(),
                attendeeUids: (stop['attendee_uids'] as List? ?? [])
                    .whereType<String>().toList(growable: false),
              ));
            }
            final revision = recommendation['recommendation_id'] ?? recommendation['source_revision'];
            if (!recommendationStale && revision is String) revisions[id] = revision;
            if (stops.isNotEmpty && roomStatus != RoomStatus.confirmed) {
              roomStatus = RoomStatus.recommended;
            }
          }
        } on PlanitApiException catch (e) {
          if (e.statusCode != 404 && e.statusCode != 409) rethrow;
        }
        return PlanRoom(
          id: id,
          title: (detail['title'] ?? (PlanitApi.languageCode == 'ko' ? '새 약속방' : 'New plan room')).toString(),
          subtitle: (sharedIdentity['subtitle'] ?? '').toString(),
          subtitleEn: (sharedIdentity['subtitle_en'] ?? '').toString(),
          keywords: identityTags('keywords'),
          keywordsEn: identityTags('keywords_en'),
          date: start ?? DateTime.tryParse((detail['appointment_day'] ?? '').toString()),
          end: end,
          appointmentVersion: version,
          recommendationStale: recommendationStale,
          calendarVisible: appointment?['calendar_visible'] != false,
          availabilityStart: availabilityStart,
          availabilityEnd: availabilityEnd,
          region: status == 'confirmed' && (location?.isNotEmpty ?? false)
              ? location!
              : recommendedRegion ?? '지역 미정',
          inviteCode: (detail['invite_code'] ?? '').toString(),
          members: members,
          capacity: (detail['max_members'] as num?)?.toInt() ?? 8,
          status: roomStatus,
          course: stops,
          recommendationSource: recommendationSource,
        );
      } on PlanitApiException catch (error) {
        if (error.statusCode == 403 || error.statusCode == 404) {
          owners.remove(id);
          revisions.remove(id);
          return null;
        }
        failedRooms.add(id);
        final index = _rooms.indexWhere((room) => room.id == id);
        if (index >= 0) {
          final owner = _roomOwners[id];
          final previousRevision = _revisions[id];
          if (owner != null) owners[id] = owner;
          if (previousRevision != null) revisions[id] = previousRevision;
          return _rooms[index];
        }
        return PlanRoom(
          id: id,
          title: (item['title'] ?? (PlanitApi.languageCode == 'ko' ? '새 약속방' : 'New plan room')).toString(),
          inviteCode: (item['invite_code'] ?? '').toString(),
          region: '지역 미정',
          members: const [],
        );
      }
    }

    // Load rooms concurrently without sending an unbounded burst of requests.
    const batchSize = 3;
    for (var start = 0; start < list.length; start += batchSize) {
      if (_disposed || generation != _refreshGeneration) return;
      final rooms = await Future.wait(
        list.skip(start).take(batchSize).map(loadRoom),
      );
      restored.addAll(rooms.whereType<PlanRoom>());
    }

    if (_disposed || generation != _refreshGeneration) return;
    // A refresh that started before the POST or PUT may carry an older snapshot.
    for (final current in _rooms) {
      final revision = _roomCreationChanges[current.id];
      if (revision == null || revision < generation) continue;
      final index = restored.indexWhere((room) => room.id == current.id);
      if (index == -1) {
        restored.add(current);
      } else {
        restored[index] = current;
      }
      final owner = _roomOwners[current.id];
      if (owner != null) owners[current.id] = owner;
    }
    _roomCreationChanges.removeWhere((_, revision) => revision < generation);
    _revisions..clear()..addAll(revisions);
    _roomOwners..clear()..addAll(owners);
    _failedRoomIds..clear()..addAll(failedRooms);
    _roomListRevision = failedRooms.isEmpty ? revision : null;
    final visibleIds = restored.map((room) => room.id).toSet();
    _recommendationIssues.removeWhere((id, _) => !visibleIds.contains(id) || remoteRecommending.contains(id));
    _remoteRecommending..clear()..addAll(remoteRecommending);
    _rooms..clear()..addAll(restored);
    logRoomCreation('room refresh applied count=${_rooms.length}');
    notifyListeners();
  }

  Future<RoomCreationResult> createRemote({
    required String title,
    required int capacity,
    required DateTime date,
    EventCategory category = EventCategory.personal,
  }) async {
    final service = api;
    if (service == null || _disposed) throw StateError('API not configured.');
    final attempt = (title, capacity, date.toUtc());
    if (_creating) {
      throw StateError('Room creation already in progress.');
    }
    _creating = true;
    try {
      final owner = service.currentUserId;
      final requestId = _creationRequests.putIfAbsent(attempt, PlanitApi.newRequestId);
      late final Map<String, dynamic> created;
      try {
        created = await service.createRoom(title, capacity, timeout: _createTimeout,
            requestId: requestId, startsAt: date);
      } on PlanitApiException catch (error) {
        if (!error.mayHaveReachedServer) rethrow;
        throw const RoomCreationUncertain();
      }
      final id = created['room_id'];
      final inviteCode = created['invite_code'];
      if (id is! String || id.isEmpty || inviteCode is! String || inviteCode.isEmpty) {
        throw const RoomCreationUncertain();
      }

      _creationRequests.remove(attempt);
      final scheduleVersion = (created['schedule_version'] as num?)?.toInt();
      final room = PlanRoom(
        id: id,
        title: title,
        date: scheduleVersion == 1 ? date : null,
        appointmentVersion: scheduleVersion,
        region: '지역 미정',
        inviteCode: inviteCode,
        members: const [RoomMember(name: '나', submitted: false, isSelf: true)],
        capacity: capacity,
        category: category,
      );
      if (_disposed) return (room: room, scheduleSaved: false);
      if (owner != null) _roomOwners[id] = owner;
      _publishCreatedRoom(room);
      if (scheduleVersion == 1) return (room: room, scheduleSaved: true);

      try {
        await service.request('PUT', '/rooms/${Uri.encodeComponent(id)}/schedule',
            timeout: _createTimeout,
            body: {'starts_at': date.toUtc().toIso8601String(), 'version': 0});
      } on PlanitApiException {
        logRoomCreation('room created; schedule not confirmed');
        return (room: room, scheduleSaved: false);
      }
      final scheduled = room.copyWith(date: date);
      _publishCreatedRoom(scheduled);
      return (room: scheduled, scheduleSaved: true);
    } finally {
      _creating = false;
    }
  }

  void _publishCreatedRoom(PlanRoom room) {
    if (_disposed) return;
    final index = _rooms.indexWhere((existing) => existing.id == room.id);
    if (index == -1) {
      _rooms.insert(0, room);
    } else {
      _rooms[index] = room;
    }
    _roomCreationChanges[room.id] = _refreshGeneration;
    logRoomCreation('room list updated count=${_rooms.length} scheduled=${room.date != null}');
    notifyListeners();
  }

  Future<bool> joinRemote(String code) async {
    final service = api;
    if (service == null) throw StateError('API not configured.');
    final response = await service.joinRoom(code);
    await refresh();
    return response['joined'] != false;
  }

  Future<void> setDateRemote(String id, DateTime? value, {int? expectedVersion}) async {
    final service = api;
    if (service == null) throw StateError('API not configured.');
    await verifyScheduleOwner(id);
    var version = expectedVersion;
    if (version == null) {
      final current = await service.request(
          'GET', '/rooms/${Uri.encodeComponent(id)}/schedule');
      final saved = current['schedule'];
      version = saved is Map ? (saved['version'] as num?)?.toInt() ?? 0 : 0;
    }
    await service.request('PUT', '/rooms/${Uri.encodeComponent(id)}/schedule', body: {
      'starts_at': value?.toUtc().toIso8601String(), 'version': version,
    });
    await refresh();
  }

  Future<bool> saveConditionsRemote(String roomId, {
    required String region,
    required DateTime date,
    required String start,
    required String end,
    required int budget,
    required List<String> activities,
    String notes = '',
    int? expectedVersion,
  }) async {
    final service = api;
    if (service == null) throw StateError('API not configured.');
    final dateText = '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final result = await service.request('POST',
        '/rooms/${Uri.encodeComponent(roomId)}/preferences', body: {
      'region': region.trim(),
      'available_date': dateText,
      if (expectedVersion != null) 'expected_version': expectedVersion,
      'start_time': start,
      'end_time': end,
      'budget': budget,
      'activities': activities,
      'additional_notes': notes,
    }, timeout: const Duration(seconds: 45));
    final error = result['recommendation_error'];
    if (result['recommendation_status'] == 'failed' && error is String) {
      _recommendationIssues[roomId] = PlanitApiException(error, isServerMessage: true);
    } else {
      _recommendationIssues.remove(roomId);
    }
    try {
      await refresh();
    } on PlanitApiException {
      notifyListeners();
    }
    return false;
  }

  Future<void> recommendRemote(String roomId) async {
    final service = api;
    if (service == null) throw StateError('API not configured.');
    if (!canGenerate(roomId)) {
      throw const PlanitApiException('코스 생성은 방장만 할 수 있습니다.');
    }
    if (_disposed || isRecommending(roomId)) return;
    _recommendationIssues.remove(roomId);
    _recommending.add(roomId);
    if (!_disposed) notifyListeners();
    try {
      await service.request('POST',
          '/rooms/${Uri.encodeComponent(roomId)}/recommend',
          timeout: const Duration(seconds: 180));
      _recommendationIssues.remove(roomId);
      await refresh();
    } on PlanitApiException catch (error) {
      if (_disposed) return;
      if (error.recommendationInProgress) {
        _remoteRecommending.add(roomId);
        _roomListRevision = null;
        try { await refresh(); } on PlanitApiException { /* Recheck on next sync. */ }
        return;
      }
      if (error.mayHaveReachedServer) {
        try {
          await refresh();
          if (_remoteRecommending.contains(roomId)) return;
        } on PlanitApiException { /* Surface the original failure. */ }
      }
      if (!_disposed) _recommendationIssues[roomId] = error;
      rethrow;
    } finally {
      _recommending.remove(roomId);
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> changeConfirmedDateRemote(String roomId, DateTime date, {int? expectedVersion}) async {
    final service = api;
    if (service == null) throw StateError('API not configured.');
    await verifyScheduleOwner(roomId);
    var version = expectedVersion;
    if (version == null) {
      final latest = await service.request('GET',
          '/rooms/${Uri.encodeComponent(roomId)}/appointment');
      final appointment = latest['appointment'];
      version = appointment is Map ? (appointment['version'] as num?)?.toInt() : null;
    }
    if (version == null) {
      throw const PlanitApiException('확정된 약속 정보를 확인할 수 없습니다.');
    }
    final day = '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    await service.request('PATCH',
        '/rooms/${Uri.encodeComponent(roomId)}/appointment/date',
        body: {'date': day, 'version': version},
        timeout: const Duration(seconds: 180));
    await refresh();
  }

  Future<void> reopenRemote(String roomId, {int? expectedVersion}) async {
    final service = api;
    if (service == null) throw StateError('API not configured.');
    if (!canConfirm(roomId)) {
      throw const PlanitApiException('확정 취소는 방장만 할 수 있습니다.');
    }
    final current = room(roomId);
    if (current.status != RoomStatus.confirmed || current.appointmentVersion == null) {
      throw const PlanitApiException('확정된 약속 정보를 다시 불러와 주세요.');
    }
    await service.request('POST',
        '/rooms/${Uri.encodeComponent(roomId)}/appointment/reopen',
        body: {'version': expectedVersion ?? current.appointmentVersion});
    await refresh();
  }

  Future<void> leaveRemote(String roomId) async {
    final service = api;
    if (service == null) throw StateError('API not configured.');
    await service.request('DELETE',
        '/rooms/${Uri.encodeComponent(roomId)}/members/me');
    if (_disposed) return;
    _refreshGeneration++;
    _rooms.removeWhere((room) => room.id == roomId);
    _roomCreationChanges.remove(roomId);
    _roomOwners.remove(roomId);
    _revisions.remove(roomId);
    _failedRoomIds.remove(roomId);
    _recommendationIssues.remove(roomId);
    _remoteRecommending.remove(roomId);
    _roomListRevision = null;
    notifyListeners();
  }
  Future<bool> confirmRemote(String roomId) async {
    final service = api;
    if (service == null) throw StateError('API not configured.');
    if (_confirming.contains(roomId)) return false;
    if (!canConfirm(roomId)) {
      throw const PlanitApiException('약속 확정은 방장만 할 수 있습니다.');
    }
    final revision = _revisions[roomId];
    if (revision == null || revision.isEmpty) {
      throw const PlanitApiException('최신 AI 추천을 먼저 불러와 주세요.');
    }
    _confirming.add(roomId);
    if (!_disposed) notifyListeners();
    try {
      await service.request('POST',
          '/rooms/${Uri.encodeComponent(roomId)}/appointment/confirm',
          body: {'recommendation_revision': revision});
      await refresh();
      return true;
    } finally {
      _confirming.remove(roomId);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _refreshGeneration++;
    super.dispose();
  }
}
