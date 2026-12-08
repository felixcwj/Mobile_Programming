import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/firebase_accounts.dart';
import '../models/plan_room.dart';
import '../services/planit_api.dart';
import 'generated/app_localizations.dart';
import 'generated/app_localizations_ko.dart';
import 'generated/app_localizations_en.dart';

final _koreanFallback = AppLocalizationsKo();
final _englishFallback = AppLocalizationsEn();

AppLocalizations l10n(BuildContext context) =>
    AppLocalizations.of(context) ??
    (PlanitApi.languageCode == 'ko' ? _koreanFallback : _englishFallback);

String displayLabel(BuildContext context, String label) {
  final strings = l10n(context);
  return switch (label) {
    "반복되지 않음" => strings.doesNotRepeat,
    "매일" => strings.daily,
    "매주" => strings.weekly,
    "매월" => strings.monthly,
    "매년" => strings.yearly,
    "개인" => strings.personal,
    "대학" => strings.school,
    "업무" => strings.work,
    "약속방" => strings.room,
    "외부 활동" => strings.outdoorActivities,
    "실내 활동" => strings.indoorActivities,
    "둘 다 좋아요" => strings.both,
    "여성" => strings.female,
    "남성" => strings.male,
    "기타" => strings.other,
    "응답하지 않음" => strings.preferNotToSay,
    "잘 모르겠어요" => strings.iMNotSure,
    "전체 약속" => strings.allPlans,
    "취향 진행 중" => strings.collectingPreferences2,
    "취향 모으는 중" => strings.collectingPreferences,
    "코스 확인하기" => strings.viewSuggestedItinerary,
    "약속 확정" => strings.planConfirmedBadge,
    "지역 미정" => strings.localeName == "ko" ? "지역 미정" : "Location not set",
    "확정된 약속" => strings.confirmedPlans,
    "초록" => strings.green,
    "파랑" => strings.blue,
    "보라" => strings.purple,
    "주황" => strings.orange,
    "분홍" => strings.pink,
    "빨강" => strings.red,
    "노랑" => strings.yellow,
    "청록" => strings.teal,
    _ => label,
  };
}

String displayMemberName(BuildContext context, RoomMember member) {
  if (member.displayNumber case final number?) {
    return l10n(context).numberedMember(number);
  }
  if (member.isSelf && member.name == '나') return l10n(context).me;
  return member.name;
}

