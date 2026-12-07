import 'package:flutter/material.dart';
import '../../l10n/planit_l10n.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/plan_room.dart';
import '../../services/rooms_controller.dart';
import '../../services/planit_api.dart';
import '../../widgets/planit_loading.dart';
import 'room_widgets.dart';
import 'room_conditions_screen.dart';
import '../../widgets/planit_notice.dart';

class AiResultScreen extends StatelessWidget {
  const AiResultScreen({
    super.key,
    required this.roomId,
    required this.controller,
    this.onConfirmed,
  });
  final String roomId;
  final RoomsController controller;
  final ValueChanged<PlanRoom>? onConfirmed;

  Future<void> _openVerifiedPlace(BuildContext context, String placeId) async {
    if (placeId.isEmpty ||
        placeId.startsWith('-') ||
        int.tryParse(placeId) == null) {
      showPlanitNotice(context, Text(l10n(context).theMapLinkForThisPlaceIs));
      return;
    }
    final link = Uri.parse('https://map.kakao.com/link/map/$placeId');
    try {
      if (!await launchUrl(link, mode: LaunchMode.externalApplication)) {
        throw const FormatException('No map handler');
      }
    } catch (_) {
      if (context.mounted) {
        showPlanitNotice(
          context,
          Text(l10n(context).couldNotOpenTheMapCheckYour),
        );
      }
    }
  }

  Future<void> _confirm(BuildContext context) async {
    final revision = controller.recommendationRevision(roomId);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n(context).confirmThisItinerary),
        content: Text(l10n(context).roomMembersWillSeeTheConfirmedPlan),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n(context).confirmPlan),
          ),
        ],
      ),
    );
    if (accepted != true || !context.mounted) return;
    try {
      if (controller.online && revision != controller.recommendationRevision(roomId)) {
        throw const PlanitApiException("추천 코스가 바뀌었습니다. 최신 코스를 확인해 주세요.");
      }
      final confirmed = controller.online
          ? await controller.confirmRemote(roomId)
          : controller.confirm(roomId);
      if (confirmed && context.mounted) {
        onConfirmed?.call(controller.room(roomId));
        if (context.mounted) {
          showPlanitNotice(context, Text(l10n(context).planSavedToTheServer));
        }
      }
    } on PlanitApiException catch (e) {
      if (context.mounted) {
        showPlanitNotice(context, Text(displayError(context, e)));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (!controller.rooms.any((room) => room.id == roomId)) {
        return RoomPageScaffold(
          title: l10n(context).aiRecommendations,
          child: Center(child: Text(
            Localizations.localeOf(context).languageCode == 'ko'
                ? '이 약속 방에 더 이상 접근할 수 없습니다.'
                : 'This room is no longer available.',
          )),
        );
      }
      final room = controller.room(roomId);
      final confirmed = room.status == RoomStatus.confirmed;
      final korean = Localizations.localeOf(context).languageCode == 'ko';
      return RoomPageScaffold(
        title: confirmed
            ? l10n(context).confirmedItinerary
            : l10n(context).aiRecommendations,
        child: PlanitLoadingOverlay(
          loading: controller.isConfirming(roomId) || controller.isSubmittingRecommendation(roomId),
          message: controller.isRecommending(roomId)
              ? l10n(context).generatingAiRecommendations
              : l10n(context).confirming,
          child: ListView(
            key: const ValueKey('itinerary-scroll'),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              const Icon(
                Icons.auto_awesome_outlined,
                color: roomBlue,
                size: 36,
              ),
              const SizedBox(height: 16),
              Text(
                confirmed
                    ? l10n(context).yourDayTogetherIsPlanned
                    : l10n(context).aDayToEnjoyTogether,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  color: roomInk,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${room.title}\n${roomDate(room.date, context: context)} · ${displayLabel(context, room.region)}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: roomMuted, height: 1.7),
              ),
              if (room.availabilityStart != null && room.availabilityEnd != null) ...[
                const SizedBox(height: 8),
                Text(
                  '${korean ? '전체 가능 시간' : 'Available time range'} · ${room.availabilityStart}–${room.availabilityEnd}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: roomBlue, fontWeight: FontWeight.w600),
                ),
              ],
              const SizedBox(height: 28),
              if (!controller.online)
                RoomPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n(context).sampleItinerary,
                        style: TextStyle(
                          color: roomBlue,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        l10n(context).thisSampleItineraryIncludesAMealA,
                        style: TextStyle(color: roomMuted, height: 1.7),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 20),
              RoomPanel(
                child: Column(
                  children: [
                    for (var i = 0; i < room.course.length; i++) ...[
                      if (i > 0)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Divider(height: 1),
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: roomTint,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(
                                color: roomBlue,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  room.course[i].endTime == null
                                      ? room.course[i].time
                                      : '${room.course[i].time}–${room.course[i].endTime}',
                                  style: const TextStyle(
                                    color: roomBlue,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  room.course[i].title,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  room.course[i].description,
                                  style: const TextStyle(
                                    color: roomMuted,
                                    height: 1.5,
                                  ),
                                ),
                                if (room.members.any((member) => room.course[i].attendeeUids.contains(member.uid)))
                                  Text(
                                    '${korean ? '참여 가능' : 'Available'} · '
                                    '${room.members.where((member) => room.course[i].attendeeUids.contains(member.uid)).map((member) => displayMemberName(context, member)).join(', ')}',
                                    style: const TextStyle(color: roomMuted),
                                  ),
                                if (room.course[i].placeId != null)
                                  TextButton.icon(
                                    onPressed: () => _openVerifiedPlace(
                                      context,
                                      room.course[i].placeId!,
                                    ),
                                    icon: const Icon(
                                      Icons.map_outlined,
                                      size: 17,
                                    ),
                                    label: Text(l10n(context).viewOnKakaoMap),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),
              if (!confirmed && room.recommendationStale)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(l10n(context).outdatedItineraryNotice),
                ),
              if (!confirmed && controller.online)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RoomConditionsScreen(
                            controller: controller,
                            roomId: roomId,
                            initialDate: room.date,
                            initialRegion: room.region,
                          ),
                        ),
                      ),
                      child: Text(l10n(context).editMyPlanPreferences),
                    ),
                    if (controller.canGenerate(roomId) &&
                        room.allSubmitted && room.date != null && room.course.isNotEmpty)
                      OutlinedButton(
                        onPressed: controller.isRecommending(roomId) ? null : () async {
                          try {
                            await controller.recommendRemote(roomId);
                          } on PlanitApiException catch (error) {
                            if (context.mounted) {
                              showPlanitNotice(context, Text(displayError(context, error)));
                            }
                          }
                        },
                        child: Text(controller.isRecommending(roomId)
                            ? l10n(context).generatingAiRecommendations
                            : l10n(context).regenerateAiRecommendations),
                      ),
                  ],
                ),
              RoomAction(
                label: confirmed
                    ? l10n(context).planConfirmed
                    : !controller.canConfirm(roomId)
                    ? l10n(context).theRoomOwnerCanConfirmThePlan
                    : controller.isConfirming(roomId)
                    ? l10n(context).confirming
                    : l10n(context).confirmThisItinerary2,
                icon: Icons.check,
                onPressed:
                    !confirmed &&
                        controller.canConfirm(roomId) &&
                        !controller.isConfirming(roomId) &&
                        !controller.isRecommending(roomId) &&
                        room.allSubmitted &&
                        room.course.isNotEmpty
                    ? () => _confirm(context)
                    : null,
              ),
              if (!controller.online) const RoomDemoNotice(),
            ],
          ),
        ),
      );
    },
  );
}
