import 'dart:typed_data';

import 'calendar_event.dart';

enum RoomStatus {
  collecting('취향 모으는 중'),
  recommended('코스 확인하기'),
  confirmed('약속 확정');

  const RoomStatus(this.label);
  final String label;
}

class RoomMember {
  const RoomMember({
    required this.name,
    required this.submitted,
    this.summary = '',
    this.isSelf = false,
    this.displayNumber,
    this.isOwner = false,
    this.uid,
    this.photoBytes,
  });
  final String name;
  final bool submitted;
  final String summary;
  final bool isSelf;
  final int? displayNumber;
  final bool isOwner;
  final String? uid;
  final Uint8List? photoBytes;

  RoomMember copyWith({bool? submitted, String? summary}) => RoomMember(
    name: name,
    submitted: submitted ?? this.submitted,
    summary: summary ?? this.summary,
    isSelf: isSelf,
    displayNumber: displayNumber,
    isOwner: isOwner,
    uid: uid,
    photoBytes: photoBytes,
  );
}

class CourseStop {
  const CourseStop({
    required this.time,
    this.endTime,
    required this.title,
    required this.description,
    this.placeId,
    this.attendeeUids = const [],
  });
  final String time;
  final String? endTime;
  final String title;
  final String description;
  final String? placeId;
  final List<String> attendeeUids;
}

class PlanRoom {
  PlanRoom({
    required this.id,
    required this.title,
    this.date,
    this.end,
    this.recommendationSource,
    this.appointmentVersion,
    this.recommendationStale = false,
    this.calendarVisible = true,
    this.availabilityStart,
    this.availabilityEnd,
    this.subtitle = '',
    this.subtitleEn = '',
    this.keywords = const [],
    this.keywordsEn = const [],
    required this.region,
    required this.inviteCode,
    required List<RoomMember> members,
    this.status = RoomStatus.collecting,
    this.capacity = 8,
    this.category = EventCategory.personal,
    List<CourseStop> course = const [],
  }) : members = List.unmodifiable(members),
       course = List.unmodifiable(course);

  final String id;
  final String title;
  final DateTime? date;
  final DateTime? end;
  final String? recommendationSource;
  final int? appointmentVersion;
  final bool recommendationStale;
  final bool calendarVisible;
  final String? availabilityStart;
  final String? availabilityEnd;
  final String subtitle;
  final String subtitleEn;
  final List<String> keywords;
  final List<String> keywordsEn;
  final String region;
  final String inviteCode;
  final List<RoomMember> members;
  final RoomStatus status;
  final int capacity;
  final EventCategory category;
  final List<CourseStop> course;

  int get submittedCount => members.where((member) => member.submitted).length;
  bool get allSubmitted =>
      members.isNotEmpty && submittedCount == members.length;

  PlanRoom copyWith({
    List<RoomMember>? members,
    RoomStatus? status,
    List<CourseStop>? course,
    DateTime? date,
    DateTime? end,
    bool clearDate = false,
    EventCategory? category,
  }) => PlanRoom(
    id: id,
    title: title,
    date: clearDate ? null : date ?? this.date,
    end: clearDate ? null : end ?? this.end,
    recommendationSource: recommendationSource,
    appointmentVersion: appointmentVersion,
    recommendationStale: recommendationStale,
    calendarVisible: calendarVisible,
    availabilityStart: availabilityStart,
    availabilityEnd: availabilityEnd,
    subtitle: subtitle,
    subtitleEn: subtitleEn,
    keywords: keywords,
    keywordsEn: keywordsEn,
    region: region,
    inviteCode: inviteCode,
    members: members ?? this.members,
    status: status ?? this.status,
    capacity: capacity,
    category: category ?? this.category,
    course: course ?? this.course,
  );
}