String displayError(BuildContext context, Object error) {
  final strings = l10n(context);
  final korean = strings.localeName == 'ko';
  if (error is PlanitApiException && error.recommendationInProgress) {
    return strings.generatingAiRecommendations;
  }
  if (error is PlanitApiException || error is AccountException) {
    final raw = error is PlanitApiException ? error.message : (error as AccountException).message;
    const translations = {
      '약속 일정 설정은 방장만 할 수 있습니다.': 'Only the host can change the plan date.',
      '이 방의 추천을 생성 중입니다. 잠시 후 다시 시도해 주세요.': 'An itinerary is already being generated for this room. Please wait.',
      '추천을 생성 중입니다. 잠시 후 다시 시도해 주세요.': 'The recommendation service is busy. Please try again later.',
      '약속 시작 시간이 서버에 저장되지 않았습니다. 방 일정을 먼저 설정해 주세요.': 'The start time has not been saved. Set the room schedule first.',
      '약속 정보를 불러오지 못했습니다. 다시 열어 주세요.': 'Could not load the plan. Please reopen this screen.',
      '서버에 연결되지 않았습니다.': 'Not connected to the server.',
      '추천 코스가 바뀌었습니다. 최신 코스를 확인해 주세요.': 'The itinerary changed. Please review the latest itinerary.',
      '확정 취소는 방장만 할 수 있습니다.': 'Only the host can reopen the itinerary.',
      '확정된 약속 정보를 다시 불러와 주세요.': 'Please reload the confirmed plan.',
      '서버에 저장했지만 일정 정보를 해석하지 못했습니다. 목록을 새로고침해 주세요.': 'The event was saved, but its details could not be read. Refresh the list.',
      '일정을 찾을 수 없습니다.': 'Event not found.',
      '로그인 세션이 만료되었습니다.': 'Your session expired. Please sign in again.',
      '로그인 상태를 확인할 수 없습니다. 연결을 확인해 주세요.': 'Could not check your sign-in status. Check your connection.',
      '추천 생성 시간이 초과되었습니다.': 'Generating the itinerary timed out. Please try again.',
      '추천 서버가 일시적으로 응답하지 않습니다.': 'The recommendation service is temporarily unavailable.',
      '코스 생성은 방장만 할 수 있습니다.': 'Only the host can generate an itinerary.',
      '조건에 맞는 다른 장소를 찾지 못했습니다. 기존 코스는 유지됩니다.': 'No different places matched your preferences. The current itinerary was kept.',
      'AI 추천 생성 중 조건이 변경되었습니다. 다시 실행해 주세요.': 'Preferences changed while generating the itinerary. Please try again.',
      '추천 생성 중 약속이 변경되었습니다. 다시 시도해 주세요.': 'The plan changed while generating the itinerary. Please try again.',
    };
    for (final entry in translations.entries) {
      if (raw == entry.key || raw == entry.value) return korean ? entry.key : entry.value;
    }
    final serverMessage = error is PlanitApiException ? error.isServerMessage : (error as AccountException).isServerMessage;
    if (serverMessage) {
      final containsKorean = RegExp(r'[가-힣ㄱ-ㅎㅏ-ㅣ]').hasMatch(raw);
      if (containsKorean == korean) return raw;
      // Known client/server messages still get the specific mapping below.
    }
  }
  final message = switch (error) {
    PlanitApiException() => error.message,
    AccountException() => error.message,
    FormatException() => error.message,
    StateError() => error.message,
    _ => error.toString(),
  };
  final status = RegExp(
    r'^서버 응답이 올바르지 않습니다\. \(HTTP (\d+)\)$',
  ).firstMatch(message);
  if (status != null) return strings.invalidServerResponse(status[1]!);
  return switch (message) {
    "서버 주소가 설정되지 않았습니다. PLANIT_API_BASE_URL을 확인하세요." =>
      strings.theServerAddressIsMissingCheckPlanit,
    "서버 주소 형식이 올바르지 않습니다." => strings.theServerAddressIsInvalid,
    "로그인이 필요합니다." => strings.signInToContinue,
    "인증 토큰을 가져오지 못했습니다." => strings.couldNotRetrieveTheAuthenticationToken,
    "서버 응답이 지연되고 있습니다. 다시 시도해 주세요." => strings.theServerTookTooLongToRespond,
    "서버에 연결할 수 없습니다. 인터넷과 서버 주소를 확인하세요." =>
      strings.couldNotConnectToTheServerCheck,
    "요청을 처리하지 못했습니다." => strings.couldNotCompleteTheRequest,
    "서버 데이터 형식이 올바르지 않습니다." => strings.theServerReturnedDataInAnUnexpected,
    "프로필 사진은 250KB 이하로 선택해 주세요." => strings.chooseAProfilePhotoUpToKb,
    "계정은 생성되었지만 자동 로그인에 실패했습니다. 로그인 화면에서 다시 시도해 주세요." =>
      strings.yourAccountWasCreatedPleaseSignIn,
    "서버에서 계정 이메일을 받지 못했습니다." => strings.theServerDidNotReturnTheAccount,
    "서버와 Firebase 계정 정보가 일치하지 않습니다." =>
      strings.theServerAndFirebaseAccountDetailsDo,
    "로그인하지 못했습니다. 아이디와 비밀번호를 확인해 주세요." =>
      strings.couldNotSignInCheckYourUsername2,
    "다른 사용자의 프로필을 저장할 수 없습니다." => strings.youCanOnlySaveYourOwnProfile,
    "비밀번호가 변경됐습니다. 보안을 위해 다시 로그인해 주세요." =>
      strings.yourPasswordChangedPleaseSignInAgain,
    "방 ID를 받지 못했습니다." => strings.theServerDidNotReturnARoom,
    "지도에서 확인할 수 없는 국내 지역입니다." => strings.thisAreaInSouthKoreaCouldNot,
    "확정된 약속 정보를 확인할 수 없습니다." => strings.couldNotRetrieveTheConfirmedPlan,
    "약속 확정은 방장만 할 수 있습니다." => strings.onlyTheRoomOwnerCanConfirmThe,
    "최신 AI 추천을 먼저 불러와 주세요." => strings.loadTheLatestAiRecommendationsFirst,
    "HTTPS 서버 주소를 입력해 주세요. 내부망 HTTP는 개발용 디버그 앱에서만 지원합니다." =>
      strings.enterAnHttpsServerAddressDebugBuilds,
    "서버 주소를 저장하지 못했습니다." => strings.couldNotSaveTheServerAddress,
    "서버 주소 초기화에 실패했습니다." => strings.couldNotResetTheServerAddress,
    "서버 상태가 정상이 아닙니다." => strings.theServerHealthCheckFailed,
    "서버 연결 후 방에서 나갈 수 있습니다." => strings.connectToTheServerToLeaveThe,
    _ => !korean && RegExp(r'[가-힣ㄱ-ㅎㅏ-ㅣ]').hasMatch(message)
        ? strings.couldNotCompleteTheRequest
        : korean && error is PlanitApiException && error.isServerMessage &&
            !RegExp(r'[가-힣]').hasMatch(message)
          ? strings.couldNotCompleteTheRequest
          : message,
  };
}

String planDateLabel(
  BuildContext context,
  DateTime date, {
  bool includeYear = true,
  bool weekday = true,
}) {
  final strings = l10n(context);
  if (strings.localeName == 'en') {
    if (!weekday) return DateFormat.yMMMd('en_US').format(date);
    return (includeYear
            ? DateFormat.yMMMEd('en_US')
            : DateFormat.MMMEd('en_US'))
        .format(date);
  }
  final days = [
    strings.monday,
    strings.tuesday,
    strings.wednesday,
    strings.thursday,
    strings.friday,
    strings.saturday,
    strings.sunday,
  ];
  final year = includeYear ? '${date.year}년 ' : '';
  final day = weekday ? ' (${days[date.weekday - 1]})' : '';
  return '$year${date.month}월 ${date.day}일$day';
}

String planMonthLabel(BuildContext context, DateTime date) =>
    l10n(context).localeName == 'ko'
    ? '${date.year}년 ${date.month}월'
    : DateFormat.yMMMM('en_US').format(date);

String planCompactDate(BuildContext context, DateTime date) =>
    l10n(context).localeName == 'ko'
    ? DateFormat('yyyy.MM.dd', 'en_US').format(date)
    : DateFormat.yMMMd('en_US').format(date);
